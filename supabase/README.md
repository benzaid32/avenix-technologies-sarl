# Supabase database package

Status: migrations 001–006 applied to hosted project `sqdwouelegomxcodahak`; migration 006 passed its exact hosted postflight on 2026-08-29; owner-invitation delivery, real operational data, billing, and finance remain gated

## Production migration order

1. `migrations/20260820000001_initial_tenancy.sql`
2. `migrations/20260820000002_access_control.sql`
3. `migrations/20260826000003_harden_rls_auto_enable_grants.sql`
4. `migrations/20260826000004_founder_control_plane.sql`
5. `migrations/20260827000005_generic_property_onboarding.sql`
6. `migrations/20260828000006_property_profile_and_capacity_changes.sql` — hosted release verified by exact postflight 053

Migration 001 is the reviewed tenant/property/inventory foundation. It records only Riad Tifawt, Ouarzazate, 12 declared units, and the 7-room/5-suite category split. It creates no individual unit label, guest, reservation, contact, rate, payment, identity document, or operational event.

Migration 002 adds the approved owner/receptionist roles, makes AAL2 mandatory in shared tenant authorization helpers, and implements auth-user-bound access invitations. It creates no Auth identity, email, password, invitation bearer, membership, assignment, or delivery record. A one-time initial-owner capability remains unbound until the private operator step.

Migration 003 is a single-purpose production hardening change. It removes effective `EXECUTE` access to the platform-owned `public.rls_auto_enable()` event-trigger function from `PUBLIC`, `anon`, `authenticated`, and `service_role` while preserving `postgres` execution. Its independently approved SHA-256 is `5E8D9A39DD557F37CC311B45D8FBCBA62C8829884E522BBE23A3A8C6DAD4110C`.

Migration 004 installs the database-bound founder Control principal, its recovery boundary, and minimized Control read/owner-access commands. Migration 005 installs generic founder-operated property-shell creation and property-bound initial-owner preparation; its separately approved operation enables only the fixed Ouarzazate creation scope. Migration 006 adds pre-operations Control corrections and active hotel-owner add-only capacity expansion. Its exact hash-locked release created no price, subscription, invoice, payment, client, invitation, or operational record, and exact postflight 053 verified its hosted ledger, grants, RLS, append-only protections, and platform-owner isolation.

The older files under `proposals/` are design history only. They are not part of the migration chain. In particular, do not apply proposal 002 or 003: their raw application-token/short-cookie contract and standing service-role bootstrap behavior are superseded.

## Verification order

Before any initial-owner authorization:

1. Run `verification/001_initial_tenancy.verify.sql` after migration 001.
2. Run rollback-only `verification/002_inventory_trigger.write-test.sql` after migration 001.
3. Run `verification/access_001_final.verify.sql` after migration 002.
4. Run rollback-only `verification/access_002.write-test.sql` after migration 002.
5. Run `supabase test db` against the approved test target for `tests/database/001_access_control_catalog.test.sql`.
6. Obtain independent review of migration SQL, tenant-isolation evidence, grants, Auth configuration, and application integration before promotion.

The final-state verifier is intentionally pre-bootstrap: it expects no membership, assignment, invitation, delivery attempt, or command receipt. The behavioral verifier uses only reserved `.invalid` identities and rolls back every write.

## Access contract

- `create_reception_invitation(uuid, uuid, text, uuid)` is authenticated-owner/AAL2 only. It creates the fixed receptionist approval and durable delivery work in one transaction.
- `start_access_invitation_delivery(uuid, uuid, uuid)` and `complete_access_invitation_delivery(uuid, text, uuid, text, uuid)` are service-role delivery commands. They cannot create an invitation or membership and verify the Auth user's email fingerprint before binding.
- `sweep_expired_access_invitations(uuid)` is the service-role maintenance command that removes temporary delivery addresses from expired pending work; run it on the reviewed recurring schedule and alert on failure.
- `accept_pending_access_invitation(uuid)` is authenticated/AAL2 only. It takes no invitation token or identifier; it resolves the invitation already bound to `auth.uid()` and is safe to retry after a later login.
- `list_reception_team`, `list_reception_invitations`, `revoke_reception_invitation`, and `manage_receptionist_access` require an active owner assigned to the exact property at AAL2.
- `app_private.authorize_initial_owner(text, uuid)` is executable by `postgres` only and consumes the Riad-bound one-time capability. It is not granted to `service_role`.

