# Multi-Tenant Onboarding Data Contract

Status: design proposal only; not an approved migration or production operation  
Owner: data and tenancy specialist  
Date: 2026-08-24  
Applies to: onboarding multiple independent customer organizations while Release 1 remains single-property per customer identity

## Decision and evidence labels

- **Verified repository fact** means the statement is present in the applied migrations or signed project decisions.
- **Founder decision** means the project lead has explicitly selected the boundary.
- **Proposal** means this document recommends a future design; it is not implemented or approved.
- **Unresolved** means project-lead or human-authority input is still required.

This document proposes a generic onboarding contract. It does not modify migrations 001 or 002, authorize a new production migration, create a tenant, activate Auth, invite a person, or admit real operational or personal data.

## Executive contract

**Founder decision:** Riad Tifawt must use the same onboarding path as every future customer. The product must serve multiple independent customer organizations, even though Release 1 excludes chain administration and an individual hotel identity is currently restricted to one organization and one property.

**Proposal:** split onboarding into four independently controlled concerns:

1. a generic customer-tenant and property shell;
2. versioned assertions and customer confirmation;
3. a separately reviewed first-owner capability;
4. an activation decision that proves readiness without implying legal, privacy, backup, or production-release approval.

Schema installation must never create a customer tenant. Platform operators must never become ordinary members of customer organizations. Synthetic demo/test tenants must never be mixed with customer tenants or treated as a shortcut around the real-data gates.

## Scope and non-goals

This proposal covers:

- many independent customer organizations in one product;
- one bootstrap property per organization for Release 1;
- minimal, provenance-linked property and inventory declarations;
- platform-operator versus hotel-user identity separation;
- first-owner authorization and recovery;
- deterministic state transitions, audit evidence, and idempotency;
- synthetic demo/test classification and safe reset semantics;
- a forward-only migration/backfill path from applied migrations 001 and 002.

This proposal does not approve:

- one hotel identity belonging to multiple organizations;
- multi-property or chain administration;
- manager, accountant, housekeeping, or support permissions;
- public signup or self-service customer provisioning;
- real guest, passport, CIN, payment, reservation, tax, or government-submission data;
- tenant deletion, offboarding retention, or legal erasure behavior;
- a production migration or release.

Those boundaries remain controlled by D-003, D-006, D-009, and D-014.

## Current reusable foundation

The following are **verified repository facts** and should be preserved in any forward design:

- `organizations` is the top-level tenant and `properties` is tenant-bound through composite keys.
- Property, category, unit, role, membership, assignment, invitation, capability, and audit relationships carry organization identity in their database constraints.
- Stable IDs, tenant parents, source identity, and external keys cannot be silently reparented.
- Property activation is protected by deferred inventory, timezone, organization-state, and customer-confirmation checks.
- Authenticated reads are deny-by-default, forced through RLS, explicit membership, property assignment, permission, lifecycle status, and AAL2.
- Migration 002 restricts Release 1 identities to one organization-membership history and one property-assignment history.
- Initial-owner authorization is dormant after migration, short-lived when explicitly opened, single-use, tenant/property-bound, and resettable only before activation.
- Reception invitations are owner-authorized, fixed to a non-privileged receptionist role, idempotent, quota-bound, and bound to a verified Auth user before acceptance.
- Security/business audit events and access command receipts are append-only and PII-minimized.
- Migration 002 revoked service-role DML on tenant configuration, roles, memberships, and assignments; reviewed RPCs are the mutation boundary.

These controls are a base, not evidence that generic onboarding is implemented.

## Trust-plane separation

### Principal classes

