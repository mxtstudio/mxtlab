
CREATE OR REPLACE FUNCTION public.list_assignable_accounts()
RETURNS TABLE(id uuid, full_name text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT p.id,p.full_name
    FROM public.profiles p
   WHERE p.role='teacher'
     AND p.department_id IS NULL
     AND NOT EXISTS (SELECT 1 FROM public.department_roles dr WHERE dr.profile_id=p.id)
     AND EXISTS (
       SELECT 1 FROM public.profiles actor
        WHERE actor.id=(SELECT auth.uid())
          AND actor.role='teacher'
          AND actor.department_id IS NOT NULL
          AND actor.school_id=p.school_id
          AND EXISTS (
            SELECT 1 FROM public.department_roles dr
             WHERE dr.profile_id=actor.id AND dr.department_id=actor.department_id AND dr.role='hod'
          )
     )
   ORDER BY p.full_name;
$function$;

CREATE OR REPLACE FUNCTION public.assign_department_member(
  _profile_id uuid,_department_id uuid,_dept_role text,_subjects text[]
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_actor_id uuid := (SELECT auth.uid());
  v_actor_role text;
  v_actor_school uuid;
  v_actor_department uuid;
  v_department_school uuid;
  v_department_active boolean;
  v_target_role text;
  v_target_school uuid;
  v_target_department uuid;
  v_is_admin boolean;
  v_updated integer;
BEGIN
  IF v_actor_id IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF _profile_id IS NULL OR _department_id IS NULL THEN RAISE EXCEPTION 'A target profile and department are required'; END IF;
  IF _dept_role IS NULL OR _dept_role NOT IN ('teacher','hod') THEN RAISE EXCEPTION 'Department role must be teacher or hod'; END IF;

  SELECT d.school_id,d.is_active INTO v_department_school,v_department_active
    FROM public.departments d WHERE d.id=_department_id;
  IF NOT FOUND OR v_department_active IS NOT TRUE THEN RAISE EXCEPTION 'Department not found or inactive'; END IF;

  SELECT p.role,p.school_id,p.department_id INTO v_actor_role,v_actor_school,v_actor_department
    FROM public.profiles p WHERE p.id=v_actor_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Actor profile not found'; END IF;

  v_is_admin := public.current_role_is_admin();
  IF NOT v_is_admin AND (
    v_actor_role IS DISTINCT FROM 'teacher'
    OR v_actor_school IS DISTINCT FROM v_department_school
    OR v_actor_department IS DISTINCT FROM _department_id
    OR NOT EXISTS (SELECT 1 FROM public.department_roles dr
      WHERE dr.department_id=_department_id AND dr.profile_id=v_actor_id AND dr.role='hod')
  ) THEN RAISE EXCEPTION 'Only this department''s HOD or an administrator can assign members'; END IF;
  IF NOT v_is_admin AND _dept_role<>'teacher' THEN
    RAISE EXCEPTION 'Only an administrator can appoint a department HOD';
  END IF;

  SELECT p.role,p.school_id,p.department_id INTO v_target_role,v_target_school,v_target_department
    FROM public.profiles p WHERE p.id=_profile_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Target profile not found'; END IF;
  IF v_target_role IS DISTINCT FROM 'teacher' THEN
    RAISE EXCEPTION 'Only an approved teacher account can be assigned to a department';
  END IF;
  IF v_target_school IS DISTINCT FROM v_department_school THEN
    RAISE EXCEPTION 'Target teacher must belong to the department''s school';
  END IF;
  IF v_target_department IS NOT NULL AND v_target_department<>_department_id THEN
    RAISE EXCEPTION 'Target teacher is already assigned to another department';
  END IF;
  IF EXISTS (SELECT 1 FROM public.department_roles dr WHERE dr.profile_id=_profile_id AND dr.department_id<>_department_id) THEN
    RAISE EXCEPTION 'Target teacher already has another department membership';
  END IF;
  IF _dept_role='teacher' AND EXISTS (
    SELECT 1 FROM public.department_roles dr
     WHERE dr.department_id=_department_id AND dr.profile_id=_profile_id AND dr.role='hod'
  ) THEN RAISE EXCEPTION 'Assign another HOD before changing the current HOD to teacher'; END IF;

  IF _dept_role='hod' THEN
    UPDATE public.department_roles SET role='teacher'
     WHERE department_id=_department_id AND role='hod' AND profile_id<>_profile_id;
    UPDATE public.departments SET head_of_department_id=_profile_id
     WHERE id=_department_id AND head_of_department_id IS DISTINCT FROM _profile_id;
  END IF;

  UPDATE public.profiles
     SET department_id=_department_id,subjects=COALESCE(_subjects,ARRAY[]::text[])
   WHERE id=_profile_id AND role='teacher' AND school_id=v_department_school
     AND (department_id IS NULL OR department_id=_department_id);
  GET DIAGNOSTICS v_updated=ROW_COUNT;
  IF v_updated<>1 THEN RAISE EXCEPTION 'Target teacher changed during assignment; refresh and try again'; END IF;

  INSERT INTO public.department_roles(department_id,profile_id,role)
  VALUES(_department_id,_profile_id,_dept_role)
  ON CONFLICT(department_id,profile_id) DO UPDATE SET role=EXCLUDED.role;
END;
$function$;

CREATE OR REPLACE FUNCTION public.remove_department_member(_profile_id uuid,_department_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_actor_id uuid := (SELECT auth.uid());
  v_actor_role text;
  v_actor_school uuid;
  v_actor_department uuid;
  v_department_school uuid;
  v_target_role text;
  v_target_school uuid;
  v_target_department uuid;
  v_membership_role text;
  v_is_admin boolean;
  v_deleted integer;
  v_remaining_department uuid;
BEGIN
  IF v_actor_id IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  IF _profile_id IS NULL OR _department_id IS NULL THEN RAISE EXCEPTION 'A target profile and department are required'; END IF;

  SELECT d.school_id INTO v_department_school FROM public.departments d WHERE d.id=_department_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Department not found'; END IF;

  SELECT p.role,p.school_id,p.department_id INTO v_actor_role,v_actor_school,v_actor_department
    FROM public.profiles p WHERE p.id=v_actor_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Actor profile not found'; END IF;

  v_is_admin := public.current_role_is_admin();
  IF NOT v_is_admin AND (
    v_actor_role IS DISTINCT FROM 'teacher'
    OR v_actor_school IS DISTINCT FROM v_department_school
    OR v_actor_department IS DISTINCT FROM _department_id
    OR NOT EXISTS (SELECT 1 FROM public.department_roles dr
      WHERE dr.department_id=_department_id AND dr.profile_id=v_actor_id AND dr.role='hod')
  ) THEN RAISE EXCEPTION 'Only this department''s HOD or an administrator can remove members'; END IF;

  SELECT p.role,p.school_id,p.department_id INTO v_target_role,v_target_school,v_target_department
    FROM public.profiles p WHERE p.id=_profile_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Target profile not found'; END IF;
  IF v_target_role IS DISTINCT FROM 'teacher' THEN RAISE EXCEPTION 'Only teacher accounts can be removed from department membership'; END IF;
  IF v_target_department IS DISTINCT FROM _department_id THEN RAISE EXCEPTION 'Target account is not assigned to this department'; END IF;
  IF NOT v_is_admin AND v_target_school IS DISTINCT FROM v_department_school THEN RAISE EXCEPTION 'Target teacher does not belong to this school'; END IF;

  SELECT dr.role INTO v_membership_role FROM public.department_roles dr
   WHERE dr.department_id=_department_id AND dr.profile_id=_profile_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Department membership not found'; END IF;
  IF v_membership_role='hod' AND NOT v_is_admin THEN
    RAISE EXCEPTION 'Only an administrator can remove or replace the department HOD';
  END IF;

  IF v_membership_role='hod' THEN
    UPDATE public.department_roles SET role='teacher'
     WHERE department_id=_department_id AND profile_id=_profile_id;
    UPDATE public.departments SET head_of_department_id=NULL
     WHERE id=_department_id AND head_of_department_id=_profile_id;
  END IF;

  DELETE FROM public.department_roles WHERE department_id=_department_id AND profile_id=_profile_id;
  GET DIAGNOSTICS v_deleted=ROW_COUNT;
  IF v_deleted<>1 THEN RAISE EXCEPTION 'Department membership not found'; END IF;

  SELECT dr.department_id INTO v_remaining_department
    FROM public.department_roles dr WHERE dr.profile_id=_profile_id LIMIT 1;
  UPDATE public.profiles
     SET department_id=v_remaining_department,
         subjects=CASE WHEN v_remaining_department IS NULL THEN ARRAY[]::text[] ELSE subjects END
   WHERE id=_profile_id AND department_id=_department_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_assign_teacher_to_department(
  _profile_id uuid,_department_id uuid,_dept_role text
)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_department_school uuid;
  v_department_active boolean;
  v_target_role text;
  v_target_department uuid;
  v_subjects text[];
BEGIN
  IF auth.uid() IS NULL OR NOT public.current_role_is_admin() THEN RAISE EXCEPTION 'Administrator access required'; END IF;
  IF _profile_id IS NULL OR _department_id IS NULL THEN RAISE EXCEPTION 'A teacher and department are required'; END IF;
  IF _dept_role IS NULL OR _dept_role NOT IN ('teacher','hod') THEN RAISE EXCEPTION 'Department role must be teacher or hod'; END IF;

  SELECT d.school_id,d.is_active INTO v_department_school,v_department_active
    FROM public.departments d WHERE d.id=_department_id;
  IF NOT FOUND OR v_department_active IS NOT TRUE THEN RAISE EXCEPTION 'Department not found or inactive'; END IF;

  SELECT p.role,p.department_id,p.subjects INTO v_target_role,v_target_department,v_subjects
    FROM public.profiles p WHERE p.id=_profile_id FOR UPDATE;
  IF NOT FOUND OR v_target_role IS DISTINCT FROM 'teacher' THEN
    RAISE EXCEPTION 'Only an existing approved teacher account can be assigned';
  END IF;
  IF v_target_department IS NOT NULL AND v_target_department<>_department_id THEN
    RAISE EXCEPTION 'Teacher is already assigned to another department';
  END IF;
  IF EXISTS (SELECT 1 FROM public.department_roles dr WHERE dr.profile_id=_profile_id AND dr.department_id<>_department_id) THEN
    RAISE EXCEPTION 'Teacher already has another department membership';
  END IF;

  UPDATE public.profiles SET school_id=v_department_school WHERE id=_profile_id AND role='teacher';
  PERFORM public.assign_department_member(_profile_id,_department_id,_dept_role,COALESCE(v_subjects,ARRAY[]::text[]));
END;
$function$;

REVOKE ALL ON FUNCTION public.list_assignable_accounts() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.list_assignable_accounts() TO authenticated;
REVOKE ALL ON FUNCTION public.assign_department_member(uuid,uuid,text,text[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.assign_department_member(uuid,uuid,text,text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.remove_department_member(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.remove_department_member(uuid,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.admin_assign_teacher_to_department(uuid,uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_assign_teacher_to_department(uuid,uuid,text) TO authenticated;