Direct `service_role` writes to roles, role permissions, memberships, and property assignments are revoked. Private invitation/delivery/receipt tables force RLS and grant no direct table access to `anon`, `authenticated`, or `service_role`.

## Initial-owner and hosted Auth rollout

Follow `PRODUCTION_AUTH_RUNBOOK.md`. Keep the hosted Before User Created hook disabled until migration 002 exists and passes verification. Then authorize the exact first-owner identity through `operations/001_authorize_initial_owner.psql`, enable `app_private.before_user_created_access_invitation(jsonb)`, and deliver the native Supabase invitation through the start/complete RPC pair.

The application redirect may contain a static `#flow=invite` marker so the native Supabase token hash remains in the URL fragment. It must contain no Avenix claim, invitation UUID, tenant/property identifier, role, or email. The app must not use the deprecated invitation-claim cookie.

## Known release gates

This package is not self-approved. It still requires successful execution against a disposable/test database, independent SQL/security review, hosted Auth-hook/SMTP/redirect/TOTP evidence, web integration with the new RPC contract, backup/restore evidence, and a separately reviewed production change. D-014 retention/offboarding remains open; no claim of full production readiness follows from these migrations alone.

## Unpromoted core PMS proposal

`proposals/004_core_pms.sql` is the current local-only reservation, occupant, room-status, and room-block proposal. It is not in the production migration chain and must not be applied to the hosted project until its frozen hash receives independent data/security review.

Its command-integrity contract is deliberately fail-closed:

- every successful mutation stores a PII-minimized response receipt, `request_hmac_key_version`, and HMAC-SHA-256 over the complete normalized input;
- no raw normalized request, occupant name, unit label, customer confirmation reference, or human room-block note is stored in the command ledger;
- PostgreSQL resolves version 1 only from the unique Supabase Vault secret named `avenix-pms-command-hmac-v1` through `vault.decrypted_secrets.decrypted_secret`;
- the secret value is exactly 32 cryptographically random bytes encoded as 44-character standard base64, is provisioned outside migrations from approved secret custody, and must never appear in source, logs, test output, or an API role;
- `anon`, `authenticated`, and `service_role` must have no `SELECT` on `vault.decrypted_secrets`; every command fails with a generic database state error if Vault, the unique versioned secret, its encoding, or that privilege boundary is wrong;
- rotation is a reviewed migration that provisions a new version before making it active and retains old Vault versions while their idempotency receipts remain replayable.

`pms_configure_property_units` returns and replays the immutable minimal receipt `{property_id, configured_unit_count}`. Current unit details come from `pms_get_workspace`; they are not duplicated forever in the idempotency ledger. Room blocks accept only `p_reason_code` values `maintenance`, `deep_cleaning`, `safety_inspection`, `owner_use`, or `operational_hold`; the workspace returns `block_reason_code` and has no human free-text block-reason field.

Core verification order on a disposable PostgreSQL 17/Supabase-compatible target is:

1. `verification/005_core_pms.verify.sql` (read-only catalog/grant/HMAC checks);
2. `verification/006_core_pms.write-test.sql` (rollback-only behavior, denial, audit, no-op, and HMAC checks);
3. `verification/007_core_pms_concurrency.setup.sql`;
4. run `008_core_pms_concurrency.session-a.sql` and `009_core_pms_concurrency.session-b.sql` concurrently;
5. always run `010_core_pms_concurrency.assert-cleanup.sql` to assert measured waits and remove the reserved fixture;
6. run `tests/004_core_pms_catalog_test.sql` where pgTAP is installed.

The rollback test creates a transaction-scoped, deterministic Vault-view shim only when the real view is absent. The concurrency suite may commit the same unmistakably synthetic shim on its disposable branch and removes it in step 5. Neither shim is a production key or a production bootstrap path.
