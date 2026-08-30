# Internal Client-Onboarding Control Plane: Threat Model and Security Contract

Status: **proposal only; fail closed; not implemented, independently approved, or authorized for production use**  
Scope owner: security and privacy specialist  
Required approvers: project lead, independent security/data reviewer, platform owner, and privacy authority where personal data is involved

## 1. Purpose and evidence status

This contract governs the proposed Avenix-only client-onboarding control plane. Its purpose is to create a tenant shell, track onboarding readiness, initiate the native initial-owner invitation, and manage explicitly synthetic demonstration tenants without giving platform operators an ordinary hotel role or standing access to hotel data.

Material statements use these evidence labels:

- **Verified project fact:** the workspace governance requires separate public and administrative control planes, MFA for platform operators, no standing support access, database-enforced tenant consistency, append-only audit, and independent review of critical access/data changes.
- **Approved design input:** the control plane is intended as a separate `apps/control` deployment and origin using the same Supabase project as the PMS. Platform operators are distinct from tenant members. The control UI is limited to onboarding/readiness metadata and excludes guest, reservation, and finance records. Mutations use narrow audited RPCs with AAL2; owner invitation and other higher-risk commands require recent TOTP, while property-shell creation uses the active login-time AAL2 session under ADR-CONTROL-006. Demonstration tenants are synthetic, labeled, isolated, resettable, and excluded from customer or commercial claims.
- **Verified implementation constraint:** hosted migrations 001 through 004 are present. The hosted initial-owner operator command remains fixed to the existing Riad Tifawt shell; generic multi-client property onboarding exists only in unapplied local migration 005 and remains NO-GO for hosted execution and real-data onboarding.
- **Proposal:** every control below that is not already evidenced in code and a deployed test target.
- **Unresolved:** platform identity provisioning/recovery, the least-privilege database execution role, generic tenant-onboarding migrations/RPCs, operator approval workflow, retention, demo reset implementation, and hosted verification.

Passing this document review does not mean the control plane is secure or production-ready. Each control needs implementation evidence and independent verification.

## 2. Explicit scope and exclusions

### Allowed control-plane data

The control plane may process only the minimum data needed to establish and track onboarding:

- internal onboarding/request ID and customer contract or approval reference;
- organization/property identifiers, property display name, city, lifecycle state, and explicit tenant kind;
- assigned platform operator IDs and approval state;
- declared aggregate room/suite totals and whether the owner has completed exact inventory entry;
- readiness gates as booleans or fixed states, such as owner claimed, inventory reconciled, training pending, restore evidence pending, or pilot blocked;
- initial-owner invitation status and expiry without exposing the invitation token, password, raw email in listings, or identity history;
- immutable command/audit references, fixed reason codes, and non-PII correlation IDs;
- synthetic demo generation/reset state.

The owner enters and confirms exact unit labels in the tenant product. A platform operator may see declared aggregate inventory and completion status, not guest-facing unit notes or operational history.

### Prohibited data and powers

The control plane must not read, copy, search, export, mutate, or proxy:

- guests, occupants, identity documents, nationality, birth data, passport/CIN fields, or guest contact details;
- reservations, stays, room assignments, folios, balances, invoices, payment references, tax details, compliance exports, or property-performance analytics;
- hotel staff credentials, passwords, TOTP secrets, recovery codes, sessions, native invitation tokens, provider secrets, or database service-role keys;
- arbitrary tenant tables, SQL, filters, RPC names, object-storage paths, or Auth administration operations;
- government credentials or submission workflows;
- tenant impersonation, “view as hotel,” silent session minting, or standing support membership.

No count or readiness flag may be derived from guest, reservation, finance, or compliance records. Readiness is based on explicit onboarding evidence, not inspection of hotel business data.

## 3. Assets and security objectives

