import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import path from "node:path";
import test from "node:test";

const appRoot = path.resolve(import.meta.dirname, "..");

async function source(relativePath) {
  return readFile(path.join(appRoot, relativePath), "utf8");
}

test("owner team access is permission-derived and repeated at the server mutation boundary", async () => {
  const [workspace, teamPage, teamActions] = await Promise.all([
    source("src/lib/property-workspace.ts"),
    source("src/app/team/page.tsx"),
    source("src/app/team/actions.ts"),
  ]);

  assert.match(workspace, /permissions\.has\("membership\.reception\.manage"\)/);
  assert.match(teamPage, /!workspace\.actor\.canManageReception/);
  assert.match(teamActions, /!resolution\.workspace\.actor\.canManageReception/);
  assert.doesNotMatch(teamActions, /endsWith\([^)]*@/);
  assert.doesNotMatch(teamActions, /===\s*["'][^"']+@[^"']+["']/);
});

test("reception access uses audited lifecycle RPCs rather than hard deletion", async () => {
  const teamActions = await source("src/app/team/actions.ts");

  assert.match(teamActions, /create_reception_invitation/);
  assert.match(teamActions, /revoke_reception_invitation/);
  assert.match(teamActions, /manage_receptionist_access/);
  assert.doesNotMatch(teamActions, /\.delete\s*\(/);
  assert.doesNotMatch(teamActions, /deleteUser\s*\(/);
});

test("credential and invitation mutations require the trusted site origin", async () => {
  const files = await Promise.all([
    source("src/app/login/actions.ts"),
    source("src/app/forgot-password/actions.ts"),
    source("src/app/set-password/actions.ts"),
    source("src/app/mfa/actions.ts"),
    source("src/app/accept-invite/actions.ts"),
    source("src/app/auth/confirm/actions.ts"),
    source("src/app/team/actions.ts"),
  ]);

  for (const file of files) {
    assert.match(file, /hasTrustedMutationOrigin/);
  }
});

test("MFA enrollment normalizes the bounded vendor SVG before rendering", async () => {
  const action = await source("src/app/mfa/actions.ts");
  assert.match(action, /qr_code\.trimEnd\(\)/);
  assert.match(action, /value\.length <= 512 \* 1024/);
  assert.match(action, /\n\s+qrCode,\n/);
  assert.doesNotMatch(action, /qrCode:\s*data\.totp\.qr_code/);
});

test("native email bearer values stay in fragments and are POSTed after URL clearing", async () => {
  const [
    recoveryAction,
    recoveryTemplate,
    recoveryForm,
    invitationDelivery,
    inviteTemplate,
    inviteAction,
    inviteForm,
  ] = await Promise.all([
    source("src/app/forgot-password/actions.ts"),
    source("../../supabase/templates/recovery.html"),
    source("src/app/auth/confirm/confirm-recovery-form.tsx"),
    source("src/lib/access-invitations.ts"),
    source("../../supabase/templates/invite.html"),
    source("src/app/accept-invite/actions.ts"),
    source("src/app/accept-invite/accept-invite-form.tsx"),
  ]);

  assert.match(recoveryAction, /redirectUrl\.hash = "flow=recovery"/);
  assert.match(invitationDelivery, /nativeInviteRedirectPath = "\/accept-invite#flow=invite"/);
  assert.match(recoveryTemplate, /RedirectTo.*&amp;token_hash/);
  assert.match(inviteTemplate, /RedirectTo.*&amp;token_hash/);
  assert.doesNotMatch(recoveryAction, /verifyOtp/);
  assert.match(recoveryForm, /window\.location\.hash/);
  assert.match(recoveryForm, /window\.history\.replaceState/);
  assert.match(inviteForm, /window\.location\.hash/);
  assert.match(inviteForm, /window\.history\.replaceState/);
  assert.match(inviteForm, /parameters\.get\("flow"\) !== "invite"/);
  assert.match(inviteAction, /verifyOtp\(\{ token_hash: tokenHash, type: "invite" \}\)/);
  assert.doesNotMatch(inviteAction, /cookies\(\)|\.set\(/);
  assert.doesNotMatch(invitationDelivery, /claimToken|invitation_token|token_digest/);
  assert.doesNotMatch(inviteForm, /parameters\.get\("claim"\)|name="claim"/);
});

test("approved invitation delivery uses the service-only durable RPC contract", async () => {
  const [teamActions, invitationDelivery] = await Promise.all([
    source("src/app/team/actions.ts"),
    source("src/lib/access-invitations.ts"),
  ]);

  assert.match(teamActions, /invitee_email: email/);
  assert.doesNotMatch(teamActions, /email_fingerprint|token_digest|randomBytes|createHash/);
  assert.match(invitationDelivery, /start_access_invitation_delivery_by_request/);
  assert.match(invitationDelivery, /reconcile_existing_access_identity/);
  assert.match(invitationDelivery, /inviteUserByEmail/);
  assert.match(invitationDelivery, /complete_access_invitation_delivery/);
  assert.match(invitationDelivery, /reported_outcome: "sent"/);
  assert.doesNotMatch(invitationDelivery, /reported_outcome: "reconciled_existing"/);
  assert.doesNotMatch(invitationDelivery, /listUsers|maximumAuthUserPages|authUsersPageSize/);
  assert.doesNotMatch(invitationDelivery, /console\.|logger\./);
  assert.doesNotMatch(invitationDelivery, /return\s+\{[^}]*email/i);
});

test("delivery recovery remains truthful while the owner result stays generic", async () => {
  const [teamActions, invitationDelivery, ownerDeliveryOperation, ownerAuthorization] =
    await Promise.all([
      source("src/app/team/actions.ts"),
      source("src/lib/access-invitations.ts"),
      source("scripts/deliver-approved-invitation.mjs"),
      source("../../supabase/operations/001_authorize_initial_owner.psql"),
    ]);

  assert.match(invitationDelivery, /"reconciled_existing"/);
  assert.match(invitationDelivery, /"reconciled_invited"/);
  assert.doesNotMatch(teamActions, /delivery\s*===/);
  assert.match(teamActions, /Demande enregistrée/);
  assert.doesNotMatch(teamActions, /Invitation envoyée|Aucun e-mail n’a été envoyé/);
  assert.match(ownerDeliveryOperation, /IDENTITY_RECONCILED_NO_EMAIL_SENT/);
  assert.doesNotMatch(ownerDeliveryOperation, /console\.|logger\./);
  assert.doesNotMatch(
    ownerDeliveryOperation,
    /process\.(stdout|stderr)\.write\([^)]*(approvedEmail|AVENIX_APPROVED_EMAIL)/,
  );
  assert.match(ownerAuthorization, /\\set ON_ERROR_STOP on/);
  assert.match(ownerAuthorization, /owner_postcondition_verified_invitation_id/);
  assert.doesNotMatch(ownerAuthorization, /:'owner_email'::(?:text|varchar)\s+as\s+/i);
});

test("access maintenance has a redacted, project-pinned scheduler contract", async () => {
  const [maintenanceOperation, packageManifest] = await Promise.all([
    source("scripts/sweep-access-maintenance.mjs"),
    source("package.json"),
  ]);

  assert.match(
    maintenanceOperation,
    /expectedProjectHostname = "sqdwouelegomxcodahak\.supabase\.co"/,
  );
  assert.match(maintenanceOperation, /sweep_expired_access_invitations/);
  assert.match(maintenanceOperation, /request_identifier: crypto\.randomUUID\(\)/);
  assert.match(maintenanceOperation, /ACCESS_MAINTENANCE_OK/);
  assert.doesNotMatch(maintenanceOperation, /console\.|logger\.|JSON\.stringify/);
  assert.doesNotMatch(maintenanceOperation, /process\.stdout\.write\([^)]*data/);
  assert.match(packageManifest, /ops:sweep-access-maintenance/);
});

test("initial-owner recovery is explicit, audited, and verifies fingerprint cleanup", async () => {
  const [authorization, reset] = await Promise.all([
    source("../../supabase/operations/001_authorize_initial_owner.psql"),
    source("../../supabase/operations/002_reset_initial_owner_authorization.psql"),
  ]);

  assert.match(authorization, /authorize_initial_owner/);
  assert.match(authorization, /interval '31 minutes'/);
  assert.match(reset, /reset_initial_owner_authorization/);
  assert.match(reset, /authorized_email_fingerprint is null/);
  assert.match(reset, /membership\.owner\.authorization\.reset/);
  assert.match(reset, /bootstrap\.operator_recovery/);
  assert.doesNotMatch(reset, /owner_email|recipient_email/);
});

test("owner team mutations require a recent TOTP claim and expose a step-up path", async () => {
  const [teamActions, controls, mfaPage, mfaAction] = await Promise.all([
    source("src/app/team/actions.ts"),
    source("src/app/team/team-controls.tsx"),
    source("src/app/mfa/page.tsx"),
    source("src/app/mfa/actions.ts"),
  ]);

  assert.match(teamActions, /candidate\.method === "totp"/);
  assert.match(teamActions, /candidate\.timestamp >= now - 600/);
  assert.match(teamActions, /createRecentStepUpClient\(\)/);
  assert.match(controls, /\/mfa\?step_up=team/);
  assert.match(mfaPage, /parameters\.step_up === "team"/);
  assert.match(mfaAction, /requestedDestination === "\/team"/);
});

test("pending access acceptance is actor-bound and resumes after AAL2 authentication", async () => {
  const [accessInvitations, loginAction, passwordAction, mfaAction] = await Promise.all([
    source("src/lib/access-invitations.ts"),
    source("src/app/login/actions.ts"),
    source("src/app/set-password/actions.ts"),
    source("src/app/mfa/actions.ts"),
  ]);

  assert.match(accessInvitations, /accept_pending_access_invitation/);
  assert.match(accessInvitations, /request_identifier: crypto\.randomUUID\(\)/);
  assert.doesNotMatch(accessInvitations, /target_invitation_id.*accept_pending|invitation_token/);
  assert.match(loginAction, /acceptPendingAccessInvitation\(supabase\)/);
  assert.match(passwordAction, /acceptPendingAccessInvitation\(supabase\)/);
  assert.match(mfaAction, /acceptPendingAccessInvitation\(supabase\)/);
  assert.doesNotMatch(passwordAction, /invitationClaim|accept_reception_invitation/);
  assert.doesNotMatch(mfaAction, /invitationClaim|accept_reception_invitation/);
});

test("successful password setup redirects outside the provider error boundary", async () => {
  const passwordAction = await source("src/app/set-password/actions.ts");

  assert.match(passwordAction, /let destination = "\/mfa"/);
  assert.match(passwordAction, /redirect\(destination\);\s*\n}/);
  assert.doesNotMatch(passwordAction, /try\s*{[\s\S]*redirect\([^;]+;[\s\S]*}\s*catch/);
});

test("production scripts use a per-request nonce instead of unsafe-inline", async () => {
  const [proxy, nextConfig, layout] = await Promise.all([
    source("src/lib/supabase/proxy.ts"),
    source("next.config.ts"),
    source("src/app/layout.tsx"),
  ]);

  assert.match(proxy, /nonce-\$\{nonce\}/);
  assert.match(proxy, /strict-dynamic/);
  assert.match(proxy, /requestHeaders\.set\("Content-Security-Policy"/);
  assert.doesNotMatch(nextConfig, /script-src[^\n]*unsafe-inline/);
  assert.match(layout, /await connection\(\)/);
});
