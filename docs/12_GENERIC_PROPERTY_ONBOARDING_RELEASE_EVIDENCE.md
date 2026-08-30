# Generic Property Onboarding Release Evidence

Status: hosted migration and property-command release completed; no client or invitation created  
Evidence date: 2026-08-28  
Target if approved: Supabase project `sqdwouelegomxcodahak`

## Scope

Verified fact: Avenix Control contains a protected `/properties/new` workflow for a platform owner to record a new Ouarzazate property shell from customer-provided facts. Property creation and hotel-owner invitation are separate reviewed commands.

Verified fact: migration 005 installs the property command disabled. Operation 007 is the separate enable command and binds its audit provenance to `founder-release:20260828-property-onboarding-005`.

Verified fact: owner-invitation delivery remains fail-closed unless `AVENIX_OWNER_INVITATION_DELIVERY_ENABLED=true` and every server-side delivery prerequisite is valid. This release does not authorize real invitation delivery.

## Database evidence

The following evidence was executed against a clean disposable PostgreSQL 16 database with a minimal Supabase-compatible local catalog. Synthetic identities used the reserved `.invalid` domain and were removed after verification.

- Migrations 001 through 005 applied in order from a clean database.
- `035_generic_property_onboarding.verify.sql`: passed.
- `036_generic_property_onboarding.write-test.sql`: passed with full rollback, including AAL1 denial, stale-AAL2 property creation, stale-TOTP owner-invitation denial, mismatched automatic-source denial, and exact stored-source verification.
- `037` through `040`: passed six synchronized two-session races and passed exact cleanup.
  - normalized duplicate property, different requests;
  - same request and same input;
  - same request and conflicting input;
  - same property with different owner emails;
  - same property and same owner email under different requests;
  - rolling quota at the 24-to-25 boundary while a 26th command competed.
- `041_enable_founder_property_onboarding.write-test.sql`: operation 007 passed and restored the disabled baseline.

Verified fact: the concurrency evidence observed bounded database lock waits and ended with exactly 25 successful rolling-window property receipts, two successful owner-access receipts, rejected losing commands, and no stranded fixture.

## Application evidence

- Biome lint: passed, 44 files.
- TypeScript `--noEmit`: passed.
- Node boundary suite: passed, 13 tests.
- Next.js production build: passed; `/properties/new` is included as a dynamic route.
- Playwright on the local development server: passed, 18 tests across desktop and mobile Chromium.
- Production dependency audit at high severity: no known vulnerabilities reported.
- Local health check: `http://localhost:3100/login` returned HTTP 200.

Verified fact: a production-mode local server correctly disabled login without a valid production Turnstile site key. Local browser testing therefore ran under the intended development server, where CAPTCHA is not required.

### Property-creation authentication decision, 2026-08-28

Verified implementation fact: property creation no longer opens a per-command authenticator challenge or uses a 10-minute TOTP freshness window. The founder completes TOTP when signing in to Control. The page and server action call `requireOperator`, which admits only an active database-bound platform owner with an AAL2 session, and the database command independently checks `app_private.is_aal2()` plus active platform-owner status.

Verified scope fact: this change applies only to property-shell creation. The separate hotel-owner invitation command retains recent-TOTP protection. Trusted-origin checks, final review, request idempotency, release limits, atomicity, and append-only audit remain in force.

Verified fact: sign-out now reaches its trusted-origin POST handler even when the incoming Control session cookie is stale. The handler expires the Control cookie base, chunks, and code-verifier namespace and does not match the separate PMS cookie. Browser evidence verified trusted-origin clearing and cross-origin rejection on desktop and mobile Chromium.

Verified negative-path evidence: the disposable-database suite rejected an active platform owner at AAL1 and accepted the same owner at AAL2 when the TOTP authentication event was older than 10 minutes. No real property data or production mutation is authorized by this local evidence.

### Onboarding provenance simplification, 2026-08-28

Verified implementation fact: the operator no longer types an evidence reference. The form asks for one customer-source confirmation, defaults the received date to the current Ouarzazate business date, and allows that date to be corrected. The server derives `operator-intake:<request UUID>` after validating the request ID, and the database rejects any source reference that is not the exact derivation of the same request UUID. Retries therefore retain one bounded reference without accepting an invented note or identifier through either the UI or direct RPC.

Verified fact: automatic provenance did not change the database record shape. Migration 005 is now changed only by ADR-CONTROL-006's property-command authorization contract; its append-only creation receipt and platform audit event continue to record the authenticated actor, occurrence time, request ID, organization/property boundary, action, outcome, and fixed reason code. The property detail page no longer exposes the internal source reference as routine UI.

## Independent review

Superseded evidence: the earlier no-defect verdict applied to the prior migration hash and was invalidated by ADR-CONTROL-006. The first review of the revised contract found database-enforced provenance and invitation-freshness evidence gaps. Both were corrected and reverified.

Verified fact: a fresh independent security/data re-review found no remaining blocking, high, or medium defect in the corrected application, migration, verification, and governance package. It confirmed request-bound provenance at the database boundary, AAL2 property creation without a freshness window, retained recent-TOTP protection for owner invitation, exact source assertions, and consistent command-specific assurance documentation.

