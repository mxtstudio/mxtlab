-- MXT Lab: enforce school, department, membership and recorder boundaries for attendance and behaviour records.
-- This migration is forward-only. It does not rewrite existing student or teacher records.

CREATE SCHEMA IF NOT EXISTS mxt_private;
REVOKE ALL ON SCHEMA mxt_private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA mxt_private TO authenticated;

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
       AND actor.school_id = department.school_id
       AND actor.department_id = department.id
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

-- Keep the original recorder attribution immutable during client-side corrections.
CREATE OR REPLACE FUNCTION mxt_private.prevent_attendance_recorder_change()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
BEGIN
  IF (SELECT auth.uid()) IS NOT NULL
     AND NEW.recorded_by IS DISTINCT FROM OLD.recorded_by THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Attendance recorder attribution cannot be changed';
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION mxt_private.prevent_attendance_recorder_change()
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION mxt_private.prevent_attendance_recorder_change()
  TO authenticated;

DROP TRIGGER IF EXISTS attendance_recorder_attribution_immutable
  ON public.attendance_records;
CREATE TRIGGER attendance_recorder_attribution_immutable
  BEFORE UPDATE OF recorded_by ON public.attendance_records
  FOR EACH ROW
  EXECUTE FUNCTION mxt_private.prevent_attendance_recorder_change();

ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.behavior_notes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Department members can view attendance"
  ON public.attendance_records;
CREATE POLICY "Department members can view attendance"
  ON public.attendance_records
  FOR SELECT
  TO authenticated
  USING (
    mxt_private.can_access_department_student_record(department_id, student_id)
  );

DROP POLICY IF EXISTS "Department members can record attendance"
  ON public.attendance_records;
CREATE POLICY "Department members can record attendance"
  ON public.attendance_records
  FOR INSERT
  TO authenticated
  WITH CHECK (
    mxt_private.can_access_department_student_record(department_id, student_id)
    AND recorded_by = (SELECT auth.uid())
  );

DROP POLICY IF EXISTS "Department members can update attendance"
  ON public.attendance_records;
CREATE POLICY "Department members can update attendance"
  ON public.attendance_records
  FOR UPDATE
  TO authenticated
  USING (
    mxt_private.can_access_department_student_record(department_id, student_id)
  )
  WITH CHECK (
    mxt_private.can_access_department_student_record(department_id, student_id)
  );

DROP POLICY IF EXISTS "Department members can view behavior notes"
  ON public.behavior_notes;
CREATE POLICY "Department members can view behavior notes"
  ON public.behavior_notes
  FOR SELECT
  TO authenticated
  USING (
    mxt_private.can_access_department_student_record(department_id, student_id)
  );

DROP POLICY IF EXISTS "Department members can record behavior notes"
  ON public.behavior_notes;
CREATE POLICY "Department members can record behavior notes"
  ON public.behavior_notes
  FOR INSERT
  TO authenticated
  WITH CHECK (
    mxt_private.can_access_department_student_record(department_id, student_id)
    AND recorded_by = (SELECT auth.uid())
  );