| Principal | Purpose | Allowed tenant relationship | Prohibited behavior |
|---|---|---|---|
| Tenant user | Owner or individually invited hotel staff | Explicit `organization_memberships` and `property_assignments` only | Platform administration, cross-tenant discovery, self-grant, or standing support elevation |
| Platform operator | Company-controlled onboarding/recovery operator | No ordinary customer membership | Routine customer-data access, hotel-role impersonation, or unilateral critical approval |
| Service worker | Executes a previously approved delivery or maintenance command | No human membership | Creating approval, selecting a tenant from browser input, or direct tenant-table DML |
| Synthetic demo actor | Exercises a fully synthetic demo in a dedicated environment | Synthetic-demo organization only | Customer tenant access or production credentials |
| Automated test actor | Runs rollback/disposable verification | Disposable test database only | Any production or customer environment |

### Operator identity invariant

**Proposal:** prefer a separate platform control-plane identity provider/project. If platform and tenant identities temporarily share `auth.users`, enforce all of the following in the database:

- an active platform operator identity cannot have any organization membership;
- an organization member cannot become a platform operator;
- platform authorization is stored in a private platform-principal table, never in tenant roles or JWT-editable metadata;
- operator sessions require MFA, recent step-up, short expiry, reason, ticket/change reference, and immutable audit;
- critical onboarding approval and recovery require two distinct accountable operators, or one operator plus an independently recorded reviewer, in accordance with the release runbook;
- customer support access is not represented as membership. Any future support grant needs the still-unresolved D-009 decision and a separate just-in-time, tenant-approved contract.

The `service_role` credential is not a platform operator identity and must not be used as one.

## Tenant and environment classification

### Tenant class

**Proposal:** add one immutable tenant classification through a forward migration and command boundary:

| Value | Meaning | Permitted environment |
|---|---|---|
| `customer` | An intended or contracted customer shell using confirmed/authorized facts | Production, staging with sanitized metadata only, or controlled pilot |
| `synthetic_demo` | Fully invented training/demo data with no real person or customer facts | Dedicated demo/non-production only |
| `synthetic_test` | Disposable automated fixtures using reserved identities | Disposable test databases only |

Classification is not a lifecycle. A `customer` organization may still be only `onboarding`; that label does not prove a contract, legal readiness, or permission to process personal data.

### Classification invariants

- Tenant class is set by the create command and cannot be changed in place.
- A demo/test tenant cannot be promoted into a customer tenant. Create a fresh customer organization through the real onboarding flow.
- A customer tenant cannot be reset through demo/test commands.
- Production configuration rejects creation of `synthetic_demo` and `synthetic_test` tenants. Physical project/environment separation remains the primary control.
- No platform operator, platform configuration, or shared catalogue is modelled as an organization tenant.
- External keys and display names are not trusted classifiers.

## Generic organization and property contract

### Stable identity

- Organization and property UUIDs are server-generated and immutable.
- `external_key` is an immutable integration/idempotency handle, not an authorization input and not necessarily a public slug.
- Display name, city, timezone, and inventory declarations are facts with source and confirmation status; they do not define tenant identity.
- Every child relation capable of crossing a tenant boundary retains a composite foreign key including `organization_id`, and property-scoped children also retain `property_id`.
- Cross-tenant reparenting is never an update. A mistaken shell is cancelled/closed and a new shell is created through an audited command.
- No destructive cascade may erase access, audit, financial, reservation, compliance, or onboarding history.

### Provenance and corrections

The current `organization_onboardings` row is suitable as an immutable assertion batch, but not as the entire workflow state.

**Proposal:**

- retain each existing onboarding row as the origin assertion/evidence record;
- add a tenant-scoped onboarding case for workflow state and optimistic version;
- add associations from a case/property to one or more assertion batches, with one reviewed current assertion version;
- record a new assertion version when customer-confirmed facts correct an earlier founder/operator assertion;
- never rewrite the source kind, source reference, asserted date, or original evidence row;
- record supersession links and before/after fact digests without storing raw source documents or contact details in these tables;
- treat the existing immutable `properties.onboarding_id`, category onboarding ID, and unit onboarding ID as origin provenance after backfill, not as a pointer that must be reparented.

Raw contracts, identity documents, emails, phone numbers, and uploaded source artifacts require a separately approved data lifecycle and do not belong in the generic shell.

