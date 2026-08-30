import "server-only";

import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import {
  getPmsSiteUrl,
  getSupabaseAdminConfig,
  isOwnerInvitationDeliveryEnabled,
} from "@/lib/supabase/config";

export type OwnerDeliveryResult = "sent" | "linked" | "pending" | "unavailable";

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

function firstRow(data: unknown): Record<string, unknown> | null {
  return Array.isArray(data) && data.length === 1 && data[0] && typeof data[0] === "object"
    ? (data[0] as Record<string, unknown>)
    : null;
}

function normalizedEmail(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const normalized = value.trim().toLowerCase();
  return normalized.length >= 3 &&
    normalized.length <= 254 &&
    !/[\s\r\n]/.test(normalized) &&
    /^[^@]+@[^@]+\.[^@]+$/.test(normalized)
    ? normalized
    : null;
}

export function isOwnerDeliveryConfigured() {
  return Boolean(isOwnerInvitationDeliveryEnabled() && getSupabaseAdminConfig() && getPmsSiteUrl());
}

async function reconcile(
  admin: ReturnType<typeof createSupabaseAdminClient>,
  attemptId: string,
): Promise<"absent" | "unconfirmed" | "linked" | "unavailable"> {
  const { data, error } = await admin.rpc("reconcile_existing_access_identity", {
    target_attempt_id: attemptId,
    request_identifier: crypto.randomUUID(),
  });
  const row = firstRow(data);
  if (error || !row || typeof row.resolution !== "string") return "unavailable";
  if (row.resolution === "reconciled_existing" || row.resolution === "reconciled_invited") {
    return "linked";
  }
  if (row.resolution === "absent" || row.resolution === "unconfirmed") return row.resolution;
  return "unavailable";
}

async function recordRetryableFailure(
  admin: ReturnType<typeof createSupabaseAdminClient>,
  attemptId: string,
  reasonCode: string,
) {
  try {
    await admin.rpc("complete_access_invitation_delivery", {
      target_attempt_id: attemptId,
      reported_outcome: "failed_retryable",
      bound_auth_user_id: null,
      outcome_reason_code: reasonCode,
      request_identifier: crypto.randomUUID(),
    });
  } catch {
    // The next worker lease closes an interrupted attempt. No sensitive value is logged.
  }
}

export async function deliverInitialOwnerForProperty(
  propertyId: string,
): Promise<OwnerDeliveryResult> {
  const siteUrl = getPmsSiteUrl();
  if (!uuidPattern.test(propertyId) || !siteUrl || !isOwnerDeliveryConfigured()) {
    return "unavailable";
  }

  const admin = createSupabaseAdminClient();
  let attemptId: string | null = null;

  try {
    const { data, error } = await admin.rpc("control_start_initial_owner_delivery_for_property", {
      target_property_id: propertyId,
      worker_identifier: crypto.randomUUID(),
      delivery_request_identifier: crypto.randomUUID(),
    });
    const attempt = firstRow(data);
    if (error || !attempt) return "unavailable";

    if (attempt.already_completed === true) {
      if (attempt.completion_outcome === "sent") return "sent";
      if (
        attempt.completion_outcome === "reconciled_existing" ||
        attempt.completion_outcome === "reconciled_invited" ||
        attempt.completion_outcome === "bound"
      ) {
        return "linked";
      }
      return "unavailable";
    }

    const deliveryEmail = normalizedEmail(attempt.delivery_email);
    if (!uuidPattern.test(String(attempt.attempt_id)) || !deliveryEmail) return "unavailable";
    attemptId = String(attempt.attempt_id);

    const existingIdentity = await reconcile(admin, attemptId);
    if (existingIdentity === "linked") return "linked";
    if (existingIdentity === "unavailable") return "unavailable";

    const redirectTo = new URL("/accept-invite#flow=invite", siteUrl).toString();
    const { data: inviteResult, error: inviteError } = await admin.auth.admin.inviteUserByEmail(
      deliveryEmail,
      { redirectTo },
    );
    const invitedUser = inviteResult?.user;

    if (
      !inviteError &&
      invitedUser &&
      uuidPattern.test(invitedUser.id) &&
      normalizedEmail(invitedUser.email) === deliveryEmail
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
        return "sent";
      }
      return "unavailable";
    }

    const recoveredIdentity = await reconcile(admin, attemptId);
    if (recoveredIdentity === "linked") return "linked";
    if (recoveredIdentity !== "unavailable") {
      await recordRetryableFailure(
        admin,
        attemptId,
        recoveredIdentity === "unconfirmed"
          ? "delivery.existing_identity_unconfirmed"
          : "delivery.auth_invite_failed",
      );
      return "pending";
    }
    return "unavailable";
  } catch {
    if (attemptId) {
      await recordRetryableFailure(admin, attemptId, "delivery.worker_interrupted");
    }
    return "unavailable";
  }
}
