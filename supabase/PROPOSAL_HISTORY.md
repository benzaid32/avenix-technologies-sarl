# Supabase database proposal history

Status: superseded local proposal history; never apply files from `proposals/` directly
Scope: tenant, property, inventory onboarding, invitation-only receptionist access, RBAC, RLS, and private audit foundations

## What this records

The seed records only the founder-provided onboarding facts:

- organization/property working name: `Riad Tifawt`;
- city: `Ouarzazate`;
- declared inventory: 12 accommodation units;
- declared category split: 7 rooms and 5 suites.

It creates **no** guest, reservation, payment, contact, rate, identity-document, or individual room record. The property remains in `onboarding` state and the source remains `pending_customer_confirmation`. `public.units` is intentionally empty because no verified room identifiers or labels were provided.

This is a founder-confirmed project onboarding instruction with explicit provenance, not demo data. `pending_customer_confirmation` means the property/customer has not yet independently confirmed the facts; it does not contradict the founder's instruction. The row is not evidence of a signed customer contract or classified-property status.

## Files

- `proposals/001_initial_tenancy.sql` — transactional schema proposal with an idempotent, conflict-detecting onboarding seed.
- `verification/001_initial_tenancy.verify.sql` — read-only structural and seed assertions.
- `verification/002_inventory_trigger.write-test.sql` — transactional negative/positive inventory-trigger tests that always roll back.
- `proposals/002_reception_access_lifecycle.sql` — local-only receptionist invitation and access-lifecycle proposal; depends on 001.
- `verification/003_reception_access_lifecycle.verify.sql` — read-only catalog, RLS, grant, owner, signature, and no-seed assertions.
- `verification/004_reception_access_lifecycle.write-test.sql` — rollback-only synthetic Auth, AAL2, lifecycle, and tenant-isolation tests.

The schema DDL is not rerunnable and is not presented as idempotent. The onboarding `DO` block is safe to rerun only after the schema exists: it resolves rows by stable natural keys and rejects conflicting facts instead of overwriting them. The SQL lives under `proposals/`, not `migrations/`, on purpose. Supabase's current CLI guidance requires an actual migration file to be created with `supabase migration new <name>`; no CLI-generated filename has been fabricated here.

## Security shape

- Every exposed `public` table has RLS enabled and forced.
- `anon` receives no privileges on these objects.
- `authenticated` receives read-only grants, and RLS still requires an active membership, an explicit property assignment where applicable, and the relevant role permission.
- Browser clients receive no direct write grant. State changes must go through the authenticated application command boundary.
- `service_role` has explicit operational table grants for a server-only boundary. Its key must never enter a browser bundle, mobile bundle, log, issue, screenshot, or repository.
- Authorization uses `auth.uid()` and database membership records, never user-editable JWT metadata.
- Composite foreign keys carry `organization_id` through every relationship that could otherwise cross a tenant boundary.
- Customer confirmation must be attributed to an existing same-tenant membership. Property activation requires that confirmation evidence, a valid IANA timezone, an active organization, and exactly the declared provenance-linked physical units in each category.
- Audit events live in `app_private`, have no `anon` or `authenticated` table access, and reject application-level update, delete, and truncate operations.
- No `SECURITY DEFINER` function exists in `public`. The three RLS lookup helpers that need to bypass policy recursion live in the unexposed `app_private` schema, have an empty `search_path`, and are executable only by `authenticated`.
- The proposal fails closed if `app_private` already exists or if it is not run by Supabase's `postgres` migration owner with `BYPASSRLS`. All helper owners are pinned to that role; the verification pack checks this forced-RLS strategy.

RLS remains defense in depth. The server must independently authorize actor, organization, property, permission, resource, and state transition before every command. `service_role` bypasses RLS and is therefore an elevated server credential, not a substitute for application authorization.

## Safe review and promotion workflow

Do not apply this proposal directly to production.

