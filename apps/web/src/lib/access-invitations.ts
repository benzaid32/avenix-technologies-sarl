import "server-only";

import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { getAvenixSiteUrl } from "@/lib/supabase/config";
import type { createSupabaseServerClient } from "@/lib/supabase/server";

type ServerSupabaseClient = Awaited<ReturnType<typeof createSupabaseServerClient>>;

type PendingAccessAcceptance = "accepted" | "none" | "unavailable";
type ExistingIdentityResolution =
  | "absent"
  | "unconfirmed"
  | "reconciled_existing"
  | "reconciled_invited"
  | "unavailable";

export type AccessInvitationDeliveryResult =
  | "sent"
  | "reconciled_existing"
  | "reconciled_invited"
  | "unavailable";

const nativeInviteRedirectPath = "/accept-invite#flow=invite";

function isUuid(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)
  );
}

function normalizeEmail(value: unknown) {
  if (typeof value !== "string") {
    return null;
  }

  const normalized = value.trim().toLowerCase();

  if (
    normalized.length < 3 ||
    normalized.length > 254 ||
    /[\r\n\s]/.test(normalized) ||
    !/^[^@]+@[^@]+\.[^@]+$/.test(normalized)
  ) {
    return null;
  }

  return normalized;
}

async function reconcileExistingIdentity(attemptId: string): Promise<ExistingIdentityResolution> {
  try {
    const admin = createSupabaseAdminClient();
    const { data, error } = await admin.rpc("reconcile_existing_access_identity", {
      target_attempt_id: attemptId,
      request_identifier: crypto.randomUUID(),
    });
    const result = Array.isArray(data) ? data[0] : null;

    if (error || typeof result !== "object" || result === null || !("resolution" in result)) {
      return "unavailable";
    }

    return result.resolution === "absent" ||
      result.resolution === "unconfirmed" ||
      result.resolution === "reconciled_existing" ||
      result.resolution === "reconciled_invited"
      ? result.resolution
      : "unavailable";
  } catch {
    return "unavailable";
  }
}

async function completeDeliveryFailure(
  attemptId: string,
  reasonCode: string,
  outcome: "failed_retryable" | "failed_terminal" = "failed_retryable",
) {
  try {
    const admin = createSupabaseAdminClient();
    await admin.rpc("complete_access_invitation_delivery", {
      target_attempt_id: attemptId,
      reported_outcome: outcome,
      bound_auth_user_id: null,
      outcome_reason_code: reasonCode,
      request_identifier: crypto.randomUUID(),
    });
  } catch {
    // A later trusted worker closes an unresolved attempt after its lease. No
    // recipient, bearer, or provider error is written to application logs.
  }
}

async function completeSentDelivery(attemptId: string, userId: string) {
  const admin = createSupabaseAdminClient();
  const { data, error } = await admin.rpc("complete_access_invitation_delivery", {
    target_attempt_id: attemptId,
    reported_outcome: "sent",
    bound_auth_user_id: userId,
    outcome_reason_code: null,
    request_identifier: crypto.randomUUID(),
  });
  const result = Array.isArray(data) ? data[0] : null;

  return (
    !error &&
    typeof result === "object" &&
    result !== null &&
    "delivery_status" in result &&
    result.delivery_status === "bound" &&
    "auth_user_id" in result &&
    result.auth_user_id === userId
  );
}

/**
 * Delivers an invitation already approved by a recently stepped-up owner.
 * Owner-created requests are resolved to their private invitation only inside
 * the service-role RPC, so the owner-facing create response is never an
 * identity-history oracle. Initial-owner operations use the invitation UUID.
 */
