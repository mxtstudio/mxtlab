-- Run after attendance_behavior_rls_fixture.sql and the matching migration.
-- All synthetic records and test mutations are rolled back.

BEGIN;

INSERT INTO public.schools (id, name) VALUES
  ('11111111-1111-4111-8111-111111111111', 'Test School A'),
  ('22222222-2222-4222-8222-222222222222', 'Test School B'),
  ('00000000-0000-0000-0000-000000000001', 'Global teacher placeholder');

INSERT INTO public.departments (id, school_id, is_active)
VALUES ('33333333-3333-4333-8333-333333333333',
        '11111111-1111-4111-8111-111111111111', true);

INSERT INTO public.profiles (id, role, school_id, department_id) VALUES
  ('44444444-4444-4444-8444-444444444444', 'teacher',
   '11111111-1111-4111-8111-111111111111', '33333333-3333-4333-8333-333333333333'),
  ('55555555-5555-4555-8555-555555555555', 'teacher',
   '11111111-1111-4111-8111-111111111111', '33333333-3333-4333-8333-333333333333'),
  ('66666666-6666-4666-8666-666666666666', 'teacher',
   '22222222-2222-4222-8222-222222222222', '33333333-3333-4333-8333-333333333333'),
  ('77777777-7777-4777-8777-777777777777', 'teacher',
   '11111111-1111-4111-8111-111111111111', NULL),
  ('88888888-8888-4888-8888-888888888888', 'admin',
   '11111111-1111-4111-8111-111111111111', NULL),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'teacher',
   '11111111-1111-4111-8111-111111111111', '33333333-3333-4333-8333-333333333333'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'teacher',
   '00000000-0000-0000-0000-000000000001', '33333333-3333-4333-8333-333333333333'),
  ('99999999-9999-4999-8999-999999999991', 'student',
   '11111111-1111-4111-8111-111111111111', NULL),
  ('99999999-9999-4999-8999-999999999992', 'student',
   '22222222-2222-4222-8222-222222222222', NULL);

