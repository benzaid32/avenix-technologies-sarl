# Decisions Required from the Project Lead

Status: partially answered; synthetic-data build authorized  
Instruction: answer with the decision IDs. If evidence is unavailable, say "unknown"; the team will research it rather than guess.

## P0 — answer before implementation or external presentation

### D-001 — Presentation brief

Provide the exact presentation date, audience/organizations, desired decision (investment, procurement, partnership, approval, or strategy), speaking time, language, expected artifact (deck, memo, demo), and confidentiality constraints. Clarify whether Google is literally a client/sponsor/audience member or whether "Google-level" is only the internal quality standard; provide documentary authority before any external Google association is stated.

Recommendation: do not promise a live production demo until discovery and assurance gates support it. Present an evidence-backed strategy/prototype if the date is earlier.

Decision: **OPEN**

### D-002 — Launch city and pilot cohort

Name the city and 1–3 known pilot properties. For each: accommodation type/classification, room count, current tools, main contact, staff languages, reception devices, internet reliability, and willingness to allow observation and provide sanitized artifacts.

Recommendation: one city, one property first, maximum three during controlled pilot.

Decision: **PARTIAL — Ouarzazate is the launch city. Known local hotels and riads are the first-client pool. Exact pilot properties and operational profiles remain to be recorded.**

### D-003 — Product wedge and Release 1 boundary

Approve or amend this proposed wedge: compliance-first front desk for independent 5–30-room Moroccan properties using manual/fragmented workflows.

Approve or amend Release 1: rooms/staff, reservations/calendar, all required occupants, check-in/out, database overlap protection, verified STDN-compatible export with human upload, verified forms/invoices, audit, backup/recovery/support.

Explicitly defer: cloud AI OCR/raw ID images, government automation, direct OTA channel manager, native app, payments, booking engine, WhatsApp automation, multi-property, and expansion.

Recommendation: **approve the narrow release**.

Decision: **PARTIAL — Web app first. Synthetic-data scaffold and frontend implementation are authorized. The recommended narrow Release 1 remains the working boundary unless the founder changes it.**

### D-004 — Product surface and outage contract

Choose the operational requirement, not a technology brand:

- Recommended: desktop-first responsive web/PWA, responsive owner summary, online-first with restricted encrypted degraded mode.
- Higher-cost alternative: true multi-hour/full-shift offline writes with a signed desktop client and explicit reconciliation program.

State the longest outage the pilot must survive and which actions absolutely must work during it. State whether any guest identity data may exist locally.

Decision: **PARTIAL — Desktop-first responsive web app approved. React Native + Expo Router approved for the future mobile app. Offline/outage behavior is deferred and must not be guessed.**

### D-005 — STDN and property-operation authority

Confirm whether the pilot properties can provide the current official Excel template/specification, their certificate/login workflow, submission history, paper forms/registers, downtime instructions, and an authorized person who can validate our interpretation.

Recommendation: file generation + human portal upload only until a written supported interface and authority exist. No scraping or stored government credentials.

Decision: **DEFERRED — No STDN submission automation or exact production export will be implemented until pilot artifacts/authority are available.**

### D-006 — Legal, privacy, tax, and brand authorities

Confirm who will provide:

- Moroccan privacy/CNDP counsel or qualified advisor;
- hotel accountant/tax expert;
- STDN/DGSN or ministry-authorized operational confirmation;
- OMPIC/WIPO trademark counsel/search;
- customer contracts and data-processing terms.

Recommendation: budget these as core product work, not launch paperwork.

Decision: **DEFERRED — Remains mandatory before real guest data or production pilot.**

### D-007 — Team, budget, ownership, and deadline

List current people, weekly availability, roles, hiring/contractor budget, cloud/security/legal budget, and the desired pilot date. Confirm who owns source code, domains, cloud accounts, signing keys, and customer contracts.

Recommendation: do not commit a date until independent security, quality, operations, and legal coverage are credible.

