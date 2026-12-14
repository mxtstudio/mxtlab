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
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY,
  role text NOT NULL,
  school_id uuid REFERENCES public.schools(id),
  department_id uuid REFERENCES public.departments(id)
);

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
