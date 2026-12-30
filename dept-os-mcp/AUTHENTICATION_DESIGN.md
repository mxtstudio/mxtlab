# MCP authentication implementation — current status

Last reviewed: 2026-12-30

## Current implementation

The MCP service (`dept-os-mcp`) requires an individual Supabase access token in the `Authorization: Bearer <token>` header. The server validates the token with Supabase Auth, confirms that the matching `profiles.id` exists, and establishes request-scoped identity for the request.

This is **Supabase bearer-token authentication, not a complete OAuth authorization-server integration or remote-client sign-in flow**. A compatible MCP client must already be able to obtain and send a valid individual Supabase access token. OAuth discovery/authorization-server integration and a user-friendly reconnect flow remain outstanding before broad teacher rollout.

## Implemented controls

- Token validation through Supabase Auth.
- Request-scoped identity using `AsyncLocalStorage`.
- Authentication checks on `/api/mcp`, `/api/curriculum/subjects`, and `/api/student/progress`.
- Explicit owner predicates in teacher and student data queries.
- Server-only service-role key; it must never enter browser bundles, public assets, logs, or source control.
- Input validation and generic client-facing errors in the MCP route.

The service-role client bypasses RLS. Therefore, explicit ownership predicates in every service-role query remain essential; database RLS alone does not protect those calls.

## Dashboard status

The legacy dashboard remains closed. It must not be reopened until it has a verified server-side session flow, derives identity from that session, and passes cross-account authorization tests. The legacy demo dashboard implementation is not evidence of a working authenticated teacher workspace.

## Verification status and limitations

The automated MCP regression tests exercise the route against an in-memory Supabase substitute. They cover invalid credentials, per-user isolation, spoofed ownership fields, concurrent requests, and failure handling. They do not prove the live Supabase project's RLS policies, real Auth configuration, or deployed preview behavior.

Before multi-teacher rollout, use two real test accounts in an isolated preview project to verify that each account can access only its own records. Do not use production student data for these tests.

## Remaining work

1. Implement and verify OAuth discovery/authorization-server support for remote MCP clients.
2. Add integration tests against an isolated Supabase project with two real accounts.
3. Verify live RLS policies and grants independently of service-role route predicates.
4. Add and test rate limiting and abuse monitoring for public API routes.
5. Keep this document and `README.md` aligned when authentication behavior changes.
