import "server-only";

import {
  assertPropertyWorkspaceSnapshot,
  isBoundedText,
  isSafeCount,
  isUuid,
  type PropertyWorkspaceSnapshot,
} from "@/lib/property-workspace-model";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export type {
  InventoryCategory,
  OperationalDatasetKey,
  OperationalDatasetState,
  PropertyWorkspaceSnapshot,
} from "@/lib/property-workspace-model";

export type AuthorizedWorkspace = {
  actor: {
    userId: string;
    canManageReception: boolean;
    permissions: readonly string[];
  };
  snapshot: PropertyWorkspaceSnapshot;
};

export type WorkspaceResolution =
  | { status: "authorized"; workspace: AuthorizedWorkspace }
  | { status: "no_access" | "multiple_properties" | "mfa_required" | "unavailable" };

function provenanceFromConfirmation(
  value: unknown,
): PropertyWorkspaceSnapshot["provenance"] | null {
  if (value === "confirmed_by_customer") {
    return { kind: "customer_confirmed", label: "Confirmé par le client" };
  }

  if (value === "pending_customer_confirmation") {
    return {
      kind: "customer_confirmation_pending",
      label: "Données reçues du fondateur · confirmation client requise",
    };
  }

  return null;
}

/**
 * Resolves the workspace from the authenticated actor. There is deliberately no
 * tenant fallback: identity, active membership, property assignment and RLS must
 * all agree before a property name or fact is returned.
 */
export async function resolveAuthorizedWorkspace(): Promise<WorkspaceResolution> {
  try {
    const supabase = await createSupabaseServerClient();
    const { data: claimsData, error: claimsError } = await supabase.auth.getClaims();
    const userId = claimsData?.claims?.sub;

    if (claimsError || !isUuid(userId)) {
      return { status: "no_access" };
    }

    if (claimsData?.claims?.aal !== "aal2") {
      return { status: "mfa_required" };
    }

    const { data: memberships, error: membershipError } = await supabase
      .from("organization_memberships")
      .select("organization_id, role_id")
      .eq("user_id", userId)
      .eq("membership_status", "active")
      .limit(2);

    if (membershipError) {
      return { status: "unavailable" };
    }

    if (!memberships || memberships.length === 0) {
      return { status: "no_access" };
    }

    if (memberships.length !== 1) {
      return { status: "multiple_properties" };
    }

    const membership = memberships[0];

    if (!membership || !isUuid(membership.organization_id) || !isUuid(membership.role_id)) {
      return { status: "unavailable" };
    }

    const { data: assignments, error: assignmentError } = await supabase
      .from("property_assignments")
      .select("organization_id, property_id")
      .eq("organization_id", membership.organization_id)
      .eq("user_id", userId)
      .limit(2);

    if (assignmentError) {
      return { status: "unavailable" };
    }

    if (!assignments || assignments.length === 0) {
      return { status: "no_access" };
    }

    if (assignments.length !== 1) {
      return { status: "multiple_properties" };
    }

    const assignment = assignments[0];

    if (
      !assignment ||
      assignment.organization_id !== membership.organization_id ||
      !isUuid(assignment.property_id)
    ) {
      return { status: "unavailable" };
    }

    const [propertyResult, categoryResult, permissionResult] = await Promise.all([
      supabase
        .from("properties")
        .select(
          "id, organization_id, onboarding_id, display_name, city, country_code, declared_unit_count",
        )
        .eq("organization_id", membership.organization_id)
        .eq("id", assignment.property_id)
        .maybeSingle(),
      supabase
        .from("unit_categories")
        .select("external_key, display_name, declared_unit_count, sort_order")
        .eq("organization_id", membership.organization_id)
        .eq("property_id", assignment.property_id)
        .eq("lifecycle_status", "active")
        .order("sort_order", { ascending: true }),
      supabase
        .from("organization_role_permissions")
        .select("permission_key")
        .eq("organization_id", membership.organization_id)
        .eq("role_id", membership.role_id),
    ]);

    if (propertyResult.error || categoryResult.error || permissionResult.error) {
      return { status: "unavailable" };
    }

    const property = propertyResult.data;
    const categories = categoryResult.data;
    const permissions = new Set(
      (permissionResult.data ?? [])
        .map((entry) => entry.permission_key)
        .filter((permission): permission is string => typeof permission === "string"),
    );

    if (
      !property ||
      !isUuid(property.id) ||
      !isUuid(property.organization_id) ||
      !isUuid(property.onboarding_id) ||
      property.organization_id !== membership.organization_id ||
      property.id !== assignment.property_id ||
      !isBoundedText(property.display_name, 160) ||
      !isBoundedText(property.city, 120) ||
      property.country_code !== "MA" ||
      !isSafeCount(property.declared_unit_count) ||
      !categories ||
      categories.length === 0 ||
      !permissions.has("property.read") ||
      !permissions.has("inventory.read")
    ) {
      return { status: "no_access" };
    }

    const { data: onboarding, error: onboardingError } = await supabase
      .from("organization_onboardings")
      .select("confirmation_status")
      .eq("organization_id", membership.organization_id)
      .eq("id", property.onboarding_id)
      .maybeSingle();

    const provenance = provenanceFromConfirmation(onboarding?.confirmation_status);

    if (onboardingError || !provenance) {
      return { status: "unavailable" };
    }

    const snapshot: PropertyWorkspaceSnapshot = {
      provenance,
      property: {
        id: property.id,
        organizationId: property.organization_id,
        name: property.display_name,
        city: property.city,
        countryCode: "MA",
        inventory: {
          total: property.declared_unit_count,
          categories: categories.map((category) => ({
            key: category.external_key,
            label: category.display_name,
            count: category.declared_unit_count,
          })),
        },
      },
      datasets: [
        {
          key: "units",
          label: "Détail des unités",
          status: "summary_only",
          explanation:
            "La répartition est enregistrée, mais chaque unité doit encore être vérifiée individuellement.",
        },
        {
          key: "reservations",
          label: "Réservations",
          status: "not_loaded",
          explanation: "Aucun dossier de réservation vérifié n’est chargé dans cet espace.",
        },
        {
          key: "housekeeping",
          label: "État des chambres",
          status: "not_loaded",
          explanation: "Aucun état de préparation vérifié n’est chargé dans cet espace.",
        },
        {
          key: "compliance",
          label: "Conformité",
          status: "not_loaded",
          explanation:
            "Aucun dossier voyageur ou export réglementaire n’est chargé dans cet espace.",
        },
      ],
    };

    assertPropertyWorkspaceSnapshot(snapshot);

    return {
      status: "authorized",
      workspace: {
        actor: {
          userId,
          canManageReception: permissions.has("membership.reception.manage"),
          permissions: [...permissions].sort(),
        },
        snapshot,
      },
    };
  } catch {
    return { status: "unavailable" };
  }
}