1. Confirm the Supabase CLI version with `supabase --version` and inspect current commands with `supabase migration --help`.
2. Audit the target project's existing schemas, exposed Data API schemas, default privileges, migrations, roles, and extensions. This proposal intentionally does not alter project-wide default privileges because doing so could change unrelated existing objects.
3. Create or select a disposable development branch with synthetic/non-production data.
4. Create a CLI migration with `supabase migration new initial_tenancy`, copy only reviewed proposal 001 into it, apply it to the disposable branch, run read-only verification 001, then run rollback-only write-test 002.
5. Independently review the 001 evidence before continuing. Do not combine proposals 001 and 002 into one migration.
6. Create a second CLI migration with `supabase migration new reception_access_lifecycle`, copy only reviewed proposal 002 into it, apply it after 001, run read-only verification 003, then run rollback-only write-test 004.
7. Independently run the two-session concurrency/idempotency test, the two-identity tenant-isolation suite, and Supabase security/performance advisors. Static catalog checks are not a substitute for those runtime tests.
8. Only after both proposals pass review, run the separately reviewed first-owner bootstrap. Never enable the receptionist-only Before User Created hook before that owner exists; the proposal cannot bootstrap an owner.
9. Keep public signup disabled, then configure and verify the hosted Auth hook, invite redirects, SMTP/provider ownership, rate limits, recovery, TOTP/AAL2, and the trusted server invitation path.
10. Generate database types only after the accepted schema and RPC contract are stable.
11. Promote through a separate, approved production change with backup, forward-reversal, founder sign-off, and independent release approval.

The 2026 Supabase Data API behavior is explicit here: grants determine whether an object is reachable and RLS determines which rows are reachable. The proposal grants each created object deliberately instead of relying on project defaults, which are changing during 2026.

The write-test files create only synthetic `.invalid` identities and rollback-only tenant/inventory fixtures inside transactions that end in `ROLLBACK`; they are test evidence, never onboarding or customer records.

## Reception access proposal

Additional unapplied files:

- `proposals/002_reception_access_lifecycle.sql` — receptionist invitation and access-lifecycle proposal; depends on proposal 001.
- `verification/003_reception_access_lifecycle.verify.sql` — read-only catalog, RLS, grant, owner, signature, and no-seed assertions.
- `verification/004_reception_access_lifecycle.write-test.sql` — rollback-only synthetic Auth tests for AAL2, owner scope, tenant isolation, issue/accept/revoke, single use, lifecycle transitions, and history preservation.

The pilot access model is invite-only and owner-managed:

1. A separately reviewed bootstrap creates the first owner identity, fixed `owner` and `receptionist` roles, permissions, owner membership, and property assignment. Proposal 002 cannot bootstrap or promote an owner.
2. An active AAL2 owner assigned to the property and holding `membership.reception.manage` can invite only the active, non-privileged role whose stable key is `receptionist`.
3. The trusted web server generates a 256-bit random base64url application bearer token, canonicalizes the invitee email as trimmed lowercase text, computes its email fingerprint and token digest, and invokes the create RPC with the owner’s AAL2 user JWT. The RPC is not a service-role command: `service_role` EXECUTE is revoked and cannot provide the required `auth.uid()`. The separately approved email delivery carries the raw application token only in the URL fragment; the acceptance page must remove it from the address bar and submit it in a redacted POST body under `Referrer-Policy: no-referrer`. The token necessarily exists during generation, delivery, and acceptance, but must never enter persistent storage, URL query/path, browser history, referrers, statement-parameter logs, proxy/access logs, analytics, error telemetry, or application logs.
4. Creating an invitation does not create a membership or property assignment. The invited person first completes the Supabase invite/password flow, confirms the email, enrolls TOTP, obtains an AAL2 session, and then accepts the application invitation.
5. Acceptance locks the invitation row and, in one transaction, verifies pending state, expiry, token digest, confirmed Auth-email fingerprint, fixed role, tenant/property lifecycle, and absence of prior membership. It then creates exactly one receptionist membership and one property assignment, consumes the invitation, and appends an audit event.
6. An AAL2 owner holding `membership.read` can list receptionist accounts through a minimized, audited RPC. It returns only the Auth user UUID, a masked email hint, lifecycle status, and membership timestamps—not the full email.
7. Owner management supports only `suspend`, `reactivate`, and terminal `revoke` for an existing non-privileged receptionist assigned to that one property. It cannot target or create an owner, rewrite a role, or hard-delete membership/assignment history.