### Role profile

**Proposal:** a generic provisioning command instantiates tenant-scoped roles from a reviewed, versioned role profile. It must:

- resolve fixed role keys itself rather than accepting arbitrary role IDs or permission arrays;
- create exactly the approved Release 1 `owner` and `receptionist` permissions;
- record the role-profile key and version used;
- conflict on any pre-existing role or permission difference;
- remain deny-by-default for all roles not yet approved by D-009.

Role seeding must not depend on a particular organization external key.

## Onboarding case state machine

The case state is finer-grained than `organizations.lifecycle_status` or `properties.lifecycle_status`. It controls onboarding work; lifecycle controls whether the tenant/property is operationally available.

| State | Meaning | Allowed next state | Required actor/evidence |
|---|---|---|---|
| `draft` | Minimal tenant/property assertions recorded, no invitation authority | `review_pending`, `cancelled` | Platform operator create command and immutable request receipt |
| `review_pending` | Exact assertion digest frozen for independent review | `owner_authorization_ready`, `draft`, `cancelled` | Distinct reviewer; conflicts return to a new draft version |
| `owner_authorization_ready` | Shell, role profile, and dormant capability verified | `owner_invitation_pending`, `cancelled` | Two-person approval record and fresh authorization request |
| `owner_invitation_pending` | Short-lived first-owner invitation is awaiting delivery/acceptance | `customer_confirmation_pending`, `owner_authorization_ready`, `cancelled` | Existing capability/invitation state machine; reset never silently rebinds |
| `customer_confirmation_pending` | First owner is active and must review property assertions | `configuration_pending`, `cancelled` | AAL2 owner confirmation or dispute with a reference |
| `configuration_pending` | Timezone, exact categories, and exact unit labels are incomplete | `ready_for_activation`, `customer_confirmation_pending`, `cancelled` | Tenant-owner commands; all facts provenance-linked |
| `ready_for_activation` | Database readiness checks pass but release gates may still block use | `activated`, `configuration_pending`, `cancelled` | Frozen readiness snapshot and independent verification |
| `activated` | Organization/property lifecycle transition committed atomically | none in onboarding; operational suspension/closure is separate | Approved activation command and release evidence reference |
| `cancelled` | Pre-activation onboarding stopped | none; create a new case to restart | Fixed reason and audit event; no silent deletion |

### Transition rules

- State changes occur only through named transactional commands with expected case version and request UUID.
- A transition locks the case, validates current state and all target rows, writes domain changes, appends audit evidence, and records an immutable receipt in one transaction.
- Replaying the same request and same canonical input returns the original result. Reusing a request UUID with different input fails.
- Skipping a state is prohibited, including by service credentials.
- Cancellation or reset terminalizes any live invitation and clears recipient-derived fields before the case moves.
- `activated` does not itself prove CNDP/legal, backup, hosting, contract, or real-data approval. A separate release/admission gate remains mandatory.

## Readiness invariants

An activation command must fail unless all applicable conditions are true:

1. tenant class is `customer`;
2. the case is the sole current non-terminal case for the organization/bootstrap property;
3. the reviewed assertion digest and role-profile version still match current rows;
4. the organization and property are both in `onboarding` lifecycle state;
5. exactly one accepted initial-owner capability is linked to the organization and bootstrap property;
6. that owner has one active owner membership and the intended property assignment;
7. the confirmation was performed by an active same-tenant owner at AAL2 and is not disputed or superseded;
8. an approved IANA timezone is present;
9. active category declarations total the property declaration;
10. exact active/out-of-service unit rows match every category and the property total;
11. unit external keys and display labels are non-empty and unique within the property;
12. no unresolved data-conflict, duplicate, migration, or security hold exists;
13. the required external release/admission evidence reference exists.

Organization and bootstrap property activation should occur in one command/transaction. Directly setting the organization active before property readiness is not the generic onboarding contract.

## Generic initial-owner capability