| Asset | Security objective |
|---|---|
| Platform operator identities and sessions | Individual, invitation-only identities; strong MFA; no sharing; rapid revocation; no tenant membership |
| Onboarding approvals | Authentic, purpose-bound, versioned, independently reviewable, and resistant to replay or unilateral fabrication |
| Tenant shell and tenant-kind state | Correct tenant, property, lifecycle, and `client`/`demo` classification; no cross-kind conversion or collision |
| Initial-owner authorization | Bound to the verified intended recipient, tenant, owner role, short expiry, and native invitation flow |
| Readiness status | Evidence-backed and monotonic where appropriate; never a fabricated launch/compliance claim |
| Demo reset authority | Incapable of targeting a client tenant; bounded to one demo generation; preserves security evidence |
| Control-plane audit | Append-only, complete, PII-minimized, time-synchronized, independently queryable, and retention-controlled |
| Database/project credentials | Never in the browser; least privilege; separately rotated; no general service-role dependency |
| Same-project tenant data | Inaccessible to platform operator/control identities through grants, RLS, RPCs, caches, logs, or error paths |

Primary objectives are confidentiality of hotel data, integrity of tenant creation and owner authorization, availability without unsafe bypass, non-repudiation of privileged actions, and containment of demo/reset operations.

## 4. Trust boundaries

```text
Managed Avenix operator device
  | individual workforce identity + MFA
  v
Dedicated control origin (apps/control)
  | strict origin/session/CSRF boundary
  v
Control BFF or authenticated control RPC adapter
  | explicit command schema + AAL2 operator authorization + command-specific step-up
  v
Narrow control-plane RPC execution boundary
  | transaction + state machine + idempotency + append-only audit
  +---------------------> onboarding/readiness schema
  |                                   |
  |                                   +-- no guest/reservation/finance joins
  |
  +---------------------> native Auth invitation/delivery worker
  |                                   |
  |                                   +-- owned SMTP + exact callback allowlist
  |
  +---------------------> tenant shell in shared Supabase project

Tenant PMS origin ------> tenant membership authorization ------> hotel data
                             (must not trust platform role)

Redacted monitoring <---- fixed event codes/correlation IDs only
```

The separate origin is an important browser and deployment boundary, but it is **not** a database blast-radius boundary because both applications use the same Supabase project. A compromised project owner, service-role credential, migration path, or overly privileged database function can cross both planes. This shared-failure-domain risk remains open until least-privilege execution, independent tests, recovery, and project-owner controls are evidenced or the control plane is moved to a separate project.

### Required boundary rules

1. Tenant cookies are not accepted by the control origin, and control cookies are not sent to tenant origins. Cookie names, domains, callback URLs, CSP, and CSRF origins are separate.
2. A platform operator Auth UUID cannot have an organization membership or property assignment. A hotel member cannot have a platform-operator record. The database must reject both directions transactionally, including historical/suspended states.
3. Tenant RLS and RPC authorization never treat a platform role, email domain, JWT metadata string, or control-plane cookie as hotel membership.
4. The control browser receives no service-role or broad database credential. If a server machine principal is necessary, it may execute only reviewed control RPCs and cannot select or mutate tenant business tables.
5. The control plane uses a private schema and explicit function grants. It receives no direct table DML, no generic query endpoint, and no arbitrary Auth admin proxy.
6. Observability, analytics, crash reporting, and support tooling must use a control-plane-specific allowlist and must not ingest request bodies, recipient addresses, session values, or tenant business data.

## 5. Platform operator identity and authentication contract

### Provisioning

- No public registration or tenant-owner invitation may create a platform operator.
- Operators use named Avenix workforce identities distinct from hotel identities and provider-dashboard break-glass identities.
- Provisioning requires a recorded employment/contract authority, role, scope, approver, start date, and automatic review/expiry date.
- Production client creation, initial-owner authorization/reset, demo reset, and any future support grant require a second authorized approver. One person cannot request and approve the same action.
- Termination or role change revokes control sessions, pending approvals, machine credentials under the person's custody, and future scheduled actions promptly.

### Session assurance

