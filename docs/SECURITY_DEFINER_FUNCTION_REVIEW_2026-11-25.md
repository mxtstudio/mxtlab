# SECURITY DEFINER Function Review — 2026-11-25

## Scope and method

Read-only review of live PostgreSQL function definitions, function ACLs, relevant table constraints, and the Supabase Security Advisor output for project `mqiwckclyohjdhjaoaor`. No SQL was applied and no production data was changed.

This is a targeted review of the exposed `public` SECURITY DEFINER functions. It is not a full penetration test and does not establish exploitability for every function under every account configuration.

## Finding: department assignment does not validate the target profile's school or eligibility

**Severity: High — authorization/integrity boundary**

Function: `public.assign_department_member(_profile_id uuid, _department_id uuid, _dept_role text, _subjects text[])`

Verified properties:

- The function is `SECURITY DEFINER` and has an empty search path.
- The live ACL grants `EXECUTE` to `authenticated`.
- The caller is accepted when they are either an HOD for the supplied department or an admin.
- The function validates `_dept_role` as `teacher` or `hod`.
- It then updates the supplied `_profile_id` without checking that the target belongs to the department's school, is an eligible unassigned student, or is otherwise authorized for transfer.
- For any target profile whose current role is not `admin`, the update sets `profiles.role = 'teacher'`, then inserts or updates the target's `department_roles` row.

Because this function runs with definer privileges, the target-profile update is not constrained by the caller's ordinary profile RLS policies. A caller with HOD authority for one department can therefore submit a known profile UUID outside the intended candidate set; the function itself does not enforce same-school membership or the intended candidate eligibility. This can produce cross-school department membership and promote a student account to the teacher role.

The Teacher OS UI's candidate query filters for `role = 'student'` and `department_id IS NULL`, but a browser-side filter is not a server-side authorization boundary. The RPC must enforce the same restrictions independently.

### Recommended remediation

Before changing this function, confirm the intended HOD assignment workflow. The UI candidate query suggests the normal HOD workflow is to assign only unassigned student accounts.

At minimum, the function should:

1. Resolve the target department's `school_id` from `departments` rather than trusting caller-supplied school context.
2. Resolve the target profile and reject a missing profile.
3. For HOD callers, require the target profile's `school_id` to equal the department's school and require the target to be an unassigned student (`role = 'student'` and `department_id IS NULL`), matching the visible candidate query.
4. Keep admin authority explicit and separately documented; do not silently allow HOD rules to become broader through an admin branch.
5. Validate subjects and role assignment against the department's supported configuration if such constraints exist.
6. Add SQL-level regression tests proving that an HOD cannot assign a student from another school, an already assigned account, or an arbitrary teacher/admin account, while valid same-school assignment and authorized admin workflows continue to work.

Do not simply revoke all authenticated execution: the RPC is part of the department management workflow. Do not change production until the intended admin and HOD assignment cases have been tested in an isolated database branch.

## Other functions reviewed

The following exposed SECURITY DEFINER functions were inspected at definition level:

- `approve_or_decline_teacher_request`: checks the caller is an HOD for the request's department, locks the pending request, and applies the decision to the linked user. No immediate cross-department authorization gap was identified in the reviewed body.
- `review_teacher_application`: checks `auth.uid()` and `current_role_is_admin()`, locks a pending application, promotes only an existing student profile (or accepts an already-teacher profile), and records the decision. Review the intended follow-up process for school/department assignment separately.
- `review_sap` and the primary `review_lesson_plan` overload: verify HOD membership in the record's department before changing review state.
- The legacy `review_lesson_plan(_lesson_plan_id, _decision text, _notes)` overload allows either a department HOD or an admin. Multiple overloads of the same RPC name increase API ambiguity; inventory all callers and retire obsolete overloads only after compatibility testing.
- `claim_school`: requires the caller's own profile to be a student on the platform school before changing their own school.
- `create_class_code` and `join_class_with_code`: scope class-code creation to the caller's teacher account and class joining to the caller's student account, matching school IDs.
- `generate_my_api_token`: requires an authenticated teacher/admin profile and stores only a SHA-256 token hash; returns the raw token once.
- `submit_lesson_plan`: updates only a lesson plan owned by `auth.uid()`.
- `is_my_student`, `is_teacher_in_school`, `roster_is_same_school_teacher`, and `roster_shared_with_me`: use the caller's identity in their predicates rather than trusting the caller to supply the acting user ID.
- `increment_resource_downloads`: updates only a resource in the caller's own department; an unmatched target produces no update.

## Advisor context

Supabase Security Advisor reported 27 authenticated-executable SECURITY DEFINER function signatures and leaked-password protection disabled. The 26-function warning is not proof that all 27 functions are vulnerable: several are intentional RPCs with caller/ownership checks. Continue reviewing each function's authorization predicates and grants rather than revoking EXECUTE indiscriminately.

Leaked-password protection should be enabled after reviewing its authentication impact and user communication. No Auth setting was changed as part of this audit.

## Verification status

- Live function definitions and ACLs: inspected read-only.
- Table constraints for profiles, department roles, departments, schools, teacher requests, and teacher applications: inspected read-only.
- SQL regression tests for the finding: not yet run.
- Migration or production change: not performed.

