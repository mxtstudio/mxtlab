# Database Access-Control Review — 26 November 2026

## Scope

Read-only review of selected public-schema grants and RLS policies, the Supabase security-advisor output, and repository references for the conversation tables. No database writes, grants, policy changes, migrations, or user-data changes were performed.

This is a focused follow-up to the broader architecture audit, not a claim that every table and SECURITY DEFINER function has been exhaustively penetration-tested.

## How to interpret the Supabase advisor warnings

The advisor reported:
- 3 public-schema objects visible to the `anon` role through GraphQL: `lessons`, `store_categories`, and `store_products`.
- 51 public-schema objects discoverable in the GraphQL schema to authenticated users.
- 25 SECURITY DEFINER functions executable by authenticated users.
- 21 tables with RLS enabled but no policies (including internal `districtos` tables and internal/public tables).
- Leaked-password protection disabled and `pg_net` installed in `public`.

These findings are not, by themselves, proof that private rows can be read or changed. GraphQL schema discoverability is different from row access: table grants expose an API surface, while RLS policies still determine which rows a caller can access. I verified all 21 no-policy tables reported in the public/districtos schemas: RLS is enabled, and none grants SELECT or INSERT to `anon` or `authenticated`. This is why the advisor's informational RLS finding is not evidence of public row exposure and must not be "fixed" by adding broad policies.

The three anonymous GraphQL-visible tables appear to be catalogue/content objects intended for public browsing. Their exposure should remain intentional and separately tested.

## Selected sensitive-table policy review

The following live policies were inspected:

- `profiles`: SELECT is limited to the caller's own profile, administrators, and students explicitly linked to the caller through the teacher-student relationship. UPDATE includes checks preserving the caller's role and school. The current self-insert policy still permits a user to insert their own profile with a non-student role if the insert path is reached; PR #46 proposes a reviewed migration that limits self-inserts to `student`. That migration has not been applied.
- `teacher_applications`: users can submit only their own pending application while their profile is a student; SELECT is limited to the applicant or an administrator.
- `student_progress` and `practice_attempts`: SELECT is limited to the record owner, an explicitly linked teacher, or an administrator as applicable. Progress INSERT/UPDATE/DELETE is owner-scoped.
- `quiz_attempts`: INSERT is owner-scoped; SELECT is limited to the student or a linked teacher.
- `roster_students` and `roster_shares`: ownership, school membership and explicit share relationships constrain access.
- `license_keys`: SELECT and UPDATE are scoped to the caller's own `profile_id`.
- `sessions`: SELECT/UPDATE are limited to the owner or an administrator.
- `subscriptions`: the inspected policy is administrator-only.
- `messages` and `conversations`: message SELECT requires conversation membership; message INSERT requires the sender to be the caller and the caller to be a member.

## Latent messaging policy weakness

The live policy `conversation_members_insert_self` checks only that the inserted `user_id` equals `auth.uid()`. It does not verify that the caller created the conversation, received an invitation, or has another valid join authorization.

Because `conversations_select_members` and `messages_select_members` grant access based on membership, a user who obtains a conversation UUID could potentially insert themselves as a member and then read that conversation's messages.

At the time of review:
- `conversations`: 0 rows
- `conversation_members`: 0 rows
- `messages`: 0 rows
- No application-code references to `conversation_members` were found in the repository.

This is a latent design weakness with no current message rows or observed application use. Before enabling messaging, replace the open self-join policy with an invitation/participant-authorization mechanism (for example, creator/admin-controlled member insertion or a validated invite token). Do not simply add a broad policy or enable the messaging UI before that design is in place.

## SECURITY DEFINER function review

The advisor's 27 authenticated-executable SECURITY DEFINER findings require per-function review; the presence of EXECUTE privilege is not sufficient to establish a vulnerability. The inspected `public.current_role_is_admin()` function:
- has a fixed `search_path`;
- checks the caller's own `auth.uid()` against their own profile role;
- accepts no target-user argument;
- returns only a boolean; and
- is not executable by `anon`.

Other functions must be assessed individually for caller identity checks, target-object ownership, role checks, and safe search paths before any EXECUTE grants are changed. Revoking EXECUTE indiscriminately could break RLS policies or application workflows.

## Remediation update (2026-11-29)

The following findings have now been remediated in the live project and recorded in the migration ledger:

1. **Profile self-insert:** migration `20261129004041_harden_department_membership_and_dormant_messaging` restricts self-created profiles to the authenticated user's own `student` profile, with no department assignment or self-supplied subjects. Administrator-created profiles remain supported.
2. **Department assignment:** the same migration validates the active department, the HOD's own department and school, and the target account's student role, school, and unassigned state. Cross-school promotion and promotion of arbitrary non-student profiles are rejected.
3. **Teacher requests:** migration `20261129004131_correct_teacher_request_decision_policy_and_schema` requires the request school to match the department, restricts request creation to teacher accounts with pending status, and routes decisions through the validated HOD RPC. Direct client UPDATE privileges are revoked.
4. **Dormant messaging:** INSERT policies and client INSERT privileges on `conversation_members` are removed until an invitation/participant authorization workflow exists. The conversations, membership, and message tables had zero rows at the audit timestamp and no application references.
5. **Student profile visibility:** a fresh live policy check confirms `profiles_select_merged` allows administrators, the profile owner, and explicitly linked students through `is_my_student`; it does not grant every same-school teacher access to all student profiles. The older broad-access note in `AUDIT_REPORT.md` was stale and has been corrected.

### Regression evidence

Transaction-scoped SQL checks were run against the live database. Same-school assignment succeeded in a rolled-back test transaction; cross-school assignment and student-initiated assignment were rejected. Teacher-request approval was exercised with synthetic records and rolled back; a request whose school did not match its department was rejected. The checks also confirmed the new profile INSERT policy, no client INSERT path for conversation memberships, and no direct authenticated UPDATE privilege on teacher requests. No real profile, school, request, membership, or student record was changed by these tests.

### Remaining platform-level recommendations

- Leaked-password protection remains disabled in Supabase Auth; enable it after reviewing the project's current plan and sign-in impact.
- `pg_net` remains in its existing schema. Do not move it until all dependent trigger functions and extension compatibility are checked.
- The 27 SECURITY DEFINER advisor entries were reviewed as individual functions; the advisor count is an inventory signal, not 26 confirmed vulnerabilities. Authenticated and anonymous users cannot CREATE objects in the `public` schema, and no reviewed function grants EXECUTE to `anon`.

## Change record

Documentation-only. No database objects, grants, policies, users, accounts, student progress, classes, or application deployments were changed.

The live SECURITY DEFINER inventory is now 27 authenticated-executable functions after adding the admin-only `admin_assign_teacher_to_department` RPC. The new RPC has no anon EXECUTE grant. Department assignment now requires an existing teacher profile; student promotion through the HOD assignment path is rejected.