- MFA is mandatory. The first implementation may use TOTP only if the hosted provider proves the method and timestamp in the signed session; phishing-resistant hardware-backed MFA is the target for platform administration.
- Every mutating onboarding command requires AAL2. Under ADR-CONTROL-006, property-shell creation accepts the active Control login session without a 10-minute TOTP freshness check. Owner invitation and every command whose approved contract calls for step-up still require a `totp` authentication-method reference no older than 10 minutes.
- Enrollment, factor replacement, account recovery, approval-role changes, and session revocation require a separately reviewed high-assurance recovery procedure. Help-desk email alone cannot reset a platform operator.
- Sessions use Secure, HttpOnly, SameSite cookies, exact control-origin callbacks, inactivity expiry, absolute expiry, session listing/revocation, and reauthentication after risk events. Tokens are not persisted in local storage or logged.
- Mutations accept only the exact trusted control origin and a CSRF defense independent of SameSite behavior. Login/step-up return paths are allowlisted and cannot accept arbitrary destinations.
- Shared operator accounts, shared TOTP seeds, password sharing, API keys as human identity, and production access from unmanaged devices are prohibited.

### Authorization roles

Initial roles should remain narrow:

- **onboarding requester:** creates a draft and uploads/references approved non-sensitive evidence; cannot create a tenant or send an invitation;
- **onboarding approver:** approves or rejects an exact frozen draft; cannot approve their own request;
- **onboarding executor:** executes an approved, unexpired command; cannot alter the approved payload;
- **security auditor:** reads PII-minimized control audit and configuration evidence; cannot mutate onboarding;
- **demo custodian:** requests a demo reset; cannot reset a client tenant or approve their own reset.

Combining roles for staffing convenience is a project-lead risk decision and cannot remove dual control for production tenant creation, owner authorization/reset, or demo destruction.

## 6. Audited onboarding command/RPC contract

No UI component or operator may insert/update tenant, property, capability, membership, assignment, invitation, or demo records directly. The database exposes a small, versioned semantic command set. Names remain proposals until migration review; required command meanings are:

1. create/update a draft onboarding request;
2. freeze and approve/reject the exact request version;
3. create one client tenant/property shell from an approved request;
4. explicitly authorize one short-lived native initial-owner invitation;
5. reset an unactivated initial-owner authorization through audited recovery;
6. record owner claim and owner-completed inventory reconciliation evidence;
7. transition readiness state without skipping required gates;
8. create and reset an explicitly synthetic demo tenant;
9. revoke or archive an onboarding request without deleting audit history.

Every mutating command must:

- derive the operator UUID and assurance from the verified session, never a request field;
- require a fresh UUID request ID, command version, expected aggregate version, fixed purpose/reason code, and approval reference;
- validate the operator role/scope, command-specific assurance contract, separation of duties, approval expiry, tenant kind, and allowed state transition inside the database transaction; property-shell creation requires AAL2, while owner invitation retains recent TOTP;
- bind idempotency to operator, command, tenant/request scope, and a canonical digest of every security-relevant input;
- replay the original restricted response only for an exact retry; reject reuse of the request ID with a different input;
- lock the authoritative onboarding/tenant state and handle concurrent requests deterministically;
- write domain state and a PII-minimized append-only audit event atomically;
- return a purpose-built response with no address, token, identity-history result, internal grant, or unrestricted row representation;
- emit only fixed denial codes and non-PII correlation values to logs;
- fail closed on missing audit, ambiguous state, stale approval, a stale step-up where the command requires one, quota exhaustion, or downstream uncertainty.

### State machine

A client onboarding follows an explicit state machine such as:

```text
draft -> frozen -> approved -> shell_created -> owner_authorized
      -> owner_claimed -> inventory_pending -> inventory_reconciled
      -> pilot_gate_review -> pilot_ready

Any non-terminal state -> blocked
draft/frozen/approved -> cancelled
```

`pilot_ready` is an internal operational state, not a legal, security, compliance, or production-ready claim. It may be reached only from recorded gate evidence and project-lead approval. A control-plane operator cannot mark a property compliant, production-ready, or legally authorized by changing one field.

