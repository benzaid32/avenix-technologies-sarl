# Product Charter and MVP

Status: recommended baseline pending founder approval  
Product codename: Project Avenix

## Product promise

Help an independent Moroccan accommodation run a reception shift with one trustworthy view of rooms, stays, occupants, compliance outputs, and invoices—without requiring enterprise IT expertise.

## Initial customer profile

The working ICP is an independently operated hotel, riad, guesthouse, or similar regulated accommodation with approximately 5–30 rooms, one property, a shared reception desk, limited IT support, and current dependence on Excel, paper, messaging, or fragmented software.

Ouarzazate is the founder-confirmed launch city. Riad Tifawt is the first client and tenant. The only confirmed property facts currently authorized for onboarding are its name, city, and inventory totals: 12 accommodation units comprising 7 rooms and 5 suites. Legal details, contacts, exact unit identifiers, rates, staff, policies, guests, reservations, and historical performance remain unknown until confirmed by the client.

## Primary jobs to be validated

1. Know which room is sellable, occupied, due in, due out, dirty, or blocked.
2. Create or change a reservation without causing an overlap.
3. Register the correct people, documents, dates, and stay details at check-in.
4. Produce the correct daily compliance file/form with proof of who reviewed it.
5. Produce a correct, traceable invoice or receipt.
6. Hand a shift to another staff member without missing money, arrivals, departures, or unresolved issues.
7. Recover safely from an internet or vendor outage.

These are hypotheses until observed at pilot properties.

## Personas and minimum permissions

| Persona | Initial needs | Guardrail |
|---|---|---|
| Receptionist | reservations, occupants, check-in/out, room state, permitted documents | no staff/role administration, tax changes, destructive history edits, bulk guest export, or unrestricted finance access |
| Property owner/manager | operational overview, configuration approvals, staff, reports | step-up authentication for high-risk actions; no silent historical rewrites |
| Accountant/auditor | invoices, credit notes, tax reports, exports | read/export or narrowly scoped finance actions; no guest-document access unless justified |
| Housekeeping | assigned room state and notes | no identity, invoice, or broad reservation access |
| Avenix support | diagnostics and tenant-approved assistance | no standing PII access; just-in-time, time-bounded, reasoned, approved, and audited access only |
| Platform operator | service health, releases, recovery | separated production duties and no ordinary hotel role membership |

The final role/resource/action matrix must be signed before implementation.

## Core product flows

### Reservation and walk-in

Search availability -> select room/date -> enter minimum booking data -> server validates and commits inventory atomically -> confirmation and audit event.

### Check-in

Open arrival or create walk-in -> register primary guest and every required occupant -> validate dates/document fields -> staff confirms against the original document -> commit check-in -> generate permitted printable record -> audit access and result.

### Daily compliance export

Select property date -> preflight completeness and format checks -> resolve errors -> authorized staff reviews a frozen snapshot -> create versioned official-template export -> record template version, snapshot hash, actor, time, and outcome -> human uploads through the approved official channel -> record submission evidence/status.

The product must not automate a government login or submission until written authorization and an official interface contract exist.

### Checkout and invoice

Review folio -> verify effective-dated tax rules -> finalize immutable invoice number/series -> take an external or recorded payment outcome -> issue invoice -> corrections occur through credit-note/reissue flow, not mutation or deletion.

### Shift handover

Review unresolved arrivals, departures, room states, failed exports, balances, and exceptions -> acknowledge handover -> retain an audit record.

## Release 0: real-client configuration workspace

Use only founder- or client-confirmed property facts and accurate empty states. Do not fabricate guests, reservations, revenue, occupancy, room labels, contacts, timestamps, alerts, or status. Configure and usability-test:

- room calendar and availability;
- create/edit/cancel booking;
- walk-in and multi-occupant check-in;
- compliance preflight/review/export;
- invoice review;
- shift handover and exception queue.

Until real operational records are authorized and entered through the normal workflow, unpopulated flows remain visibly unavailable or incomplete. Exit when operators can complete the critical flows with authorized records, terminology is understood in French, Arabic/RTL needs are documented, and material errors are categorized. Visual approval alone is not an exit criterion.

## Release 1: controlled single-property pilot

### Included

- organization/property/room configuration;
- individual staff accounts, invitations, session controls, and role enforcement;
- owner/admin MFA;
- room calendar, reservation lifecycle, walk-ins, room blocks, and transactional overlap prevention;
- guest and occupant records with data minimization;
- check-in, check-out, cancellation, no-show, room-state handoff;
- STDN-compatible file export based on a verified versioned template, with human approval and audit receipt;
- required printable guest/police form only after authoritative validation;
- effective-dated tax/invoice configuration, invoice lifecycle, credit notes, and export;
- operational reports required by the pilot, not speculative analytics;
- append-only audit events, monitoring, alerting, backup, restore, and support workflow;
- controlled import from sanitized pilot spreadsheets if mappings are approved.

### Explicitly excluded

- cloud/generative-AI passport or CIN processing;
- storage of raw identity images;
- automated STDN/DGSN login or submission;
- guaranteed two-way OTA synchronization or direct channel-manager status;
- multi-device offline mutation of bookings, invoices, or guest identity records;
- production native iOS/Android owner application (a React Native + Expo Router synthetic scaffold may continue outside the pilot critical path);
- direct booking website;
- card-number handling, embedded payment acquiring, or transaction-fee business model;
- automated WhatsApp marketing or guest lifecycle messaging;
- multi-property/chain administration;
- public APIs, marketplace, dynamic pricing, loyalty, CRM, or expansion outside Morocco.

An exclusion moves into scope only through a signed decision, threat/data-flow update, acceptance criteria, and revised schedule.

## Degraded-mode recommendation

The first pilot is online-first. A restricted encrypted continuity capability may show minimum operational information and queue provisional actions during short outages. It must not silently resolve conflicting room sales, cache raw identity images, or become a complete local replica.

If pilot discovery proves full offline writes are essential, treat them as a separate product track with device identity, protected keys, a durable command outbox, idempotency, versioning, conflict ownership, reconciliation UI, lost-device response, and exhaustive power/network-failure tests.

## Later options, contingent on evidence

- On-device deterministic OCR/MRZ parsing with confidence, checksum validation, mandatory human confirmation, and no image retention.
- Integration with an existing certified channel manager before pursuing direct OTA partner status.
- Native React Native owner/operations app once mobile-only jobs and retention justify it.
- PSP-hosted/tokenized payments where Avenix never handles card data.
- Consent-based WhatsApp messages with approved templates and no sensitive data in message content or URLs.
- Direct booking and multi-property only after the core ledger and support model are stable.

## Pilot success measures

Targets must be calibrated during discovery; no invented benchmark becomes a promise. Measure at minimum:

- critical-task completion and material operator error rate;
- median and 90th-percentile check-in/reservation completion time;
- prevented/created booking conflicts and every manual override;
- compliance export first-pass validation and submission outcomes;
- invoice correction rate;
- support contacts by root cause;
- service availability, failed writes, queue age, restore results, and security events;
- daily/weekly active staff and property retention;
- operator willingness to pay, captured through real offers rather than surveys alone.

## Pilot exit gate

Do not move from controlled pilot to general availability until:

- the agreed pilot period completes without data loss or unresolved severity-1 incident;
- no open critical/high security or privacy finding remains;
- tenant-isolation, booking-concurrency, invoice, export, and role tests pass independently;
- restore and incident exercises meet signed objectives;
- legal/tax/compliance evidence is current;
- pilot properties sign acceptance and data-processing documents;
- support load and failure modes are understood;
- the founder signs the residual-risk and launch decision.
