# Avenix Control Plane Reference Lock

Status: approved implementation direction; operator validation still required  
Date: 2026-08-24  
Method: Refero research-first methodology. Live Refero MCP was unavailable, so the existing Calm Command Desk lock, bundled Refero craft guidance, and current official product documentation were used.

## Brief

Design a separate, internal web application for Avenix operators to onboard and activate independent accommodation clients. It is not part of a hotel's PMS workspace and it is not a support back door.

- **Primary user:** the founder or a specifically authorized Avenix platform operator.
- **Primary job:** turn verified property facts into an isolated tenant, invite its owner, confirm exact inventory, and activate access with evidence.
- **Secondary job:** provision an unmistakably labeled, isolated demonstration property using synthetic data for supervised sales demonstrations.
- **Tone:** quiet, exact, operational, high assurance.
- **Language:** English only. Hotel-facing English/French localization remains outside this application's trust boundary.
- **Memorable idea:** every client has one visible next requirement and one defensible activation state.
- **Main risk:** a convenient admin interface becoming a cross-tenant data browser or an unaudited production mutation surface.

## Product boundary

The control plane may display and mutate onboarding metadata only:

- organization and property identity supplied by the client;
- city, property timezone, preferred language, and declared inventory totals;
- owner invitation status without exposing invitation tokens;
- inventory-confirmation and release-readiness status;
- contractual, privacy, recovery, and operational evidence status;
- immutable operator-action references and timestamps;
- tenant kind: `customer` or `demonstration`.

It does not display guest, occupant, reservation, folio, invoice, payment, identity-document, room-rate, or property-performance data. Hotel support access is a separate, future just-in-time flow requiring an approved reason, expiry, step-up authentication, and audit.

## Research lock

### Primary direction: Calm Command Desk

Inherit the PMS design system from `docs/06_DESIGN_REFERENCE_LOCK.md` so the company has one operational visual language:

- cool near-white canvas, dark ink, thin neutral dividers, and one deep-teal action accent;
- Noto Sans and Noto Sans Arabic, with 400/500/600 weights;
- 8 px spacing foundation and restrained 6–8 px radii;
- light mode, minimal shadow, no gradients, no decorative hotel imagery;
- semantic status always combines text, icon/shape, and color;
- compact tables and linear sections before rounded card grids.

The control plane is intentionally denser and more administrative than the hotel workspace. Accent color marks the selected client or the one primary action; it is never decorative.

### Control asset lock

**Project-lead decision:** Control uses the supplied horizontal Avenix lockup for authentication and operator-shell identity, the supplied browser/saved-link icons for application identity, and the connection-unavailable illustration only on the exact full-page failure route. Control does not use hotel-operation empty-state artwork, a login hero, export artwork, social previews, or a PWA manifest. Images have fixed intrinsic dimensions, remain secondary to operational copy, and never replace the recovery action.

### Flow reference: Stripe connected-account requirements