## 7. Tenant-isolation contract

- The control plane's global view is an intentional platform view limited to onboarding/readiness metadata. Operators are assigned to an explicit portfolio; default scope is none.
- Every control record carries its onboarding request and tenant/property identifiers. Cross-entity relationships use database-enforced consistency constraints.
- A requested organization/property ID is never authorization. The command resolves the approved request and target from trusted state, then verifies equality.
- Control RPC owners do not inherit broad table privileges. `SECURITY DEFINER` functions, if used, pin an empty `search_path`, fully qualify objects, validate caller role/assurance, and revoke execution from `public`, `anon`, tenant users, and unrelated machine roles.
- Platform operators cannot use tenant list/read/write RPCs. Tenant users cannot discover the control app, operator directory, onboarding queue, approval records, demo controls, or control audit.
- Caches, realtime channels, exports, queues, object keys, error pages, and telemetry preserve the same separation. No control response contains guest/reservation/finance fields even if an upstream query accidentally supplies them.
- Tests use at least two client tenants, one demo tenant, one platform operator, and two tenant identities. Negative coverage applies to tables, views, RPCs, Auth hooks, storage, realtime, logs, and cached responses.

## 8. Native owner invitation and abuse controls

- The platform operator must verify the intended owner's address against the approved onboarding evidence through an out-of-band customer process. The control plane cannot infer ownership from an email domain.
- The invitation is native, single-recipient, short-lived, single-use, recipient-bound, and restricted to the fixed owner role for the approved tenant/property.
- No password is created, displayed, accepted, seeded, or sent by an operator. The owner chooses a new private password and enrolls MFA through the native flow.
- Owner authorization is an explicit renewable command, not a migration-time capability. Recovery/reset is audited, refuses an activated owner, terminalizes the prior invitation, and clears temporary recipient/capability fingerprints before renewal.
- The operator-facing create result is generic. It must not reveal whether the address has an Auth identity, invitation history, tenant history, delivery result, confirmation state, or eligibility.
- Recipient-bound idempotency must not retain plaintext or a durable unkeyed address digest after terminal state. Any retained verifier is pseudonymous personal data, resistant to bulk disclosure but not immune to targeted dictionary testing, and remains governed by the unresolved retention decision.
- Database-enforced quotas bound requests per operator/tenant/window, pending invitations per tenant, and delivery attempts per invitation. Independent edge/account/IP controls protect login, step-up, command, and email delivery paths.
- Delivery uses an owned custom SMTP configuration, exact HTTPS control/tenant callback allowlists, reviewed templates, disabled tracking, no application bearer in URLs, bounded retries, reconciliation after ambiguous provider outcomes, and PII-safe alerts.
- Confirmed and unconfirmed existing Auth identities follow explicit recovery branches. Provider-success/worker-crash must not send duplicate invitations or create duplicate memberships.
- Cross-tenant membership history, ambiguous identity matches, quota exhaustion, and terminal states fail with the same external acknowledgement and fixed internal evidence.

The currently deployed fixed Riad Tifawt initial-owner command cannot serve as a generic multi-client onboarding RPC. A new forward migration and full independent access/tenant review are prerequisites; existing applied migrations must not be edited.

## 9. Demonstration tenant safety and reset contract

Demo capability is high risk because reset is destructive and the proposed demo shares a database project with client tenants.

### Creation and use

- `tenant_kind` is database-enforced as `demo` or `client` at creation and immutable afterward. A demo is never promoted or converted into a client; a real client receives a fresh tenant through the approved onboarding path.
- Every demo screen has a persistent, accessible “SYNTHETIC DEMONSTRATION” marker. Demo IDs, emails, names, and fixtures are unmistakably synthetic; email identities use reserved `.invalid` addresses.
- Demo records cannot reference client organizations, properties, identities, invitations, audit events, object keys, or configuration. Composite constraints and command checks enforce this.
- Outbound email, SMS, WhatsApp, webhooks, government paths, payment paths, analytics export, and customer notifications are disabled for demo tenants. Email testing uses an approved sink, never a real recipient.
- Demo activity is excluded from occupancy, revenue, customer, pipeline, reliability, adoption, market-validation, and presentation claims.
- Demo operators have no additional client-tenant powers. Demonstration mode is a data classification, not an administrative bypass.

