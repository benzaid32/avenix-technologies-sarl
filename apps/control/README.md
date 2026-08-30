# Avenix Control

Internal client-onboarding control plane. It is a separate Next.js workspace and must be deployed on a separate origin from the hotel PMS.

## Purpose

- list existing client tenant shells using minimized onboarding metadata;
- show verified property and declared-inventory facts;
- authorize and deliver the initial hotel-owner invitation;
- show the resulting owner-access state without exposing the recipient address;
- record append-only platform audit evidence; the detailed audit read view remains gated.

The application never provides standing access to hotel guest, reservation, finance, compliance, or identity-document records.

Release 1 supports the existing Riad Tifawt tenant shell and a reviewed generic property-creation workflow for independent, single-property clients. The workflow remains unavailable on a hosted environment until migration 005 is independently approved and applied there.

## Local development

Copy `.env.example` to `.env.local`, provide the pinned project's publishable key and server-only secret key, and run:

```powershell
corepack pnpm --filter @avenix/control dev
```

Local URL: `http://localhost:3100`.

## Founder access and recovery

The control interface is English-only. Hotel-facing applications maintain their separate English/French localization contract.

- The founder identity is bound by Auth user UUID in `app_private.control_platform_owners`; it is not trusted from an email environment variable.
- `AVENIX_CONTROL_SITE_URL` is the one exact control origin. Hosted Auth must allow only the matching HTTPS callback `/auth/callback?flow=recovery` in production.
- `AVENIX_PMS_SITE_URL` is the exact hotel-PMS origin used for owner invitation callbacks.
- `SUPABASE_SECRET_KEY` is used only by the server-only invitation worker. Keep it in protected runtime configuration; never place it in source, logs, a browser bundle, or any `NEXT_PUBLIC_` variable.
- `NEXT_PUBLIC_AVENIX_CONTROL_TURNSTILE_SITE_KEY` is the public Cloudflare Turnstile widget key. The matching secret belongs only in Supabase Auth's CAPTCHA configuration, never in this app.
- Password recovery deliberately returns the same result for known and unknown addresses. The hosted Auth PKCE code is single-use, and the callback accepts only the exact founder identity on the pinned control origin.
- Local development does not require CAPTCHA. Production fails closed unless the Turnstile site key is present, and Supabase validates the token for both password sign-in and recovery.
- Configure and read back Turnstile enforcement, the password-recovery per-user cooldown, the project email quota, owned custom SMTP, exact redirect URLs, and short session limits before release. Verify the complete hosted reset flow, including rate-limit and CAPTCHA failures. Never insert directly into `auth.users` or store a conversational password.
- Global Auth sign-out revokes refresh-token sessions; existing access JWTs can remain valid until expiry. The UI does not claim immediate universal session closure, and short privileged-session limits remain a production gate.

The Release 1 founder account receives only the `platform_owner` control-plane role. Database triggers prevent that same Auth identity from receiving hotel membership. A hotel owner must use a separate Auth account.

## Operator workflow

1. The platform owner signs in with a password and verified TOTP.
2. Control lists client shells through metadata-only RPCs.
3. **Add Property** records customer-supplied organization, property, city, time-zone, declared-category, and evidence-reference facts.
4. A review step calls one recent-TOTP, idempotent database command that atomically creates the tenant shell, roles, exact permissions, and a dormant initial-owner capability.
5. From the resulting property page, the platform owner separately enters the address confirmed directly with the hotel owner.
6. A narrow, recent-TOTP database command creates the initial-owner authorization.
7. When the explicit invitation-delivery switch, custom SMTP, sending domain, and callback configuration have been verified, the trusted server worker reconciles an existing Auth identity or sends the Supabase invitation.
8. The hotel owner chooses a private password, enrolls TOTP, accepts access in the PMS, and then manages receptionist accounts there.

Property creation never creates an Auth identity or sends an email. Invitation delivery is disabled unless `AVENIX_OWNER_INVITATION_DELIVERY_ENABLED=true` and all trusted server configuration is present. Enabling the variable is an operational release action, not proof that SMTP delivery works.

The staffed three-person requester/reviewer/executor model remains a future control target, but ADR-CONTROL-002 supersedes it for the founder-operated Release 1. Shared credentials remain prohibited. Demonstration tenants may be created only in a separate non-production environment and must be labeled as synthetic demonstrations.

The UI fails closed until the forward control-plane migration, platform-owner principal, MFA, audited RPCs, and trusted worker configuration exist. Cloudflare API credentials are setup-time credentials and are not application runtime configuration.

Verification commands:

```powershell
corepack pnpm --filter @avenix/control lint
corepack pnpm --filter @avenix/control typecheck
corepack pnpm --filter @avenix/control test
corepack pnpm --filter @avenix/control build
corepack pnpm --filter @avenix/control exec playwright test
```

## Production gates

See `docs/11_CONTROL_PLANE_REFERENCE_LOCK.md`, `docs/12_CONTROL_PLANE_SECURITY.md`, and `docs/13_MULTI_TENANT_ONBOARDING_DATA_CONTRACT.md`. A build is not authorization to push a migration, change hosted Auth, create a client, send an invitation, deploy, or admit real data.