[Stripe's connected-account dashboard](https://docs.stripe.com/connect/dashboard) and [verification requirements](https://docs.stripe.com/connect/handling-api-verification) provide the dominant workflow principle:

- show a stable lifecycle state;
- put exact actions required before summary information;
- distinguish incomplete, pending review, restricted, and enabled;
- explain why activation is unavailable;
- keep future requirements visible without confusing them with current blockers.

Borrow the requirements model, not Stripe's colors, financial terminology, or component styling.

### Invitation reference: Vercel team membership

[Vercel's team-member workflow](https://vercel.com/docs/rbac/managing-team-members) provides these supporting patterns:

- pending invitations are a distinct state from active membership;
- invitations expire visibly;
- roles are assigned deliberately;
- removal is an explicit action and does not masquerade as account deletion.

Avenix does not adopt shareable team invite links. Every hotel owner invitation is addressed, single-use, short-lived, and bound to the intended property.

### Identity boundary reference: Auth0 organization invitations

[Auth0 organization invitations](https://auth0.com/docs/manage-users/organizations/configure-organizations/invite-members) reinforce that an invitation must carry explicit organization context and must be accepted by the invited identity. Avenix adds stricter controls: invitation approval is audited, the owner chooses a fresh private password, and privileged access requires TOTP MFA.

### Craft and accessibility sources

- Refero bundled typography, color, craft-details, anti-AI-slop, and copywriting guidance;
- [WCAG 2.2](https://www.w3.org/TR/WCAG22/) for contrast, focus, errors, target sizes, and status announcements;
- [WAI form guidance](https://www.w3.org/WAI/tutorials/forms/) for labels, grouped inputs, instructions, and validation;
- `docs/02_SECURITY_PRIVACY_RELIABILITY_BASELINE.md` for privileged administration and tenant isolation.

## Information architecture

The first release has four sections only:

1. **Properties** — filterable client lifecycle list and the only place to start onboarding.
2. **Invitations** — owner invitations awaiting delivery, acceptance, expiry, or revocation.
3. **Readiness** — properties blocked on exact inventory, privacy, recovery, domain/email, or release evidence.
4. **Audit** — minimized platform-operator actions; no hotel business records.

There is no analytics home page. The initial route is the Properties work queue.

## Primary flow

### 1. Create property shell

Operator selects **Add Property** and records only verified facts:

- client type: Customer or Demonstration;
- organization name;
- property name;
- city and named timezone;
- preferred operating language;
- declared room-category totals;
- one operator confirmation and the date the property supplied the facts; the server generates the internal audit reference.

The form never asks for guest data, rates, tax rules, or invented unit labels. Saving creates a draft through one audited, idempotent server command.

### 2. Review generated boundary

Before confirmation, show the exact organization, property, inventory totals, customer-source confirmation, and consequences. Creation requires the active Control session already upgraded to AAL2 at login; it does not interrupt the operator with a second authenticator code. The server and database still revalidate platform-owner authority, and duplicate-property checks return safe, actionable errors.

### 3. Invite owner

The operator enters the client-confirmed owner address and creates a time-limited authorization. The server sends the native invitation through the approved mail path. The UI shows `Approved`, `Delivery pending`, `Delivered`, `Accepted`, `Expired`, or `Revoked`; it never shows a secret token or claims delivery from request success alone.

### 4. Owner confirms the hotel

The owner uses the hotel PMS, not the control plane, to:

- set a fresh private password;
- enroll and verify TOTP;
- enter exact room and suite labels;
- confirm the declared total;
- review property timezone and minimum settings;
- invite individual receptionists after activation.

### 5. Activate

The control plane shows a deterministic checklist. **Activate Property** remains unavailable with an adjacent explanation until every required item passes. Activation requires recent MFA, a reason, confirmation, and an immutable audit event.

### 6. Operate or offboard

Suspension and offboarding are explicit workflows, never a generic Delete button. They preserve audit and regulated history, require a reason, and remain blocked until retention/export decisions are approved.

## Demonstration-property contract

A demonstration property is a product environment, not a claimed client.

- Every list, detail page, exported artifact, and hotel-workspace header shows **Demonstration**.
- Data is synthetic, contains no real person's identity or contact details, and uses reserved `.invalid` email domains where possible.
- Demonstration tenants are isolated by the same database invariants as customer tenants.
- They cannot send external compliance files, invoices, messages, or invitations to arbitrary recipients.
- Reset is a dedicated, audited command that replaces only records inside the selected demonstration tenant from a versioned scenario.
- Demonstration tenants are excluded from revenue, customer count, case-study, occupancy, and operational claims.
- A real case study requires an attributable client, written permission, and measured evidence.

## Screen contract

### Properties list

- one table, not a grid of cards;
- columns: Property, City, Kind, Stage, Required action, Owner access, Updated;
- stage tabs or filters are encoded in the URL;
- the required-action column uses concrete language such as `Confirm 12 unit labels`;
- the primary action is **Add Property**;
- no invented totals, graphs, growth copy, or celebratory metrics.

### Property detail

- persistent identity header with customer/demonstration label;
- chronological lifecycle rail;
- current requirements first;
- verified facts and declared inventory second;
- invitation delivery and activation history third;
- dangerous actions in a separate final section;
- complex edits use a full page, not a crowded modal.

### Add property

- one linear, saveable form;
- explicit labels and field help;
- an error summary links to each invalid field;
- unsaved-change protection;
- review page before tenant creation;
- specific actions: **Save Draft**, **Review Property**, **Create Property Shell**.

## Copy rules

Operational copy follows Orientation + Status + Action.

- Use `Onboarding progress`, not `Your journey`.
- Use `Owner invitation expires 27 Aug 2026, 14:30`, not `Almost there`.
- Use `Activation blocked: exact unit labels are missing`, not `Something went wrong`.
- Use `Suspend property access`, not `Delete client`.
- Use `Demonstration property`, not `fake client` or `case study`.
- Never use `seamless`, `powerful`, `world-class`, `AI-powered`, or unsupported security/compliance claims.

## Responsive, keyboard, and RTL behavior

- Desktop table becomes a priority-ordered list below 760 px; it does not become horizontally unreadable.
- Detail sections remain in lifecycle order on all widths.
- Every action is reachable by keyboard with a visible `:focus-visible` state.
- Status changes use `aria-live`; validation focuses an error summary and links to fields.
- Dialog focus starts on the safest action and returns to the triggering control.
- No destructive action depends on swipe, drag, hover, or color.
- CSS logical properties and semantic `dir` support future Arabic RTL.
- The control interface is validated only in English; its logical layout must not block future directionality work in shared components.
- Emails, references, timestamps, and tenant identifiers remain isolated LTR sequences inside RTL.
- Reduced-motion users receive no nonessential transitions; normal motion is limited to 120–180 ms opacity/transform feedback and never delays work.

## Decision ledger

| Decision | Evidence | Reason |
|---|---|---|
| Separate control-plane app and deployment | security baseline | Prevents a hotel role or PMS route from becoming platform administration |
| Properties work queue as home | Stripe requirements dashboard | Operators need exceptions and next actions, not invented KPIs |
| Lifecycle plus explicit requirements | Stripe verification model | Makes activation state explainable and auditable |
| Invitation distinct from membership | Vercel/Auth0 | A sent request is not accepted access |
| Linear form with review step | Refero form/copy craft | Reduces accidental tenant creation and clarifies consequences |
| Automatic provenance reference | founder decision and append-only command audit | Preserves accountability without asking the operator to invent an internal code |
| Login-session MFA for property creation | founder decision, `requireOperator`, and database AAL2 check | Keeps the add-property flow direct while preserving MFA and database-bound platform authority |
| Same calm visual language as PMS | existing design lock | Creates consistency without merging trust boundaries |
| Table/sections before cards | Refero anti-AI-slop | Fits dense operational comparison and avoids decorative containers |
| Demonstrations visibly classified | evidence and privacy rules | Supports honest sales demos without fabricating customer evidence |
| No standing guest-data view | security/privacy baseline | Onboarding does not require guest PII |

## Pre-implementation gate

Implementation may begin when:

- the data/tenancy contract defines platform-operator separation and onboarding invariants;
- the security contract defines authentication, step-up, audit, and denied data paths;
- every mutation has an RPC/API acceptance contract and idempotency behavior;
- demonstration reset behavior is tenant-bounded and independently testable;
- the first screen is built from real database state or an accurate empty state, never hardcoded client rows.

Rendered validation must cover 360 px, 768 px, 1280 px, and 1440 px, keyboard-only operation, 200% zoom, Windows high contrast, reduced motion, long names/emails, empty/error/loading states, and French/Arabic directionality scaffolding.