### Reset

A reset command requires recent TOTP, a second approver, a fixed reason, a fresh request ID, the exact demo tenant UUID, the current demo generation UUID/version, and a preview receipt generated from the authoritative database.

Before mutation, the database must prove:

- target `tenant_kind = demo` and has never been a client;
- every target row belongs to that same demo tenant through enforced keys;
- no client identity, real delivery address, native client invitation, financial artifact, compliance artifact, or external object is referenced;
- the generation/version and preview receipt still match;
- no conflicting reset or seed operation is active.

Reset then revokes demo sessions/invitations, cancels workers/outbox items, removes only approved synthetic mutable records, installs a versioned deterministic synthetic baseline, advances the generation UUID, and writes immutable before/after counts plus the command/approval references. It preserves security audit and prior reset receipts according to the approved retention contract.

The reset implementation must never accept a table name, filter, SQL fragment, wildcard, tenant slug, or client-supplied cascade list. A production/client tenant must be rejected even when the caller has the strongest platform role and fresh MFA. Failure leaves the prior generation authoritative; partial seed/reset is not exposed as success.

Until this contract has a reviewed implementation, two-tenant destructive tests, restore evidence, and an explicit scheduler/egress configuration, demos belong in a separate non-production project. Same-project demo reset is a release blocker, not an assumed safe feature.

## 10. Support access contract

D-009 leaves platform support and guest-PII permissions unresolved. Therefore the initial control plane has **no support-data route, grant, impersonation function, break-glass button, or hotel membership capability**.

Any future just-in-time support design is a separate gated slice and must include:

- a customer-visible ticket, exact purpose, requested fields/actions, and tenant approval where practicable;
- a distinct support identity and support-specific permission, not an onboarding-operator or hotel role;
- recent strong MFA, second-party approval, a short non-renewing expiry, read-only default, and explicit prohibition on bulk export;
- field-level minimization/masking and no raw identity images, credentials, payment secrets, or unrestricted guest search;
- visible session banner/watermark, request and record-access audit, tenant notification, immediate revocation, and post-access review;
- no token minting or tenant impersonation; all reads remain attributable to the support actor;
- a separately approved emergency procedure with incident declaration and retrospective review—never a silent bypass.

Support remains disabled until the project lead, relevant hotel, privacy authority, independent reviewer, and D-009 decision approve the exact design.

## 11. Threat register

All inherent ratings are provisional risk assessments. Residual risk remains unresolved until controls are implemented and evidenced.

