<!-- BEGIN:nextjs-agent-rules -->

# This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev` — verify at `node_modules/next/dist/server/lib/generate-agent-files.js`. Removing it from a diff only re-creates the uncommitted change; committing it with your work keeps the tree clean.

<!-- END:nextjs-agent-rules -->

# Avenix Control rules

- This application is a separate privileged control plane, not a hotel PMS route.
- It may read onboarding/readiness metadata only. It must never query guest, reservation, finance, compliance, or identity-document data.
- Browser code receives only the Supabase publishable key and Turnstile site key. No secret/service credential may enter a client bundle.
- The Supabase secret key is restricted to the server-only owner-invitation worker and protected runtime configuration. It must never enter source, logs, error messages, or `NEXT_PUBLIC_*` variables.
- Every founder mutation uses an authenticated, narrow database command that re-authorizes the database-bound platform owner, MFA freshness, state, scope, and idempotency input.
- The platform-owner Auth identity must never receive hotel membership. Initial hotel owners use separate Auth identities.
- Release 1 may manage only the already-created Riad Tifawt shell. Generic property creation requires a separately reviewed slice.
- Real client creation, owner invitation, activation, demo reset, and production deployment remain explicitly gated by the root governance rules.
- UI state comes from the database or an honest empty/error state. Never hardcode client rows or success states.
