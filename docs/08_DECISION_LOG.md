# Project Decision Log

This log records explicit founder decisions and controlled waivers. Newer entries supersede older proposals only within their stated scope.

## 2026-08-13

### ADR-PROD-001 — Launch geography

- **Decision:** Ouarzazate, Morocco is the launch city and permanent starting market.
- **Evidence:** founder instruction in the active project conversation.
- **Implication:** discovery, terminology, workflows, pricing evidence, support, and pilot recruitment begin with known Ouarzazate hotels and riads.
- **Not decided:** exact first property, property category/room count, or expansion sequence.

### ADR-PROD-002 — Initial customer acquisition

- **Decision:** hotels and riads already known by the founder in Ouarzazate form the first-client pool.
- **Implication:** real workflow observation and sanitized artifact collection should use this trusted access before broader market claims.
- **Constraint:** no real guest data enters development or demos.

### ADR-PROD-003 — First client and confirmed onboarding facts

- **Decision:** Riad Tifawt is client/tenant 1 and must use the same onboarding path as every future property.
- **Founder-confirmed facts:** property name `Riad Tifawt`; city `Ouarzazate`; 12 accommodation units in total, comprising 7 rooms and 5 suites.
- **Unknown until client confirmation:** legal entity details, street address, contacts, unit names/numbers, rates, staff, tax settings, policies, guests, reservations, balances, and historical performance.
- **Implementation consequence:** unknown values remain absent or visibly marked for client confirmation; they must not be invented to make a screen look complete.

### ADR-DATA-001 — No fabricated client or demo operations

- **Decision:** product interfaces and connected tenant databases use confirmed client facts and real system state only. No mock guests, reservations, revenue, occupancy, room labels, timestamps, contacts, alerts, or success states.
- **Empty-state rule:** when data does not exist, show an accurate empty or incomplete-configuration state.
- **Test boundary:** isolated automated-test fixtures may be generated only inside a disposable test environment, must be unmistakably non-client data, and must never be copied into Riad Tifawt, a demo, pilot, or production database.
- **PII boundary:** no passport, CIN, payment, or guest personal data is authorized by this decision.

### ADR-TECH-001 — Web first

- **Decision:** build the web application first.
- **Implementation direction:** desktop-first responsive Next.js application following the Calm Command Desk reference lock.
- **Reason:** reception work is desktop-centric and a centrally updated web surface avoids early Windows installer/version fragmentation.

### ADR-TECH-002 — Mobile foundation

- **Decision:** the mobile application will use React Native with Expo Router.
- **Scope:** scaffold now; owner/operations mobile work follows evidence and is not the first Release 1 critical path.
- **Current priority:** mobile implementation is paused until the web application is online and has met the production-readiness gates.
- **Version baseline:** stable Expo SDK 57 family, React Native 0.86, React 19.2.3 compatibility line; no preview navigation stack.

### ADR-TECH-003 — Supported engineering baseline

- **Decision:** monorepo using pnpm workspaces; Node.js 24 LTS; patched active-LTS web dependencies.
- **Current pins:** pnpm 11.21.0; Next.js 16.3.0; web React 19.2.7; TypeScript 6.0.3. Mobile follows Expo's exact compatibility set rather than the web React patch.
- **Supply-chain correction:** Next.js 16.2.11 was replaced after the 2026-08-13 production audit reported high-severity vulnerabilities in its inherited `sharp` and PostCSS versions. Next.js 16.3.0 requires patched `sharp` 0.35.x and PostCSS 8.5.x; acceptance still depends on a clean lockfile audit and rebuild.
- **Security:** exact pins and lockfile, minimum dependency release age, strict peer/engine checks, synthetic data only.

### ADR-TECH-004 — Supabase connection

- **Founder statement:** a Supabase project is already connected.
- **Project reference:** `sqdwouelegomxcodahak`, supplied by the founder through an existing VS Code Supabase MCP configuration.
- **Decision:** treat Supabase as the initial backend platform and preserve the existing connection; do not create a competing database project.
- **Verification status:** the VS Code user-level MCP configuration and project reference are locally verified. That OAuth session is not inherited by this running Codex process; remote project state remains unverified until the alternative CLI session is authenticated and linked. No competing Supabase project will be created.
- **Security boundary:** connection does not authorize browser-side sensitive-table CRUD, production data, service-role keys in clients, permissive RLS, schema mutation, or remote deployment. Those remain gated by the tenant model, role matrix, migrations, threat model, recovery plan, and explicit environment separation.