| ID | Threat / abuse case | Inherent risk | Required prevention and evidence |
|---|---|---:|---|
| CP-01 | Phished/stolen operator session creates a tenant or owner invitation | Critical | individual identity, managed device, MFA, AAL2 for property creation, recent TOTP for owner invitation, origin/CSRF defense, short session, revocation drill, and command-specific approval |
| CP-02 | Malicious operator fabricates a customer or sends an invitation to an attacker | Critical | frozen approved onboarding evidence, payload-bound dual control, verified recipient process, append-only audit, alert and review |
| CP-03 | Operator becomes a hotel member or tenant user becomes an operator | Critical | mutually exclusive database constraints/triggers across complete history; negative and concurrency tests |
| CP-04 | Broad service credential or definer RPC compromises the shared project | Critical | no service role in browser/runtime; narrow executor; empty search path; explicit grants; credential inventory/rotation; adversarial RPC review |
| CP-05 | Control query or error leaks guest/reservation/finance data | Critical | no grants/joins; allowlisted response schemas; field-level tests; cache/log/trace inspection; two-tenant DAST |
| CP-06 | Client-supplied tenant ID causes confused-deputy onboarding mutation | Critical | approved-request-derived target, database consistency constraints, expected version, transactional authorization |
| CP-07 | Demo reset targets or cascades into client data | Critical | immutable tenant kind, generation/preview binding, dual control, no dynamic SQL, destructive cross-tenant tests, restore drill |
| CP-08 | Synthetic demo sends real email or contaminates client metrics | High | `.invalid` identities, egress sink/deny, database references, permanent demo banner, analytics/claim exclusion tests |
| CP-09 | Invitation endpoint enumerates identity history or spams recipients | High | generic result, recipient-bound idempotency, DB quotas, edge limits, delivery reconciliation, PII-safe denial telemetry |
| CP-10 | Concurrent/replayed commands create duplicate tenants, owners, or audit gaps | High | canonical idempotency, advisory/row locks, unique constraints, atomic state/audit, multi-session tests |
| CP-11 | XSS/CSRF/open redirect performs privileged command | Critical | separate origin/cookies, nonce CSP, strict schemas, trusted-origin/CSRF check, exact redirect allowlist, browser tests |
| CP-12 | Logs/analytics become a shadow customer/contact database | High | fixed codes, no bodies/emails/tokens, schema allowlist, redaction tests, access/retention controls |
| CP-13 | Audit is modified, deleted, or omits denied/failed action | High | append-only separate grants, atomic success audit, bounded denial telemetry, time/correlation integrity, export/review |
| CP-14 | Hidden standing support or impersonation bypass exposes hotel PII | Critical | no initial support surface; future JIT contract and D-009 gate; catalog tests for absence of grants/functions |
| CP-15 | Dependency/CI/deployment compromise changes privileged control app | Critical | protected branch, independent review, pinned lockfile, SBOM/scans, signed immutable build, separate deploy credentials, rollback |
| CP-16 | Supabase dashboard/project-owner compromise bypasses application controls | Critical | minimal named project owners, phishing-resistant MFA, JIT provider access, audit/log export, secret rotation and incident drill |
| CP-17 | Backup/restore or rollback mixes demo/client generations or loses audit | Critical | signed RPO/RTO/retention, PITR/off-account recovery, full and tenant-level restore tests, generation reconciliation |
| CP-18 | Readiness status is used as an unsupported legal/security/commercial claim | High | fixed evidence gates, restricted transitions, claim labels, project-lead approval, no automatic “compliant/production-ready” state |
| CP-19 | Account recovery bypasses MFA or separation of duties | Critical | documented high-assurance recovery, no email-only reset, independent approver, session/factor revocation, recovery exercise |
| CP-20 | Availability incident leads operators to bypass controls in the provider dashboard | High | fail-closed runbook, queued idempotent operations, no manual row editing, reviewed break-glass/forward-recovery procedure |

## 12. Required verification matrix

Before any production client is onboarded through this plane, independent tests must prove at minimum:

1. anonymous users, tenant owners/receptionists, stale/suspended operators, and unrelated machine roles cannot load the control app or execute any control RPC;
2. a platform operator receives no tenant PMS rows and cannot call tenant read/write/team/finance/compliance RPCs;
3. an operator cannot be assigned any hotel membership/assignment, and a hotel identity cannot be promoted to operator, including concurrent requests;
4. AAL1 rejects every mutation; missing or malformed TOTP evidence, future timestamps, and TOTP older than 10 minutes reject every freshness-protected mutation. Property-shell creation must accept an active AAL2 platform owner and must not depend on TOTP event age;
5. a requester cannot self-approve, an executor cannot alter approved inputs, and an expired/revoked approval cannot execute;
6. the same idempotency key with the same canonical input replays safely; a changed input conflicts; concurrent exact commands have one effect and one coherent audit history;
7. cross-tenant identifiers, stale versions, invalid state transitions, arbitrary fields, oversized inputs, and direct table access fail closed;
8. owner create/history/quota outcomes are externally indistinguishable and logs contain no address, verifier, token, or credential;
9. confirmed/unconfirmed existing-identity and provider-success/worker-crash recovery do not duplicate invitation or membership;
10. a demo cannot reference a client, send externally, appear as a client, or contribute to commercial/usage metrics;
11. demo reset rejects every client target regardless of operator power, changes only the expected demo generation, preserves audit, and survives forced failure at each step;
12. CSP, CSRF, origin, cookie, clickjacking, cache, open-redirect, and browser-history tests pass on the dedicated origin;
13. source maps, client bundles, logs, traces, crash reports, alerts, and CI contain no service credential, session, address, or tenant business payload;
14. catalog tests prove the absence of support/impersonation grants and broad control-plane DML;
15. backup/PITR and tenant/demo restore drills reconcile lifecycle, generations, invitations, approvals, and audit.

