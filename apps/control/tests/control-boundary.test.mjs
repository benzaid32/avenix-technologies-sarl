import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const appRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const repoRoot = resolve(appRoot, "..", "..");

function readFromApp(path) {
  return readFileSync(join(appRoot, path), "utf8");
}

function readFromRepo(path) {
  return readFileSync(join(repoRoot, path), "utf8");
}

test("Control owns and consistently renders its required brand assets", () => {
  const brand = readFromApp("src/components/brand-lockup.tsx");
  const surfaces = [
    "src/components/control-shell.tsx",
    "src/app/login/page.tsx",
    "src/app/forgot-password/page.tsx",
    "src/app/mfa/page.tsx",
    "src/app/reset-password/page.tsx",
  ].map(readFromApp);
  const unavailable = readFromApp("src/app/service-unavailable/page.tsx");

  assert.match(brand, /logo-horizontal-ink\.png/);
  for (const surface of surfaces) assert.match(surface, /BrandLockup/);
  assert.doesNotMatch(`${brand}\n${surfaces.join("\n")}`, /wordmark-mark/);
  assert.match(unavailable, /state-connection-unavailable\.png/);
  assert.match(unavailable, /control-state-illustration/);
  assert.equal(existsSync(join(appRoot, "src/app/favicon.ico")), true);
  assert.equal(existsSync(join(appRoot, "src/app/icon.png")), true);
  assert.equal(existsSync(join(appRoot, "src/app/apple-icon.png")), true);
  assert.equal(existsSync(join(appRoot, "src/app/icon.svg")), false);
});

