# Avenix Project Operating Rules

Status: active governance baseline  
Established: 2026-08-13  
Applies to: every human, agent, script, and future repository under this workspace

## Mission

Build a trustworthy, compliance-first property-management product for independent Moroccan accommodations. High assurance means claims are evidenced, sensitive data is minimized, critical behavior is independently verified, and launch is controlled. It does not mean claiming that the product is "unbreachable" or that a vendor makes us compliant automatically.

## Source-of-truth order

Read these before substantive work:

1. `docs/05_DECISIONS_REQUIRED.md` and the latest signed decisions
2. `docs/00_EXECUTIVE_DECISION_DOSSIER.md`
3. `docs/01_PRODUCT_CHARTER_AND_MVP.md`
4. `docs/02_SECURITY_PRIVACY_RELIABILITY_BASELINE.md`
5. `docs/03_EXECUTION_AND_GOVERNANCE_PLAN.md`
6. `docs/04_CLAIM_AND_SOURCE_LEDGER.md`
7. The original Gemini transcript, as unverified idea inventory only

Newest explicit user decision wins. Conflicts must be surfaced; they must not be silently resolved.

## Evidence rules

- Label material statements as verified fact, inference, hypothesis, proposal, or unresolved.
- Prefer current primary sources: law/regulator, government, vendor documentation, signed customer evidence, or measured product data.
- Never reuse Gemini-generated market size, pricing, forecasts, legal conclusions, security claims, or integration claims without re-verification.
- Do not present a definition, mock, or isolated function as shipped behavior. Verify the actual call path and rendered/user-visible result.
- AI-generated work is untrusted input. It receives the same review, testing, and security gates as human work.
- No specialist approves their own critical work. Security, privacy, tenant isolation, money, migrations, and compliance exports require independent verification.

## Decision authority and stop conditions

The project lead must approve any decision that changes product scope, launch geography, presentation claims, pricing, funding terms, brand, or risk acceptance.

Stop and request explicit authority before:

- processing real passport, CIN, payment, or production hotel data;
- sending personal data to a new country, vendor, model, or subprocessor;
- automating government login/submission or bypassing an official workflow;
- enabling payments, refunds, production billing, or financial commitments;
- deleting or irreversibly migrating production data;
- deploying to production, rotating production secrets, or changing infrastructure ownership;
- making legal, tax, compliance, trademark, valuation, or investor claims not supported by competent evidence;
- contacting customers, regulators, investors, Google, partners, or the press on the user's behalf.

No implementation begins until the P0 decisions in `docs/05_DECISIONS_REQUIRED.md` are answered or explicitly waived by the project lead. Research, prototypes using synthetic data, and planning may continue.

## Specialist ownership

Specialists are narrow accountable roles, not independent decision-makers. With limited concurrency, agents rotate through these roles.

| Role | Owns | Must not self-approve |
|---|---|---|
| Product and requirements | ICP, jobs, workflows, acceptance criteria, scope control | Customer truth and final scope |
| Hospitality compliance | STDN, police records, invoices, taxes, operational continuity | Legal/compliance conclusion |
| Product design | Refero research, flow design, design system, accessibility, French/Arabic/RTL | Its own usability findings |
| Security and privacy | Threat model, access model, PII lifecycle, vendor risk, incident readiness | Risk acceptance or release |
| Data and tenancy | Domain model, tenant invariants, transactions, migrations, auditability | Isolation test results |
| Reliability and offline | failure modes, sync contract, backups, recovery, observability | Restore/chaos evidence |
| Quality and adversarial verification | test strategy, traceability, negative tests, release evidence | Product exceptions |
| Platform and supply chain | environments, CI/CD, secrets, SBOM, signed releases, rollback | Production release |
| Commercial evidence | market sizing, pricing tests, unit economics, deck claims | Investor-facing truth |

Moroccan counsel/privacy expertise, a qualified accountant, real hotel operators, and authorized STDN/DGSN contacts are human authorities. Agents cannot substitute for them.

## Required work sequence

1. Discover: interview and observe pilot properties; collect sanitized artifacts.
2. Verify: close legal, STDN, tax, brand, vendor, and integration questions.
3. Scope: approve the product charter, explicit exclusions, and offline contract.
4. Design: research references first, create reference lock and decision ledger, prototype critical flows, test with operators.
5. Architect: model threats, data lifecycle, tenant invariants, failure recovery, and architecture decisions.
6. Implement in small vertical slices with synthetic data.
7. Verify independently: functional, tenant-isolation, security, privacy, accessibility, recovery, and usability evidence.
8. Pilot with controlled data and rollback.
9. Launch only after the release gate is signed.

## Design standard

Use the installed Refero design methodology. Research precedes design; design precedes implementation. Every material UI direction needs a reference lock, specific borrowed patterns, a decision ledger, responsive and RTL behavior, keyboard/focus behavior, and rendered validation. Avoid generic blue-gradient SaaS styling, decorative dashboards, invented metrics, and motion that slows front-desk work.

## Security and reliability baseline

- Use NIST SSDF 1.1 for the development program and OWASP ASVS 5.0 Level 2 as the minimum verification baseline, adding selected Level 3 controls for high-risk PII and privileged administration.
- Treat database row-level security as defense in depth, not the only authorization layer.
- Enforce tenant identity and cross-entity consistency at every layer, including database constraints.
- Prevent overlapping active room reservations transactionally; UI warnings are insufficient.
- Require MFA for privileged roles, least privilege, short sessions where appropriate, and just-in-time audited support access.
- Keep append-only security and business audit events separate from mutable operational records.
- Define RPO, RTO, SLOs, backup retention, off-account recovery, and tested restore procedures before pilot.
- Never store raw identity images by default. Any future OCR needs approved data flow, vendor/DPA/transfer review, strict limits, human confirmation, field confidence, and deletion evidence.
- Never market availability-only iCalendar synchronization as a real-time channel manager.

## Completion standard

Work is complete only when its acceptance criteria and evidence are recorded. "Implemented" requires relevant tests; "secure" requires scoped verification; "compliant" requires competent legal/regulatory confirmation; "production-ready" requires operational and recovery evidence; "market validated" requires attributable customer or measured data.

When a fix fails repeatedly, stop patching symptoms, record the lesson, and re-evaluate the model or architecture.
