-- Minimal PostgreSQL 17 fixture for the attendance/behaviour RLS migration.
-- This database is disposable and contains synthetic identities only.

CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;

CREATE SCHEMA auth;
CREATE OR REPLACE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql
STABLE
AS $function$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid;
$function$;

GRANT USAGE ON SCHEMA auth TO authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated;
GRANT USAGE ON SCHEMA public TO authenticated;

CREATE TABLE public.schools (
  id uuid PRIMARY KEY,
  name text NOT NULL
);

CREATE TABLE public.departments (
  id uuid PRIMARY KEY,
  school_id uuid NOT NULL REFERENCES public.schools(id),
  name text NOT NULL DEFAULT 'Test Department',
  display_name text,
  head_of_department_id uuid,
  description text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  health_score numeric,
  health_updated_at timestamptz
);

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY,
  role text NOT NULL,
  full_name text,
  grade_level text,
  school_id uuid REFERENCES public.schools(id),
  department_id uuid REFERENCES public.departments(id),
  subjects text[],
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  current_streak integer NOT NULL DEFAULT 0,
  longest_streak integer NOT NULL DEFAULT 0,
  last_activity_date date
);
ALTER TABLE public.departments
  ADD CONSTRAINT departments_head_of_department_id_fkey
  FOREIGN KEY (head_of_department_id) REFERENCES public.profiles(id);

CREATE TABLE public.license_keys (
  key text PRIMARY KEY,
  profile_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  tier text NOT NULL CHECK (tier IN ('pro', 'school')),
  issued_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz,
  activated_at timestamptz,
  is_active boolean NOT NULL DEFAULT true
);
ALTER TABLE public.license_keys ENABLE ROW LEVEL SECURITY;
GRANT SELECT, UPDATE ON public.license_keys TO authenticated;
CREATE POLICY "Users can view their own license key"
  ON public.license_keys FOR SELECT TO public
  USING ((SELECT auth.uid()) = profile_id);
CREATE POLICY "Users can update their own license key"
  ON public.license_keys FOR UPDATE TO public
  USING ((SELECT auth.uid()) = profile_id);

CREATE TABLE public.department_roles (
  department_id uuid NOT NULL REFERENCES public.departments(id),
  profile_id uuid NOT NULL REFERENCES public.profiles(id),
  role text NOT NULL CHECK (role IN ('teacher', 'hod')),
  PRIMARY KEY (department_id, profile_id)
);

CREATE TABLE public.attendance_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES public.profiles(id),
  department_id uuid NOT NULL REFERENCES public.departments(id),
  record_date date NOT NULL DEFAULT CURRENT_DATE,
  status text NOT NULL DEFAULT 'present'
    CHECK (status IN ('present', 'absent', 'late', 'excused')),
  recorded_by uuid REFERENCES public.profiles(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, record_date)
);

CREATE TABLE public.behavior_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES public.profiles(id),
  department_id uuid NOT NULL REFERENCES public.departments(id),
  note text NOT NULL,
  category text NOT NULL DEFAULT 'neutral'
    CHECK (category IN ('positive', 'negative', 'neutral')),
  recorded_by uuid REFERENCES public.profiles(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.behavior_notes ENABLE ROW LEVEL SECURITY;

GRANT SELECT, INSERT, UPDATE
  ON public.attendance_records, public.behavior_notes
  TO authenticated;

-- Minimal fixture objects for testing the HOD review RPC boundaries.
CREATE TYPE public.lesson_plan_status AS ENUM
  ('DRAFT', 'SUBMITTED', 'APPROVED', 'REJECTED', 'ARCHIVED');

CREATE TABLE public.lesson_plans (
  id uuid PRIMARY KEY,
  teacher_id uuid NOT NULL,
  department_id uuid NOT NULL REFERENCES public.departments(id),
  status public.lesson_plan_status NOT NULL DEFAULT 'DRAFT',
  hod_review_notes text,
  reviewed_by uuid,
  reviewed_at timestamptz
);

CREATE TABLE public.saps (
  id uuid PRIMARY KEY,
  teacher_id uuid NOT NULL,
  department_id uuid NOT NULL REFERENCES public.departments(id),
  school_id uuid NOT NULL REFERENCES public.schools(id),
  status text NOT NULL,
  approved_at timestamptz,
  approved_by uuid
);

CREATE TABLE public.notifications (
  user_id uuid NOT NULL,
  type text NOT NULL,
  title text NOT NULL,
  body text,
  data jsonb NOT NULL
);

CREATE OR REPLACE FUNCTION public.current_role_is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
     WHERE id = (SELECT auth.uid()) AND role = 'admin'
  );
$function$;

CREATE OR REPLACE FUNCTION public.log_audit_event(
  p_user_id uuid,
  p_school_id uuid,
  p_action text,
  p_table_name text,
  p_record_id uuid,
  p_old_data jsonb,
  p_new_data jsonb,
  p_severity text
)
RETURNS void
LANGUAGE plpgsql
AS $function$
BEGIN
  RETURN;
END;
$function$;

-- Baseline profile/department policies mirror the live policies being hardened.
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.departments ENABLE ROW LEVEL SECURITY;
GRANT SELECT, UPDATE ON public.profiles, public.departments TO authenticated;

CREATE POLICY profiles_select_fixture
  ON public.profiles FOR SELECT TO authenticated USING (true);
CREATE POLICY departments_select_fixture
  ON public.departments FOR SELECT TO authenticated USING (true);
CREATE POLICY profiles_update_merged
  ON public.profiles FOR UPDATE TO public
  USING (public.current_role_is_admin() OR (SELECT auth.uid()) = id)
  WITH CHECK (
    public.current_role_is_admin()
    OR (
      (SELECT auth.uid()) = id
      AND role = (SELECT p.role FROM public.profiles p WHERE p.id = (SELECT auth.uid()))
      AND NOT (school_id IS DISTINCT FROM
        (SELECT p.school_id FROM public.profiles p WHERE p.id = (SELECT auth.uid())))
    )
  );
CREATE POLICY "hod or admin updates department"
  ON public.departments FOR UPDATE TO authenticated
  USING (head_of_department_id = (SELECT auth.uid()) OR public.current_role_is_admin());

-- Minimal teacher-request fixture for school/department insert-policy regression.
CREATE TABLE public.teacher_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requested_by uuid NOT NULL REFERENCES public.profiles(id),
  school_id uuid NOT NULL REFERENCES public.schools(id),
  department_id uuid NOT NULL REFERENCES public.departments(id),
  status text NOT NULL DEFAULT 'pending',
  hod_id uuid REFERENCES public.profiles(id),
  hod_feedback text,
  hod_decided_at timestamptz
);
ALTER TABLE public.teacher_requests ENABLE ROW LEVEL SECURITY;
GRANT INSERT ON public.teacher_requests TO authenticated;

-- Match production grants needed by policy subqueries in the teacher-request checks.
GRANT SELECT ON public.profiles, public.departments TO authenticated;