INSERT INTO public.department_roles (department_id, profile_id, role) VALUES
  ('33333333-3333-4333-8333-333333333333',
   '44444444-4444-4444-8444-444444444444', 'teacher'),
  ('33333333-3333-4333-8333-333333333333',
   '55555555-5555-4555-8555-555555555555', 'teacher'),
  ('33333333-3333-4333-8333-333333333333',
   '66666666-6666-4666-8666-666666666666', 'hod'),
  ('33333333-3333-4333-8333-333333333333',
   'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'hod'),
  ('33333333-3333-4333-8333-333333333333',
   'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'teacher');

-- Synthetic review records include a HOD membership whose profile school is wrong.
INSERT INTO public.lesson_plans (id, teacher_id, department_id, status) VALUES
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', 'SUBMITTED'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', 'SUBMITTED'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', 'SUBMITTED'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb4', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', 'SUBMITTED'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', 'SUBMITTED'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb6', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', 'SUBMITTED'),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', 'SUBMITTED');

INSERT INTO public.saps (id, teacher_id, department_id, school_id, status) VALUES
  ('cccccccc-cccc-4ccc-8ccc-ccccccccccc1', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', '11111111-1111-4111-8111-111111111111', 'submitted'),
  ('cccccccc-cccc-4ccc-8ccc-ccccccccccc2', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', '11111111-1111-4111-8111-111111111111', 'submitted'),
  ('cccccccc-cccc-4ccc-8ccc-ccccccccccc3', '44444444-4444-4444-8444-444444444444', '33333333-3333-4333-8333-333333333333', '22222222-2222-4222-8222-222222222222', 'submitted');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-8444-444444444444', true);

-- A same-school student can be recorded by an approved member of the department.
INSERT INTO public.attendance_records (
  student_id, department_id, record_date, status, recorded_by
) VALUES (
  '99999999-9999-4999-8999-999999999991',
  '33333333-3333-4333-8333-333333333333',
  DATE '2099-01-01', 'present',
  '44444444-4444-4444-8444-444444444444'
);

DO $tests$
DECLARE
  v_count integer;
BEGIN
  -- Cross-school students must not be recorded in this department.
  BEGIN
    INSERT INTO public.attendance_records (
      student_id, department_id, record_date, status, recorded_by
    ) VALUES (
      '99999999-9999-4999-8999-999999999992',
      '33333333-3333-4333-8333-333333333333',
      DATE '2099-01-02', 'present',
      '44444444-4444-4444-8444-444444444444'
    );
    RAISE EXCEPTION 'CROSS_SCHOOL_ATTENDANCE_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_ATTENDANCE_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  -- A teacher cannot attribute a new record to another teacher.
  BEGIN
    INSERT INTO public.attendance_records (
      student_id, department_id, record_date, status, recorded_by
    ) VALUES (
      '99999999-9999-4999-8999-999999999991',
      '33333333-3333-4333-8333-333333333333',
      DATE '2099-01-03', 'present',
      '55555555-5555-4555-8555-555555555555'
    );
    RAISE EXCEPTION 'SPOOFED_ATTENDANCE_RECORDER_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'SPOOFED_ATTENDANCE_RECORDER_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  -- Same-department staff can correct attendance fields without changing recorder attribution.
  UPDATE public.attendance_records
     SET status = 'late'
   WHERE student_id = '99999999-9999-4999-8999-999999999991'
     AND record_date = DATE '2099-01-01';
  IF NOT FOUND THEN RAISE EXCEPTION 'VALID_ATTENDANCE_UPDATE_WAS_NOT_ALLOWED'; END IF;

  -- Existing attendance can be corrected, but its recorder cannot be reassigned.
  BEGIN
    UPDATE public.attendance_records
       SET recorded_by = '55555555-5555-4555-8555-555555555555'
     WHERE student_id = '99999999-9999-4999-8999-999999999991'
       AND record_date = DATE '2099-01-01';
    RAISE EXCEPTION 'ATTENDANCE_RECORDER_CHANGE_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'ATTENDANCE_RECORDER_CHANGE_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  -- Updates cannot move an existing record to a student in another school.
  BEGIN
    UPDATE public.attendance_records
       SET student_id = '99999999-9999-4999-8999-999999999992'
     WHERE student_id = '99999999-9999-4999-8999-999999999991'
       AND record_date = DATE '2099-01-01';
    RAISE EXCEPTION 'CROSS_SCHOOL_ATTENDANCE_UPDATE_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_ATTENDANCE_UPDATE_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  INSERT INTO public.behavior_notes (
    student_id, department_id, note, category, recorded_by
  ) VALUES (
    '99999999-9999-4999-8999-999999999991',
    '33333333-3333-4333-8333-333333333333',
    'Synthetic same-school note', 'positive',
    '44444444-4444-4444-8444-444444444444'
  );

  -- Cross-school behaviour notes and spoofed recorder IDs must be rejected.
  BEGIN
    INSERT INTO public.behavior_notes (
      student_id, department_id, note, category, recorded_by
    ) VALUES (
      '99999999-9999-4999-8999-999999999992',
      '33333333-3333-4333-8333-333333333333',
      'Synthetic cross-school note', 'neutral',
      '44444444-4444-4444-8444-444444444444'
    );
    RAISE EXCEPTION 'CROSS_SCHOOL_BEHAVIOR_NOTE_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_BEHAVIOR_NOTE_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  BEGIN
    INSERT INTO public.behavior_notes (
      student_id, department_id, note, category, recorded_by
    ) VALUES (
      '99999999-9999-4999-8999-999999999991',
      '33333333-3333-4333-8333-333333333333',
      'Synthetic spoofed-recorder note', 'neutral',
      '55555555-5555-4555-8555-555555555555'
    );
    RAISE EXCEPTION 'SPOOFED_BEHAVIOR_RECORDER_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'SPOOFED_BEHAVIOR_RECORDER_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  SELECT count(*) INTO v_count FROM public.attendance_records;
  IF v_count <> 1 THEN RAISE EXCEPTION 'Expected one visible valid attendance row, found %', v_count; END IF;
  SELECT count(*) INTO v_count FROM public.behavior_notes;
  IF v_count <> 1 THEN RAISE EXCEPTION 'Expected one visible valid behaviour note, found %', v_count; END IF;
END;
$tests$;

-- A profile whose school does not match its department must see no records.
SELECT set_config('request.jwt.claim.sub', '66666666-6666-4666-8666-666666666666', true);
DO $mismatch$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.attendance_records;
  IF v_count <> 0 THEN RAISE EXCEPTION 'MISMATCHED_SCHOOL_TEACHER_READ_ATTENDANCE'; END IF;
  SELECT count(*) INTO v_count FROM public.behavior_notes;
  IF v_count <> 0 THEN RAISE EXCEPTION 'MISMATCHED_SCHOOL_TEACHER_READ_BEHAVIOR'; END IF;
END;
$mismatch$;

-- A teacher without department membership and an administrator cannot use this staff-only workflow.
SELECT set_config('request.jwt.claim.sub', '77777777-7777-4777-8777-777777777777', true);
DO $outsider$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.attendance_records;
  IF v_count <> 0 THEN RAISE EXCEPTION 'UNASSIGNED_TEACHER_READ_ATTENDANCE'; END IF;
  SELECT count(*) INTO v_count FROM public.behavior_notes;
  IF v_count <> 0 THEN RAISE EXCEPTION 'UNASSIGNED_TEACHER_READ_BEHAVIOR'; END IF;
END;
$outsider$;

SELECT set_config('request.jwt.claim.sub', '88888888-8888-4888-8888-888888888888', true);
DO $admin$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.attendance_records;
  IF v_count <> 0 THEN RAISE EXCEPTION 'ADMIN_WITHOUT_MEMBERSHIP_READ_ATTENDANCE'; END IF;
  SELECT count(*) INTO v_count FROM public.behavior_notes;
  IF v_count <> 0 THEN RAISE EXCEPTION 'ADMIN_WITHOUT_MEMBERSHIP_READ_BEHAVIOR'; END IF;
END;
$admin$;

-- The designated placeholder-school teacher is allowed only through an explicit
-- active department assignment and membership; cross-school students remain blocked.
SELECT set_config('request.jwt.claim.sub', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', true);
INSERT INTO public.attendance_records (
  student_id, department_id, record_date, status, recorded_by
) VALUES (
  '99999999-9999-4999-8999-999999999991',
  '33333333-3333-4333-8333-333333333333',
  DATE '2099-01-04', 'present',
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
);
DO $sentinel_membership$
BEGIN
  BEGIN
    INSERT INTO public.attendance_records (
      student_id, department_id, record_date, status, recorded_by
    ) VALUES (
      '99999999-9999-4999-8999-999999999992',
      '33333333-3333-4333-8333-333333333333',
      DATE '2099-01-05', 'present',
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
    );
    RAISE EXCEPTION 'SENTINEL_TEACHER_CROSS_SCHOOL_ATTENDANCE_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'SENTINEL_TEACHER_CROSS_SCHOOL_ATTENDANCE_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  INSERT INTO public.behavior_notes (
    student_id, department_id, note, category, recorded_by
  ) VALUES (
    '99999999-9999-4999-8999-999999999991',
    '33333333-3333-4333-8333-333333333333',
    'Sentinel teacher valid same-department note', 'positive',
    'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
  );

  BEGIN
    INSERT INTO public.behavior_notes (
      student_id, department_id, note, category, recorded_by
    ) VALUES (
      '99999999-9999-4999-8999-999999999992',
      '33333333-3333-4333-8333-333333333333',
      'Sentinel teacher cross-school note', 'neutral',
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
    );
    RAISE EXCEPTION 'SENTINEL_TEACHER_CROSS_SCHOOL_BEHAVIOR_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'SENTINEL_TEACHER_CROSS_SCHOOL_BEHAVIOR_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;
END;
$sentinel_membership$;

-- A HOD with a matching teacher profile and explicit HOD membership is also authorized.
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
DO $hod$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.attendance_records;
  IF v_count <> 2 THEN RAISE EXCEPTION 'HOD_CANNOT_READ_DEPARTMENT_ATTENDANCE'; END IF;
  SELECT count(*) INTO v_count FROM public.behavior_notes;
  IF v_count <> 2 THEN RAISE EXCEPTION 'HOD_CANNOT_READ_DEPARTMENT_BEHAVIOR'; END IF;

END;
$hod$;

-- A HOD membership cannot override a mismatched profile school or department.
SELECT set_config('request.jwt.claim.sub', '66666666-6666-4666-8666-666666666666', true);
DO $review_denials$
BEGIN
  BEGIN
    PERFORM public.review_lesson_plan(
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1'::uuid, 'APPROVED'::text, 'denial test'
    );
    RAISE EXCEPTION 'CROSS_SCHOOL_HOD_TEXT_REVIEW_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_HOD_TEXT_REVIEW_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.review_lesson_plan(
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3'::uuid,
      'APPROVED'::public.lesson_plan_status, 'denial test'
    );
    RAISE EXCEPTION 'CROSS_SCHOOL_HOD_ENUM_REVIEW_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_HOD_ENUM_REVIEW_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.review_lesson_plan(
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5'::uuid, true, 'denial test'
    );
    RAISE EXCEPTION 'CROSS_SCHOOL_HOD_BOOLEAN_REVIEW_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_HOD_BOOLEAN_REVIEW_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.review_sap('cccccccc-cccc-4ccc-8ccc-ccccccccccc1'::uuid, true);
    RAISE EXCEPTION 'CROSS_SCHOOL_HOD_SAP_REVIEW_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_HOD_SAP_REVIEW_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;
END;
$review_denials$;

-- A properly assigned HOD retains the existing review workflow.
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
DO $sap_school_denial$
BEGIN
  BEGIN
    PERFORM public.review_sap('cccccccc-cccc-4ccc-8ccc-ccccccccccc3'::uuid, true);
    RAISE EXCEPTION 'MISMATCHED_SAP_SCHOOL_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'MISMATCHED_SAP_SCHOOL_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;
END;
$sap_school_denial$;
SELECT public.review_lesson_plan(
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2'::uuid, 'APPROVED'::text, 'valid HOD'
);
SELECT public.review_lesson_plan(
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb4'::uuid,
  'APPROVED'::public.lesson_plan_status, 'valid HOD'
);
SELECT public.review_lesson_plan(
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb6'::uuid, true, 'valid HOD'
);
SELECT public.review_sap('cccccccc-cccc-4ccc-8ccc-ccccccccccc2'::uuid, true);

-- Inspect the results as the fixture owner, not as the restricted authenticated role.
RESET ROLE;
DO $review_success$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.lesson_plans WHERE status = 'APPROVED';
  IF v_count <> 3 THEN RAISE EXCEPTION 'VALID_HOD_REVIEW_OVERLOADS_FAILED: %', v_count; END IF;
  SELECT count(*) INTO v_count FROM public.saps WHERE status = 'approved';
  IF v_count <> 1 THEN RAISE EXCEPTION 'VALID_HOD_SAP_REVIEW_FAILED: %', v_count; END IF;
END;
$review_success$;

-- Every legacy review overload must reject a second decision after submission is resolved.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
DO $review_state_guard$
BEGIN
  BEGIN
    PERFORM public.review_lesson_plan(
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2'::uuid, 'REJECTED'::text, 'repeat review'
    );
    RAISE EXCEPTION 'TEXT_REVIEW_ALLOWED_SECOND_DECISION';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'TEXT_REVIEW_ALLOWED_SECOND_DECISION' THEN RAISE; END IF;
    IF SQLSTATE <> '22023' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.review_lesson_plan(
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb4'::uuid,
      'REJECTED'::public.lesson_plan_status, 'repeat review'
    );
    RAISE EXCEPTION 'ENUM_REVIEW_ALLOWED_SECOND_DECISION';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'ENUM_REVIEW_ALLOWED_SECOND_DECISION' THEN RAISE; END IF;
    IF SQLSTATE <> '22023' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.review_lesson_plan(
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb6'::uuid, false, 'repeat review'
    );
    RAISE EXCEPTION 'BOOLEAN_REVIEW_ALLOWED_SECOND_DECISION';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'BOOLEAN_REVIEW_ALLOWED_SECOND_DECISION' THEN RAISE; END IF;
    IF SQLSTATE <> '22023' THEN RAISE; END IF;
  END;
END;
$review_state_guard$;
RESET ROLE;

-- The existing administrator path remains available on the legacy text overload.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '88888888-8888-4888-8888-888888888888', true);
SELECT public.review_lesson_plan(
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7'::uuid, 'APPROVED'::text, 'valid admin'
);

