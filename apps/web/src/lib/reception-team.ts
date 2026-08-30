import "server-only";

import type { AuthorizedWorkspace } from "@/lib/property-workspace";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export type ReceptionTeamMember = {
  userId: string;
  emailHint: string;
  status: "active" | "suspended" | "revoked";
  createdAt: string;
  updatedAt: string;
};

export type ReceptionTeamResolution =
  | { status: "loaded"; members: readonly ReceptionTeamMember[] }
  | { status: "forbidden" | "unavailable" };

export type ReceptionInvitation = {
  id: string;
  status: "pending" | "accepted" | "revoked" | "expired";
  createdAt: string;
  expiresAt: string;
};

export type ReceptionInvitationResolution =
  | { status: "loaded"; invitations: readonly ReceptionInvitation[] }
  | { status: "forbidden" | "unavailable" };

function isUuid(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)
  );
}

function isTimestamp(value: unknown): value is string {
  return typeof value === "string" && !Number.isNaN(Date.parse(value));
}

function isMemberStatus(value: unknown): value is ReceptionTeamMember["status"] {
  return value === "active" || value === "suspended" || value === "revoked";
}

function isInvitationStatus(value: unknown): value is ReceptionInvitation["status"] {
  return value === "pending" || value === "accepted" || value === "revoked" || value === "expired";
}

export async function loadReceptionTeam(
  workspace: AuthorizedWorkspace,
): Promise<ReceptionTeamResolution> {
  if (!workspace.actor.canManageReception) {
    return { status: "forbidden" };
  }

  try {
    const supabase = await createSupabaseServerClient();
    const { data, error } = await supabase.rpc("list_reception_team", {
      target_organization_id: workspace.snapshot.property.organizationId,
      target_property_id: workspace.snapshot.property.id,
      request_identifier: crypto.randomUUID(),
    });

    if (error || !Array.isArray(data)) {
      return { status: "unavailable" };
    }

    const members: ReceptionTeamMember[] = [];

    for (const value of data) {
      if (
        typeof value !== "object" ||
        value === null ||
        !("member_user_id" in value) ||
        !("member_email_hint" in value) ||
        !("membership_status" in value) ||
        !("membership_created_at" in value) ||
        !("membership_updated_at" in value) ||
        !isUuid(value.member_user_id) ||
        typeof value.member_email_hint !== "string" ||
        value.member_email_hint.length > 254 ||
        !isMemberStatus(value.membership_status) ||
        !isTimestamp(value.membership_created_at) ||
        !isTimestamp(value.membership_updated_at)
      ) {
        return { status: "unavailable" };
      }

      members.push({
        userId: value.member_user_id,
        emailHint: value.member_email_hint,
        status: value.membership_status,
        createdAt: value.membership_created_at,
        updatedAt: value.membership_updated_at,
      });
    }

    return { status: "loaded", members };
  } catch {
    return { status: "unavailable" };
  }
}

export async function loadReceptionInvitations(
  workspace: AuthorizedWorkspace,
): Promise<ReceptionInvitationResolution> {
  if (!workspace.actor.canManageReception) {
    return { status: "forbidden" };
  }

  try {
    const supabase = await createSupabaseServerClient();
    const { data, error } = await supabase.rpc("list_reception_invitations", {
      target_organization_id: workspace.snapshot.property.organizationId,
      target_property_id: workspace.snapshot.property.id,
      request_identifier: crypto.randomUUID(),
    });

    if (error || !Array.isArray(data)) {
      return { status: "unavailable" };
    }

    const invitations: ReceptionInvitation[] = [];

    for (const value of data) {
      if (
        typeof value !== "object" ||
        value === null ||
        !("invitation_id" in value) ||
        !("invitation_status" in value) ||
        !("invitation_created_at" in value) ||
        !("invitation_expires_at" in value) ||
        !isUuid(value.invitation_id) ||
        !isInvitationStatus(value.invitation_status) ||
        !isTimestamp(value.invitation_created_at) ||
        !isTimestamp(value.invitation_expires_at)
      ) {
        return { status: "unavailable" };
      }

      invitations.push({
        id: value.invitation_id,
        status: value.invitation_status,
        createdAt: value.invitation_created_at,
        expiresAt: value.invitation_expires_at,
      });
    }

    return { status: "loaded", invitations };
  } catch {
    return { status: "unavailable" };
  }
}
