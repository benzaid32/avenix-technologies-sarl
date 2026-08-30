# Cross-Application Verification

Cross-application contract, tenant-isolation, concurrency, recovery, and adversarial suites live here when behavior spans more than one package. App-owned tests stay beside the app.

Product code is not considered complete because a screen renders. Critical behavior requires traceable evidence at the real boundary: browser/mobile -> API -> authorization -> database/job -> user-visible result.

Current browser evidence is under `apps/web/tests-e2e`. It runs against real rendered routes at desktop and 390px mobile viewports and must not submit credentials, create users, or fabricate client operations. Database verification is split between read-only catalog checks, rollback-only synthetic `.invalid` tests, and explicit two-session concurrency checks under `supabase/verification` and `supabase/tests`.