### WAIVER-001 — Controlled start before all P0 answers

- **Founder instruction:** remaining planning questions are not important now; start building.
- **Interpretation:** authorization to create repository structure, documentation, production-shaped migrations, frontend code, and the non-sensitive Riad Tifawt onboarding record described in ADR-PROD-003.
- **Does not waive:** company/trademark clearance; privacy/CNDP; tax/invoice validation; real guest data; government automation; payments; production deployment; external claims; security/recovery release gates.
- **Stop condition:** if implementation reaches any unresolved boundary above, pause that path and request the required decision/evidence.

### ADR-DESIGN-001 — Initial product direction

- **Decision:** implement the already researched **Calm Command Desk** direction for the real-client web workspace.
- **Source truth:** `docs/06_DESIGN_REFERENCE_LOCK.md`.
- **Validation:** still provisional until tested with actual Ouarzazate receptionists in French/Arabic and on their devices.

### ADR-AUTH-001 — Invitation-only owner and receptionist access

- **Decision:** the property owner is the only hotel-side role that may invite, suspend, reactivate, or revoke receptionist access from the dashboard.
- **Boundary:** the owner workflow is fixed to the non-privileged receptionist role; it cannot create another owner or expand permissions.
- **Receptionist:** each receptionist receives an individual account and cannot manage team access.
- **Removal semantics:** “remove” revokes operational access and preserves business/security audit history; it is not a destructive account-history delete.
- **Credential handling:** a founder-supplied owner address is treated as an intended invitation recipient, not as an authorization rule. The password disclosed in conversation is compromised and must never be stored, seeded, logged, or used. The owner must claim a one-time invitation, choose a new private password, and complete MFA.
- **Pilot invitation lifetime:** receptionist invitations expire 24 hours after issue and are single-use and revocable.
- **Still gated:** no real invitation may be sent until the hosted Auth configuration, SMTP/template delivery, privacy authority, tenant schema, and independent authorization tests pass.

## 2026-08-20

### ADR-PROD-004 — Production-shaped Release 1 is the active build target

- **Founder instruction:** clients are waiting; build the complete web PMS needed for a real launch rather than a demo or visual prototype.
- **Approved product boundary:** the single-property Release 1 in `docs/01_PRODUCT_CHARTER_AND_MVP.md`: invitation-only access, property and exact-unit onboarding, reservations and walk-ins, occupants, room blocks and status handoff, check-in/out/cancellation/no-show, finance and invoice foundations, human-reviewed compliance-export boundary, auditability, backup/recovery evidence, and production deployment preparation.
- **Data rule:** no mock operational records and no invented Riad Tifawt facts. Automated tests may use transaction-scoped, unmistakably synthetic `.invalid` identities and must roll back.
- **Quality rule:** “Google-level” is an internal assurance standard, not an affiliation, certification, or claim of perfection. Production access is enabled only after independent authorization, tenant-isolation, concurrency, migration, recovery, and deployment checks pass.
- **Unchanged stop conditions:** this decision does not invent Moroccan tax/STDN rules, authorize raw identity images or government automation, authorize a commercial hosting charge, or approve unreviewed real guest/identity/payment data.

### ADR-AUTH-002 — Hosted authentication production boundary

- **Decision:** the hosted Supabase project is invitation-only and accepts only exact HTTPS production callback URLs. Localhost callbacks belong to disposable local Auth environments and are not allowlisted in hosted production.
- **Hook:** the reviewed Postgres `before_user_created_access_invitation` hook must be installed before it is enabled in hosted Auth. It rejects identities that have no current approved access invitation.
- **Delivery:** Supabase's default mail service is not a production dependency. An owned custom SMTP provider, authenticated sending domain, disabled link tracking, reviewed templates, and a successful end-to-end delivery test are release gates.
- **Capacity:** after custom SMTP is configured, the starting project-wide Auth email limit is 30 messages per hour, matching Supabase's documented custom-SMTP default. Application-level throttling, generic errors, delivery reconciliation, and alerting remain required; this value is not a marketing-email allowance.
- **Evidence status:** these values are recorded in version control, but hosted configuration is not considered changed or verified until the post-migration configuration operation and read-back check succeed.

