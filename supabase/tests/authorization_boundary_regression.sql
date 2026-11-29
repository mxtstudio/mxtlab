-- Run in Supabase SQL Editor. All fixture mutations are inside a subtransaction and rolled back.
DO $regression$
DECLARE
  v_admin uuid;
  v_teacher1 uuid;
  v_teacher2 uuid;
  v_student1 uuid;
  v_student2 uuid;
  v_department uuid;
  v_school uuid;
  v_other_school uuid;
  v_count integer;
  v_role text;
  v_school_after uuid;
  v_department_after uuid;
BEGIN
  SELECT id INTO v_admin FROM public.profiles WHERE role='admin' LIMIT 1;
  SELECT id INTO v_teacher1 FROM public.profiles WHERE role='teacher' ORDER BY id LIMIT 1;
  SELECT id INTO v_teacher2 FROM public.profiles WHERE role='teacher' AND id<>v_teacher1 ORDER BY id LIMIT 1;
  SELECT id INTO v_student1 FROM public.profiles WHERE role='student' ORDER BY id LIMIT 1;
  SELECT id INTO v_student2 FROM public.profiles WHERE role='student' AND id<>v_student1 ORDER BY id LIMIT 1;
  SELECT id,school_id INTO v_department,v_school FROM public.departments WHERE is_active IS TRUE LIMIT 1;
  SELECT id INTO v_other_school FROM public.schools WHERE id<>v_school LIMIT 1;
  IF v_admin IS NULL OR v_teacher1 IS NULL OR v_teacher2 IS NULL OR v_student1 IS NULL OR v_student2 IS NULL OR v_department IS NULL OR v_school IS NULL OR v_other_school IS NULL THEN
    RAISE EXCEPTION 'Department assignment regression fixtures missing';
  END IF;

  BEGIN
    PERFORM set_config('request.jwt.claim.sub',v_admin::text,true);
    PERFORM public.admin_assign_teacher_to_department(v_teacher1,v_department,'hod');
    PERFORM public.admin_assign_teacher_to_department(v_teacher2,v_department,'teacher');
    SELECT role,school_id,department_id INTO v_role,v_school_after,v_department_after FROM public.profiles WHERE id=v_teacher1;
    IF v_role<>'teacher' OR v_school_after<>v_school OR v_department_after<>v_department THEN
      RAISE EXCEPTION 'Admin HOD setup did not preserve teacher role and align school/department';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.department_roles WHERE department_id=v_department AND profile_id=v_teacher1 AND role='hod') THEN
      RAISE EXCEPTION 'Admin HOD setup did not create HOD membership';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.departments WHERE id=v_department AND head_of_department_id=v_teacher1) THEN
      RAISE EXCEPTION 'Admin HOD setup did not update department head';
    END IF;

    DELETE FROM public.department_roles WHERE department_id=v_department AND profile_id=v_teacher2;
    UPDATE public.profiles SET department_id=NULL,school_id=v_school WHERE id=v_teacher2;
    PERFORM set_config('request.jwt.claim.sub',v_teacher1::text,true);
    SELECT count(*) INTO v_count FROM public.list_assignable_accounts() WHERE id=v_teacher2;
    IF v_count<>1 THEN RAISE EXCEPTION 'HOD candidate RPC did not return eligible teacher'; END IF;

    PERFORM public.assign_department_member(v_teacher2,v_department,'teacher',ARRAY['Agriculture']::text[]);
    SELECT role,school_id,department_id INTO v_role,v_school_after,v_department_after FROM public.profiles WHERE id=v_teacher2;
    IF v_role<>'teacher' OR v_school_after<>v_school OR v_department_after<>v_department THEN
      RAISE EXCEPTION 'HOD assignment changed teacher role or failed school scope';
    END IF;
    SELECT count(*) INTO v_count FROM public.list_department_members(v_department);
    IF v_count<>2 THEN RAISE EXCEPTION 'HOD roster expected two members, found %',v_count; END IF;

    BEGIN
      PERFORM public.assign_department_member(v_student1,v_department,'teacher',ARRAY[]::text[]);
      RAISE EXCEPTION 'STUDENT_PROMOTION_WAS_NOT_REJECTED';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM='STUDENT_PROMOTION_WAS_NOT_REJECTED' THEN RAISE; END IF;
      IF SQLERRM NOT LIKE 'Only an approved teacher account%' THEN RAISE; END IF;
    END;

    BEGIN
      PERFORM public.assign_department_member(v_teacher2,v_department,'hod',ARRAY[]::text[]);
      RAISE EXCEPTION 'HOD_APPOINTMENT_WAS_NOT_REJECTED';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM='HOD_APPOINTMENT_WAS_NOT_REJECTED' THEN RAISE; END IF;
      IF SQLERRM NOT LIKE 'Only an administrator can appoint%' THEN RAISE; END IF;
    END;

    UPDATE public.profiles SET department_id=NULL,school_id=v_other_school WHERE id=v_teacher2;
    DELETE FROM public.department_roles WHERE department_id=v_department AND profile_id=v_teacher2;
    BEGIN
      PERFORM public.assign_department_member(v_teacher2,v_department,'teacher',ARRAY[]::text[]);
      RAISE EXCEPTION 'CROSS_SCHOOL_ASSIGNMENT_WAS_NOT_REJECTED';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM='CROSS_SCHOOL_ASSIGNMENT_WAS_NOT_REJECTED' THEN RAISE; END IF;
      IF SQLERRM NOT LIKE 'Target teacher must belong%' THEN RAISE; END IF;
    END;

    UPDATE public.profiles SET school_id=v_school,department_id=NULL WHERE id=v_teacher2;
    PERFORM public.assign_department_member(v_teacher2,v_department,'teacher',ARRAY[]::text[]);
    PERFORM public.remove_department_member(v_teacher2,v_department);
    SELECT role,department_id INTO v_role,v_department_after FROM public.profiles WHERE id=v_teacher2;
    IF v_role<>'teacher' OR v_department_after IS NOT NULL THEN
      RAISE EXCEPTION 'Removing department membership demoted or left teacher assigned';
    END IF;

    PERFORM set_config('request.jwt.claim.sub',v_student2::text,true);
    BEGIN
      PERFORM public.admin_assign_teacher_to_department(v_teacher2,v_department,'teacher');
      RAISE EXCEPTION 'NON_ADMIN_USED_ADMIN_SETUP_RPC';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM='NON_ADMIN_USED_ADMIN_SETUP_RPC' THEN RAISE; END IF;
      IF SQLERRM NOT LIKE 'Administrator access required%' THEN RAISE; END IF;
    END;
    SELECT count(*) INTO v_count FROM public.list_assignable_accounts();
    IF v_count<>0 THEN RAISE EXCEPTION 'Non-HOD received assignable teacher candidates'; END IF;
    BEGIN
      PERFORM * FROM public.list_department_members(v_department);
      RAISE EXCEPTION 'STUDENT_READ_HOD_ROSTER_WAS_NOT_REJECTED';
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM='STUDENT_READ_HOD_ROSTER_WAS_NOT_REJECTED' THEN RAISE; END IF;
      IF SQLERRM NOT LIKE 'Only this department%' THEN RAISE; END IF;
    END;

    RAISE EXCEPTION 'ROLLBACK_SUCCESSFUL_DEPARTMENT_ASSIGNMENT';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM<>'ROLLBACK_SUCCESSFUL_DEPARTMENT_ASSIGNMENT' THEN RAISE; END IF;
  END;
END;
$regression$;
SELECT 'Approved-teacher assignment, school scoping, HOD appointment, student-promotion denial, roster access and role-preservation checks passed; all test writes rolled back' AS result;
