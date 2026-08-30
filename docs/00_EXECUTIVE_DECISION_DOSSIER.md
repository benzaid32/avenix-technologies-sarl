# Executive Decision Dossier

Status: pre-discovery draft; not an external pitch  
Date: 2026-08-13  
Working company name: Avenix Technologies SARL, pending documentary confirmation  
Working product name: unresolved; "Avenix" has confirmed technology-sector collisions and is not trademark-cleared

## Executive verdict

There is a credible product hypothesis here: independent Moroccan accommodations need a simpler front-desk system that handles reservations, guest records, local operational compliance, and invoices better than spreadsheets or fragmented software.

There is not yet a validated company plan. The Gemini transcript mixes the founder's real intent with generated assumptions, contradictory architectures, insecure prototype code, invented investor metrics, and unverified claims about STDN, OTA APIs, payments, tax, CNDP compliance, and trademark availability.

The correct next move is a controlled discovery and assurance program, followed by a narrow pilot. It is not a ten-day production build.

## Explicit founder intent preserved from the transcript

- Replace spreadsheet/current-tool workflows for newer or budget-sensitive hotels in the founder's city.
- Build a solid live product for Morocco and compete seriously on quality.
- Protect client and guest data as a non-negotiable requirement.
- Use the founder's React Native strength and existing hotel network where they provide leverage.
- The original transcript did not select an architecture. The founder has since selected web-first delivery, React Native + Expo Router for mobile, and reported an existing Supabase connection; the connection still requires local/remote verification before implementation.
- Produce plans, requirements, features, security, and operating detail before code.
- Use only deeply researched, accurate claims in any important presentation.

## Recommended company wedge

Position the first product as a **compliance-first front-desk operating system for independent Moroccan accommodations**, initially focused on properties that:

- have roughly 5–30 rooms;
- rely on Excel, paper, WhatsApp, or disconnected tools;
- have a working reception process but limited IT capacity;
- can participate in direct observation and a controlled pilot;
- operate in Ouarzazate, the founder-confirmed launch city, and can join an observed controlled pilot.

"Low-budget hotels" is useful for discovery but weak external positioning. The product should sell operational clarity, local fit, trustworthy records, and low training burden—not cheap software.

## Product decision recommended now

Build the founder-approved desktop-first responsive web application. A React Native + Expo Router mobile scaffold exists for later owner/operations work; it is not in the first Release 1 critical path. Do not begin with a Windows-only executable.

Use an online-first transactional core and a deliberately restricted degraded mode. Full offline multi-device writes are a separate architecture program because silent conflicts could corrupt bookings, invoices, and guest records.

The first real-data pilot should include:

1. property, room, and staff setup;
2. individual accounts, roles, MFA for privileged users, and audited access;
3. reservation calendar, walk-ins, room assignment, check-in/out, cancellation, and no-show;
4. primary guest plus all occupants required by the verified local workflow;
5. database-enforced protection against overlapping active reservations;
6. versioned STDN-compatible export with validation, human review, and an audit receipt;
7. printable records/forms only after the required fields and format are verified;
8. invoices and taxes driven by a signed, effective-dated accountant/legal matrix;
9. append-only business/security audit events;
10. backup, recovery, monitoring, support, and controlled data export.

Defer native mobile, AI OCR, raw identity-image storage, government browser automation, direct OTA channel management, payments, direct booking, WhatsApp automation, multi-property enterprise features, and expansion outside Morocco.

## Why this is the defensible direction

- A centrally updated web surface reduces installation and version fragmentation on hotel PCs.
- The highest-value initial workflow is reception/compliance, not a decorative owner dashboard.
- A human-approved STDN export can be piloted without pretending that an undocumented government API exists.
- Avoiding raw ID images and cloud AI in the first pilot materially reduces privacy and breach exposure.
- Deferring OTA and payments keeps partner certification, reconciliation, PCI, and financial risk outside the first trust boundary.
- A narrow pilot creates the evidence required for pricing, market size, time-saved, retention, and investor claims.

## Claims safe enough for an internal presentation now

- Morocco recorded 19.8 million tourist arrivals in 2025, according to the Ministry of Tourism. This supports sector growth, not the size of our software market.
- Moroccan personal-data processing and foreign transfers have CNDP procedures; EU hosting alone is not sufficient.
- STDN is an operational requirement for covered accommodation providers, but our exact pilot workflow and current template still require official confirmation.
- Hospitality VAT is listed at 10% in Morocco's 2026 General Tax Code, while applicability, invoice fields, and local stay taxes still require an accountant-approved rules matrix.
- Direct Booking.com connectivity requires partner onboarding, and the official portal currently says new connectivity-provider integrations are paused.
- Airbnb iCalendar refresh is periodic, not real-time channel management.
- Stripe does not list Morocco as a supported country for locally based businesses as of this review.
- Exact-name technology businesses already use Avenix and `avenix.com`; this establishes collision risk, not the result of a Moroccan legal analysis.

## Claims prohibited until proven

- "Google-level security," if used as a certification or guarantee.
- "Unbreachable," "zero leak," or "PII exposure eliminated."
- A 10-day production timeline.
- 25,000 target properties, $180M TAM, $30M SAM, $1.2M SOM, or any generated CAC/LTV/churn/margin forecast.
- 25% OTA commissions, 15 hours saved weekly, 90% WhatsApp usage, or similar unsupported statistics.
- Direct DGSN/STDN API submission or an authorized browser bot.
- Real-time two-way OTA sync through iCalendar.
- Automatic CNDP compliance from Frankfurt/EU hosting.
- Native Stripe acceptance by a Moroccan company.
- Trademark or domain availability for Avenix, Avenir, Atlas, or any other explored name.
- Fundraising terms or valuation not selected by the founder and counsel.

## Non-negotiable approval gates

No real guest data or pilot launch before all of the following have owners and evidence:

- observed hotel workflows and sanitized source artifacts;
- confirmed STDN process/template and required police/guest records;
- accountant-approved tax and invoice matrix;
- CNDP/legal analysis, filings/authorizations, data map, retention, contracts, and subprocessors;
- threat model and tenant/role matrix;
- tested booking integrity and cross-tenant isolation;
- backup/restore rehearsal and incident runbook;
- independent security and privacy review;
- trademark/domain clearance for the public name;
- founder sign-off on pilot scope, residual risks, and presentation claims.

## Presentation readiness

We are not yet ready for an external investment or high-stakes product presentation. Ouarzazate and the known-hotel/riad first-client pool are now set; a credible decision deck still requires customer evidence, regulatory workflow, scope, presentation objective, and brand status. Until then, a polished deck would amplify uncertainty rather than demonstrate control.

The unanswered presentation brief is itself P0: audience, exact date, desired decision, time limit, confidentiality level, and whether the audience expects a product strategy, procurement response, investment ask, or live demo.

"Google-level" is treated only as an internal quality bar. No document may state or imply that Google hired, sponsors, endorses, or will buy the project unless the founder provides the exact relationship and documentary authority for that claim.
