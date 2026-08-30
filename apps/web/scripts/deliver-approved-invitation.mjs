import { createClient } from "@supabase/supabase-js";

const expectedProjectHostname = "sqdwouelegomxcodahak.supabase.co";
const nativeInviteRedirectPath = "/accept-invite#flow=invite";

function isUuid(value) {
  return (
    typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)
  );
}

function normalizeEmail(value) {
  if (typeof value !== "string") {
    return null;
  }

  const normalized = value.trim().toLowerCase();
  return normalized.length >= 3 &&
    normalized.length <= 254 &&
    !/[\r\n\s]/.test(normalized) &&
    /^[^@]+@[^@]+\.[^@]+$/.test(normalized)
    ? normalized
    : null;
}

function configuration() {
  const invitationId = process.env.AVENIX_APPROVED_INVITATION_ID?.trim();
  const approvedEmail = normalizeEmail(process.env.AVENIX_APPROVED_EMAIL);
  const secretKey = process.env.SUPABASE_SECRET_KEY?.trim();
  let projectUrl;
  let siteUrl;

  try {
    projectUrl = new URL(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "");
    siteUrl = new URL(process.env.AVENIX_SITE_URL ?? "");
  } catch {
    return null;
  }

  if (
    !isUuid(invitationId) ||
    !approvedEmail ||
    !secretKey?.startsWith("sb_secret_") ||
    secretKey.length < 32 ||
    /\s/.test(secretKey) ||
    projectUrl.protocol !== "https:" ||
    projectUrl.hostname !== expectedProjectHostname ||
    projectUrl.pathname !== "/" ||
    projectUrl.search !== "" ||
    projectUrl.hash !== "" ||
    siteUrl.protocol !== "https:" ||
    siteUrl.pathname !== "/" ||
    siteUrl.search !== "" ||
    siteUrl.hash !== ""
  ) {
    return null;
  }

  return {
    invitationId,
    approvedEmail,
    secretKey,
    projectUrl: projectUrl.origin,
    siteUrl,
  };
}

function firstRow(data) {
  return Array.isArray(data) && typeof data[0] === "object" && data[0] !== null ? data[0] : null;
}

async function reconcile(admin, attemptId) {
  const { data, error } = await admin.rpc("reconcile_existing_access_identity", {
    target_attempt_id: attemptId,
    request_identifier: crypto.randomUUID(),
  });
  const row = firstRow(data);

  if (
    error ||
    !row ||
    !["absent", "unconfirmed", "reconciled_existing", "reconciled_invited", "unavailable"].includes(
      row.resolution,
    )
  ) {
    return "unavailable";
  }

  return row.resolution;
}

async function recordFailure(admin, attemptId, reasonCode) {
  try {
    await admin.rpc("complete_access_invitation_delivery", {
      target_attempt_id: attemptId,
      reported_outcome: "failed_retryable",
      bound_auth_user_id: null,
      outcome_reason_code: reasonCode,
      request_identifier: crypto.randomUUID(),
    });
  } catch {
    // A later leased attempt closes stale evidence; nothing sensitive is logged.
  }
}

async function run() {
  const config = configuration();

  if (!config) {
    process.stderr.write("Delivery configuration is invalid or incomplete.\n");
    return 2;
  }

  const admin = createClient(config.projectUrl, config.secretKey, {
    auth: {
      autoRefreshToken: false,
      detectSessionInUrl: false,
      persistSession: false,
    },
  });
  let attemptId = null;

  try {
    const { data, error } = await admin.rpc("start_access_invitation_delivery", {
      target_invitation_id: config.invitationId,
      worker_identifier: crypto.randomUUID(),
      request_identifier: crypto.randomUUID(),
    });
    const attempt = firstRow(data);

    if (error || !attempt) {
      return 3;
    }

    if (attempt.already_completed === true) {
      if (attempt.completion_outcome === "sent") {
        process.stdout.write("DELIVERY_SENT\n");
        return 0;
      }

      if (attempt.completion_outcome === "reconciled_existing") {
        process.stdout.write("IDENTITY_RECONCILED_NO_EMAIL_SENT\n");
        return 0;
      }

      if (attempt.completion_outcome === "reconciled_invited") {
        process.stdout.write("IDENTITY_INVITE_RECOVERED\n");
        return 0;
      }

      return 3;
    }

    if (
      !isUuid(attempt.attempt_id) ||
      attempt.invitation_id !== config.invitationId ||
      normalizeEmail(attempt.delivery_email) !== config.approvedEmail
    ) {
      return 3;
    }

    attemptId = attempt.attempt_id;
    const existingIdentity = await reconcile(admin, attemptId);

    if (existingIdentity === "reconciled_existing") {
      process.stdout.write("IDENTITY_RECONCILED_NO_EMAIL_SENT\n");
      return 0;
    }

    if (existingIdentity === "reconciled_invited") {
      process.stdout.write("IDENTITY_INVITE_RECOVERED\n");
      return 0;
    }

    if (existingIdentity === "unavailable") {
      return 3;
    }

    const redirectTo = new URL(nativeInviteRedirectPath, config.siteUrl).toString();
    const { data: inviteResult, error: inviteError } = await admin.auth.admin.inviteUserByEmail(
      config.approvedEmail,
      { redirectTo },
    );
    const invitedUser = inviteResult?.user;

    if (
      !inviteError &&
      invitedUser &&
      isUuid(invitedUser.id) &&
      normalizeEmail(invitedUser.email) === config.approvedEmail
    ) {
      const { data: completionData, error: completionError } = await admin.rpc(
        "complete_access_invitation_delivery",
        {
          target_attempt_id: attemptId,
          reported_outcome: "sent",
          bound_auth_user_id: invitedUser.id,
          outcome_reason_code: null,
          request_identifier: crypto.randomUUID(),
        },
      );
      const completion = firstRow(completionData);

      if (
        !completionError &&
        completion?.delivery_status === "bound" &&
        completion.auth_user_id === invitedUser.id
      ) {
        process.stdout.write("DELIVERY_SENT\n");
        return 0;
      }

      return 3;
    }

    const afterFailure = await reconcile(admin, attemptId);

    if (afterFailure === "reconciled_existing") {
      process.stdout.write("IDENTITY_RECONCILED_NO_EMAIL_SENT\n");
      return 0;
    }

    if (afterFailure === "reconciled_invited") {
      process.stdout.write("IDENTITY_INVITE_RECOVERED\n");
      return 0;
    }

    if (afterFailure !== "unavailable") {
      await recordFailure(
        admin,
        attemptId,
        afterFailure === "unconfirmed"
          ? "delivery.existing_identity_unconfirmed"
          : "delivery.auth_invite_failed",
      );
    }

    return 3;
  } catch {
    if (attemptId) {
      await recordFailure(admin, attemptId, "delivery.worker_interrupted");
    }

    return 3;
  }
}

const exitCode = await run();

if (exitCode !== 0) {
  process.stderr.write("Delivery did not complete; inspect redacted database audit evidence.\n");
}

process.exitCode = exitCode;
