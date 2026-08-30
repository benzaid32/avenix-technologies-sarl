# Property Changes and Subscription Unit Basis

Status: hosted migration 006 released and postflight verified; authenticated property-edit acceptance pending  
Date: 2026-08-29  
Method: Avenix Calm Command Desk reference lock, Refero craft rules, current official billing documentation, and current official hospitality-software pricing pages

## Outcome

**Verified fact:** Avenix now has a local forward migration and application flow for two different jobs:

1. an Avenix platform owner can correct property identity and category totals only while the property is onboarding, has no hotel membership, and has no exact unit rows;
2. an authenticated hotel owner can add exact rooms or suites to an active property from the hotel PMS.

Both commands are atomic, tenant-bound, idempotent, append-only in their receipt history, and separately audited. Neither command creates or changes a price, subscription contract, invoice, tax record, payment, refund, or payment-provider object.

**Verified fact:** the hosted Supabase project has migrations 001–006. Migration 006 was released through the exact project-lead-approved, independently reviewed, hash-locked sequence on 2026-08-29.

## Hosted release evidence

**Verified root cause:** the property-edit failure shown on 2026-08-29 occurred while Control called `public.control_update_onboarding_property` but the hosted release remained at migrations 001–005. That command is installed by migration 006.

The corrected bounded release tooling received an independent technical GO with no remaining blocking, high, or medium finding. Exact preflight 052 passed, migration 006 committed atomically with its exact full text in the migration ledger, and exact postflight 053 passed. The release created no property, client, Auth identity, invitation, price, invoice, payment, or operational record.

| Artifact | SHA-256 |
|---|---|
| Preflight 052 | `3DADECF46E35606ACE3EACAF7C0B74B934E7E7A8E8215B662A70FC4BC2BB0305` |
| Migration 006 | `55EDC16927E021CD9B63CA394F18C500D2385644F49E5025E41274D53847603C` |
| Postflight 053 | `831144BC82B4B430A77E14EE05D1DE6D11F3212286095795098021519C77DCE5` |
| Atomic migration executor | `C02C91D17FC41ABE7EFBDF1EC07F0049B3073ACD4B225C66203AC5744183493B` |
| Verification executor | `89AFE84EF2072B90C8D81F7CE90E1EFF1778BF74D8B4BC9960D80D77D80539A9` |

The privileged read-only preflight proved the exact version/name history through migration 005 and the full-text digests of migrations 004 and 005. The atomic executor repeated those checks inside the mutation transaction, applied the unchanged migration, and stored its exact full text in the migration ledger. The postflight verified the migration digest, function ownership and grants, forced RLS, exact append-only triggers, zero receipt policies, zero direct API-role table privileges, and platform-owner/hotel-membership separation.

**Acceptance boundary:** database availability is verified. An authenticated operator must still refresh Control and complete one authorized correction through the rendered application before the actual user-visible save path is claimed as accepted. That correction is a separate business-data action and was not performed by the release.

## Product decision

**Founder decision:** monthly commercial pricing will be based on total accommodation units: rooms plus suites.

**Product inference:** this is a persistent licensed quantity, not metered usage. The current property unit count is the candidate subscription basis. It is not itself a charge and does not prove that a commercial contract is active.

Current primary documentation supports that interpretation:

