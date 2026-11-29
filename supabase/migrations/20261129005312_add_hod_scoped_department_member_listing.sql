CREATE OR REPLACE FUNCTION public.list_department_members(_department_id uuid)
RETURNS TABLE(profile_id uuid, full_name text, subjects text[], role text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_actor_id uuid := (SELECT auth.uid());
  v_department_school uuid;
  v_is_admin boolean;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;
  IF _department_id IS NULL THEN
    RAISE EXCEPTION 'A department is required';
  END IF;

  SELECT d.school_id INTO v_department_school
    FROM public.departments d WHERE d.id = _department_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Department not found'; END IF;

  v_is_admin := public.current_role_is_admin();

  IF NOT v_is_admin AND NOT EXISTS (
    SELECT 1
      FROM public.profiles actor
      JOIN public.department_roles dr
        ON dr.profile_id = actor.id
       AND dr.department_id = _department_id
       AND dr.role = 'hod'
     WHERE actor.id = v_actor_id
       AND actor.role = 'teacher'
       AND actor.school_id = v_department_school
       AND actor.department_id = _department_id
  ) THEN
    RAISE EXCEPTION 'Only this department''s HOD or an administrator can view department members';
  END IF;

  RETURN QUERY
  SELECT dr.profile_id, p.full_name, p.subjects, dr.role
    FROM public.department_roles dr
    JOIN public.profiles p ON p.id = dr.profile_id
   WHERE dr.department_id = _department_id
     AND (v_is_admin OR (p.school_id = v_department_school AND p.department_id = _department_id))
   ORDER BY CASE WHEN dr.role = 'hod' THEN 0 ELSE 1 END, p.full_name;
END;
$function$;

REVOKE ALL ON FUNCTION public.list_department_members(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_department_members(uuid) TO authenticated;