The existing capability table already has the correct core shape: one organization key, one bootstrap property, dormant/issued/activated states, short-lived authorization, and no reset after activation.

**Proposal:** generalize the command path while preserving these invariants:

- provisioning creates one dormant capability for the new customer organization; schema migration does not;
- authorization receives explicit organization, bootstrap property, onboarding case, expected case version, recipient address, and request UUID;
- the function verifies the organization/property/case relationship and resolves the fixed active owner role itself;
- the authorizer must be a recently stepped-up platform operator acting under a separately approved review record, not a tenant role and not an anonymous service worker;
- the address is normalized only inside the trusted boundary, retained only for live delivery, and cleared on acceptance, expiry, revocation, or reset;
- pending-address and pending-Auth-user uniqueness remains global while Release 1 forbids cross-organization identity history;
- acceptance takes only the authenticated actor and request UUID; it never accepts organization, property, role, address, or invitation bearer from the browser;
- reset requires a fresh request UUID, fixed reason, operator/reviewer attribution, and an unactivated capability; it terminalizes the former invitation and cannot rebind it;
- no command may create a second initial owner, upgrade a receptionist, or reset an activated owner;
- future co-owner or multi-property behavior requires a new signed product/access decision and cannot be inferred from this bootstrap flow.

## Demo and test reset contract

### Primary reset strategy

- Automated tests reset by destroying and recreating the disposable database. They do not run a tenant reset against production.
- A shared demo resets by rotating a private demo slot to a newly created synthetic organization generation, then revoking access to the previous generation.
- The stable demo URL/alias maps to a private demo-slot record; customer code never treats an organization external key as that alias.

### Reset invariants

- Reset accepts a demo slot ID, expected generation, and request UUID, not an arbitrary organization ID from the browser.
- It verifies deployment is non-production and the current tenant is `synthetic_demo` before any destructive work.
- It creates a new UUID generation from a reviewed synthetic blueprint; it never changes classification or copies customer rows.
- The alias switches only after the new generation passes its invariant verifier.
- Sessions and invitations for the old generation are revoked before it becomes unreachable.
- Old-generation cleanup is explicit, bounded, and independently verified. It must not use an unscoped cascade, wildcard, or schema-wide truncate.
- PII-minimized reset evidence survives outside the reset target. Synthetic operational history may be purged only under the approved demo-environment retention rule.
- Any evidence that a demo contains customer or personal data stops reset and triggers incident handling; classification is not permission to erase suspected real data.
- Customer organizations have no reset operation. Their offboarding/deletion remains blocked on D-014 and competent privacy/legal authority.

## Constraint contract

Any future implementation must preserve or add database enforcement for:

- immutable tenant class, IDs, parent keys, origin provenance, external keys, and command receipts;
- one current non-terminal onboarding case per organization/bootstrap property;
- one dormant/issued/activated initial-owner capability per organization;
- one accepted initial-owner invitation per organization;
- exact tenant/property/role consistency through composite foreign keys;
- a platform-operator/tenant-member mutual-exclusion invariant if identities share an Auth store;
- environment restrictions on synthetic tenant creation and reset;
- state-dependent non-null/cleared fields for cases, approvals, capabilities, invitations, and resets;
- version and digest checks on every transition;
- no service-role direct DML as a substitute for reviewed commands;
- append-only case transitions, approvals, command receipts, delivery outcomes, and audit evidence;
- `ON DELETE RESTRICT` for customer and regulated history unless a later retention design proves a bounded alternative.

RLS remains defense in depth. Server authorization must independently resolve actor, principal class, organization, property, permission, state, and expected version.

## Audit contract

At minimum, use fixed action/reason codes for:

- tenant shell creation, submission, approval, return, cancellation, and activation;
- assertion creation, customer confirmation, dispute, and supersession;
- role-profile instantiation and conflict;
- initial-owner capability creation, authorization, delivery, acceptance, expiry, reset, and denial;
- demo generation creation, verification, alias switch, access revocation, cleanup, failure, and abort;
- operator authorization denial and cross-plane access attempts.

