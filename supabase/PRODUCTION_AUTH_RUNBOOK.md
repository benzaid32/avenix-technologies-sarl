# Production access rollout

Status: implementation contract only; independent review and hosted evidence are still required

This runbook covers the initial owner and receptionist access boundary. It does not authorize production deployment, real staff invitations, guest data, identity documents, payments, tax processing, or government integrations.

## Security invariants

- Public and email self-signup remain disabled. The hosted **Before User Created** hook is `app_private.before_user_created_access_invitation(jsonb)`.
- A user may have only one organization-membership history and one property-assignment history in release 1. Database constraints enforce both limits.
- Tenant reads require AAL2. Owner team mutations additionally require a TOTP authentication-method reference no older than 600 seconds. Supabase documents `amr` entries as `{method,timestamp}` and defines `totp` as a method in [JWT fields](https://supabase.com/docs/guides/auth/jwt-fields). Treat the hosted token shape and repeated challenge behavior as evidence still to capture.
- The browser never receives a service-role key. Only `service_role` may lease, reconcile, complete, or sweep delivery work; it cannot create the owner authorization or a receptionist approval.
- Migration application opens no owner authorization window. Only `postgres` may explicitly open or reset the initial-owner capability.
- The browser receives the same `{request_id, request_status: "received"}` result for a new receptionist approval, a safe retry/recovery, a duplicate/history denial, and a quota denial. The result must not be used to enumerate identity history.
- No Avenix bearer token is generated. Delivery uses Supabase's native invitation flow, and acceptance binds the authenticated user UUID and verified address to the pending authorization.
- Audit events and delivery outcomes use fixed reason codes. Logs contain fixed denial codes and UUID correlation values, never an address, verifier, token, or credential.

## Data-minimization boundary

- A pending invitation temporarily retains the normalized delivery address and its SHA-256 lookup fingerprint. Both are cleared on acceptance and on every terminal invitation path.
- An initial-owner capability clears its authorization fingerprint when it becomes terminal, is reset, or is activated.
- A receptionist-create command receipt retains no plaintext address or unkeyed address digest. It retains a recipient verifier computed as bcrypt(cost 10, lowercase-hex(SHA-256(normalized address))). The transient 64-character prehash avoids PostgreSQL bcrypt's 72-byte input truncation collision. Replays compare with `crypt`, not equality against a reusable digest.
- That bcrypt verifier is still pseudonymous personal data. A targeted address dictionary can be tested at bcrypt cost; it therefore carries history-leakage and retention risk. Terminal invitation cleanup does **not** remove the command receipt's verifier.
- Receipt retention, deletion/anonymization, backup propagation, legal holds, and deletion evidence remain dependent on the signed D-014 retention/offboarding decision. Do not claim full PII deletion or completed erasure while D-014 remains open.

## Ordered rollout

1. Record the exact hosted project, operator, reviewed migration hashes, change request, rollback plan, and current restore evidence. Stop if the target is ambiguous.
2. Independently review and apply `migrations/20260820000001_initial_tenancy.sql`, then `migrations/20260820000002_access_control.sql`. Never edit an applied migration; use a reviewed corrective migration.
3. Before any identity is authorized, run `verification/access_001_final.verify.sql`, the rollback-only `verification/access_002.write-test.sql`, and `supabase test db` for `tests/database/001_access_control_catalog.test.sql` in an approved non-production target. Record exact outputs.
4. Confirm `anon`, `authenticated`, and `service_role` do not have direct DML on private access tables. Confirm `service_role` has no direct DML on organizations, onboardings, properties, categories, units, roles, permissions, memberships, or assignments. Use only the audited RPC contracts.
5. Configure the hosted Before User Created hook to exactly `app_private.before_user_created_access_invitation(jsonb)`. Keep self-signup disabled. Test with synthetic identities: an uninvited identity is rejected generically and a live authorized identity is allowed. Do not use the deprecated proposal hooks.
6. Configure the exact HTTPS `/accept-invite` redirect allowlist, custom SMTP under company control, generic email copy, Auth delivery rate limits, TOTP enrollment/challenge, session settings, redacted Auth logs, and operator alerting. Capture hosted evidence; a local database test does not establish any of these settings.
7. Only after steps 1-6 pass, run `operations/001_authorize_initial_owner.psql` as `postgres` with the reviewed address and a fresh UUID supplied through a protected process environment. The command opens one 30-minute authorization, verifies its postconditions in the same transaction, and prints only the invitation UUID/status/expiry.
8. Deliver that already-approved initial-owner invitation from the trusted server with `pnpm --filter @avenix/web ops:deliver-approved-invitation`. Supply the invitation ID and approved address through protected environment injection. Never paste them into shared shell history, tickets, or logs. The script pins the Supabase hostname and HTTPS site origin and prints only a fixed outcome code.
9. The recipient verifies the native link, sets a private password, enrolls TOTP, obtains AAL2, and calls `accept_pending_access_invitation(request_id)`. Acceptance takes no invitation ID or email parameter and is safe to retry after a later login.
10. Verify exactly one active owner membership and one intended property assignment, AAL1 tenant reads return no rows, AAL2 reads stay within the intended tenant, and the bootstrap capability is `activated` with its authorization fingerprint cleared.
11. Before an owner creates, revokes, suspends, or reactivates team access, require a fresh TOTP challenge. A merely AAL2 session with a stale TOTP `amr.timestamp` is rejected with the fixed `access.step_up.required` path.
12. For owner-created receptionist access, treat the returned request ID/status as an acknowledgement only. The trusted server resolves the private invitation through `start_access_invitation_delivery_by_request(create_request_id, worker_id, request_id)`; the browser never receives an invitation ID for delivery.
13. Schedule the maintenance command in the trusted server environment before inviting anyone. Run `pnpm --filter @avenix/web ops:sweep-access-maintenance` every five minutes with overlap prevention, a 60-second execution timeout, nonzero-exit alerting, and consecutive-failure paging. The script generates a fresh request UUID, pins the project hostname, emits no counts or identifiers, and prints only `ACCESS_MAINTENANCE_OK` on success. Alert if no success is observed for 15 minutes. A scheduler definition and alert route are an external release gate; this repository does not create infrastructure automatically.

## Initial-owner reset and renewal

- The migration leaves the capability `dormant`; there is no migration-time fuse.
- A live or expired unactivated authorization is not silently rebound. Run `operations/002_reset_initial_owner_authorization.psql` as `postgres` with a fresh UUID and one fixed reason: `operator_recovery` or `delivery_recovery`.
- Reset refuses an activated owner or any existing owner membership, terminalizes the prior pending invitation, clears its address/fingerprint, clears every capability authorization field including the capability fingerprint, and appends a fixed-code audit event.
- After the reset postcondition is verified, rerun `operations/001_authorize_initial_owner.psql` with a new request UUID to open a new 30-minute authorization.
- Never delete or manually update access rows to recover bootstrap state.

## Delivery and crash recovery

- Every external Auth send is preceded by an immutable database attempt with a five-minute lease. A repeated request UUID replays the same result; another worker cannot claim the active lease.
- `reconcile_existing_access_identity(attempt_id, request_id)` must run before a native send and after any ambiguous send failure. Callers cannot provide an address or Auth UUID.
- No existing identity returns `absent`. An unconfirmed identity without recorded invite evidence returns retryable `unconfirmed`.
- An unconfirmed identity whose `invited_at` falls inside a recorded delivery lease is bound as `reconciled_invited`; this repairs provider-success/worker-crash without sending a second invite.
- A confirmed, live identity with no organization-membership history is bound as `reconciled_existing`, and no email is sent.
- Deleted, anonymous, banned, ambiguous, or membership-history identities become terminal `unavailable`; the invitation address/fingerprint is cleared.
- A successful new native invitation is completed as `sent` only when its Auth identity and `invited_at` evidence match the active attempt. A stale failure cannot overwrite a completed binding.
- Delivery is bounded to ten attempts per invitation. Exhaustion is terminal, clears the pending address/fingerprint, and records only fixed-code evidence.
- The sweeper expires overdue invitations, records outcomes for stale leases, and prunes rate-counter windows older than 48 hours. It does not replace delivery reconciliation.

## Quotas and abuse controls

- Owner-create approvals are database-bounded to 10 accepted requests per owner/property/hour and 10 live pending receptionist invitations per property. Counters are transactionally serialized and quota denials increment durable, PII-free evidence.
- Delivery is bounded to 10 attempts per invitation. These database limits remain effective if an application node is bypassed.
- Configure independent edge/WAF limits by source and account for login, MFA challenge, invitation requests, and maintenance endpoints. Edge limits are required for volumetric protection; database quotas are not a substitute.
- A quota denial uses the same owner-facing acknowledgement as an accepted request. Investigate through privileged, redacted audit/metric channels only.

## Evidence and stop conditions

Required hosted evidence includes disabled signup, hook URI and behavior, redirect allowlist, company SMTP/DNS ownership, generic templates, fresh/stale TOTP behavior, session expiry, native invitation delivery, all recovery branches, edge limits, scheduler health, redacted log export, backup/PITR, restore, and tenant-isolation results.

Stop if a migration, verifier, hook, TOTP, delivery reconciliation, quota, tenant-isolation, scheduler, or cleanup check fails. Do not invite real staff, process hotel data, deploy, rotate production secrets, or declare release approval without the project lead's authority and independent security/privacy/data verification.
