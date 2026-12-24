-- Regression tests for self-service profile and HOD department update boundaries.
-- Runs only against the disposable PostgreSQL fixture; all writes are rolled back.

BEGIN;

INSERT INTO public.schools (id, name) VALUES
  ('11111111-1111-4111-8111-111111111111', 'Policy Test School A'),
  ('22222222-2222-4222-8222-222222222222', 'Policy Test School B');

INSERT INTO public.profiles (id, role, full_name, school_id, department_id, subjects) VALUES
  ('44444444-4444-4444-8444-444444444444', 'teacher', 'HOD Test', '11111111-1111-4111-8111-111111111111', NULL, ARRAY['Agriculture']),
  ('55555555-5555-4555-8555-555555555555', 'teacher', 'Other Teacher', '11111111-1111-4111-8111-111111111111', NULL, ARRAY[]::text[]),
  ('66666666-6666-4666-8666-666666666666', 'admin', 'Admin Test', '11111111-1111-4111-8111-111111111111', NULL, ARRAY[]::text[]),
  ('77777777-7777-4777-8777-777777777777', 'student', 'Student Test', '11111111-1111-4111-8111-111111111111', NULL, ARRAY[]::text[]);

INSERT INTO public.departments (
  id, school_id, name, display_name, head_of_department_id, description, is_active
) VALUES
  ('33333333-3333-4333-8333-333333333333', '11111111-1111-4111-8111-111111111111',
   'Agriculture', 'Agriculture Department', '44444444-4444-4444-8444-444444444444',
   'Initial description', true),
  ('33333333-3333-4333-8333-333333333334', '22222222-2222-4222-8222-222222222222',
   'Science', 'Science Department', NULL, 'Second school department', true);

UPDATE public.profiles
   SET department_id = '33333333-3333-4333-8333-333333333333'
 WHERE id = '44444444-4444-4444-8444-444444444444';

INSERT INTO public.license_keys (key, profile_id, tier, issued_at, expires_at, is_active)
VALUES ('MXT-TEST-LICENSE-001', '44444444-4444-4444-8444-444444444444',
        'pro', now(), now() + interval '30 days', true);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-8444-444444444444', true);

-- A user can read their own entitlement but cannot mutate the license table directly.
DO $license_entitlement_guard$
DECLARE v_count integer;
BEGIN
  SELECT count(*) INTO v_count FROM public.license_keys
   WHERE profile_id = '44444444-4444-4444-8444-444444444444';
  IF v_count <> 1 THEN RAISE EXCEPTION 'OWNER_CANNOT_READ_OWN_LICENSE_KEY'; END IF;

  BEGIN
    UPDATE public.license_keys SET tier = 'school'
     WHERE key = 'MXT-TEST-LICENSE-001';
    RAISE EXCEPTION 'SELF_SERVICE_LICENSE_TIER_CHANGE_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE public.license_keys SET expires_at = now() + interval '10 years'
     WHERE key = 'MXT-TEST-LICENSE-001';
    RAISE EXCEPTION 'SELF_SERVICE_LICENSE_EXPIRY_CHANGE_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE public.license_keys SET is_active = true
     WHERE key = 'MXT-TEST-LICENSE-001';
    RAISE EXCEPTION 'SELF_SERVICE_LICENSE_ACTIVATION_CHANGE_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$license_entitlement_guard$;

-- A teacher can edit ordinary profile details.
UPDATE public.profiles
   SET full_name = 'HOD Test Updated'
 WHERE id = '44444444-4444-4444-8444-444444444444';

DO $profile_denials$
BEGIN
  BEGIN
    UPDATE public.profiles
       SET department_id = '33333333-3333-4333-8333-333333333334'
     WHERE id = '44444444-4444-4444-8444-444444444444';
    RAISE EXCEPTION 'SELF_SERVICE_DEPARTMENT_CHANGE_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE public.profiles SET subjects = ARRAY['Physics','Chemistry']
     WHERE id = '44444444-4444-4444-8444-444444444444';
    RAISE EXCEPTION 'SELF_SERVICE_SUBJECT_CHANGE_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE public.profiles SET role = 'admin'
     WHERE id = '44444444-4444-4444-8444-444444444444';
    RAISE EXCEPTION 'SELF_SERVICE_ROLE_ESCALATION_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$profile_denials$;

-- A HOD may edit department description/name, but not ownership or control fields.
UPDATE public.departments
   SET name = 'Agriculture and Applied Sciences',
       description = 'Updated by the department HOD'
 WHERE id = '33333333-3333-4333-8333-333333333333';

DO $department_denials$
BEGIN
  BEGIN
    UPDATE public.departments
       SET school_id = '22222222-2222-4222-8222-222222222222'
     WHERE id = '33333333-3333-4333-8333-333333333333';
    RAISE EXCEPTION 'HOD_CROSS_SCHOOL_DEPARTMENT_MOVE_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE public.departments SET is_active = false
     WHERE id = '33333333-3333-4333-8333-333333333333';
    RAISE EXCEPTION 'HOD_DEPARTMENT_DEACTIVATION_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE public.departments
       SET head_of_department_id = '66666666-6666-4666-8666-666666666666'
     WHERE id = '33333333-3333-4333-8333-333333333333';
    RAISE EXCEPTION 'HOD_REASSIGNMENT_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE public.departments
       SET health_score = 100
     WHERE id = '33333333-3333-4333-8333-333333333333';
    RAISE EXCEPTION 'HOD_SYSTEM_SCORE_EDIT_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$department_denials$;

-- Students cannot change their profile primary key, even when updating their own row.
SELECT set_config('request.jwt.claim.sub', '77777777-7777-4777-8777-777777777777', true);
DO $identity_denial$
BEGIN
  BEGIN
    UPDATE public.profiles
       SET id = '77777777-7777-4777-8777-777777777778'
     WHERE id = '77777777-7777-4777-8777-777777777777';
    RAISE EXCEPTION 'SELF_SERVICE_PROFILE_ID_CHANGE_WAS_NOT_REJECTED';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
$identity_denial$;

-- Administrators retain the approved control path.
SELECT set_config('request.jwt.claim.sub', '66666666-6666-4666-8666-666666666666', true);
UPDATE public.departments
   SET is_active = false,
       school_id = '22222222-2222-4222-8222-222222222222'
 WHERE id = '33333333-3333-4333-8333-333333333333';
UPDATE public.profiles
   SET department_id = '33333333-3333-4333-8333-333333333334',
       subjects = ARRAY['Physics']
 WHERE id = '55555555-5555-4555-8555-555555555555';

RESET ROLE;
ROLLBACK;

SELECT 'Profile identity/role/department/subject protections, HOD department controls, permitted descriptive edits, and administrator access passed; all writes rolled back.' AS result;