- `remove_department_member`: checks HOD membership in the supplied department or admin role before deleting that department membership. Its profile cleanup is conditional on the profile's current `department_id`; if multi-department memberships are intended, the resulting `department_roles` and `profiles.department_id` state deserves an explicit invariant/test.
- `compute_department_health` and `check_rate_limit`: the live ACL grants execution to `service_role`, not `authenticated`; they were not counted as user-callable RPCs in the risk assessment.
- `current_role_is_admin`: checks only the caller's own profile role using `auth.uid()`.
- `list_my_api_keys`, `list_my_api_tokens`, `revoke_my_api_key`, and `revoke_my_api_token`: list/revoke operations are scoped to rows whose `profile_id` equals `auth.uid()`; list functions return metadata, not raw secret values.


## Remediation follow-up (2026-11-29)

- Reviewed the live SECURITY DEFINER inventory and ACLs. The 27 authenticated-executable signatures are not 26 confirmed vulnerabilities; no reviewed function is executable by `anon`, and `anon`, `authenticated`, and `PUBLIC` do not have CREATE privilege on the `public` schema.
- Fixed `assign_department_member` and `remove_department_member` to enforce same-school and department boundaries, target eligibility, and safe HOD removal.
- Fixed `approve_or_decline_teacher_request` to enforce department-school consistency, teacher eligibility, and HOD identity. The request INSERT policy now accepts only valid pending requests; direct authenticated UPDATE is revoked.
- Restricted self-created profiles to student role and removed the dormant conversation-membership self-join INSERT path.
- Ran transaction-scoped regression checks for valid same-school assignment, cross-school rejection, non-HOD rejection, valid teacher-request approval, cross-school request rejection, profile INSERT policy, and conversation membership privileges. Test writes were rolled back; no production user or student records changed.

- Added `list_department_members` as a HOD/admin-scoped SECURITY DEFINER RPC; Teacher OS now uses it instead of relying on profile-table joins under restrictive RLS. HOD access and student denial were tested in rollback-only transactions.

- The live authenticated-executable SECURITY DEFINER count is now 26 after adding `list_department_members`; `anon` EXECUTE remains revoked for all 26.

- Added `admin_assign_teacher_to_department`, a SECURITY DEFINER RPC that requires an administrator and only assigns an existing teacher profile. It may align the selected teacher's school to the chosen department and appoint the HOD; anon EXECUTE is revoked.
- Department assignment now rejects student-to-teacher promotion, restricts HODs to assigning approved teachers in their own school, and preserves the teacher role when a department membership is removed.


## Live recheck — 2026-12-17

A read-only recheck of the active Supabase project confirmed:

- attendance_records and behavior_notes remain empty; the earlier authorization finding concerns future writes, not evidence of a student-record disclosure.
- Their existing policies only compared the record department to the caller profile department. They did not independently require an active department, matching actor/student school, an approved teacher membership, or recorded_by = auth.uid().
- The exposed review_sap function and all three review_lesson_plan overloads used department HOD membership or department-head identity without consistently checking the actor profile's role, school, and active department. The live membership snapshot contains one school-mismatched non-HOD teacher membership and no school-mismatched HOD membership. This is a boundary-hardening issue; the snapshot did not show a mismatched HOD currently exercising review access.
- The pending forward-only migration now applies one shared non-exposed HOD predicate to every review overload, checks the SAP row school against its active department, and adds regression coverage for cross-school HOD denial while preserving valid HOD and administrator workflows.
- Security Advisor reports 27 authenticated-executable SECURITY DEFINER signatures, 51 authenticated-visible public tables in the GraphQL schema, three anon-visible public tables, and leaked-password protection disabled. These are review signals, not proof that every object is exploitable: RLS and per-function authorization remain relevant. No broad revocation of authenticated access was made.
- The live function ACL check found no anon EXECUTE grants among the reviewed public SECURITY DEFINER functions. The new migration is not applied to production.

Leaked-password protection remains a separate Auth configuration task. It must be enabled through the Supabase Auth settings after reviewing the expected sign-in impact; it is not changed by this SQL migration.

## Advisor disposition — 2026-12-17

The remaining Security Advisor warnings were checked against live grants and RLS rather than mass-revoked:

- All 51 public-schema objects visible to authenticated users have RLS enabled and at least one policy. No authenticated-visible public object in this inventory lacked RLS.
- The three anon-visible public objects are the public lesson catalogue and store category/product catalogue. Each has RLS enabled and a policy; these are intentional public-read surfaces.
- The 21 RLS-enabled/no-policy findings are deny-all objects: 17 tables in the non-exposed districtos schema and four internal public tables (anon_lesson_completions, curriculum_chunks, curriculum_documents, teacher_api_keys). None grants SELECT to anon or authenticated. Do not add permissive policies just to silence the lint.
- The pg_net extension is installed in public and reports extrelocatable = false. It cannot be moved with a simple ALTER EXTENSION SET SCHEMA. Dropping/recreating it could disrupt database HTTP hooks, so the warning is documented rather than changed without a dependency inventory and maintenance plan.
- Security Advisor returned no performance or health issues at the time of this recheck.
- The remaining 27 authenticated-executable SECURITY DEFINER signatures are application RPCs already reviewed for caller scoping; do not revoke them indiscriminately. Keep the private-schema HOD helper non-exposed and preserve explicit authorization checks in each RPC.

The only remaining configuration item that needs an administrator action in Supabase Studio is enabling leaked-password protection under Authentication settings. No available project-management action in this workflow exposes that Auth setting, and it has not been changed.
