-- Run against a staging database after applying the authorization migrations.
-- All writes are enclosed in exception subtransactions and rolled back.
DO $tests$
DECLARE
  v_admin uuid;
  v_student_one uuid;
  v_student_two uuid;
  v_department uuid;
  v_department_school uuid;
  v_test_school uuid := gen_random_uuid();
  v_actor uuid;
  v_requester uuid;
  v_request_id uuid;
BEGIN
  SELECT id INTO v_admin FROM public.profiles WHERE role='admin' LIMIT 1;
  SELECT id INTO v_student_one FROM public.profiles WHERE role='student' AND department_id IS NULL ORDER BY id LIMIT 1;
  SELECT id INTO v_student_two FROM public.profiles WHERE role='student' AND department_id IS NULL AND id <> v_student_one ORDER BY id LIMIT 1;
  SELECT id, school_id INTO v_department, v_department_school FROM public.departments WHERE is_active IS TRUE LIMIT 1;
  IF v_admin IS NULL OR v_student_one IS NULL OR v_student_two IS NULL OR v_department IS NULL THEN
    RAISE EXCEPTION 'Test fixture preconditions not met';
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  BEGIN
    UPDATE public.profiles SET school_id=v_department_school WHERE id=v_student_one;
    PERFORM public.assign_department_member(v_student_one,v_department,'teacher',ARRAY['Agriculture']);
    RAISE EXCEPTION 'ROLLBACK_SUCCESSFUL_ASSIGNMENT';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'ROLLBACK_SUCCESSFUL_ASSIGNMENT' THEN RAISE; END IF;
  END;

  BEGIN
    INSERT INTO public.schools(id,name,slug)
    VALUES(v_test_school,'Security regression test','mxt-security-'||substr(v_test_school::text,1,8));
    UPDATE public.profiles SET school_id=v_test_school WHERE id=v_student_one;
    PERFORM public.assign_department_member(v_student_one,v_department,'teacher',ARRAY['Agriculture']);
    RAISE EXCEPTION 'CROSS_SCHOOL_ASSIGNMENT_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='CROSS_SCHOOL_ASSIGNMENT_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE 'Target account must belong to the department%' THEN RAISE; END IF;
  END;

  PERFORM set_config('request.jwt.claim.sub',v_student_two::text,true);
  BEGIN
    PERFORM public.assign_department_member(v_student_one,v_department,'teacher',ARRAY[]::text[]);
    RAISE EXCEPTION 'UNAUTHORIZED_ASSIGNMENT_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='UNAUTHORIZED_ASSIGNMENT_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE 'Only this department%' THEN RAISE; END IF;
  END;

  SELECT id INTO v_actor FROM public.profiles WHERE role='teacher' ORDER BY id LIMIT 1;
  SELECT id INTO v_requester FROM public.profiles WHERE role='teacher' AND id<>v_actor ORDER BY id LIMIT 1;
  IF v_actor IS NULL OR v_requester IS NULL THEN RAISE EXCEPTION 'Teacher request fixtures missing'; END IF;
  BEGIN
    UPDATE public.profiles SET school_id=v_department_school,department_id=v_department WHERE id=v_actor;
    UPDATE public.profiles SET school_id='00000000-0000-0000-0000-000000000001'::uuid,department_id=NULL WHERE id=v_requester;
    INSERT INTO public.department_roles(department_id,profile_id,role)
    VALUES(v_department,v_actor,'hod')
    ON CONFLICT(department_id,profile_id) DO UPDATE SET role='hod';
    INSERT INTO public.teacher_requests(school_id,department_id,email,full_name,requested_by)
    VALUES(v_department_school,v_department,'regression@example.invalid','Synthetic Regression Teacher',v_requester)
    RETURNING id INTO v_request_id;
    PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
    PERFORM public.approve_or_decline_teacher_request(v_request_id,true,'rollback-only regression test');
    RAISE EXCEPTION 'ROLLBACK_SUCCESSFUL_TEACHER_APPROVAL';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'ROLLBACK_SUCCESSFUL_TEACHER_APPROVAL' THEN RAISE; END IF;
  END;

  IF has_table_privilege('authenticated','public.conversation_members','INSERT') THEN
    RAISE EXCEPTION 'conversation_members INSERT privilege remains';
  END IF;
  IF has_table_privilege('authenticated','public.teacher_requests','UPDATE') THEN
    RAISE EXCEPTION 'teacher_requests UPDATE privilege remains';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='profiles'
      AND policyname='profiles_insert_self_student_or_admin'
      AND with_check LIKE '%role = ''student''%'
  ) THEN RAISE EXCEPTION 'student-only profile insert policy missing'; END IF;
END;
$tests$;
SELECT 'authorization regression tests passed; test writes rolled back' AS result;


-- HOD roster visibility uses a scoped RPC instead of a direct profiles join.
DO $hod_listing$
DECLARE
  v_actor uuid;
  v_other uuid;
  v_department uuid;
  v_school uuid;
  v_student uuid;
  v_count integer;
BEGIN
  SELECT id INTO v_actor FROM public.profiles WHERE role='teacher' ORDER BY id LIMIT 1;
  SELECT id INTO v_other FROM public.profiles WHERE role='teacher' AND id<>v_actor ORDER BY id LIMIT 1;
  SELECT id,school_id INTO v_department,v_school FROM public.departments WHERE is_active IS TRUE LIMIT 1;
  SELECT id INTO v_student FROM public.profiles WHERE role='student' LIMIT 1;
  IF v_actor IS NULL OR v_other IS NULL OR v_department IS NULL OR v_student IS NULL THEN
    RAISE EXCEPTION 'HOD listing test fixtures missing';
  END IF;

  BEGIN
    UPDATE public.profiles SET school_id=v_school WHERE id IN (v_actor,v_other);
    INSERT INTO public.department_roles(department_id,profile_id,role)
    VALUES(v_department,v_actor,'hod')
    ON CONFLICT(department_id,profile_id) DO UPDATE SET role='hod';
    PERFORM set_config('request.jwt.claim.sub',v_actor::text,true);
    SELECT count(*) INTO v_count FROM public.list_department_members(v_department);
    IF v_count <> 2 THEN RAISE EXCEPTION 'Expected two department members, found %',v_count; END IF;
    RAISE EXCEPTION 'ROLLBACK_SUCCESSFUL_HOD_LISTING';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'ROLLBACK_SUCCESSFUL_HOD_LISTING' THEN RAISE; END IF;
  END;

  PERFORM set_config('request.jwt.claim.sub',v_student::text,true);
  BEGIN
    PERFORM * FROM public.list_department_members(v_department);
    RAISE EXCEPTION 'UNAUTHORIZED_MEMBER_LISTING_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM='UNAUTHORIZED_MEMBER_LISTING_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE 'Only this department%' THEN RAISE; END IF;
  END;
END;
$hod_listing$;
