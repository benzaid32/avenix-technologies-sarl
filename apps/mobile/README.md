# Project Avenix Mobile

Status: **synthetic Release 0 scaffold; not a production application**  
Platform choice: React Native + Expo Router  
Current product priority: the web reception application remains first

This folder establishes the future mobile application's route, feature, and design boundaries without pretending that native mobile is already part of the controlled hotel pilot. It contains no backend client, authentication, persistent storage, analytics, OCR, camera access, production identifiers, credentials, or real hotel/guest data.

`Avenix` is a working codename only. The public application name, package identifiers, domains, signing accounts, and store listings must wait for company formation and professional brand clearance.

## Product role

The mobile application is a focused owner/manager companion for short, high-confidence checks while away from the front desk. It is not a phone-sized copy of the room calendar and it is not an alternative transactional authority.

The eventual mobile MVP is expected to support:

1. A concise view of arrivals, departures, room readiness, and operational exceptions.
2. A clearly qualified STDN **preparation** status. Generated, uploaded, submitted, and accepted are always separate states.
3. An action queue that routes an owner to the exact problem without exposing guest identity in common views or notifications.
4. Read-only reservation and property summaries using the minimum data required for the task.
5. Secure session/device management, privileged MFA, revocation, and auditable step-up before any future high-risk action.

That scope requires pilot evidence and a signed decision before implementation. The current screens use deterministic synthetic fixtures only.

## Explicit non-goals

- No reservation, room-allocation, invoice, payment, guest, or compliance mutation.
- No passport/CIN fields, document images, OCR, camera, photo-library, or file permissions.
- No STDN/DGSN login, credential storage, upload, submission, scraping, or automation.
- No offline replica or queued write model.
- No OTA/channel-manager, booking engine, WhatsApp, payment, or card-data integration.
- No mock login that could be mistaken for implemented authentication.
- No production analytics, crash reporting, push notifications, deep links, or over-the-air release channel.
- No iOS bundle identifier, Android package name, EAS project, store account, or signing configuration.

## Reference-locked direction

This scaffold applies the workspace's `Calm Command Desk` direction in `docs/06_DESIGN_REFERENCE_LOCK.md`:

- light, cool-neutral operational canvas;
- dark, readable ink and thin borders;
- one deep-teal accent reserved for selection and primary navigation;
- red/amber/green/blue used only for semantic state and always paired with text;
- restrained 6–8px geometry and almost no shadow;
- information rows and dividers instead of a dashboard made of decorative cards;
- 44px minimum touch targets and visible pressed states;
- role-specific lists on a phone instead of a squeezed room-by-date matrix;
- an explicit operational pulse for connectivity, save state, outstanding work, and export readiness.

Typography currently uses the native system face so the scaffold has no unreviewed font binary. Noto Sans and Noto Sans Arabic remain the proposed multilingual product faces; both must be bundled, measured, and tested before a high-fidelity release. French copy is provisional. Arabic content and legal/operational translations require accountable human review and full RTL usability testing.

### Mobile decision ledger

| Decision | Source | Reason |
|---|---|---|
| Three text-labeled tabs | Phone task constraint + Refero craft rules | Keeps the primary destinations explicit; avoids unfamiliar icon-only navigation |
| Today is the entry route | Calm Command Desk reference lock | Owners need present exceptions before historical reports |
| Action rows, not metric-card grids | Anti-AI-slop craft gate | Rows scan faster and retain a clear relationship between state and next step |
| No guest names in fixtures or common views | Security/privacy baseline | Demonstrates data minimization before a real data contract exists |
| No fake login or backend adapter | Evidence rules | A visual shell must not be presented as shipped security or connectivity |
| Light-only prototype | Reference lock | Dark mode needs its own researched palette and field validation, not automatic inversion |

## Route map

```text
src/app/
├── _layout.tsx              Root native stack and status-bar policy
├── +not-found.tsx           Safe unknown-route recovery
├── (tabs)/
│   ├── _layout.tsx          Today / Operations / Settings tabs
│   ├── index.tsx            Synthetic owner pulse and action queue
│   ├── operations.tsx       Definitions and operational status rows
│   └── settings.tsx         Honest security/device readiness state
└── action/
    └── [id].tsx             Synthetic action explanation; no mutation
```