Audit records contain UUIDs, fixed codes, timestamps, request/correlation IDs, and version/digest references. They must not contain plaintext addresses, contacts, passwords, invitation/recovery values, TOTP material, raw artifacts, guest data, or free-form operator notes.

The current `actor_kind` values do not distinguish an accountable platform operator from a generic system/service action. A forward design should introduce an explicit platform-operator actor type or a separate append-only platform audit plane, with operator UUID attribution that survives account deletion. It must not relabel operator actions as `system`.

## Idempotency and concurrency contract

- Every mutation uses a caller-generated UUID request ID and a server-computed canonical input digest.
- Request IDs are globally unique within the command-receipt plane.
- The digest includes command version, organization, property/case, expected version, and a digest of normalized facts. Sensitive recipient identity uses the existing slow verifier strategy rather than plaintext or a reusable fast digest in receipts.
- Same request plus same actor and input returns the original bounded response.
- Same request plus different actor, target, version, or input fails as a conflict.
- External imports additionally use tenant-scoped source-system and source-object keys; display names are never deduplication keys.
- Tenant creation serializes on the external integration key; owner authorization serializes on case, request, and recipient; activation serializes on organization/property/case; demo reset serializes on slot/generation.
- Concurrent approvals cannot both advance a case, concurrent owner authorizations cannot create two capabilities/invitations, and concurrent resets cannot switch the same demo alias twice.
- Responses expose only the identifiers required for the next authorized step and remain generic where identity-history disclosure is possible.

## Proposed command boundary

Names are illustrative contracts, not permission to implement these functions now.

| Command | Principal | Result boundary |
|---|---|---|
| `create_customer_onboarding` | Platform operator | Creates generic organization/property shell, assertion version, role profile, case, and dormant capability atomically |
| `submit_onboarding_for_review` | Creating platform operator | Freezes canonical assertion digest and case version |
| `review_onboarding` | Distinct platform reviewer | Approves or returns exact version; cannot alter facts |
| `authorize_initial_owner_for_case` | Approved, stepped-up platform operator | Opens existing short-lived capability; generic acknowledgement only |
| `accept_pending_access_invitation` | Authenticated AAL2 recipient | Existing actor-bound acceptance; no tenant arguments |
| `confirm_onboarding_assertions` | Active tenant owner | Confirms or disputes exact assertion version |
| `record_property_configuration` | Active tenant owner | Records timezone/categories/units through validated, versioned commands |
| `evaluate_onboarding_readiness` | Trusted verifier | Produces a frozen readiness result without activating |
| `activate_customer_onboarding` | Separately authorized release actor | Atomically activates organization/property after all gates |
| `cancel_customer_onboarding` | Authorized operator with review | Terminalizes pre-activation case and live access authorization |
| `rotate_demo_generation` | Demo control-plane operator | Non-production synthetic slot rotation only |

None of these commands gives a platform operator ordinary hotel access.

## Forward migration and backfill strategy

Migrations 001 and 002 are already applied and immutable. Any implementation requires a separately reviewed forward migration and application rollout.

### Expand phase

1. Capture remote schema, migration history, object/grant baseline, backup/restore evidence, and exact immutable hashes.
2. Add new classification, onboarding-case, assertion-association, approval, platform-principal/audit, role-profile, readiness, and demo-slot structures without changing existing behavior.
3. Add nullable/backfill-safe columns and indexes first; validate data before adding `NOT NULL`, uniqueness, or new state constraints.
4. Backfill Riad Tifawt exactly once as `customer`, preserving its UUIDs, external keys, pending assertion, property facts, 7/5 category split, dormant owner capability, and zero units/users/invitations.
5. Treat its existing onboarding link as origin provenance and create a generic case/current assertion association around it; do not rewrite the applied seed.
6. Record the exact role profile represented by the existing owner/receptionist roles and permissions; conflict on any difference.
7. Install generic commands with new names and least-privilege grants. Do not regrant service-role table DML.
8. Deploy application support behind a disabled feature flag and run read-only compatibility checks.