The CEO-approved Riad Tifawt pilot invitation lifetime is 24 hours. Proposal 002 records that policy against the existing tenant row without creating an owner, staff identity, email, role, membership, assignment, or invitation. The table also enforces a seven-day defense-in-depth ceiling for future tenants; that ceiling is a technical constraint, not an advertised duration.

Invitation email fingerprints are pseudonymous PII, not anonymous data. They remain in `app_private`, have no browser-table access, and are never returned by the RPCs. SHA-256 equality fingerprints reduce plaintext exposure but do not make low-entropy email addresses irreversible; database grants, logs, retention, and deletion policy remain material controls. A keyed fingerprint design must be reconsidered during independent privacy review once the secret-management architecture is approved.

**Release blocker — D-014 remains open.** The current proposal intentionally preserves invitation fingerprints and membership/assignment history, while membership foreign keys and no-hard-delete controls prevent ordinary Auth-user deletion. No real staff invitation may be processed and proposal 002 must not be promoted until the project lead, privacy counsel, and pilot property approve data-class retention, offboarding/deletion, audit retention, and a reviewed forward anonymization/Auth-deletion migration with verification evidence. Append-only history is not permission to retain identifiable data forever.

### Exact RPC contract

- `public.list_reception_team(uuid, uuid, uuid)` takes organization, property, and request IDs. It requires AAL2 plus owner `membership.read` and returns `member_user_id`, `member_email_hint`, `membership_status`, `membership_created_at`, and `membership_updated_at`.
- `public.list_reception_invitations(uuid, uuid, uuid)` takes organization, property, and request IDs. It requires the same owner read scope and returns only `invitation_id`, `invitation_status`, `invitation_created_at`, and `invitation_expires_at`; it returns no recipient label, fingerprint, or token digest.
- `public.create_reception_invitation(uuid, uuid, bytea, bytea, uuid)` takes organization, property, email fingerprint, token digest, and request ID. It runs with the owner’s AAL2 user JWT—not `service_role`—and requires owner `membership.reception.manage`; the database calculates the exact policy expiry.
- `public.revoke_reception_invitation(uuid, text, uuid)` takes invitation ID, reason code, and request ID. It can transition only a pending invitation.
- `public.accept_reception_invitation(text, uuid)` takes the 43-character base64url raw token in a redacted POST body plus request ID. It hashes the token transiently and requires the matching confirmed Auth identity at AAL2; callers must prevent body/parameter logging.
- `public.manage_receptionist_access(uuid, uuid, uuid, text, text, uuid)` takes organization, property, target Auth user, action, reason code, and request ID. Actions are exactly `suspend`, `reactivate`, and `revoke`.

### Auth configuration release gates

The SQL hook and functions do not prove the hosted Auth settings. Before any real staff account is invited, independently verify and record evidence that:

- public self-signup and anonymous signup are disabled; Auth users are created only through the trusted server invitation path;
- `app_private.before_user_created_reception_invitation(jsonb)` is selected as the hosted **Before User Created** hook and rejects every email without a live pending invitation;
- recurring login is email plus password; links are limited to initial invitation and account recovery;
- email confirmation, exact redirect allowlists, custom SMTP/provider ownership, generic anti-enumeration responses, rate limits, and recovery behavior are configured and tested;
- TOTP enrollment/challenge is available and AAL2 is required before acceptance or any pilot-data read;
- no service-role key, token, full email, password, recovery secret, or TOTP material appears in a browser bundle or operational logs.

Disabling public signup is the primary account-creation boundary. The hook is defense in depth; it must not be treated as permission for public signup, because knowledge of an invited email is not proof that the caller owns that mailbox.