-- Leave the authenticated admin context before seeding cross-school fixture data.
RESET ROLE;

-- Seed the second school's department as the fixture owner before applying the
-- authenticated role; the authenticated test actor must not be able to create departments.
INSERT INTO public.departments (id, school_id, is_active)
VALUES ('33333333-3333-4333-8333-333333333334',
        '22222222-2222-4222-8222-222222222222', true);

-- Teacher-request INSERT must bind both school and department to the selected department.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-8444-444444444444', true);

INSERT INTO public.teacher_requests (requested_by, school_id, department_id)
VALUES ('44444444-4444-4444-8444-444444444444',
        '11111111-1111-4111-8111-111111111111',
        '33333333-3333-4333-8333-333333333333');

DO $teacher_request_scope$
BEGIN
  -- A teacher cannot create a request that targets a different school.
  BEGIN
    INSERT INTO public.teacher_requests (requested_by, school_id, department_id)
    VALUES ('44444444-4444-4444-8444-444444444444',
            '22222222-2222-4222-8222-222222222222',
            '33333333-3333-4333-8333-333333333334');
    RAISE EXCEPTION 'CROSS_SCHOOL_TEACHER_REQUEST_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'CROSS_SCHOOL_TEACHER_REQUEST_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  -- A request cannot claim the actor's school while targeting another school's department.
  BEGIN
    INSERT INTO public.teacher_requests (requested_by, school_id, department_id)
    VALUES ('44444444-4444-4444-8444-444444444444',
            '11111111-1111-4111-8111-111111111111',
            '33333333-3333-4333-8333-333333333334');
    RAISE EXCEPTION 'MISMATCHED_DEPARTMENT_TEACHER_REQUEST_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'MISMATCHED_DEPARTMENT_TEACHER_REQUEST_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;

  -- An administrator cannot submit a teacher's department request.
  PERFORM set_config('request.jwt.claim.sub', '88888888-8888-4888-8888-888888888888', true);
  BEGIN
    INSERT INTO public.teacher_requests (requested_by, school_id, department_id)
    VALUES ('88888888-8888-4888-8888-888888888888',
            '11111111-1111-4111-8111-111111111111',
            '33333333-3333-4333-8333-333333333333');
    RAISE EXCEPTION 'ADMIN_TEACHER_REQUEST_WAS_NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE = 'P0001' AND SQLERRM = 'ADMIN_TEACHER_REQUEST_WAS_NOT_REJECTED' THEN RAISE; END IF;
    IF SQLSTATE <> '42501' THEN RAISE; END IF;
  END;
END;
$teacher_request_scope$;

RESET ROLE;
ROLLBACK;

SELECT 'Attendance, behaviour, HOD review, school-boundary, recorder and update-boundary tests passed; all test data rolled back.' AS result;