- [Stripe subscription quantities](https://docs.stripe.com/billing/subscriptions/quantities) models persistent seats, licenses, and similar units with a subscription quantity; metered usage is a different model.
- [Stripe customer portal configuration](https://docs.stripe.com/customer-management/configure-portal) supports controlled subscription-quantity changes and makes the proration policy explicit.
- [Little Hotelier pricing](https://www.littlehotelier.com/pricing/) states that its price mainly depends on the number of bookable rooms.
- [Sirvoy pricing](https://sirvoy.com/pricing/) uses the number of rooms, apartments, or campsites as its pricing basis.

These references support the quantity model only. They do not validate an Avenix price, contract term, tax treatment, proration policy, or payment provider.

## Reference lock

### Visual direction

The feature inherits `docs/11_CONTROL_PLANE_REFERENCE_LOCK.md` and `docs/06_DESIGN_REFERENCE_LOCK.md`:

- cool near-white canvas, dark ink, thin dividers, and one deep-teal action color;
- Noto Sans, restrained radii, no gradients, no decorative metrics, and no generic card grid;
- full-page editing for material property changes;
- explicit field labels, review before submission, visible focus, error summary, and unsaved-change protection;
- English in Avenix Control and the existing French hotel-operations surface pending the approved bilingual localization system.

### Borrowed workflow patterns

| Reference | Pattern borrowed | Pattern not borrowed |
|---|---|---|
| Stripe licensed quantities | Persistent quantity is separate from usage; quantity changes have an explicit effective/proration policy | Stripe branding, payment activation, or a claim that Stripe is available as Avenix's Moroccan merchant provider |
| Stripe portal | Show current quantity and the consequence of the proposed quantity | Self-service price, payment method, cancellation, or refund changes |
| Little Hotelier | Bookable room count is a recognizable hospitality pricing basis | Its thresholds, price, packaging, or commercial claims |
| Sirvoy | Accommodation count can cover more than one physical category | Its unit-equivalence rules or price |
| Avenix Calm Command Desk | Linear form, exact labels, review step, operational copy, minimal surfaces | Dashboard decoration, invented KPIs, or modal editing |

## Domain boundaries

### Operational inventory

`properties.declared_unit_count`, active `unit_categories`, and active/out-of-service `units` must agree transactionally. An active property can never contain a partial category or unit total.

### Capacity change history

Every accepted addition records previous, added, and current counts in a private append-only receipt. Unit labels are not copied into that receipt; the normalized input is represented by a private SHA-256 digest. Ordinary unit rows remain the source of truth for exact labels.

### Future subscription schedule

**Proposal, not implemented:** when commercial terms are approved, add a separate effective-dated subscription-quantity schedule linked to a signed contract. Operational inventory may supply a proposed quantity, but billing must consume an approved schedule entry rather than infer charges directly from a mutable property row.

### Future invoice snapshot

**Proposal, not implemented:** every issued invoice line must snapshot its exact quantity, unit price, currency, tax treatment, service period, and contract reference. A later room addition or correction must never rewrite a finalized historical invoice.

## Flows

### Avenix Control: correct onboarding facts

1. Open a property still in `onboarding`.
2. Select **Edit property**.
3. Correct company, property name, or declared category counts.
4. Review the resulting unit basis and confirm that the facts came from an authorized property representative.
5. Save one atomic command.

The database rejects a stale page, a property that entered operations, invalid totals, reused retired identifiers, and an actor who is not the active platform owner with a TOTP step-up no older than 10 minutes. The edit page sends a stale session through the existing MFA screen before showing the form; there is no authenticator-code field mixed into the property form. The database repeats the freshness check when the command runs.

### Hotel PMS: add rooms or suites

1. The active hotel owner opens **Chambres** and selects **Ajouter des hébergements**.
2. Enter the exact staff-facing name and an existing category for each new unit.
3. Review current count, addition, and new unit basis.
4. Confirm and submit one atomic command.

The database locks the property, rejects non-owner and AAL1 sessions, rejects duplicate historical labels and inactive categories, inserts exact units, increments category totals, increments the property total, fires all inventory constraints, and records one receipt plus one business audit event.

The separately reviewed core PMS operational-status module is a hard command-time dependency. If it is absent, the command stops before any unit, count, receipt, or audit write. When it is present, every newly added unit receives `inspection_required` in the same transaction. The broad PMS workspace therefore never receives a unit with an undefined preparation state.

### Reductions and removals

**Unresolved and deliberately not implemented:** reducing capacity is not the inverse of adding it. A safe retirement workflow must check future reservations, room blocks, finance history, channel mappings, reporting, and the contract effective date. Existing units must be retired, not deleted. This requires a separate design and approval.

## Subscription change policy

The following decisions remain unresolved and no code may silently choose them:

- monthly price per unit and any plan minimum;
- MAD currency and tax/VAT treatment confirmed by a qualified Moroccan accountant;
- whether an increase changes billing immediately, at the next renewal, or after operator approval;
- proration and credit behavior;
- billing anchor, trial, grace, suspension, cancellation, refund, and failed-payment rules;
- contract acceptance and evidence;
- annual plans or volume tiers;
- payment provider and merchant eligibility in Morocco;
- invoice numbering and legally required fields.

**Current safe behavior:** an inventory addition updates the operational count and displayed unit basis immediately. It triggers no charge. Future billing must use a separately approved effective-dated schedule.

## Security and data guarantees

- Control never reads hotel guest, reservation, finance, identity, or compliance records.
- The platform correction command stops when hotel operations have begun and requires a fresh TOTP step-up at both application and database boundaries.
- The capacity command requires the exact active hotel owner, tenant assignment, `inventory.read`, and AAL2.
- Capacity replay reauthorizes the current owner before returning any prior receipt.
- Capacity expansion fails closed when the canonical PMS operational-status module is absent.
- Both commands use trusted-origin server actions and database authorization.
- Property locks prevent lost updates; the Control command also uses optimistic `updated_at` concurrency.
- Request identifiers are idempotent and input-bound.
- Receipt tables force RLS, grant no direct browser or service-role reads, and block update, delete, and truncate.
- The capacity command is add-only and has no delete path.
- Existing deferred inventory constraints are forced immediate before the command returns.

## Local verification evidence

**Superseded evidence:** the first migration-006 candidate applied cleanly after migrations 001–005 and passed verifications 045 and 046, but independent review found missing status-module, recent-TOTP, replay-authorization, and concurrency coverage. That candidate is not releasable.

**Verified database evidence:** the corrected migration applied after migrations 001â€“005 on disposable database `avenix_verify_property_changes_006_v6`. Verifications 045 and 046 passed, including Control AAL1 denial, AAL2-without-recent-TOTP denial, recent-TOTP success, absent-status-module fail-closed behavior before writes, fail-safe `inspection_required` creation, exact-replay AAL1 denial, and revoked-owner exact-replay denial.

Verifications 047â€“050 passed in synchronized PostgreSQL sessions. They covered same-request replay, duplicate-label competition with different requests, a concurrent 9,999-to-10,000 capacity boundary, and two Control corrections with the same expected timestamp. The suite created and then removed 10,003 synthetic units and its related receipts, audits, helpers, and test principals in the disposable database.

**Verified application evidence:** Control passes lint, TypeScript, 16 unit/boundary tests, a production build, and 20 desktop/mobile browser tests. Its stale-AAL2 behavior test proves that an allowlisted property-edit return presents a new verified-factor challenge while a satisfied root or recovery flow redirects normally. The PMS passes lint, TypeScript, 32 unit/boundary tests, a production build, and 30 desktop/mobile browser tests. The rendered suite confirms the tenant-neutral login, strict browser policy, keyboard entry, branded unavailable state, responsive fit, and anonymous denial for every protected PMS and Control route.

**Independent verdict:** renewed security/data review found no remaining blocking, high, or medium issue in the combined local release package. This verdict does not authorize production.

**Evidence still required before production release:** a valid non-production authenticated session for rendered desktop/mobile review of the property-correction and capacity-addition forms, and a separately hash-locked production approval. The asset empty-state branches are code- and build-verified but are not claimed as rendered authenticated evidence.

## Decision ledger

| Decision | Classification | Reason |
|---|---|---|
| Rooms plus suites form the subscription unit basis | Founder decision | Matches the stated Avenix commercial model |
| Treat unit count as licensed quantity, not metered usage | Product inference | Unit count is persistent capacity and vendor documentation separates it from fluctuating usage |
| Control may correct facts only before hotel operations and after recent TOTP | Security/architecture decision | Preserves the platform/hotel trust boundary and the governed founder-mutation standard |
| Active-property additions are hotel-owner commands | Architecture decision | The hotel owns exact room labels and operational inventory |
| Canonical operational status is a hard expansion dependency | Security/data decision | Prevents active units with an undefined PMS readiness state |
| Additions are atomic and add-only | Security/data decision | Avoids partial inventory and preserves history |
| Unit count display does not activate billing | Risk decision | Price, tax, contract, proration, provider, and invoice policy remain unresolved |
| Reductions require a separate retirement workflow | Unresolved | Reservations, mappings, finance history, and contract dates make destructive decrement unsafe |
