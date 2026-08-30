# Production Release Runbook

Status: controlled-release procedure; no release authority implied  
Applies to: Avenix web PMS, linked Supabase project, and the first Riad Tifawt pilot

## Release rule

Production is a change window, not a command. One operator executes, one independent reviewer watches the evidence, and the project lead owns the final go/no-go. No person approves their own migration, access-control change, or recovery result.

The release stops on any unexpected remote object, failed verifier, changed file hash, unreviewed SQL, missing backup evidence, permissive Auth setting, absent custom SMTP, secret exposure, or tenant-isolation discrepancy. A stopped release does not continue from the next step; it is reconciled from the last recorded state.

## Preconditions

- The exact project reference, organization owner, region, billing plan, and production designation are recorded without exposing keys.
- Remote migration history and schema-only baseline have been captured read-only and reconciled with the reviewed local state.
- Ordered migrations have immutable review hashes and have passed a clean PostgreSQL 17 apply from an empty database.
- Catalog, rollback-only behavior, two-identity tenant-isolation, AAL1/AAL2, idempotency, and multi-session concurrency suites pass after the final upstream migration change.
- The current production backup/PITR position is evidenced, a restore target is available, and the restore drill has a measured result. A configured backup that has never restored is not release evidence.
- Hosted Auth has public signup disabled, exact HTTPS production redirects only, the reviewed Before User Created hook ready, TOTP enabled, session limits recorded, and no unreviewed provider enabled.
- Custom SMTP, authenticated sending domain, disabled link tracking, reviewed hosted templates, delivery reconciliation, throttling, and failure alerts have been tested with reserved non-customer identities.
- Production secrets exist only in server-side environment custody. The Supabase secret/service credential is absent from browser bundles, source maps, logs, CI output, and mobile configuration.
- The commercial hosting plan is approved for client use. A hobby/non-commercial deployment is not the production target.
- The compromised password disclosed during development has not been used or stored. The owner will establish a fresh private password and TOTP through the invitation flow.
- Privacy/offboarding/retention authority, incident contacts, support contacts, and pilot data boundary are signed before real staff or guest data is entered.

## Ordered database release

1. Freeze application, migration, template, and verification hashes. Record operator, reviewer, UTC time, ticket, and expected remote baseline.
2. Capture read-only remote migration history, extensions, roles/grants, exposed schemas, tables, policies, functions, hooks, and advisors. Store schema-only evidence outside the application repository; never dump production rows into a developer workstation.
3. Confirm current backup/PITR evidence and the exact recovery procedure before changing the database.
4. Generate and review an official Supabase CLI dry run. It must contain only the expected ordered migrations and must not include seeds, Vault contents, destructive repair, or unrelated schema drift.
5. Apply the initial tenancy migration. Run its read-only catalog verifier and rollback-only inventory behavior test. Stop on any difference.
6. Apply the access-control migration. Run its final catalog and adversarial write tests. Confirm that anonymous and AAL1 identities see no tenant data and that a user cannot acquire a second Release 1 tenant/property scope.
7. Enable the hosted Before User Created hook only after its database function exists. Prove an approved invitation is admitted and an unapproved identity is rejected with a generic response.
8. Apply the reviewed core PMS migration. Run catalog, rollback-only behavior, and the disposable multi-session concurrency suite outside production. In production, run only the specifically approved read-only post-deploy verifier.
9. Apply the reviewed finance/compliance-foundation migration when independently approved. No tax rate, invoice assertion, government format, or payment-processing capability is inferred from schema installation.
10. Run the combined post-stack verifier and schema linter. Capture the exact successful output and final remote migration history.

Production never receives a test seed. Riad Tifawt receives only the founder-authorized onboarding shell: property name, Ouarzazate, and declared inventory of 12 units split into 7 rooms and 5 suites. Unit labels, staff, rates, reservations, guests, balances, tax settings, and compliance formats remain absent until separately confirmed.

## Hosted Auth and application release

1. Read back hosted Auth configuration after change: site URL, redirect allowlist, signup providers, hook URI, TOTP, session limits, password controls, SMTP sender, email rate limit, and template versions.
2. Send and consume a reserved `.invalid` or owned test invitation through the hosted flow. Verify scanner-safe confirmation, password setup, TOTP enrollment, AAL2 transition, single-use behavior, expiry, retry/reconciliation, generic errors, and redacted logs.
3. Build from the reviewed lockfile in CI. Require dependency audit, formatting/lint, strict typecheck, unit/security contract tests, production build, and desktop/mobile browser tests.
4. Deploy the immutable build to a production-capable hosting plan. Verify HTTPS, security headers, nonce CSP, no-store authenticated responses, environment separation, health checks, logs, and rollback artifact before routing a client.
5. Run anonymous and authenticated smoke tests. Anonymous access must reveal no tenant name or data. Authenticated access must be derived from the verified actor's single membership and property assignment.
6. Execute the one-time initial-owner authorization and delivery operation with two-person review. Do not create a password, paste a password, or edit Auth/database rows in a dashboard.
7. The owner accepts the invitation, establishes a fresh password, enrolls TOTP, and reaches only the onboarding workspace. Verify audit events for authorization, delivery, acceptance, MFA, membership, and assignment.
8. With the owner, enter the 12 exact real unit labels and reconcile 7 rooms plus 5 suites. Do not generate labels. Customer confirmation and readiness evidence precede property activation.
9. The owner invites individually named reception staff. Shared reception accounts and standing Avenix support membership are prohibited.

## Pilot data boundary

Until the relevant human authority and release gate are signed, keep these paths locked with an explicit reason:

- passport/CIN images, OCR, identity-document upload, and historical guest import;
- tax rates, fiscal claims, invoice compliance claims, credit/refund behavior, and payment processing;
- STDN/DGSN login, direct submission, automated upload, or an asserted government export format;
- bulk exports, external analytics, WhatsApp/marketing automation, OTA/channel-manager claims, and public tenant signup.

Operational reservations and minimized occupant names may enter only after retention/offboarding authority, customer agreement, isolation evidence, backup restore, and incident readiness are complete.

## Abort and containment

- Migration or verifier failure: stop writes, preserve logs and exact error evidence, do not repair migration history, and reconcile with a reviewed forward correction.
- Auth or invitation anomaly: disable new invitation issuance, preserve the Before User Created protection, revoke affected sessions/invitations, and investigate delivery/audit state. Do not globally enable signup as a workaround.
- Suspected cross-tenant access: treat as a severity-one security incident; block affected access, preserve evidence, rotate exposed credentials where indicated, notify the accountable incident lead, and follow the approved customer/regulatory assessment.
- Data-integrity failure: stop the affected command path, identify the last verified recovery point, and use the rehearsed recovery procedure. Do not overwrite evidence or manually edit business history.
- Bad web release: route back to the last immutable verified artifact. Database reversal is a separately reviewed forward migration or restore decision; it is never an automatic destructive down-migration.

## Required evidence bundle

- signed go/no-go record and residual risks;
- source, lockfile, migration, template, and build hashes;
- CI, dependency audit, browser/accessibility, and secret-boundary results;
- migration dry run, remote baseline, per-step verifiers, and final migration history;
- hosted Auth read-back and full invitation/MFA evidence;
- backup/PITR configuration and measured restore drill;
- monitoring/alert delivery and incident tabletop result;
- owner acceptance, exact inventory reconciliation, training, rollback contact, and pilot start/end criteria.

“Deployed” means the immutable application is reachable. “Production-ready” additionally requires every applicable gate and evidence item above.