test("public configuration is pinned and privileged configuration stays server-only", () => {
  const config = readFromApp("src/lib/supabase/config.ts");
  const admin = readFromApp("src/lib/supabase/admin.ts");
  const envExample = readFromApp(".env.example");

  assert.match(config, /sqdwouelegomxcodahak/);
  assert.match(config, /sb_publishable_/);
  assert.match(config, /sb_secret_/);
  assert.match(config, /name: "avenix-control-auth"/);
  assert.match(admin, /import "server-only"/);
  assert.match(envExample, /^SUPABASE_SECRET_KEY=/m);
  assert.doesNotMatch(envExample, /NEXT_PUBLIC_SUPABASE_SECRET_KEY/);
  assert.doesNotMatch(envExample, /AVENIX_CONTROL_OWNER_EMAIL/);
  assert.doesNotMatch(envExample, /[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i);
});

test("production sign-in sends a Turnstile token to Supabase Auth", () => {
  const action = readFromApp("src/app/login/actions.ts");
  const page = readFromApp("src/app/login/page.tsx");
  const form = readFromApp("src/app/login/login-form.tsx");
  const widget = readFromApp("src/components/control-turnstile.tsx");

  assert.match(action, /cf-turnstile-response/);
  assert.match(action, /options:\s*\{ captchaToken \}/);
  assert.match(action, /isControlCaptchaRequired/);
  assert.match(page, /loginAvailable/);
  assert.match(form, /action="control-sign-in"/);
  assert.match(widget, /render=explicit/);
  assert.match(widget, /turnstile\?\.reset/);
  assert.match(action, /redirect\(requiresMfa \? "\/mfa" : "\/"\)/);
});

test("password recovery is non-enumerating and database-bound", () => {
  const request = readFromApp("src/app/forgot-password/actions.ts");
  const callback = readFromApp("src/app/auth/callback/route.ts");
  const reset = readFromApp("src/app/reset-password/actions.ts");

  assert.match(request, /resetPasswordForEmail/);
  assert.match(request, /control_recovery_target_is_owner/);
  assert.match(request, /captchaToken/);
  assert.match(request, /If this address is eligible/);
  assert.match(callback, /exchangeCodeForSession/);
  assert.match(callback, /control_recovery_identity_is_owner/);
  assert.match(reset, /control_recovery_identity_can_reset/);
  assert.match(reset, /signOut\(\{ scope: "global" \}\)/);
  assert.doesNotMatch(`${request}\n${callback}\n${reset}`, /boite412|AVENIX_CONTROL_OWNER_EMAIL/i);
});

test("the control read adapter exposes metadata RPCs, not hotel operations", () => {
  const adapter = readFromApp("src/lib/control-plane.ts");
  assert.match(adapter, /control_operator_context/);
  assert.match(adapter, /control_list_properties/);
  assert.match(adapter, /control_get_property/);
  assert.doesNotMatch(
    adapter,
    /from\(["'](?:guests|reservations|payments|folios|identity_documents)/,
  );
  assert.doesNotMatch(adapter, /recipient_email|delivery_email/);
});

test("owner delivery is a trusted server workflow and never creates a password", () => {
  const worker = readFromApp("src/lib/owner-invitation-delivery.ts");
  const action = readFromApp("src/app/properties/[id]/actions.ts");

  assert.match(worker, /import "server-only"/);
  assert.match(worker, /inviteUserByEmail/);
  assert.match(worker, /reconcile_existing_access_identity/);
  assert.match(worker, /complete_access_invitation_delivery/);
  assert.match(worker, /isOwnerInvitationDeliveryEnabled/);
  assert.doesNotMatch(worker, /console\.(?:log|error|warn)/);
  assert.doesNotMatch(worker, /password\s*:/i);
  assert.match(action, /control_prepare_initial_owner_access/);
  assert.match(action, /operator\.recentTotp/);
  assert.match(action, /ownerEmailConfirmation !== ownerEmail/);
  assert.match(action, /Use a separate email account for the hotel owner/);
});

test("founder migration separates platform and hotel identities", () => {
  const migration = readFromRepo("supabase/migrations/20260826000004_founder_control_plane.sql");

  assert.match(migration, /create table app_private\.control_platform_owners/);
  assert.match(migration, /control_platform_owners_one_active_uq/);
  assert.match(migration, /organization_memberships_separate_from_platform_owner/);
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /auth\.mfa_factors/);
  assert.match(migration, /factor\.status = 'verified'/);
  assert.match(migration, /app_private\.has_recent_totp_step_up\(600\)/);
  assert.match(migration, /select authorization_result\.\*/);
  assert.match(migration, /as authorization_result;/);
  assert.doesNotMatch(migration, /select authorization\.\*/);
  assert.match(migration, /create or replace function public\.control_recovery_target_is_owner/);
  assert.match(migration, /control_recovery_target_is_owner\(text\)[\s\S]*to service_role/);
  assert.match(migration, /create or replace function app_private\.has_recent_control_recovery/);
  assert.match(migration, /method_reference\.entry ->> 'method' = 'recovery'/);
  assert.match(migration, /control_recovery_identity_can_reset/);
  assert.match(
    migration,
    /alter table app_private\.control_platform_owners force row level security/,
  );
  assert.match(
    migration,
    /grant execute on function public\.control_operator_context\(\) to authenticated/,
  );
  assert.match(
    migration,
    /grant execute on function public\.control_start_initial_owner_delivery_for_property[\s\S]*to service_role/,
  );
  assert.match(migration, /organization\.external_key = 'riad-tifawt'/);
  assert.match(migration, /property\.external_key = 'riad-tifawt-ouarzazate'/);
});

test("founder registration operation is digest-bound without embedded PII", () => {
  const operation = readFromRepo(
    "supabase/operations/006_register_sole_founder_platform_owner.sql",
  );
  const preflight = readFromRepo(
    "supabase/verification/030_founder_control_remote_preflight.verify.sql",
  );

  assert.match(operation, /select count\(\*\) from auth\.users/);
  assert.match(operation, /register_control_platform_owner/);
  assert.match(operation, /10989fdced6525d20b477468458a77902cfcc48970c44c37993e94c22de442b7/);
  assert.match(operation, /extensions\.digest/);
  assert.match(operation, /Expected at least one verified TOTP factor/);
  assert.match(operation, /hotel_membership_count/);
  assert.doesNotMatch(operation, /[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i);
  assert.match(preflight, /10989fdced6525d20b477468458a77902cfcc48970c44c37993e94c22de442b7/);
  assert.match(preflight, /factor\.user_id = target_user_id/);
  assert.doesNotMatch(preflight, /[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i);
});

test("property creation is reviewed, server-authorized, and separate from invitation delivery", () => {
  const page = readFromApp("src/app/properties/new/page.tsx");
  const form = readFromApp("src/app/properties/new/new-property-form.tsx");
  const action = readFromApp("src/app/properties/new/actions.ts");
  const detail = readFromApp("src/app/properties/[id]/page.tsx");
  const registry = readFromApp("src/components/property-work-queue.tsx");

  assert.match(page, /requireOperator/);
  assert.match(registry, /href="\/properties\/new"/);
  assert.match(form, /Final review/);
  assert.match(form, /No owner account or invitation will be created/);
  assert.match(form, /Create property/);
  assert.match(form, /source_acknowledged/);
  assert.match(form, /provided by the property owner or an/);
  assert.match(form, /command reference are recorded/);
  assert.doesNotMatch(form, /name="evidence_reference"|meeting-YYYY-MM-DD|Evidence reference/);
  assert.doesNotMatch(detail, /Evidence reference:/);
  assert.doesNotMatch(form, /owner_email|recipient_email|password/);
  assert.match(action, /hasTrustedMutationOrigin/);
  assert.match(action, /requireOperator/);
  assert.doesNotMatch(
    `${page}\n${form}\n${action}`,
    /recentTotp|refreshPropertyVerification|challengeAndVerify|verification_required|authenticator code/,
  );
  assert.match(action, /`operator-intake:\$\{requestId\}`/);
  assert.doesNotMatch(action, /textValue\(formData, "evidence_reference"\)/);
  assert.doesNotMatch(
    `${form}\n${action}`,
    /Sign in again before (?:the final|creating a property)/,
  );
  assert.match(action, /control_create_property_shell/);
  assert.match(action, /property_timezone_name: "Africa\/Casablanca"/);
  assert.doesNotMatch(action, /inviteUserByEmail|SUPABASE_SECRET_KEY/);
});

test("sign-out expires every Control cookie without clearing the PMS session", () => {
  const route = readFromApp("src/app/auth/sign-out/route.ts");
  const proxy = readFromApp("src/lib/supabase/proxy.ts");

  assert.match(proxy, /"\/auth\/sign-out"/);
  assert.match(route, /hasTrustedMutationOrigin/);
  assert.match(route, /sec-fetch-site/);
  assert.match(route, /request\.nextUrl\.origin === configuredUrl\.origin/);
  assert.match(route, /signOut\(\{ scope: "local" \}\)/);
  assert.match(route, /request\.cookies\.getAll\(\)/);
  assert.match(route, /name\.startsWith\(`\$\{baseName\}\.`\)/);
  assert.match(route, /name\.startsWith\(`\$\{baseName\}-`\)/);
  assert.match(route, /maxAge: 0/);
  assert.doesNotMatch(route, /avenix-pms-auth/);
});

test("generic property onboarding migration is tenant-bound and deny-by-default", () => {
  const migration = readFromRepo(
    "supabase/migrations/20260827000005_generic_property_onboarding.sql",
  );
  const propertyCommandStart = migration.indexOf(
    "create or replace function public.control_create_property_shell",
  );
  const propertyCommandEnd = migration.indexOf(
    "alter function public.control_create_property_shell",
    propertyCommandStart,
  );
  const propertyCommand = migration.slice(propertyCommandStart, propertyCommandEnd);

  assert.match(migration, /create table app_private\.control_property_create_receipts/);
  assert.match(migration, /control_property_create_receipts_append_only/);
  assert.match(migration, /control_property_create_receipts_no_truncate/);
  assert.match(migration, /force row level security/);
  assert.match(migration, /create or replace function public\.control_create_property_shell/);
  assert.match(propertyCommand, /app_private\.is_aal2\(\)/);
  assert.match(propertyCommand, /app_private\.is_active_control_platform_owner/);
  assert.doesNotMatch(propertyCommand, /app_private\.has_recent_totp_step_up\(600\)/);
  assert.match(propertyCommand, /operator-intake:/);
  assert.match(propertyCommand, /request_identifier::text/);
  assert.match(migration, /app_private\.has_recent_totp_step_up\(600\)/);
  assert.match(migration, /pg_advisory_xact_lock/);
  assert.match(migration, /app_private\.authorize_initial_owner_for_property/);
  assert.match(migration, /membership\.reception\.manage/);
  assert.match(
    migration,
    /grant execute on function public\.control_create_property_shell[\s\S]*to authenticated/,
  );
  assert.doesNotMatch(migration, /inviteUserByEmail|recipient_email\s+text/);
  assert.doesNotMatch(migration, /organization\.external_key = 'riad-tifawt'/);
});

test("property corrections are full-page, audited, and limited to pre-operations facts", () => {
  const migration = readFromRepo(
    "supabase/migrations/20260828000006_property_profile_and_capacity_changes.sql",
  );
  const page = readFromApp("src/app/properties/[id]/edit/page.tsx");
  const form = readFromApp("src/app/properties/[id]/edit/edit-property-form.tsx");
  const action = readFromApp("src/app/properties/[id]/edit/actions.ts");
  const detail = readFromApp("src/app/properties/[id]/page.tsx");

  assert.match(page, /requireOperator/);
  assert.match(page, /lifecycleStatus !== "onboarding"/);
  assert.match(page, /operator\.recentTotp/);
  assert.match(page, /\/mfa\?returnTo=/);
  assert.match(detail, /\/properties\/\$\{property\.propertyId\}\/edit/);
  assert.match(form, /Subscription basis/);
  assert.match(form, /Pricing and charging are not enabled/);
  assert.match(form, /facts_confirmed/);
  assert.match(action, /hasTrustedMutationOrigin/);
  assert.match(action, /operator\.recentTotp/);
  assert.match(action, /verification_required/);
  assert.match(action, /control_update_onboarding_property/);
  assert.match(action, /expected_property_updated_at/);
  assert.match(action, /PGRST202/);
  assert.match(action, /Property editing has not been released in this environment/);
  assert.doesNotMatch(`${page}\n${form}\n${action}`, /authenticator code|challengeAndVerify/);
  assert.match(migration, /property_record\.updated_at <> expected_property_updated_at/);
  assert.match(migration, /app_private\.has_recent_totp_step_up\(600\)/);
  assert.match(migration, /property_record\.lifecycle_status <> 'onboarding'/);
  assert.match(migration, /from public\.units as unit/);
  assert.match(migration, /from public\.organization_memberships as membership/);
  assert.match(migration, /control_property_profile_change_receipts_append_only/);
  assert.match(migration, /control\.property_profile\.correct/);
  assert.match(migration, /set constraints[\s\S]*properties_inventory_total_check/);
});

test("MFA return paths are limited to Control property correction routes", () => {
  const helper = readFromApp("src/lib/mfa-return.ts");
  const page = readFromApp("src/app/mfa/page.tsx");
  const action = readFromApp("src/app/mfa/actions.ts");

  assert.match(helper, /propertyEditPath/);
  assert.match(helper, /\/properties/);
  assert.doesNotMatch(helper, /https?:/);
  assert.match(page, /safeMfaReturnTo/);
  assert.match(action, /safeMfaReturnTo/);
});

test("stale AAL2 property editing presents a fresh verified-factor challenge", async () => {
  const helperUrl = new URL("../src/lib/mfa-return.ts", import.meta.url);
  const { mustPresentMfaChallenge, safeMfaReturnTo } = await import(helperUrl.href);
  const editPath = "/properties/018f4f76-9a3b-7c21-8d45-123456789abc/edit";

  assert.equal(safeMfaReturnTo(editPath), editPath);
  assert.equal(mustPresentMfaChallenge("aal2", editPath), true);
  assert.equal(mustPresentMfaChallenge("aal2", "/"), false);
  assert.equal(mustPresentMfaChallenge("aal1", editPath), true);
  assert.equal(mustPresentMfaChallenge("aal2", "/reset-password", true), false);

  const page = readFromApp("src/app/mfa/page.tsx");
  assert.match(page, /mustPresentMfaChallenge/);
  assert.match(page, /else if \(!presentChallenge\)/);
  assert.doesNotMatch(page, /else if \(assurance\.currentLevel === "aal2"\)/);
});

test("Control and PMS use distinct cookies on shared localhost", () => {
  const controlConfig = readFromApp("src/lib/supabase/config.ts");
  const pmsConfig = readFromRepo("apps/web/src/lib/supabase/config.ts");
  assert.match(controlConfig, /name: "avenix-control-auth"/);
  assert.match(pmsConfig, /name: "avenix-pms-auth"/);
});

test("privileged pages are protected by restrictive response policy", () => {
  const proxy = readFromApp("src/lib/supabase/proxy.ts");
  const nextConfig = readFromApp("next.config.ts");

  assert.match(proxy, /frame-ancestors 'none'/);
  assert.match(proxy, /form-action 'self'/);
  assert.match(proxy, /frame-src https:\/\/challenges\.cloudflare\.com/);
  assert.match(proxy, /Cache-Control", "private, no-store"/);
  assert.match(nextConfig, /X-Frame-Options", value: "DENY"/);
  assert.match(nextConfig, /X-Robots-Tag/);
});

test("TOTP enrollment accepts a bounded Supabase SVG data URL and trims trailing whitespace", () => {
  const mfa = readFromApp("src/app/mfa/actions.ts");
  assert.match(mfa, /512 \* 1024/);
  assert.match(mfa, /startsWith\("data:image\/svg\+xml"\)/);
  assert.match(mfa, /qr_code\.trimEnd\(\)/);
  assert.match(mfa, /challengeAndVerify/);
});
