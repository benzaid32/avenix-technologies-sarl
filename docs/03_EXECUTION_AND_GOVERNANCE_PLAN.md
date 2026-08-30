# Execution and Governance Plan

Status: planning envelope pending scope, team, and deadline decisions

## Delivery principle

The project advances by evidence gates, not by optimistic feature dates. Discovery, legal/regulatory confirmation, product design, architecture, implementation, and verification overlap where safe, but no later phase may convert an unresolved critical assumption into a production dependency.

The founder makes product, commercial, presentation, and risk-acceptance decisions. Specialists recommend and verify; they do not silently expand scope or accept their own risk.

## Planning envelope

For an experienced cross-functional team, the recommended controlled-pilot path is approximately 20–32 weeks. This is an order-of-magnitude planning range, not a commitment. A solo founder assisted by AI should expect materially longer because independent review, customer discovery, legal work, testing, and operations cannot be parallelized away.

Calendar and cost can be committed only after the P0 decisions, team capacity, procurement lead times, and presentation deadline are known.

## Phase 0 — executive alignment

Target: 2–5 working days after founder answers the first decision packet.

Outputs:

- signed product wedge and explicit exclusions;
- presentation brief and confidentiality classification;
- launch city and pilot-property shortlist;
- named decision owners and external human authorities;
- confirmed status of Avenix Technologies SARL, brand, domains, and IP ownership;
- approved discovery access and artifact-handling procedure.

Gate: D-001 through D-007 in the decision log are answered. No product code or external deck is authorized before this gate.

## Phase 1 — customer and regulatory truth

Planning range: 2–4 weeks.

Work:

- interview at least five relevant properties and observe full reception workflows at a minimum of three, including morning/night or compliance preparation where permitted;
- collect sanitized examples of current spreadsheets, guest forms, STDN template/specification, invoices, room/rate setup, handover notes, and outage procedure;
- map roles, devices, languages, browsers, internet outages, printers, and support expectations;
- obtain current official/authorized answers for STDN, police records, identity capture, tax/invoices, retention, and CNDP process;
- quantify current task time, error types, rework, software spend, and willingness to switch/pay using attributable evidence;
- build a bottom-up addressable-property dataset from current official directories and a documented inclusion method;
- run formal trademark/domain clearance through the competent process.

Outputs:

- research repository with consent and redaction controls;
- current-state service blueprint and workflow maps;
- requirement traceability matrix;
- verified regulatory/tax matrix with owner and effective date;
- evidence-backed ICP, problem ranking, adoption barriers, and pilot offer;
- updated claim ledger.

Gate: the founder and product/domain leads agree that a painful, frequent, legally operable wedge exists. If not, narrow or change the wedge before building.

## Phase 2 — reference-locked product and architecture

Planning range: 3–5 weeks, overlapping the end of Phase 1 only when evidence is stable.

Product design:

- maintain the Refero reference lock and decision ledger;
- prototype five critical tasks: find availability, create a walk-in, verify guest data, safely move/change a booking, and resolve/export compliance exceptions;
- test in French and Arabic/RTL with real target operators using synthetic data;
- validate keyboard, low-resolution laptop, responsive owner view, intermittent connectivity, and destructive-action behavior;
- establish the design tokens/component accessibility contract only after flow validation.

Architecture and assurance:

- produce context/data-flow diagrams, domain model, data inventory, and threat model;
- decide hosting after security, residency, contract, cost, recovery, and exit-path due diligence;
- specify tenant, role, booking, invoice, export, audit, offline/degraded-mode, and recovery invariants;
- define RPO/RTO/SLO/support objectives and platform failure modes;
- write architecture decision records for client surface, backend boundary, tenancy, PII encryption, offline contract, observability, and deployment;
- convert OWASP ASVS/NIST SSDF requirements into traceable acceptance evidence.

Gate: usability evidence supports the critical flows; no unaccepted critical/high threat remains; legal/data path is viable; product and architecture decisions are signed.

## Phase 3 — secure foundation and vertical slices

Planning range: 7–11 weeks with an appropriately staffed team.

Build in thin end-to-end slices:

1. environments, identity, organization/property membership, least privilege, audit, CI/CD, observability, backup foundation;
2. rooms, inventory, calendar read path, and database-enforced non-overlap command;
3. reservation lifecycle and concurrency/idempotency behavior;
4. guest/occupant and check-in/out workflow with minimum PII;
5. compliance preflight, frozen snapshot, versioned export, and submission-evidence workflow;
6. invoice/credit lifecycle from the signed tax matrix;
7. restricted degraded mode and operator reconciliation;
8. controlled import, support, data export, retention, and recovery operations.

Each slice needs requirements, design states, threat/data-flow update, implementation review, unit/integration/property/concurrency/authorization tests, accessibility checks, telemetry, failure behavior, rollback, and user acceptance with synthetic data.

Gate: alpha evidence passes; no raw identity images, government automation, direct OTA, embedded payments, or other deferred boundary has slipped in.