## 2026-08-24

### ADR-REL-001 — Hosted dormant-schema release 001–002

- **Founder authorization:** `APPROVE PRODUCTION DB PUSH: migrations 001 and 002 to sqdwouelegomxcodahak`.
- **Scope applied:** only `20260820000001_initial_tenancy.sql` and `20260820000002_access_control.sql`; no seed command, Auth user, invitation, password, guest, reservation, payment, role file, or later proposal was applied.
- **Review evidence:** an independent reviewer approved the two migrations as a dormant schema change after a fresh PostgreSQL 17.11 apply, static verifier, rollback behavioral suite, cleanup proof, and exact migration-002 hash match.
- **Release evidence:** final official dry run listed only migrations 001 and 002; hosted push completed successfully at `2026-08-24T10:08:38Z`; remote migration history matched both versions; a second dry run reported the database up to date with zero pending migrations.
- **Immutable hashes:** migration 001 `B466DDD4A95278577BD09FD189403CE79FC5DDF1D05CDADA0A678568EEAED96C`; migration 002 `645EC8DDE4F6E5C7AC554736DE33564E75CB4C3B36E18E8EF66B84BD8D19CBCB`.
- **Hosted lint:** completed successfully with one non-blocking unused-variable warning in `public.reconcile_existing_access_identity`; correct it through a reviewed forward migration before invitation activation.
- **Unchanged NO-GO boundary:** hosted Auth-hook activation, owner authorization/delivery, staff invitations, and real operational or personal data remain blocked. Supabase reported no available backups and PITR disabled; backup/restore evidence is mandatory before real data.

### ADR-ARCH-001 — Separate internal client-onboarding control plane

- **Founder instruction:** provide a practical way for the founder to add each hotel client and prepare that client's access.
- **Decision:** build a separate internal web application and deployment for Avenix platform operators. The hotel PMS remains a separate tenant product surface.
- **Trust boundary:** platform operators are not hotel members. The control plane manages onboarding/readiness metadata through narrow audited commands and has no standing guest, reservation, finance, or identity-record view.
- **Onboarding sequence:** create verified property shell, authorize and deliver the owner invitation, owner enrolls MFA and confirms exact unit inventory, readiness is reviewed, then property access is activated.
- **Scope clarification:** this is an internal operating capability, not the customer-facing multi-property/chain administration excluded from Release 1.
- **Production boundary:** this decision authorizes local design and implementation. It does not authorize production migration, Auth configuration, invitation delivery, real personal data, or deployment without the existing release approvals.

### ADR-DATA-002 — Explicit demonstration tenants

- **Founder instruction:** provide populated product environments that prospective clients can explore after onboarding is ready.
- **Decision:** support isolated tenants classified as `demonstration`; do not create or describe them as fake customers or case studies.
- **Data rule:** demonstration tenants may contain versioned synthetic operational scenarios, must be visibly labeled in every relevant surface, and must contain no real person's personal data.
- **Isolation rule:** demonstration tenants use the same tenant constraints and authorization tests as customer tenants. Reset is an audited, tenant-bounded operation and cannot target a customer tenant.
- **Claim rule:** demonstration tenants are excluded from customer counts, revenue, occupancy, performance, testimonial, and case-study claims. A case study requires a real consenting client and attributable evidence.
- **Supersession:** this narrows ADR-DATA-001's prohibition on demo operations only for explicitly classified demonstration tenants. ADR-DATA-001 remains fully active for customer tenants, including Riad Tifawt.

### ADR-ARCH-002 — Release 1 onboarding identity and environment boundary