## 13. Release gates and stop conditions

Release remains NO-GO until all applicable evidence is recorded:

- signed control-plane product scope, operator role/resource/action matrix, and dual-control ownership;
- explicit risk decision on sharing the production Supabase project, backed by the least-privilege database design;
- new forward migrations/RPCs for generic tenant shells, platform identities, approvals, audit, invitation handoff, and demo reset—never edits to applied migrations;
- independent migration, grants, `SECURITY DEFINER`, tenant-isolation, concurrency, idempotency, invitation, and destructive-reset review;
- hosted invitation-only operator Auth, exact control callbacks, MFA/step-up, recovery, session, SMTP, rate-limit, and read-back evidence;
- protected separate deployment/origin, secret custody, dependency/SAST/DAST/SBOM results, immutable build, monitoring, rollback, and incident response;
- D-009 decision before any support feature; support remains absent otherwise;
- D-014 retention/offboarding decision for onboarding contacts, command receipts/verifiers, audit, demo data, backups, and deletion evidence;
- approved privacy data map, controller/processor roles, contracts/subprocessors/foreign-transfer position before real personal data;
- backup/PITR configuration and measured restore evidence. The current hosted no-backup/PITR-disabled state blocks real onboarding data;
- successful independent browser and database verification matrix with no unaccepted critical/high finding;
- project-lead sign-off on residual risk and the exact production change.

Stop immediately on unexpected grant/schema drift, cross-plane identity overlap, guest/business data in a control response or log, AAL1 mutation acceptance, stale-step-up acceptance for a freshness-protected command, self-approval, invitation enumeration, demo/client reference, reset ambiguity, missing audit, backup failure, or provider-dashboard workaround. Preserve evidence, revoke affected access, and recover through a reviewed forward change or rehearsed restore procedure.

## 14. Open blockers

1. **Shared failure domain:** a separate origin on the same Supabase project does not contain database/project-owner compromise. The least-privilege execution model and residual-risk decision are absent.
2. **No generic onboarding primitive:** the deployed initial-owner function is scoped to Riad Tifawt. Multi-client tenant creation and owner authorization require a new reviewed forward migration.
3. **Operator identity lifecycle unresolved:** provisioning, hardware-backed MFA target, recovery, managed-device policy, termination, and provider-dashboard ownership are not defined or tested.
4. **No control-plane data model/RPC evidence:** platform roles, portfolio scope, approvals, state machine, audit, and demo reset exist only as this proposal.
5. **Support authority open:** D-009 is unresolved, so JIT support is future gated work and no support-data access may ship.
6. **Retention/offboarding open:** D-014 is unresolved, including onboarding contact data, pseudonymous invitation verifiers, audit, demo reset evidence, and backups.
7. **Recovery not ready:** hosted backup/PITR and restore evidence are absent; this blocks real client/onboarding personal data.
8. **Demo isolation unresolved:** same-project destructive reset, outbound egress prevention, synthetic fixture provenance, and metrics exclusion have no implementation evidence.
9. **Independent verification absent:** this document's author cannot approve the resulting security, privacy, tenant-isolation, migration, destructive reset, or release evidence.

Until these blockers close, `apps/control` may exist only as a non-runnable or synthetic-data prototype. It must not create a production client, invite a real owner, reset a shared-project tenant, access hotel data, or be described as production-ready.