## Phase 4 — controlled pilot and hardening

Planning range: 5–8 weeks, subject to legal lead times.

- onboard one property first, then at most three in a gated cohort;
- import only reviewed/minimized data and keep rollback/export paths;
- operate feature flags, canary releases, daily integrity checks, and explicit support coverage;
- observe critical shifts and record every workaround, confusion, correction, export failure, conflict, and security event;
- rehearse backup restore, corrupted release rollback, lost device, compromised staff/support account, hosting outage, and STDN outage;
- complete external security testing and privacy review before expansion;
- close critical/high findings and document residual risk.

Gate: signed pilot exit criteria in the product charter and security baseline are satisfied.

## Phase 5 — general availability decision

Planning range: 3–5 weeks after a successful pilot.

- freeze v1 scope and support/SLA terms;
- complete contracts, policies, subprocessors, customer security guidance, and incident contacts;
- validate onboarding, migration, billing, tenant offboarding, deletion, and recovery at operational scale;
- run production-readiness review and founder risk acceptance;
- publish only verified capability/security/compliance claims;
- produce the high-stakes external deck from measured pilot evidence.

General availability is a decision, not the automatic end of a sprint.

## Team and specialist model

AI agents accelerate bounded research, drafting, test design, and implementation, but they are not the company, regulator, customer, accountant, lawyer, or independent auditor.

Recommended accountable human coverage:

| Coverage | Accountability |
|---|---|
| Founder/CEO and product owner | company direction, scope, commercial model, presentation, risk acceptance |
| Product/operations lead | customer discovery, service blueprint, requirements, adoption |
| Hospitality compliance SME | STDN/police workflow and property operations |
| Product designer | reference research, flows, system, accessibility/localization |
| Technical lead/data engineer | architecture, domain model, tenancy, backend correctness |
| Frontend engineer | high-quality reception and responsive experiences |
| Security/privacy lead | threat/privacy program and verification coordination |
| Quality/reliability engineer | traceability, automation, adversarial/concurrency/recovery testing |
| Platform/SRE | environments, delivery, observability, backup, incident readiness |
| Moroccan counsel/privacy and accountant | authoritative legal/tax conclusions and documents |

One person may cover multiple roles only when expertise and independent-review separation remain credible. Critical security and data work cannot be accepted solely by its author.

## Agent operating model

The coordinator maintains scope, decisions, source truth, and final verification. Bounded specialists rotate through:

- product/requirements evidence;
- market/legal fact checking;
- security/privacy architecture;
- Refero-led design research;
- data/tenancy and financial correctness;
- offline/reliability;
- adversarial QA;
- platform/supply-chain review.

Use parallel agents for independent research and verification, then one owner synthesizes. Use deterministic scripts for repeatable checks. Agents have minimum context/permissions, bounded tasks, no production secrets, and no external communication or deployment authority.

## Review cadence

- Daily during active build: blockers, new evidence, security/privacy changes, failed tests, scope changes.
- Weekly: decision log, risk register, requirements traceability, design findings, release evidence, budget/schedule forecast.
- End of each slice: demo plus failure/rollback evidence, not demo alone.
- Before pilot/GA: independent assurance and founder sign-off.

## Initial risk register

| Risk | Current level | Treatment |
|---|---:|---|
| Building the wrong workflow from generated assumptions | Critical | direct observation and artifact-backed discovery before build |
| Cross-tenant guest-data exposure | Critical | private data boundary, deny-by-default, DB invariants, two-tenant negative suite, independent pen test |
| Incorrect/unauthorized STDN workflow | Critical | official template/process verification, human upload, no browser automation |
| Booking corruption from concurrency/offline/OTA | Critical | transactional inventory invariant, restricted degraded mode, partner dependency gates |
| CNDP/foreign-transfer noncompliance | Critical | counsel/CNDP process, data map, DPA/subprocessor/transfer approvals before real data |
| Invoice/tax errors | High | effective-dated accountant-approved matrix, immutable correction lifecycle, property-date tests |
| Unsupported brand/investor claims | High | claim ledger and approval gate; formal trademark clearance |
| Shared-PC credential or device compromise | High | individual accounts, MFA/step-up, locking, device baseline, least privilege, response exercise |
| Vendor lock-in or incomplete recovery | High | exit/restore design, off-account recovery, tested runbooks, contractual diligence |
| AI-assisted supply-chain defects | High | untrusted-input policy, review, scanning, SBOM, signed releases, independent tests |
| Scope explosion | High | explicit exclusions and change-control decision with schedule/security impact |
| Presentation before evidence exists | High | executive brief first; external deck only after Phase 0/1 evidence |

## Change control

Every scope change records:

- customer evidence and business reason;
- affected requirements and excluded work;
- new data/vendors/permissions and threat/privacy changes;
- design/accessibility/localization impact;
- migration, test, operational, support, budget, and schedule impact;
- decision owner, date, and acceptance criteria.

Urgency does not bypass privacy, tenant isolation, money, compliance, backup, or independent-release gates.