- **Decision:** Release 1 supports many independent customer organizations with one bootstrap property each. An individual hotel identity remains limited to one organization and one property until a separate multi-membership decision and authorization redesign.
- **Platform identity:** platform operators are held in a private, mutually exclusive principal plane and never receive an ordinary hotel membership. Shared Supabase Auth may be used initially only with database-enforced mutual exclusion; a separate identity project remains the higher-isolation future option.
- **Roles:** onboarding requester, reviewer, and executor are distinct authorities. A real owner invitation, activation, initial-owner recovery, or destructive demo reset requires a second accountable reviewer; the requester cannot approve the same frozen payload.
- **Support:** no standing or just-in-time hotel-data access ships in this slice. D-009 must be explicitly closed before a separate support design begins.
- **Tenant classes:** `customer`, `synthetic_demo`, and `synthetic_test` are immutable classifications. Synthetic tenants are rejected in production; the sales demonstration runs in a separate non-production environment and cannot become a customer tenant.
- **Customer confirmation:** the active owner confirms a frozen assertion version at AAL2. Disputes create a new version; they never rewrite provenance.
- **Activation meaning:** an internal activation state requires inventory and independently referenced admission evidence. It does not claim legal, privacy, tax, backup, security, or general-production approval by itself.
- **Retention boundary:** D-014 remains open. No customer deletion, destructive offboarding, or erasure promise is implemented or inferred.
- **Change authority:** local proposal, test, and application work are authorized. A production migration, Auth change, client invitation, real-data admission, paid environment, or deployment still requires its existing explicit approval and evidence gate.

### ADR-CONTROL-001 — Founder identity, recovery, and language boundary

- **Founder instruction:** the Avenix control application uses English only. Hotel-facing products remain bilingual in English and French.
- **Ownership identity:** the exact founder address supplied in the active project conversation is the sole approved founder/project-owner identity. It must be supplied through protected runtime and Auth provisioning inputs and must not be embedded in browser code, migrations, documentation, logs, screenshots, or test fixtures.
- **Recovery:** the control application must provide non-enumerating password recovery for that exact identity. Recovery uses hosted Auth's single-use PKCE code, an exact allowlisted callback, CAPTCHA and Auth rate limits, exact identity verification, a new private passphrase, and checked provider-session revocation without claiming immediate access-token invalidation.
- **Credential boundary:** no password disclosed in conversation is valid provisioning input. The Auth user must be invited or created through the supported hosted Auth administration path and choose a new private credential.
- **Separation of authority:** sole company ownership does not collapse the requester, reviewer, and executor controls in ADR-ARCH-002. The founder may hold the requester role; independent critical approval and execution still require separate individual operator identities before a real client shell or invitation can complete.
- **Production boundary:** this decision authorizes local UI, recovery, configuration, and provisioning-runbook work. It does not itself authorize a hosted Auth mutation, production migration, SMTP change, invitation, deployment, or real personal-data processing.

### ADR-SEC-004 — Hosted Auth hardening phase 1

- **Project-lead approval:** on 2026-08-26, the project lead explicitly authorized disabling public signup, enabling the reviewed Before User Created hook, increasing the password minimum to 12, enabling leaked-password protection, and revoking browser/API execution of `public.rls_auto_enable()` on the exact linked project.
- **Verified pre-change state:** one confirmed non-anonymous password Auth account existed and had signed in; no verified TOTP factor, hotel membership, or control principal existed. Hosted signup was enabled, the Before User Created hook was disabled, the password minimum was 6, and leaked-password protection was disabled.
- **Applied Auth controls:** public signup is disabled; `app_private.before_user_created_access_invitation(jsonb)` is enabled as the hosted Before User Created hook; the password minimum is 12. Read-back confirmed all three settings, the Auth-user count remained one, hotel memberships remained zero, and the hook rejected an unauthorized synthetic identity with its generic fixed response.
- **Plan-limited control:** Supabase rejected leaked-password protection because the linked project plan does not support the feature. The combined first request failed before applying changes; the four supported settings were then applied separately. Leaked-password protection remains an explicit upgrade gate.
- **Applied database control:** migration `20260826000003_harden_rls_auto_enable_grants.sql`, SHA-256 `5E8D9A39DD557F37CC311B45D8FBCBA62C8829884E522BBE23A3A8C6DAD4110C`, was independently approved and applied. Effective execution is now false for `anon`, `authenticated`, and `service_role`, and true for `postgres`; the corresponding external security-advisor findings cleared.
- **Unchanged boundaries:** no user was created or invited, no membership or operator role was granted, and no hotel/customer data was added. Custom SMTP, CAPTCHA, exact production URLs, session limits, verified TOTP enrollment, operator bootstrap, backups/PITR, and restore evidence remain release blockers.