## Required onboarding after schema review

Before `Riad Tifawt` can become active:

- a customer-authorized person must confirm the name, location, total inventory, and category counts;
- the 12 real unit identifiers/labels must be entered from customer evidence;
- at least one individual Supabase Auth user must be onboarded;
- the founder-approved role/resource/action matrix must be represented as organization roles and permissions;
- every user must receive an explicit organization membership and property assignment;
- privileged-user MFA and session requirements must be configured and tested;
- the two-identity tenant-isolation suite must pass.

The deferred guest, booking, invoice, tax, STDN, storage, and payment domains are not part of this proposal.

## Rollback notes

- A failure while applying the proposal is transaction-safe: the surrounding transaction rolls back the schema and seed together.
- After a successful shared-environment deployment, do not edit migration history or run a destructive reset. Roll back with a new, independently reviewed forward migration.
- Before any reversal, export and retain required audit evidence and confirm that no downstream tables or services reference these objects.
- If the schema has never accepted downstream data, the dependency order for a reviewed reversal is: proposal-002 policies and grants; proposal-002 triggers and RPC/helper functions; `app_private.reception_invitations`; `app_private.reception_invitation_policies`; remaining proposal-001 policies, grants, and triggers; remaining helper functions; `app_private.audit_events`; property assignments; memberships; role permissions; roles; units; unit categories; properties; onboarding records; organizations; then the private schema.
- If any real customer or staff data exists, reversal is a data-migration/offboarding project and requires an approved export, retention, deletion, recovery, and customer-impact plan.

## Current primary references

- [Supabase: Securing your API](https://supabase.com/docs/guides/api/securing-your-api)
- [Supabase: Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Supabase: Custom claims and RBAC](https://supabase.com/docs/guides/api/custom-claims-and-role-based-access-control-rbac)
- [Supabase: General Auth configuration](https://supabase.com/docs/guides/auth/general-configuration)
- [Supabase: Before User Created hook](https://supabase.com/docs/guides/auth/auth-hooks/before-user-created-hook)
- [Supabase: Multi-factor authentication and AAL enforcement](https://supabase.com/docs/guides/auth/auth-mfa)
- [Supabase breaking-change changelog](https://supabase.com/changelog?types=breaking-change)
- [PostgreSQL: Row security policies](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)
- [PostgreSQL: Constraints](https://www.postgresql.org/docs/current/ddl-constraints.html)

## Core PMS proposal 004 hardening note

Proposal 004 adds one private allocation relation for reservations and room blocks, a database exclusion constraint over active half-open date ranges, minimum reservation-scoped occupant names, operational room status, PII-minimized business events, and authenticated AAL2 command RPCs. It remains an unpromoted proposal.

The hardened idempotency design uses a versioned HMAC over every normalized input field, including transient occupant names and the controlled room-block reason code, without persisting those raw inputs in the command ledger. The key is resolved only from the uniquely named Supabase Vault secret `avenix-pms-command-hmac-v1`; application roles cannot execute the resolver or read the decrypted Vault view. Inventory configuration replays a minimal immutable receipt, sensitive reservation-detail reads create a fresh audit event on every execution, and no-op mutations retain their version and emit no false state-change event.

Room blocks no longer accept arbitrary text. Their controlled codes are `maintenance`, `deep_cleaning`, `safety_inspection`, `owner_use`, and `operational_hold`. Release behavior is verified to remove the block from the active exclusion predicate without deleting its historical allocation row.

The PostgreSQL 17 verification pack is `005` through `010`, plus pgTAP catalog test `004`. The multi-session suite records elapsed lock waits for exact replay, primary-occupant serialization, optimistic-version rejection, and reservation/block exclusion. These results are implementation evidence only; the author cannot independently approve the proposal or a release.

Primary implementation references: [Supabase Vault](https://supabase.com/docs/guides/database/vault) and [PostgreSQL 17 pgcrypto HMAC](https://www.postgresql.org/docs/17/pgcrypto.html).
