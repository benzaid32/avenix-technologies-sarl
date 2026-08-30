# Avenix landing

Bilingual French/English public introduction for the working Avenix hospitality product direction.

## Run locally

From the repository root:

```powershell
corepack pnpm install --offline
corepack pnpm dev:landing
```

Open `http://localhost:3200` (redirects to French), `/fr`, or `/en`.

## Configuration

| Variable | Purpose | Default |
| --- | --- | --- |
| `AVENIX_PMS_SITE_URL` | HTTPS URL for the client sign-in action | `http://localhost:3000/login` in development; hidden in production when absent |
| `AVENIX_PUBLIC_INDEXING` | Enables search indexing only after publication and brand clearance | disabled |

Do not put personal email addresses, credentials, analytics identifiers, or backend secrets in this application. It has no data-collection form and no browser-side environment variables.

## Claims and assets

The page describes front-desk workflows, the current product direction, and invitation-led access. Internal release scope and exclusions remain in the governed product record rather than the public page. It does not claim production readiness or legal compliance. See [DESIGN_REFERENCE_LOCK.md](./DESIGN_REFERENCE_LOCK.md) for the reference, copy, and asset decisions.

The original supplied asset pack is preserved in `avenix-landing-assets/`. Only the reviewed subset copied into `src/assets/` is imported at runtime.

The light footer supergraphic uses `src/assets/brand/logo-horizontal-ink-trimmed.png`, a transparent-margin crop of the unchanged supplied dark logo. It is decorative in the page because the accessible corporate lockup already identifies the company. The brand generator deterministically produces both ink and reverse transparent trims alongside the corporate exports.

## Corporate footer lockup

The primary Avenix logo is unchanged. The corporate footer signature extends the supplied artwork with the legal company line `TECHNOLOGIES SARL` and is available under `src/assets/corporate/` as:

- reverse artwork for dark backgrounds;
- dark artwork for light backgrounds and documents;
- compact reverse and dark artwork for small footer placements;
- black monochrome artwork for invoices and device labels;
- standalone SVG and transparent PNG exports of every variant.

Run `corepack pnpm --filter @avenix/landing assets:brand` from the repository root to regenerate all exports. The supplied logo master is PNG-only, so the standalone SVGs preserve that exact transparent artwork as an embedded image rather than approximating it with a redraw. Replace the embedded source when an approved vector master becomes available; do not alter the lockup geometry or create a second logo.