### ADR-CONTROL-002 — Founder-operated Release 1 control plane

- **Founder decision:** the existing founder Auth account must sign in to Avenix Control, recover its password, see the existing Riad Tifawt tenant, and authorize a separate hotel-owner account from that interface.
- **Supersession:** for the founder-operated Release 1, this replaces ADR-ARCH-002 and ADR-CONTROL-001 only where they required three simultaneously staffed requester, reviewer, and executor accounts before any control-plane use. Those roles remain the target for a staffed organization, but they cannot make the sole-founder product unusable.
- **Authority:** one database-bound `platform_owner` principal may perform the narrow client-access commands exposed by this release after AAL2 and a recent TOTP step-up. The principal is provisioned through a separately approved, redacted database operation; an email address or password is never an authorization rule in application code.
- **Isolation:** the platform owner is not a hotel member and cannot read hotel guest, reservation, finance, identity-document, or compliance records. Database constraints prevent a platform principal from receiving tenant membership. A hotel owner must use a separate Auth identity.
- **Owner onboarding:** Control may display verified organization/property onboarding metadata and prepare one tenant-bound initial-owner invitation. Invitation delivery uses a server-only trusted worker, generic external results, fixed quotas, idempotency, and append-only audit evidence.
- **Recovery:** Control password recovery is non-enumerating and accepts a candidate address, but the recovered session may continue only when its Auth UUID is an active platform-owner principal. Production recovery still requires CAPTCHA, rate limits, an exact callback allowlist, and tested session revocation.
- **Limits:** this decision does not authorize platform access to hotel operations, customer deletion, impersonation, payments, government automation, real guest data, or a production database push without an exact change approval and independent migration/security verification.

## 2026-08-27

### ADR-CONTROL-003 — Corrected founder Control hosted release

- **Project-lead authorization:** the project lead approved exact preflight 030, corrected migration 004, founder-registration operation 006, exact postflight 031, and addition of only the local Control recovery callback to hosted Auth.
- **Corrected migration:** PostgreSQL logs located SQLSTATE `42601` at the dot in the keyword-qualified alias `authorization.*`. The alias alone was changed to `authorization_result`; independent review approved migration SHA-256 `E5022E774209B687DFD131E70473D14C4394CC414BD9F0224F2EF68B83E327B3`.
- **Release evidence:** preflight confirmed only migrations 001–003, one confirmed Auth identity with verified TOTP, no hotel access, and the Riad Tifawt shell. Migration 004 committed atomically. Independent read-only verification confirmed ledger version `20260826000004`, name `founder_control_plane`, one full-text statement, and the exact corrected digest.
- **Founder principal:** exact operation 006 SHA-256 `9122B417DE4964880C22DE9CD5BEFF767E342A2C97BB0FFAA0002656A17F9CD5` registered one active platform owner. Exact postflight 031 SHA-256 `93A7D777B9ACE5A886DC25258F380171C7B6BAC5549355B4B13D7B6DD697424B` confirmed four migrations, one active platform owner, zero hotel memberships, zero property assignments, and zero owner-access commands.
- **Auth callback:** hosted Auth read-back confirmed the existing site URL was preserved and the exact local callback `http://localhost:3100/auth/callback?flow=recovery` was added as the only redirect-allowlist entry.
- **Recovery-delivery boundary:** the hosted recovery template uses `ConfirmationURL` and is compatible with the PKCE callback, but custom SMTP is not configured and the founder address is not a Supabase organization Team member. No successful recovery email is claimed until one of those delivery prerequisites is configured and the full reset plus TOTP flow is tested.
- **Credential cleanup:** the temporary database password was removed from the gitignored local Control environment after the verified Management API release. No management credential was printed or persisted by the release scripts.

### ADR-CONTROL-004 — Founder-operated generic property onboarding

