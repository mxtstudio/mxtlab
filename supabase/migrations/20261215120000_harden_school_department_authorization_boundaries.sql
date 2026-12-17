-- MXT Lab: enforce school, department, membership and recorder boundaries across staff review and student records.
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

-- HOD review authority must be tied to the actor's real school and active department,
-- not only to a department_roles row that could be stale or mismatched.
CREATE OR REPLACE FUNCTION mxt_private.can_review_department(
  p_department_id uuid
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
       AND membership.role = 'hod'
     WHERE actor.id = (SELECT auth.uid())
       AND actor.role = 'teacher'
       AND actor.school_id = department.school_id
       AND actor.department_id = department.id
       AND department.is_active IS TRUE
  );
$function$;

REVOKE ALL ON FUNCTION mxt_private.can_review_department(uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION mxt_private.can_review_department(uuid)
  TO authenticated;

-- Preserve the existing RPC signatures while enforcing the same HOD boundary
-- for every review_lesson_plan overload used by older clients.
CREATE OR REPLACE FUNCTION public.review_lesson_plan(
  _lesson_plan_id uuid,
  _decision public.lesson_plan_status,
  _notes text DEFAULT NULL::text
)
RETURNS public.lesson_plans
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_plan public.lesson_plans;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF _decision IS NULL OR _decision NOT IN ('APPROVED', 'REJECTED') THEN
    RAISE EXCEPTION 'decision must be APPROVED or REJECTED' USING ERRCODE = '22023';
  END IF;

  SELECT *
    INTO v_plan
    FROM public.lesson_plans
   WHERE id = _lesson_plan_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lesson plan not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_plan.status <> 'SUBMITTED' THEN
    RAISE EXCEPTION 'Lesson plan is not awaiting review' USING ERRCODE = '22023';
  END IF;

  IF NOT public.current_role_is_admin()
     AND NOT mxt_private.can_review_department(v_plan.department_id) THEN
    RAISE EXCEPTION 'Not authorized to review this department lesson plan'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.lesson_plans
     SET status = _decision,
         hod_review_notes = _notes,
         reviewed_by = (SELECT auth.uid()),
         reviewed_at = now()
   WHERE id = _lesson_plan_id
   RETURNING * INTO v_plan;

  RETURN v_plan;
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_lesson_plan(
  _lesson_plan_id uuid,
  _decision text,
  _notes text DEFAULT NULL::text
)
RETURNS public.lesson_plans
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_plan public.lesson_plans;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF _decision IS NULL OR _decision NOT IN ('APPROVED', 'REJECTED') THEN
    RAISE EXCEPTION 'decision must be APPROVED or REJECTED' USING ERRCODE = '22023';
  END IF;

  SELECT *
    INTO v_plan
    FROM public.lesson_plans
   WHERE id = _lesson_plan_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lesson plan not found' USING ERRCODE = 'P0002';
  END IF;

  IF v_plan.status <> 'SUBMITTED' THEN
    RAISE EXCEPTION 'Lesson plan is not awaiting review' USING ERRCODE = '22023';
  END IF;

  IF NOT public.current_role_is_admin()
     AND NOT mxt_private.can_review_department(v_plan.department_id) THEN
    RAISE EXCEPTION 'Not authorized to review this department lesson plan'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.lesson_plans
     SET status = _decision::public.lesson_plan_status,
         hod_review_notes = _notes,
         reviewed_by = (SELECT auth.uid()),
         reviewed_at = now()
   WHERE id = _lesson_plan_id
   RETURNING * INTO v_plan;

  RETURN v_plan;
END;
$function$;

CREATE OR REPLACE FUNCTION public.review_lesson_plan(
  p_lesson_plan_id uuid,
  p_approve boolean,
  p_notes text DEFAULT NULL::text
)
RETURNS public.lesson_plans
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_plan public.lesson_plans;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'A review decision is required' USING ERRCODE = '22023';
  END IF;

  SELECT *
    INTO v_plan
    FROM public.lesson_plans
   WHERE id = p_lesson_plan_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lesson plan not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_plan.status <> 'SUBMITTED' THEN
    RAISE EXCEPTION 'Lesson plan is not awaiting review' USING ERRCODE = '22023';
  END IF;
  IF NOT mxt_private.can_review_department(v_plan.department_id) THEN
    RAISE EXCEPTION 'Only this department''s HOD can review this lesson plan'
      USING ERRCODE = '42501';
  END IF;

  UPDATE public.lesson_plans
     SET status = CASE WHEN p_approve THEN 'APPROVED'::public.lesson_plan_status
                       ELSE 'REJECTED'::public.lesson_plan_status END,
         hod_review_notes = p_notes,
         reviewed_by = (SELECT auth.uid()),
         reviewed_at = now()
   WHERE id = p_lesson_plan_id
   RETURNING * INTO v_plan;

  INSERT INTO public.notifications (user_id, type, title, body, data)
  VALUES (
    v_plan.teacher_id,
    CASE WHEN p_approve THEN 'lesson_plan_approved' ELSE 'lesson_plan_rejected' END,
    CASE WHEN p_approve THEN 'Lesson plan approved' ELSE 'Lesson plan needs changes' END,
    COALESCE(p_notes, CASE WHEN p_approve THEN 'Your lesson plan was approved.' ELSE 'Your lesson plan was rejected.' END),
    jsonb_build_object('lesson_plan_id', v_plan.id, 'department_id', v_plan.department_id)
  );

  PERFORM public.log_audit_event(
    (SELECT auth.uid()), NULL,
    CASE WHEN p_approve THEN 'lesson_plan.approved' ELSE 'lesson_plan.rejected' END,
    'lesson_plans', v_plan.id,
    jsonb_build_object('status', 'SUBMITTED'),
    jsonb_build_object('status', v_plan.status, 'reviewed_by', (SELECT auth.uid())),
    CASE WHEN p_approve THEN 'info' ELSE 'warning' END
  );

  RETURN v_plan;
END;
$function$;

-- SAP review is HOD-only; the SAP's own school must also match its department.
CREATE OR REPLACE FUNCTION public.review_sap(
  p_sap_id uuid,
  p_approve boolean
)
RETURNS public.saps
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_sap public.saps;
  v_department_school uuid;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'A review decision is required' USING ERRCODE = '22023';
  END IF;

  SELECT *
    INTO v_sap
    FROM public.saps
   WHERE id = p_sap_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'SAP not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_sap.status <> 'submitted' THEN
    RAISE EXCEPTION 'SAP is not awaiting review' USING ERRCODE = '22023';
  END IF;

  SELECT d.school_id
    INTO v_department_school
    FROM public.departments d
   WHERE d.id = v_sap.department_id
     AND d.is_active IS TRUE;
  IF NOT FOUND OR v_sap.school_id IS DISTINCT FROM v_department_school THEN
    RAISE EXCEPTION 'SAP school does not match an active department'
      USING ERRCODE = '42501';
  END IF;
  IF NOT mxt_private.can_review_department(v_sap.department_id) THEN
    RAISE EXCEPTION 'Only this department''s HOD can review this SAP'
      USING ERRCODE = '42501';
  END IF;

  IF p_approve THEN
    UPDATE public.saps
       SET status = 'approved', approved_at = now(), approved_by = (SELECT auth.uid())
     WHERE id = p_sap_id
     RETURNING * INTO v_sap;
  ELSE
    UPDATE public.saps
       SET status = 'draft'
     WHERE id = p_sap_id
     RETURNING * INTO v_sap;
  END IF;

  INSERT INTO public.notifications (user_id, type, title, body, data)
  VALUES (
    v_sap.teacher_id,
    CASE WHEN p_approve THEN 'sap_approved' ELSE 'sap_sent_back' END,
    CASE WHEN p_approve THEN 'SAP approved' ELSE 'SAP sent back for changes' END,
    CASE WHEN p_approve THEN 'Your assessment plan was approved.' ELSE 'Your assessment plan was sent back to draft.' END,
    jsonb_build_object('sap_id', v_sap.id, 'department_id', v_sap.department_id)
  );

  PERFORM public.log_audit_event(
    (SELECT auth.uid()), NULL,
    CASE WHEN p_approve THEN 'sap.approved' ELSE 'sap.sent_back' END,
    'saps', v_sap.id,
    jsonb_build_object('status', 'submitted'),
    jsonb_build_object('status', v_sap.status, 'reviewed_by', (SELECT auth.uid())),
    CASE WHEN p_approve THEN 'info' ELSE 'warning' END
  );

  RETURN v_sap;
END;
$function$;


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
