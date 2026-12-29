-- Preserve the designated global-school placeholder workflow without granting
-- blanket cross-school access. A placeholder teacher must still have an explicit,
-- active department assignment and membership for the exact department being accessed.

CREATE OR REPLACE FUNCTION mxt_private.can_access_department_student_record(
  p_department_id uuid,
  p_student_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
      FROM public.profiles actor
      JOIN public.departments department
        ON department.id = p_department_id
      JOIN public.department_roles membership
        ON membership.department_id = department.id
       AND membership.profile_id = actor.id
      JOIN public.profiles student
        ON student.id = p_student_id
     WHERE actor.id = (SELECT auth.uid())
       AND actor.role = 'teacher'
       AND actor.department_id = department.id
       AND (
         actor.school_id = department.school_id
         OR actor.school_id = '00000000-0000-0000-0000-000000000001'::uuid
       )
       AND department.is_active IS TRUE
       AND membership.role IN ('teacher', 'hod')
       AND student.role = 'student'
       AND student.school_id = department.school_id
  );
$function$;

REVOKE ALL ON FUNCTION mxt_private.can_access_department_student_record(uuid, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION mxt_private.can_access_department_student_record(uuid, uuid)
  TO authenticated;