- **Founder instruction:** the Properties registry must let the founder add each new independent hotel or riad and then provide that client's owner with access.
- **Workflow decision:** property-shell creation and owner invitation are two explicit actions. The first records reviewed customer-supplied facts and atomically creates the organization, property, declared categories, owner/receptionist roles, exact permissions, and a dormant initial-owner capability. It does not create an Auth identity or send an email.
- **Invitation decision:** after opening the created property, the founder separately reviews the confirmed hotel-owner address and authorizes delivery. The authorization is tenant- and property-bound, short-lived, idempotent, recent-TOTP protected, rate-limited, and audited.
- **Evidence boundary:** Control stores a bounded internal evidence reference and date, not meeting notes, documents, contact details, guest data, rates, payments, or identity records. Platform-recorded facts remain pending until the customer confirms them.
- **Delivery boundary:** owner delivery fails closed behind an explicit server-only release switch. Custom SMTP, an owned authenticated sending domain, reviewed templates, exact callbacks, and an end-to-end delivery test remain required before inviting an address outside the Supabase organization Team.
- **Release authority:** this decision authorizes local implementation and verification. Migration 005, hosted execution, a real client record, and a real invitation each retain their separate explicit approval gates.

## 2026-08-28

### ADR-CONTROL-005 — Automatic onboarding provenance

- **Founder decision:** remove the manual evidence-reference field from property onboarding because requiring the sole operator to invent identifiers adds work without improving the client record.
- **Operator experience:** Control asks for one confirmation that the property owner or an authorized representative supplied the facts. The received date defaults to the current Ouarzazate business date and remains editable for a prior meeting.
- **Audit behavior:** the server derives a bounded internal source reference from the idempotent command request. Existing append-only records retain the authenticated platform owner, command timestamp, request ID, property boundary, action, and outcome. No free-form note or contact detail is added.
- **Implementation boundary:** this decision changes the local application, design contract, and the validation contract of unapplied migration 005 so direct RPC callers cannot invent a different source reference. It does not authorize a hosted release, create a real property, or send an invitation.

### ADR-CONTROL-006 — Login-session MFA for property creation

- **Founder decision:** adding a property must not ask for another authenticator code. Authentication is required when entering Control and again only after sign-out or session expiry.
- **Scoped security decision:** the 10-minute TOTP freshness requirement is removed only from the property-shell creation command. Control still requires a password-authenticated Supabase session upgraded to AAL2 with TOTP before `requireOperator` returns, and the database independently requires both AAL2 and an active database-bound `platform_owner` principal.
- **Retained controls:** trusted-origin validation, bounded server validation, an idempotent request identifier, the Ouarzazate release gate, daily creation limits, atomic tenant creation, cross-tenant constraints, and append-only command audit remain unchanged.
- **Unaffected privileged actions:** hotel-owner invitation and other higher-risk commands retain their existing recent-TOTP requirements. This decision does not authorize invitation delivery, real client creation, or a hosted migration.
- **Release identity:** this local change modifies migration 005 and invalidates its previous SHA-256 and prior independent release verdict. A new hash, full disposable-database verification, and independent security/data review are required before any production approval can be requested.

### ADR-CONTROL-007 — Hosted property-onboarding command release

- **Project-lead authorization:** the project lead explicitly approved the corrected hash-locked sequence for Supabase project `sqdwouelegomxcodahak`, including the privileged read-only verification executor, migration 005 atomic executor, operation 007 exact executor, fixed release token, stop-on-failure behavior, and continued invitation-delivery disablement.
- **Stopped first attempt:** the original preflight used the Management API read-only endpoint, whose restricted session did not satisfy the verification's exact `postgres` requirement. It stopped before state checks and before any mutation. Migration 005 and operation 007 were not executed in that attempt.
- **Corrected verification route:** independently reviewed executor SHA-256 `24E0EAC70B7BB2DDAAFED1383979D6A0290196FC49C3AC49213225CE7645D66C` allowlists only exact verifications 042, 043, and 044 and sends their hash-locked `BEGIN READ ONLY` transactions through the privileged query endpoint.
- **Hosted result:** preflight 042 passed; migration 005 SHA-256 `E670F7C79860D064C895776DCDAD89C174F0CDA9A0A15203D45A122CA129FCEF` committed atomically with its exact full-text ledger; post-migration verification 043 passed; operation 007 SHA-256 `59C1CA7F602CCC6C8DA4E7BE9715397086FB3FF0162557306B88A92CC1FF3302` completed; final postflight 044 passed.
- **Verified boundary:** property creation is enabled only for the fixed Ouarzazate release scope with a daily limit of 25 and the reviewed release token. The release created no property, client Auth identity, invitation, owner-access receipt, or invitation delivery. Creating a real client and sending owner access remain separate explicit actions.

