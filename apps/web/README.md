# Avenix Web

Status: active web-first implementation; not approved for production deployment or guest data.

This app is the operator-facing web surface for Avenix Desk. The current vertical slice covers
invitation-only authentication, MFA, actor-derived property access, the Riad Tifawt onboarding
workspace, and owner-only reception-team access management.

## Current property evidence

The workspace contains only four founder-supplied onboarding facts awaiting customer confirmation:

- Riad Tifawt is in Ouarzazate;
- the declared inventory is 12 accommodation units;
- 7 are declared as rooms;
- 5 are declared as suites.

No unit labels, bookings, guests, occupancy, revenue, alerts, staff accounts, or compliance progress
are fabricated. Unavailable operational datasets render as `not_loaded`, never as a verified empty
or successful result.

## Routes

| Route | Access | Purpose |
| --- | --- | --- |
| `/login` | Public | Individual account sign-in |
| `/forgot-password` | Public | Generic, non-enumerating recovery request |
| `/auth/confirm` | Public | Scanner-safe recovery confirmation |
| `/accept-invite` | Public | Scanner-safe invitation confirmation |
| `/set-password` | Signed in | New password setup |
| `/mfa` | Signed in | TOTP enrollment or challenge |
| `/` | Assigned user at AAL2 | Property onboarding workspace |
| `/calendar` | Assigned user at AAL2 | Calendar boundary with honest unavailable states |
| `/team` | Owner at AAL2 | Invite, suspend, reactivate, or revoke reception access |

There is no public sign-up route. Tenant and property selection never come from an email address,
URL parameter, or hard-coded property fallback.

## Authorization model

`src/lib/property-workspace.ts` resolves the current actor from verified Supabase claims, then loads
an active organization membership, one active property assignment, and explicit permissions. It
fails closed for missing, ambiguous, invalid, or unavailable data. Protected pages are dynamic and
use private, no-store responses.

The owner-only team feature is enforced twice:

1. the server-rendered navigation and route require `membership.reception.manage`;
2. every mutation calls a database RPC that rechecks AAL2, owner role, organization, property,
   permission, lifecycle state, and target role before writing an audit event.

The browser never receives the Supabase secret key. Routine property reads use the user's session;
the server-only admin client is isolated to invitation email delivery. Raw invitation claims and
passwords are never stored in application tables or source files.

Removing a receptionist means revoking authorization while preserving audit history. It is not a
hard delete. Reception users cannot grant themselves or others owner access.

## Supabase state

The reviewed database work remains an unapplied proposal:

- `supabase/proposals/001_initial_tenancy.sql` — tenant, property, inventory, RBAC, and audit base;
- `supabase/proposals/002_reception_access_lifecycle.sql` — invitation and reception-access lifecycle;
- `supabase/verification/` — structural and adversarial verification scripts.

Local `supabase/config.toml` is a development configuration, not evidence of hosted settings. The
hosted project, SMTP, redirect allowlist, Auth controls, migrations, and two-tenant tests must be
verified before any real account is invited.

Required environment values are documented in `.env.example`. Keep real values in ignored local or
deployment secret stores.

## Design direction

The interface follows `docs/06_DESIGN_REFERENCE_LOCK.md`: a calm, compact command desk with a cool
near-white canvas, dark ink, restrained teal actions, visible labels, thin dividers, and no invented
metrics, decorative hotel imagery, gradients, testimonial panels, or security theatre.

Authentication is a single narrow column. Labels remain visible; errors receive focus and use
generic wording; password controls allow paste and password managers; all primary targets are at
least 44 pixels; reduced-motion and forced-colors behavior is included.

## Local verification

From the workspace root:

```powershell
corepack pnpm --filter @avenix/web lint
corepack pnpm --filter @avenix/web typecheck
corepack pnpm --filter @avenix/web test
corepack pnpm --filter @avenix/web build
```

Before pilot approval, also verify the rendered auth and owner flows at 320, 768, and 1440 pixels,
200% zoom, keyboard-only operation, password-manager autofill, reduced motion, and Windows forced
colors. Database approval additionally requires successful rollback-only verification against the
intended non-production Supabase branch and an independent two-tenant negative test suite.

## Launch blockers

- hosted Supabase Auth and database state have not been inspected from this workspace;
- the schema proposals have not been applied or executed against Postgres;
- production domain, SMTP identity, privacy/retention decisions, recovery authority, and external
  isolation testing are not yet approved;
- no real owner or staff account may be created from a password disclosed in chat or committed data.