Verified release-engineering correction: a subsequent independent hosted-release review stopped the first release bundle because operation 007 still contained a psql-only meta-command, migration 005 had no dedicated atomic executor, and the hosted postchecks did not bind the migration ledger to the reviewed file digest. The meta-command was removed, a target/version/name/hash-locked atomic executor was added, and verifications 043 and 044 now require one stored full-text statement whose SHA-256 equals the reviewed migration hash. A fresh independent review found no remaining blocking, high, or medium defect in that corrected bundle.

Current status: the project lead supplied the exact corrected authorization, the hosted release completed in the reviewed order, and final postflight passed. Creating a real client, sending an invitation, or enabling invitation delivery remains separately gated.

## Immutable release identities

- Remote preflight 042 SHA-256: `054BDF794490DC2D87179C8F9723EC7772CA16FACE02A46D3AE01C74B478702D`
- Privileged read-only verification executor SHA-256: `24E0EAC70B7BB2DDAAFED1383979D6A0290196FC49C3AC49213225CE7645D66C`
- Migration 005 SHA-256: `E670F7C79860D064C895776DCDAD89C174F0CDA9A0A15203D45A122CA129FCEF`
- Atomic migration-005 executor SHA-256: `F9AE5A2E62887D893A48A7172515CD7C8AD0151BEFE8DDE676DEBC00FAC3060F`
- Remote post-migration verification 043 SHA-256: `48F8B5D8E24300903573D14E74093F7A8EFC10CB7CD90A684D907E4698314AFE`
- Operation 007 SHA-256: `59C1CA7F602CCC6C8DA4E7BE9715397086FB3FF0162557306B88A92CC1FF3302`
- Exact operation executor SHA-256: `A52807CEE7877DACC68A891AEB3D7245492996A0E0E0EA5AC3935F949F700FD3`
- Remote postflight 044 SHA-256: `FD8CA0F045F365B7402ECF06C3FB151B75A8BDF9B7BBC6B0E43E80A97D1AC8B6`
- Release token: `founder-release:20260828-property-onboarding-005`

## Hosted release evidence

Verified fact: the linked Supabase CLI reported hosted migration versions 001 through 004 and no version 005 on 2026-08-28. A linked `db push --dry-run` reported `20260827000005_generic_property_onboarding.sql` as the only pending migration. Neither command mutated hosted production.

Verified diagnosis: the Control application calls `public.control_create_property_shell`, which is installed by migration 005. Because migration 005 is absent from hosted production, the server action maps the unavailable RPC to the fail-closed `Command unavailable` result. No partial property record is written on this path.

Verified stopped release attempt, 2026-08-28: exact preflight 042 reached the hosted Management API read-only endpoint and stopped before any mutation because that endpoint uses a restricted session rather than the required `postgres` verification identity. Migration 005 and operation 007 were not executed. The verification SQL remains unchanged and enforces `BEGIN READ ONLY`, a `postgres` identity, and rollback. A new dedicated executor allowlists only exact verifications 042, 043, and 044 and sends them through the privileged Management API query endpoint; PostgreSQL's read-only transaction remains the write-prevention boundary. Independent review found no blocking, high, or medium defect in the executor or revised sequence. New project-lead authorization remains required before another hosted attempt.

Verified local release-path evidence: remote preflight 042 passed against a disposable production-shaped database at the 001-through-004 state. The final dedicated executor rechecked that exact history inside its transaction, then rendered and executed the exact atomic migration-005 payload against a fresh clone, including a one-element ledger containing the full original migration text. Remote post-migration verification 043, corrected operation 007, and remote postflight 044 then passed in sequence. A separate pre-enable adversarial clone with only the migration-005 ledger text changed was rejected by operation 007; the release stayed disabled and no enable audit event was written. A separate final-state tamper check was rejected by postflight 044. The new verification executor passed PowerShell parsing and ValidateOnly for every allowlisted ID, revalidated the three unchanged SQL hashes, and rejected any transaction shape other than one `BEGIN READ ONLY` plus one rollback. These checks are read-only except for the local migration rehearsal, the separately hash-locked operation 007, and the synthetic tampers; none constitutes hosted execution.

Verified execution under the exact corrected project-lead authorization:

1. Exact preflight 042 passed through the hash-locked privileged verification executor, confirming hosted production had exactly migrations 001 through 004 and none of the migration-005 objects.
2. The exact atomic migration-005 executor returned `ATOMIC_MIGRATION_005_OK`; migration 005 and its one-element full-text ledger entry committed together.
3. Exact post-migration verification 043 passed through the same executor, confirming the reviewed migration digest, disabled release baseline, forced RLS, grants, function contracts, and zero property-create receipts.
4. Exact operation 007 completed successfully through the hash-locked exact-operation executor.
5. Exact postflight 044 passed through the privileged verification executor, confirming five migrations, the exact migration digest, the fixed Ouarzazate release token and limit, one enable audit event, one active isolated platform owner, and zero property-create receipts.
6. The local owner-invitation delivery switch remained disabled. No client, Auth identity, invitation, or delivery was created by the release.

Separate explicit approval remains required before creating a real client, sending a real invitation, enabling invitation delivery, or changing the Ouarzazate-only scope.