### ADR-PROD-005 — Unit-based subscription basis and property capacity changes

- **Founder decision:** monthly client subscriptions will be based on total accommodation units, defined for the current product as rooms plus suites.
- **Model decision:** the unit total is a persistent licensed-quantity basis, not metered usage. The operational property count is not itself a price, charge, invoice, payment, or proof of an active contract.
- **Correction boundary:** the Avenix platform owner may correct identity and declared category facts only while a property is onboarding and has no hotel membership or exact unit rows. The existing MFA screen refreshes TOTP when the session is older than 10 minutes; the property form contains no inline code field. The database independently requires the same recent TOTP step-up when the command runs.
- **Operations boundary:** after activation, only the authenticated hotel owner may add exact units from the PMS. Additions atomically insert units and increment category/property totals under the existing inventory constraints. Control does not receive hotel-operations access.
- **Readiness dependency:** capacity expansion stops before all writes unless the canonical core PMS operational-status module exists; every accepted unit begins in `inspection_required`.
- **Replay boundary:** receipt replay reauthorizes the current exact owner and AAL2 session before returning the prior result.
- **History:** both commands use input-bound idempotency, private append-only receipts, and separate audit events. Additions never delete or rewrite prior units.
- **Unresolved commercial policy:** unit price, plan minimum, currency/tax treatment, contract acceptance, billing anchor, proration, credits, annual plans, failed-payment handling, invoice rules, and payment provider remain separate project-lead decisions. No charging is authorized or implemented.
- **Reduction boundary:** lowering capacity requires a separate retirement workflow with reservation, mapping, finance-history, and contract-effective-date checks. It is not implemented as a negative quantity edit.
- **Release boundary:** migration 006 and both UI flows are local work. No production migration or hosted change is authorized by this ADR.

## 2026-08-29

### ADR-CONTROL-008 — Hosted property-changes release

- **Project-lead authorization:** the project lead explicitly approved exact preflight 052, atomic migration 006 with its full exact migration text and ledger identity, exact postflight 053, the two exact executors, stop-on-failure behavior, and memory-only management credentials for Supabase project `sqdwouelegomxcodahak`.
- **Independent review:** the first release-tooling candidate was blocked because the atomic transaction did not repeat the full locked migration-005 baseline and the postflight did not prove the complete receipt-table protection contract. The corrected package added exact version/name history, in-transaction migration-004/005 digest checks, exact trigger tuples, zero receipt policies, function ownership, and complete API-role privilege denial. Renewed independent review reported no remaining blocking, high, or medium finding.
- **Hosted result:** exact preflight 052 SHA-256 `3DADECF46E35606ACE3EACAF7C0B74B934E7E7A8E8215B662A70FC4BC2BB0305` passed; migration 006 SHA-256 `55EDC16927E021CD9B63CA394F18C500D2385644F49E5025E41274D53847603C` committed atomically as ledger version `20260828000006`, name `property_profile_and_capacity_changes`, with its full exact text; exact postflight 053 SHA-256 `831144BC82B4B430A77E14EE05D1DE6D11F3212286095795098021519C77DCE5` passed.
- **Verified boundary:** hosted functions now support pre-operations Control property corrections and authenticated hotel-owner add-only capacity expansion under the reviewed database checks. The release created no property, client, Auth identity, invitation, price, invoice, payment, or operational record.
- **Acceptance boundary:** no property correction was submitted during release execution. The founder must refresh Control and complete an authorized correction before the rendered end-to-end save is recorded as accepted. No application deployment or unrelated hosted configuration changed in this release.