## Source structure

```text
apps/mobile/
├── app.json                 Expo Router plugin, scheme, typed-route flag
├── expo-env.d.ts            Expo-generated TypeScript declarations hook
├── package.json             SDK 57-compatible runtime manifest
├── tsconfig.json            Strict TypeScript and `@/` source alias
└── src/
    ├── app/                 File-system routes only
    ├── components/          Accessible, product-specific presentation primitives
    ├── data/                Deterministic synthetic fixtures
    ├── i18n/                Provisional copy boundary; no fake Arabic translations
    ├── theme/               Semantic visual tokens
    └── types/               Domain-free mobile view models
```

Routes compose components; they do not own security, networking, persistence, or business rules. A future API layer must expose narrowly authorized, tenant-scoped view models rather than raw database tables. A future shared package may hold reviewed contracts, but this scaffold does not create or guess those contracts.

The project-lead-supplied mobile artwork is now app-owned under `assets/`. It remains intentionally disconnected from Expo configuration and routes while the mobile product is deferred; relocation does not make its onboarding or export imagery a shipped feature.

## Toolchain baseline

The manifest is pinned to the official Expo SDK 57 default-template family checked on 2026-08-13. Expo recommends file-based routes under `src/app`, `expo-router/entry`, the Router config plugin, and typed routes. See the [Expo Router introduction](https://docs.expo.dev/router/introduction/) and [manual installation guide](https://docs.expo.dev/router/installation/).

No dependency installation was performed while creating this scaffold. Once the repository's root package manager and lockfile policy are decided:

```bash
# Run through the root workspace command once it exists.
# Do not create a second, app-local lockfile.
<workspace-package-manager> install
<workspace-package-manager> --filter @avenix/mobile typecheck
<workspace-package-manager> --filter @avenix/mobile start
```

SDK 57 may require a development build during its transition period; Expo Go must not be treated as the production execution environment.

## Security implementation contract

Before connecting any API or accepting real data, the mobile track needs an approved threat/data-flow update covering:

- tenant and property membership derived server-side, never trusted from a client-supplied identifier;
- secure token storage in platform-protected storage, never plain AsyncStorage;
- owner/admin MFA, short/session-appropriate lifetime, inactivity locking, device/session visibility, revocation, and recovery;
- step-up authentication for every future export, role, finance, bulk-data, or historical correction action;
- server authorization for actor, tenant, property, role, resource, action, and record state on every request;
- response minimization, masking, screenshot/task-switcher handling, and notification redaction;
- no production PII in logs, analytics, crash reports, traces, screenshots, agent prompts, or support tools;
- certificate/network transport policy based on a reviewed mobile threat model, with bounded retries and no sensitive error bodies;
- explicit cache classification, encryption, device-bound keys, TTL, remote revocation, and lost-device response before persistence exists;
- dependency review, SBOM, signed builds, protected signing keys, staged rollout, rollback, and update-channel ownership.

Row-level security may provide defense in depth but is never the mobile authorization boundary. No client receives a service-role credential or broad sensitive-table CRUD.

## Definition of ready for implementation

The mobile application stays deferred until the founder approves its product boundary and pilot evidence identifies recurring mobile-only jobs. Before the first real vertical slice, record:

- signed personas and role/resource/action matrix;
- approved mobile view-model/API contract;
- threat model and privacy/data-flow review;
- session, secure-storage, device, notification, and redaction decisions;
- French terminology validation and Arabic/RTL plan;
- rendered iOS and Android reference targets tested with owners;
- accessibility acceptance criteria, including screen reader, text scaling, contrast, reduced motion, and 44px targets;
- unit, component, navigation, authorization, privacy, and end-to-end test plan;
- build signing, CI/CD, dependency, SBOM, release, rollback, and incident ownership.

## Scaffold verification

With dependencies installed through the future root workspace, the minimum local checks are:

```bash
<workspace-package-manager> --filter @avenix/mobile typecheck
<workspace-package-manager> --filter @avenix/mobile doctor
```

Rendered validation must cover at least a small Android phone, a current iPhone size, 200% text scaling, French copy expansion, RTL layout, screen reader order, reduced motion, offline/error states, and interrupted navigation. Passing TypeScript alone does not make this product, security, or accessibility complete.
