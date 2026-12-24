-- Prevent self-service profile edits from changing account identity or department authority.
-- Department HODs may edit descriptive fields only; school ownership and control fields
-- remain administrator-managed.

DROP POLICY IF EXISTS profiles_update_merged ON public.profiles;
CREATE POLICY profiles_update_merged
ON public.profiles
FOR UPDATE
TO public
USING (
  public.current_role_is_admin()
  OR (SELECT auth.uid()) = id
)
WITH CHECK (
  public.current_role_is_admin()
  OR (
    id = (SELECT auth.uid())
    AND role = (
      SELECT existing_profile.role
      FROM public.profiles AS existing_profile
      WHERE existing_profile.id = (SELECT auth.uid())
    )
    AND school_id IS NOT DISTINCT FROM (
      SELECT existing_profile.school_id
      FROM public.profiles AS existing_profile
      WHERE existing_profile.id = (SELECT auth.uid())
    )
    AND department_id IS NOT DISTINCT FROM (
      SELECT existing_profile.department_id
      FROM public.profiles AS existing_profile
      WHERE existing_profile.id = (SELECT auth.uid())
    )
    AND subjects IS NOT DISTINCT FROM (
      SELECT existing_profile.subjects
      FROM public.profiles AS existing_profile
      WHERE existing_profile.id = (SELECT auth.uid())
    )
  )
);

DROP POLICY IF EXISTS "hod or admin updates department" ON public.departments;
CREATE POLICY "hod or admin updates department"
ON public.departments
FOR UPDATE
TO authenticated
USING (
  head_of_department_id = (SELECT auth.uid())
  OR public.current_role_is_admin()
)
WITH CHECK (
  head_of_department_id = (SELECT auth.uid())
  OR public.current_role_is_admin()
);

CREATE SCHEMA IF NOT EXISTS mxt_private;
REVOKE CREATE ON SCHEMA mxt_private FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA mxt_private TO authenticated;

CREATE OR REPLACE FUNCTION mxt_private.guard_hod_department_update()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO ''
AS $function$
BEGIN
  IF (SELECT auth.uid()) IS NOT NULL
     AND NOT public.current_role_is_admin()
     AND (
       (to_jsonb(NEW) - ARRAY['name', 'display_name', 'description'])
       IS DISTINCT FROM
       (to_jsonb(OLD) - ARRAY['name', 'display_name', 'description'])
     ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Department ownership and control fields are administrator-managed';
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION mxt_private.guard_hod_department_update()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS guard_hod_department_control_fields
  ON public.departments;
CREATE TRIGGER guard_hod_department_control_fields
BEFORE UPDATE ON public.departments
FOR EACH ROW
EXECUTE FUNCTION mxt_private.guard_hod_department_update();

-- License entitlements are server-managed. No client code currently depends on
-- direct authenticated updates, and a caller must not be able to upgrade or
-- extend their own key by changing tier, expiry, or activation state.
DROP POLICY IF EXISTS "Users can update their own license key"
  ON public.license_keys;
REVOKE UPDATE ON TABLE public.license_keys
  FROM PUBLIC, anon, authenticated;
