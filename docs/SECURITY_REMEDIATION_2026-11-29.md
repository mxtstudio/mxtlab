# MXT Lab security remediation — 29 November 2026

## Scope

Read-only review of the live Supabase project followed by two narrowly scoped, forward-only authorization migrations. No user accounts, student records, school records, class data, or learning progress were modified.

## Confirmed findings and fixes

| Finding | Remediation |
|---|---|
| Self-created profiles could request a privileged role | Self-insert now permits only the caller's own `student` profile, without a department assignment or self-supplied subjects |
| Department HOD assignment accepted arbitrary target profile IDs without validating school or eligibility | Assignment now requires an active department, a same-school unassigned student, and a HOD of that department or administrator |
| Department removal lacked equivalent target-school checks and could remove the last HOD | Removal now checks caller and target school/department, blocks admin removal, and prevents a HOD removing the last HOD account |
| Teacher-request decisions trusted the request's school independently of its department | Request school must match department school; requester must be a teacher in that school or the platform placeholder; HOD identity is checked |
| Authenticated clients could directly update teacher requests | Direct UPDATE privilege and policy removed; decisions use the validated SECURITY DEFINER RPC |
| Any signed-in user could self-add to a conversation membership if they knew a conversation UUID | All client INSERT policies and privileges on `conversation_members` removed while messaging remains dormant |

## Applied migrations

- `20261129004041_harden_department_membership_and_dormant_messaging`
- `20261129004131_correct_teacher_request_decision_policy_and_schema`
- `20261129005312_add_hod_scoped_department_member_listing`

Both versions are present in the live Supabase migration history.

## Verification

Transaction-scoped SQL regression checks passed for:
- valid same-school department assignment (rolled back);
- cross-school assignment rejection;
- non-HOD assignment rejection;
- valid teacher-request approval with synthetic records (rolled back);
- mismatched request/department school rejection;
- student-only profile INSERT policy;
- revoked conversation-membership INSERT privilege and policy;
- revoked direct authenticated UPDATE on teacher requests.

The tests used existing test identities and synthetic records inside rollback-only subtransactions. They did not persist changes to production records.

## Advisor interpretation

Supabase Security Advisor still reports 26 authenticated-executable SECURITY DEFINER signatures, 21 RLS-enabled tables without policies, GraphQL schema-discovery findings, and leaked-password protection disabled. These are not equivalent to 26 exploitable vulnerabilities or public data exposure. The reviewed functions are not executable by `anon`; the public schema does not grant CREATE to `anon`, `authenticated`, or `PUBLIC`; and the profile SELECT policy is limited to administrators, self, and explicitly linked students.

Leaked-password protection is unavailable on this MXT Lab Supabase Free plan; Supabase documents it as Pro and above. This advisor warning does not mean MXT Lab passwords were exposed. On Free, configure a 10–12 character minimum and require digits, lowercase and uppercase letters, and symbols under Authentication → Sign In / Providers → Email. Supabase recommends at least 8 characters and documents leaked-password screening as Pro+ only ([password security](https://supabase.com/docs/guides/auth/password-security), [pricing](https://supabase.com/pricing)). Upgrade to Pro only if breached-password screening is required. `pg_net` was not moved because extension and trigger dependencies require separate compatibility verification.

## Operational note

The department currently has no HOD membership and no unassigned student candidates in its school scope. The assignment UI now uses server-side RPCs for both candidate and department-member listings, so HODs do not depend on broad profile SELECT permissions. A school administrator must still establish the correct HOD membership and student-school associations before the HOD workflow can be exercised with real users.


## Department member roster access

Migration `20261129005312_add_hod_scoped_department_member_listing` adds `list_department_members`, a SECURITY DEFINER RPC that returns only the requested department's member names and subjects to that department's HOD or an administrator. The Teacher OS now uses this RPC instead of joining `department_roles` directly to `profiles`, where the intentionally narrow profile SELECT policy could hide other teachers. Transaction-scoped tests verified HOD access and student denial; synthetic writes were rolled back.

The live count is now 26 authenticated-executable SECURITY DEFINER functions because the HOD-scoped `list_department_members` RPC was added. It is not executable by `anon`; the count is an advisory inventory, not a vulnerability count.
