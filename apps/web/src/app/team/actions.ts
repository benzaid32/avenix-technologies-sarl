"use server";

import { revalidatePath } from "next/cache";
import { deliverApprovedAccessInvitation } from "@/lib/access-invitations";
import { resolveAuthorizedWorkspace } from "@/lib/property-workspace";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type TeamActionState = {
  status: "idle" | "accepted" | "invalid" | "step_up_required" | "unavailable";
  message?: string;
};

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

  const email = value.trim().toLowerCase();

  if (
    email.length < 3 ||
    email.length > 254 ||
    /[\r\n\s]/.test(email) ||
    !/^[^@]+@[^@]+\.[^@]+$/.test(email)
  ) {
    return null;
  }

  return email;
}

async function requireOwnerWorkspace() {
  if (!(await hasTrustedMutationOrigin())) {
    return null;
  }

  const resolution = await resolveAuthorizedWorkspace();

  if (resolution.status !== "authorized" || !resolution.workspace.actor.canManageReception) {
    return null;
  }

  return resolution.workspace;
}

function hasRecentTotpStepUp(claims: unknown) {
  if (typeof claims !== "object" || claims === null || !("amr" in claims)) {
    return false;
  }

  const methods = (claims as { amr?: unknown }).amr;
  if (!Array.isArray(methods)) {
    return false;
  }

  const now = Date.now() / 1000;
  return methods.some((method) => {
    if (typeof method !== "object" || method === null) {
      return false;
    }

    const candidate = method as { method?: unknown; timestamp?: unknown };
    return (
      candidate.method === "totp" &&
      typeof candidate.timestamp === "number" &&
      candidate.timestamp <= now + 60 &&
      candidate.timestamp >= now - 600
    );
  });
}

async function createRecentStepUpClient() {
  const supabase = await createSupabaseServerClient();
  const { data, error } = await supabase.auth.getClaims();

  if (error || !hasRecentTotpStepUp(data?.claims)) {
    return null;
  }

  return supabase;
}

function stepUpRequired(): TeamActionState {
  return {
    status: "step_up_required",
    message: "Vérifiez de nouveau votre code d’authentification avant cette action sensible.",
  };
}

export async function inviteReceptionist(
  _previousState: TeamActionState,
  formData: FormData,
): Promise<TeamActionState> {
  const email = normalizeEmail(formData.get("email"));

  if (!email) {
    return {
      status: "invalid",
      message: "Saisissez une adresse e-mail professionnelle valide.",
    };
  }

  const workspace = await requireOwnerWorkspace();
  if (!workspace) {
    return {
      status: "unavailable",
      message: "L’invitation ne peut pas être envoyée maintenant. Réessayez plus tard.",
    };
  }

  try {
    const supabase = await createRecentStepUpClient();
    if (!supabase) {
      return stepUpRequired();
    }

    const requestIdentifier = crypto.randomUUID();
    const { data, error } = await supabase.rpc("create_reception_invitation", {
      target_organization_id: workspace.snapshot.property.organizationId,
      target_property_id: workspace.snapshot.property.id,
      invitee_email: email,
      request_identifier: requestIdentifier,
    });

    const request = Array.isArray(data) ? data[0] : null;

    if (
      error ||
      !request ||
      typeof request !== "object" ||
      !("request_id" in request) ||
      request.request_id !== requestIdentifier ||
      !("request_status" in request) ||
      request.request_status !== "received"
    ) {
      return {
        status: "unavailable",
        message: "L’invitation ne peut pas être envoyée maintenant. Réessayez plus tard.",
      };
    }

    await deliverApprovedAccessInvitation(requestIdentifier, email);

    revalidatePath("/team");
    return {
      status: "accepted",
      message:
        "Demande enregistrée. Si cet accès peut être créé, la personne recevra les instructions d’activation.",
    };
  } catch {
    return {
      status: "unavailable",
      message: "L’invitation ne peut pas être envoyée maintenant. Réessayez plus tard.",
    };
  }
}

export async function manageReceptionistAccess(
  _previousState: TeamActionState,
  formData: FormData,
): Promise<TeamActionState> {
  const targetUserId = formData.get("user_id");
  const requestedAction = formData.get("requested_action");
  const allowedActions = new Set(["suspend", "reactivate", "revoke"]);

  if (
    !isUuid(targetUserId) ||
    typeof requestedAction !== "string" ||
    !allowedActions.has(requestedAction)
  ) {
    return { status: "invalid", message: "Cette demande n’est pas valide." };
  }

  const workspace = await requireOwnerWorkspace();

  if (!workspace || workspace.actor.userId === targetUserId) {
    return {
      status: "unavailable",
      message: "L’accès ne peut pas être modifié maintenant.",
    };
  }

  const reasons = {
    suspend: "owner_temporary_suspension",
    reactivate: "owner_reactivation",
    revoke: "owner_access_revocation",
  } as const;

  try {
    const supabase = await createRecentStepUpClient();
    if (!supabase) {
      return stepUpRequired();
    }

    const { error } = await supabase.rpc("manage_receptionist_access", {
      target_organization_id: workspace.snapshot.property.organizationId,
      target_property_id: workspace.snapshot.property.id,
      target_user_id: targetUserId,
      requested_action: requestedAction,
      action_reason: reasons[requestedAction as keyof typeof reasons],
      request_identifier: crypto.randomUUID(),
    });

    if (error) {
      return {
        status: "unavailable",
        message: "L’accès ne peut pas être modifié maintenant.",
      };
    }

    revalidatePath("/team");
    return { status: "accepted", message: "L’accès a été mis à jour." };
  } catch {
    return {
      status: "unavailable",
      message: "L’accès ne peut pas être modifié maintenant.",
    };
  }
}

export async function revokeReceptionInvitation(
  _previousState: TeamActionState,
  formData: FormData,
): Promise<TeamActionState> {
  const invitationId = formData.get("invitation_id");

  if (!isUuid(invitationId)) {
    return { status: "invalid", message: "Cette invitation n’est pas valide." };
  }

  const workspace = await requireOwnerWorkspace();

  if (!workspace) {
    return {
      status: "unavailable",
      message: "L’invitation ne peut pas être annulée maintenant.",
    };
  }

  try {
    const supabase = await createRecentStepUpClient();
    if (!supabase) {
      return stepUpRequired();
    }

    const { error } = await supabase.rpc("revoke_reception_invitation", {
      target_invitation_id: invitationId,
      revocation_reason: "owner_cancelled",
      request_identifier: crypto.randomUUID(),
    });

    if (error) {
      return {
        status: "unavailable",
        message: "L’invitation ne peut pas être annulée maintenant.",
      };
    }

    revalidatePath("/team");
    return { status: "accepted", message: "L’invitation a été annulée." };
  } catch {
    return {
      status: "unavailable",
      message: "L’invitation ne peut pas être annulée maintenant.",
    };
  }
}
