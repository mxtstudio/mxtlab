# MCP Security Review — historical baseline and current release gate

Last reviewed: 2026-12-30

> **Historical note:** The detailed findings below were recorded on 2026-10-24. They describe the unauthenticated demonstration implementation that existed at that time. They are not a description of the current `main` branch. The MCP service has since gained per-user Supabase bearer-token validation and request-scoped identity. Do not use the historical statements below as current implementation facts.

## Current verified repository position

- The MCP route validates an individual Supabase access token and derives request identity from the verified user.
- The curriculum and student-progress API routes require bearer-token authentication.
- The legacy teacher dashboard remains closed pending its own server-side session authentication.
- Service-role database operations bypass RLS, so every operation must continue to enforce explicit ownership predicates.
- Automated tests cover route-level authentication and isolation using an in-memory Supabase substitute; they do not validate live Supabase Auth, production RLS, or a deployed preview.
- Complete OAuth discovery/authorization-server support for remote MCP clients remains outstanding.

## Current multi-user release gate

1. Test with two real accounts in an isolated Supabase preview project.
2. Confirm each account can access only its own records, including under manipulated IDs and concurrent requests.
3. Inspect actual production RLS policies and grants; do not infer their correctness from service-role route tests.
4. Keep `SUPABASE_SERVICE_ROLE_KEY` server-side and out of client bundles, logs, and source control.
5. Keep raw database diagnostics out of client responses.
6. Add and verify rate limiting and abuse monitoring.
7. Do not reopen the legacy dashboard until its own authentication and ownership checks pass.
8. Do not apply schema changes as part of this code-only security review.

## Historical review — 2026-10-24

The following section is retained as an audit trail of the earlier demonstration implementation. Its original recommendations remain useful as general controls, but statements about the unauthenticated route and shared demo identity are historical and have been superseded by the current status above.

## Required before inviting teachers

1. **Authenticate every MCP request.** Use a supported, verified identity flow. Do not trust a teacher ID supplied in tool arguments or unverified headers.
2. **Bind identity to each request/session.** Every save and read must derive the teacher ID from the verified identity for that request. Do not use a global mutable variable or a shared demo ID.
3. **Keep authorization server-side.** Verify ownership on every read/write. If the service-role client remains in use, enforce the verified teacher ID in every query and test it; preferably use a narrowly scoped server-side design.
4. **Secure the web dashboard.** Require a valid signed-in session on the server and derive the teacher ID from that session. Do not use a demo ID to select user data.
5. **Review Supabase RLS.** Verify table grants and policies in the actual project. Policies for browser calls do not protect service-role calls. Confirm that users cannot alter ownership or access other users' rows.
6. **Protect secrets.** Keep `SUPABASE_SERVICE_ROLE_KEY` only in the server environment. Never put it in static assets, client bundles, logs, or public issue reports.
7. **Validate and bound inputs.** Restrict field lengths and accepted artifact types; cap retrieval limits and output sizes.
8. **Use safe errors and operational controls.** Do not return raw database errors to callers. Add rate limiting, abuse monitoring, and redacted logs.
9. **Test isolation with two accounts.** Account A must not read, overwrite, or infer Account B's records, even when requests are manipulated.
10. **Deploy safely.** Test on a preview deployment and non-production database first; confirm rollback before production rollout.

## Minimum acceptance tests

- Unauthenticated MCP calls are rejected.
- Invalid, expired, or revoked credentials are rejected.
- A valid teacher can save and retrieve their own entries.
- Teacher A cannot read Teacher B's records by changing IDs, filters, session IDs, or request order.
- Tool inputs that exceed documented limits are rejected.
- Raw database errors and secret values are not returned to clients.
- The dashboard requires authentication and shows only the signed-in teacher's entries.
- Public learning resources remain accessible when logged out.
- No production schema is changed by this code-only review.

## Deployment note

Do not run `dept-os-mcp/schema.sql` against the production Supabase project without first inspecting the actual table, grants, policies, and migration history. This document is not a database migration and does not claim the live service has been secured.