Decision: **PARTIAL — Company registration is planned soon; the local company desk will be in Ouarzazate. Team, budget, ownership details, and pilot deadline remain open.**

### D-008 — Company and brand status

Is `AVENIX TECHNOLOGIES SARL` already legally registered? Provide the exact registered name, ICE/RC details as appropriate, ownership, registered activities, domains already owned, and any OMPIC/WIPO clearance or filings. Is "Avenix" intended as company brand, product brand, or both?

Recommendation: keep the product as an internal codename until professional clearance. Exact-name technology businesses already use Avenix and `avenix.com`; company-name registration alone is not trademark protection.

Decision: **PARTIAL — Company registration is planned but not complete. `Avenix` remains a working codename with known collision risk; no clearance is assumed.**


## P1 — close during discovery

### D-009 — Users, roles, and support access

Validate owner, manager, receptionist, accountant, housekeeping, and Avenix-support permissions. Decide whether support may ever view guest PII and what hotel approval/step-up/audit is required.

Recommendation: no standing support access; just-in-time, time-limited, reasoned, approved, and audited.

Decision: **PARTIAL — The property owner alone may invite, suspend, reactivate, or revoke receptionist access from the dashboard. Receptionists cannot manage the team or grant roles. Accounts are individual; revocation preserves audit history. Remaining manager, accountant, housekeeping, support, recovery, and guest-PII permissions remain open.**

### D-010 — Identity capture and OCR

Is photographing/scanning an ID truly required, or is staff-verified manual entry acceptable for Release 1? If OCR is later approved, choose on-device/deterministic versus external vendor only after privacy, transfer, retention, accuracy, and contract evidence.

Recommendation: no raw image persistence and no cloud/generative OCR in Release 1.

Decision: **OPEN**

### D-011 — Languages and RTL

Choose the launch UI languages and the authority for legal/operational translations. State whether Arabic is required at launch and identify Arabic-speaking receptionists for full RTL testing.

Recommendation: French first only if pilot evidence supports it; architecture/design must still support genuine Arabic RTL without rework.

Decision: **PARTIAL — Avenix Control is English-only. Hotel-facing applications must support English and French. Arabic launch scope, authoritative translations, and full RTL validation remain open.**

### D-012 — Invoicing and payments boundary

Confirm whether Release 1 needs folios, invoices, receipts, credit notes, deposits, refunds, cash/bank recording, or online payment collection. Identify the accountant-approved rules and desired PSP role.

Recommendation: correct invoice/credit lifecycle may be in Release 1; keep card handling and transaction fees out. Use PSP-hosted/tokenized flow later.

Decision: **OPEN**

### D-013 — OTA requirement

Identify actual channels used by pilot properties, current channel manager, overbooking incidents, contracts, and partner access.

Recommendation: integrate an existing certified channel manager later. Do not promise real-time direct Booking.com/Airbnb/Expedia sync in Release 1; iCalendar is availability-only/best effort.

Decision: **OPEN**

### D-014 — Retention, service, and recovery objectives

With counsel and pilot properties, approve retention by data class, customer offboarding/deletion, audit retention, support hours, availability objective, RPO, RTO, backup retention, and outage communications.

Recommendation: select objectives from business impact and budget; do not copy enterprise numbers without the ability to operate them.

Decision: **OPEN**

### D-015 — Commercial proof and fundraising

Choose whether this presentation is asking for money now. If yes, specify amount, instrument preference, use of funds, runway target, existing revenue/LOIs/pilots, ownership/cap table, and legal counsel.

Recommendation: remove all Gemini-generated valuation, TAM/SAM/SOM, CAC/LTV, churn, margin, and forecast numbers. Build them bottom-up from verified directory, pricing tests, team plan, and pilot data.

Decision: **OPEN**

## Decision discipline

Reversible implementation details may be delegated after the P0 boundaries are signed. Decisions involving law, production personal data, government automation, payments, investor terms, trademark, external communications, or residual critical/high risk always return to the project lead and appropriate human authority.