### Transition phase

1. Exercise two synthetic customer organizations and one synthetic demo organization only in disposable/non-production databases.
2. Verify old Riad read paths and dormant access behavior remain unchanged.
3. Switch new customer provisioning to the generic command after independent tenant/security review.
4. Keep existing Riad-specific bootstrap operations disabled unless a reviewed compatibility wrapper proves the exact generic case/capability binding.

### Contract phase

Only after evidence and rollback readiness:

- remove obsolete application call paths, not historical migrations;
- revoke obsolete function execution in a forward migration;
- retain old rows and immutable receipts/audit according to D-014;
- never drop the Release 1 single-organization/property identity constraints without a signed scope decision and a new authorization/UX/test design.

## Migration and backfill risks

| Risk | Impact | Required treatment |
|---|---|---|
| Applied migration history is edited | Remote drift and unverifiable release | Never edit 001/002; forward migration only |
| Clean database replay always creates Riad Tifawt | Schema provisioning remains coupled to a customer shell | Accept as historical migration behavior; generic commands create future tenants, and any future baseline/squash is a separately reviewed environment operation |
| Riad facts are altered during backfill | Violates founder truth and could fabricate client data | Hash/count preconditions and postconditions; abort on any difference |
| Immutable onboarding parent links cannot point to a corrected assertion | Corrections lose provenance or require unsafe reparenting | Keep origin link; add versioned associations/current assertion rather than rewriting parent IDs |
| Current role/capability seed exists only for Riad | New tenants lack a safe owner path | Generic atomic role-profile and dormant-capability creation command |
| Current bootstrap functions resolve hardcoded external keys | Wrong-tenant authorization or inability to onboard another tenant | New explicit case-bound functions; no silent modification of old signatures |
| Operator actions are attributed as `system` | Weak accountability and separation of duties | Explicit platform principal/reviewer and append-only operator audit |
| One-organization/one-property identity uniqueness is dropped casually | Cross-tenant access and ambiguous workspace selection | Preserve for Release 1; require signed multi-membership decision and full redesign before removal |
| Same email is needed across customers | Current global history/pending-recipient constraints reject it | Treat as expected Release 1 behavior; do not weaken until multi-membership is approved |
| Organization becomes active without a ready property | UI/data paths may imply false readiness | Atomic activation command and case/readiness guard |
| Demo reset targets a customer due to bad input | Irreversible customer loss | Separate environment, immutable class, demo-slot indirection, expected generation, independent verifier, and no browser-supplied organization target |
| New service command restores broad DML grants | Bypasses tenant/audit boundary | Function-only grants, empty search path, fixed target resolution, ACL verifier |
| Backfill locks or constraint validation disrupts production | Availability incident | Representative-volume rehearsal, bounded lock timeout, phased validation, maintenance/rollback plan |
| D-014 remains open | Undefined retention, offboarding, audit, and backup deletion | No customer deletion/reset or erasure claim; close with counsel and property authority |

## Independent weaknesses in the current hardcoded flow

These are design limitations, not evidence that migrations 001/002 were unsafe to install as a dormant schema:

