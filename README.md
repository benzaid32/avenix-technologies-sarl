# Avenix Hospitality Project

This workspace contains the project decision/assurance dossier and the first production-shaped product foundation. The web application is the only active delivery target; React Native + Expo Router mobile work is paused until the web application is online and has met the production-readiness gates.

## Current verdict

The original Gemini conversation is useful as an idea inventory, not as an approved specification. Its code, ten-day production promise, financial projections, market sizing, brand clearance, and several security/legal/integration claims are not safe to inherit.

The recommended product direction is a web-first, compliance-first PMS for independent Moroccan accommodations, beginning with a small controlled pilot. The first release should solve reception, reservations, guest/occupant records, human-approved STDN-compatible export, verified invoicing rules, and auditability. Native mobile, AI OCR, direct OTA channel management, payments, direct booking, and WhatsApp automation stay outside the first critical path until their legal, security, and partner dependencies are proven.

## Dossier

- [Executive decision dossier](docs/00_EXECUTIVE_DECISION_DOSSIER.md)
- [Product charter and MVP](docs/01_PRODUCT_CHARTER_AND_MVP.md)
- [Security, privacy, and reliability baseline](docs/02_SECURITY_PRIVACY_RELIABILITY_BASELINE.md)
- [Execution and governance plan](docs/03_EXECUTION_AND_GOVERNANCE_PLAN.md)
- [Claim and source ledger](docs/04_CLAIM_AND_SOURCE_LEDGER.md)
- [Decisions requiring the project lead](docs/05_DECISIONS_REQUIRED.md)
- [Design reference lock](docs/06_DESIGN_REFERENCE_LOCK.md)
- [Original transcript audit](docs/07_ORIGINAL_TRANSCRIPT_AUDIT.md)
- [Project decision log](docs/08_DECISION_LOG.md)
- [Production release runbook](docs/09_PRODUCTION_RELEASE_RUNBOOK.md)
- [Control-plane reference lock](docs/11_CONTROL_PLANE_REFERENCE_LOCK.md)
- [Control-plane security model](docs/12_CONTROL_PLANE_SECURITY.md)
- [Multi-tenant onboarding data contract](docs/13_MULTI_TENANT_ONBOARDING_DATA_CONTRACT.md)

## Repository map

- `apps/web` — active desktop-first reception web application.
- `apps/control` — separate founder-operated Riad Tifawt owner-access control application.
- `apps/mobile` — React Native + Expo Router scaffold for later mobile work; intentionally excluded from the active pnpm workspace until web release gates pass.
- `services/api` — future authenticated API/BFF trust boundary.
- `services/worker` — future durable export/background processing.
- `packages/contracts` — platform-neutral low-risk contracts.
- `packages/design-tokens` — semantic Calm Command Desk tokens.
- `tests` — future cross-app, accessibility, isolation, concurrency, and recovery verification.

## Immediate state

- Planning and independent audits: baseline complete; living documents remain active
- Product code: real-client web workspace and fail-closed service foundations in progress; mobile deferred
- Backend platform: Supabase project `sqdwouelegomxcodahak` is linked and healthy; migrations 001 through 004 are applied, the sole founder platform principal and exact local recovery callback are verified, and core PMS/finance remain local proposals. Recovery-email delivery remains gated by owned SMTP or temporary Supabase Team authorization.
- Client data: Riad Tifawt name, Ouarzazate location, and 12-unit inventory split (7 rooms, 5 suites) are authorized; guest PII, identity documents, payment data, and invented operational records remain prohibited
- Public/investor claims: limited to the verified claim ledger
- Brand/product name: working name only, not trademark-cleared
- Production launch date: not committed

Launch city: Ouarzazate. Client 1: Riad Tifawt. Next product action: complete its normal tenant onboarding path using only confirmed facts, then validate the web slice with the client. Unanswered legal, privacy, security, recovery, and production gates remain mandatory before guest data or deployment.