export async function deliverApprovedAccessInvitation(
  approvedRequestId: string,
  approvedEmail: string,
): Promise<AccessInvitationDeliveryResult> {
  const normalizedApprovedEmail = normalizeEmail(approvedEmail);
  const siteUrl = getAvenixSiteUrl();
  let leasedAttemptId: string | null = null;

  if (!isUuid(approvedRequestId) || !normalizedApprovedEmail || !siteUrl) {
    return "unavailable";
  }

  try {
    const admin = createSupabaseAdminClient();
    const { data, error } = await admin.rpc("start_access_invitation_delivery_by_request", {
      invitation_create_request_id: approvedRequestId,
      worker_identifier: crypto.randomUUID(),
      request_identifier: crypto.randomUUID(),
    });
    const attempt = Array.isArray(data) ? data[0] : null;

    if (error || typeof attempt !== "object" || attempt === null) {
      return "unavailable";
    }

    if ("already_completed" in attempt && attempt.already_completed === true) {
      if ("completion_outcome" in attempt && attempt.completion_outcome === "reconciled_existing") {
        return "reconciled_existing";
      }

      if ("completion_outcome" in attempt && attempt.completion_outcome === "reconciled_invited") {
        return "reconciled_invited";
      }

      return "completion_outcome" in attempt && attempt.completion_outcome === "sent"
        ? "sent"
        : "unavailable";
    }

    if (
      !("attempt_id" in attempt) ||
      !isUuid(attempt.attempt_id) ||
      !("invitation_id" in attempt) ||
      !isUuid(attempt.invitation_id) ||
      !("delivery_email" in attempt) ||
      normalizeEmail(attempt.delivery_email) !== normalizedApprovedEmail ||
      !("lease_expires_at" in attempt) ||
      typeof attempt.lease_expires_at !== "string" ||
      Number.isNaN(Date.parse(attempt.lease_expires_at))
    ) {
      return "unavailable";
    }

    const activeAttemptId = attempt.attempt_id;
    leasedAttemptId = activeAttemptId;
    const existingIdentity = await reconcileExistingIdentity(activeAttemptId);

    if (existingIdentity === "reconciled_existing") {
      return "reconciled_existing";
    }

    if (existingIdentity === "reconciled_invited") {
      return "reconciled_invited";
    }

    if (existingIdentity === "unavailable") {
      return "unavailable";
    }

    const redirectTo = new URL(nativeInviteRedirectPath, siteUrl).toString();
    const { data: invitationResult, error: invitationError } =
      await admin.auth.admin.inviteUserByEmail(normalizedApprovedEmail, { redirectTo });
    const invitedUser = invitationResult?.user;

    if (
      !invitationError &&
      invitedUser &&
      isUuid(invitedUser.id) &&
      normalizeEmail(invitedUser.email) === normalizedApprovedEmail
    ) {
      return (await completeSentDelivery(activeAttemptId, invitedUser.id)) ? "sent" : "unavailable";
    }

    // The provider may have committed a user before returning an ambiguous
    // failure. A fresh atomic lookup resolves that race before any retry.
    const reconciledAfterFailure = await reconcileExistingIdentity(activeAttemptId);

    if (reconciledAfterFailure === "reconciled_existing") {
      return "reconciled_existing";
    }

    if (reconciledAfterFailure === "reconciled_invited") {
      return "reconciled_invited";
    }

    if (reconciledAfterFailure !== "unavailable") {
      await completeDeliveryFailure(
        activeAttemptId,
        reconciledAfterFailure === "unconfirmed"
          ? "delivery.existing_identity_unconfirmed"
          : "delivery.auth_invite_failed",
      );
    }

    return "unavailable";
  } catch {
    if (leasedAttemptId) {
      await completeDeliveryFailure(leasedAttemptId, "delivery.worker_interrupted");
    }

    return "unavailable";
  }
}

/**
 * Resumes activation from the signed-in actor alone. No URL bearer,
 * cookie, tenant identifier, or role is accepted from the browser.
 */
export async function acceptPendingAccessInvitation(
  supabase: ServerSupabaseClient,
): Promise<PendingAccessAcceptance> {
  try {
    const { data, error } = await supabase.rpc("accept_pending_access_invitation", {
      request_identifier: crypto.randomUUID(),
    });
    const result = Array.isArray(data) ? data[0] : null;

    if (error || typeof result !== "object" || result === null || !("accepted" in result)) {
      return "unavailable";
    }

    return result.accepted === true ? "accepted" : "none";
  } catch {
    return "unavailable";
  }
}
