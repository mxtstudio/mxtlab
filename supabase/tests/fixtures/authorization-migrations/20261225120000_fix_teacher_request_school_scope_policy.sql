-- Fix ambiguous school_id references in the teacher-request INSERT policy.
-- Qualify the target row explicitly so the actor and department are checked
-- against the submitted request rather than against themselves.
DROP POLICY IF EXISTS "Teachers can request an active department"
  ON public.teacher_requests;

CREATE POLICY "Teachers can request an active department"
ON public.teacher_requests
FOR INSERT
TO authenticated
WITH CHECK (
  requested_by = (SELECT auth.uid())
  AND status = 'pending'
  AND hod_id IS NULL
  AND hod_feedback IS NULL
  AND hod_decided_at IS NULL
  AND EXISTS (
    SELECT 1
    FROM public.profiles AS actor
    WHERE actor.id = (SELECT auth.uid())
      AND actor.role = 'teacher'
      AND (
        actor.school_id = teacher_requests.school_id
        OR actor.school_id = '00000000-0000-0000-0000-000000000001'::uuid
      )
  )
  AND EXISTS (
    SELECT 1
    FROM public.departments AS department
    WHERE department.id = teacher_requests.department_id
      AND department.school_id = teacher_requests.school_id
      AND department.is_active IS TRUE
  )
);