1. Migration 001 combines reusable schema creation with a named Riad Tifawt customer seed. Every clean replay creates that shell.
2. Migration 002 seeds roles, permissions, and the sole dormant capability only after resolving `riad-tifawt` and `riad-tifawt-ouarzazate`. A second organization receives no onboarding access profile.
3. Initial-owner authorization and reset resolve Riad Tifawt internally rather than accepting and validating a generic approved onboarding case.
4. Bootstrap is a `postgres` operation with system-only audit attribution. It has strong privilege isolation but no generic platform-operator/reviewer identity model.
5. `organization_onboardings` mixes source assertion and confirmation while property/category/unit rows have one immutable onboarding parent. Corrected or superseding fact versions are not first-class.
6. Lifecycle status is too coarse to show review, owner bootstrap, customer confirmation, configuration, readiness, and release holds.
7. Organization activation is not exposed as one controlled readiness command. The deferred property trigger is strong, but an organization can be marked active before a property is activated.
8. Tenant class is absent, so the database cannot distinguish customer, synthetic demo, and disposable test organizations.
9. No safe demo reset/generation model exists; current restrictive foreign keys and append-only audit correctly make ad hoc deletion difficult.
10. Platform operators and future support identities are not modelled separately from tenant identities.
11. Release 1 global uniqueness permits only one organization/property history per Auth identity. This is intentional today but conflicts with the broader baseline statement that a person may belong to multiple organizations and blocks future shared accountants, owners, or approved support until explicitly redesigned.
12. The owner/receptionist role profile is duplicated as organization-specific seed data without a recorded reusable profile version.
13. The current first-owner capability is bootstrap-property-bound, which is correct for Release 1 but cannot be assumed to define future multi-property ownership.
14. The current receptionist invitation revocation RPC reads invitation existence/type before owner authorization, producing distinguishable direct-RPC error states for a caller who already knows an invitation UUID. The web maps errors generically and UUID guessing is infeasible, but a forward access hardening should authorize the caller's tenant before object-specific errors.
15. There is no operational admission flag distinct from configuration lifecycle; `active` must not be treated as proof that privacy, contract, backup/restore, or real-data release gates passed.

## Required decisions before implementation

1. Confirm that “multi-tenant” means many independent single-property customer organizations while individual hotel identities remain single-organization/single-property in Release 1.
2. Decide the platform-operator identity provider, roles, two-person approval mechanics, and emergency recovery authority.
3. Close the remaining D-009 support-access questions; do not infer support membership.
4. Approve the tenant-class vocabulary and whether any shared demo environment is needed. The recommendation is no synthetic tenants in production.
5. Define the authoritative customer confirmation artifact/reference and who may confirm it.
6. Define the external release/admission evidence required before an onboarding case can activate operational data paths.
7. Close D-014 for customer offboarding, deletion, audit/receipt retention, backup propagation, and evidence.
8. Approve whether a future identity may join multiple organizations or properties. Until then, preserve the current unique constraints.
9. Approve a forward migration/change window after independent data, security, privacy, and quality review.

## Verification and acceptance evidence

Implementation would be complete only after independent evidence proves:

- fresh PostgreSQL 17 apply of 001, 002, and the new forward migration;
- upgrade from the exact hosted 001/002 state without modifying their hashes;
- exact Riad Tifawt backfill with no changed facts and dormant capability preserved;
- generic creation of two customer tenants without hardcoded names/keys;
- two-identity negative tests across tables, views, functions, queues, caches, realtime, exports, and audit;
- operator/member mutual exclusion and no standing operator tenant access;
- RLS plus server authorization for every onboarding command;
- generic first-owner creation, delivery, acceptance, replay, expiry, reset, and concurrent authorization tests;
- cross-tenant, cross-case, stale-version, duplicate-source, request-replay, and input-conflict tests;
- atomic activation and rollback on each readiness invariant failure;
- demo reset refusal for a customer tenant, production environment, wrong slot, stale generation, and concurrent reset;
- grants proving `anon`, `authenticated`, and `service_role` have no unreviewed direct onboarding/platform DML;
- append-only, PII-minimized audit and receipt verification;
- failure injection for worker crash, provider ambiguity, transaction rollback, and partial deployment;
- backup restore and rollback evidence before any real client onboarding;
- independent security/data review and project-lead approval. The implementing data specialist cannot approve tenant-isolation results or release.

## Recommendation

**Proposal:** approve this document as the architecture target for future onboarding design, not as migration authority. Preserve the applied dormant 001/002 schema, create no second client through hardcoded SQL, and implement the generic path only through a reviewed forward migration after the decisions above are closed.
