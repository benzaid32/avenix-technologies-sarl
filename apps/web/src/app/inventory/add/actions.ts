"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { isUuid } from "@/lib/pms-model";
import { resolveAuthorizedWorkspace } from "@/lib/property-workspace";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type CapacityExpansionActionState = {
  status: "idle" | "invalid" | "conflict" | "unavailable";
  message?: string;
};

function boundedText(value: FormDataEntryValue | null, maximumLength: number) {
  if (typeof value !== "string") return null;
  const normalized = value.trim().replace(/\s+/g, " ");
  if (normalized.length < 1 || normalized.length > maximumLength) return null;
  if (Array.from(normalized).some((character) => (character.codePointAt(0) ?? 0) < 32)) return null;
  return normalized;
}

function isCapacityReceipt(data: unknown, propertyId: string, addedCount: number) {
  if (!data || typeof data !== "object" || Array.isArray(data)) return false;
  const receipt = data as Record<string, unknown>;
  const previousCount = Number(receipt.previous_unit_count);
  const currentCount = Number(receipt.current_unit_count);
  return (
    receipt.property_id === propertyId &&
    Number.isSafeInteger(previousCount) &&
    Number.isSafeInteger(receipt.added_unit_count) &&
    Number(receipt.added_unit_count) === addedCount &&
    Number.isSafeInteger(currentCount) &&
    currentCount === previousCount + addedCount &&
    Object.keys(receipt).length === 4
  );
}

export async function expandPropertyCapacity(
  _previousState: CapacityExpansionActionState,
  formData: FormData,
): Promise<CapacityExpansionActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "La commande n’a pas pu être vérifiée." };
  }

  const resolution = await resolveAuthorizedWorkspace();
  if (
    resolution.status !== "authorized" ||
    !resolution.workspace.actor.canManageReception ||
    !resolution.workspace.actor.permissions.includes("inventory.read")
  ) {
    return {
      status: "unavailable",
      message: "Seul le propriétaire actif peut ajouter des hébergements.",
    };
  }

  const requestId = formData.get("request_id");
  const labels = formData.getAll("display_label");
  const categoryKeys = formData.getAll("category_external_key");
  const allowedCategories = new Set(
    resolution.workspace.snapshot.property.inventory.categories.map((category) => category.key),
  );

  if (
    !isUuid(requestId) ||
    labels.length !== categoryKeys.length ||
    labels.length < 1 ||
    labels.length > 100 ||
    formData.get("capacity_confirmed") !== "yes"
  ) {
    return { status: "invalid", message: "Vérifiez chaque unité avant de continuer." };
  }

  const newUnits: Array<{ category_external_key: string; display_label: string }> = [];
  const normalizedLabels = new Set<string>();
  for (let index = 0; index < labels.length; index += 1) {
    const displayLabel = boundedText(labels[index] ?? null, 120);
    const categoryExternalKey = categoryKeys[index];
    if (
      !displayLabel ||
      typeof categoryExternalKey !== "string" ||
      !allowedCategories.has(categoryExternalKey) ||
      normalizedLabels.has(displayLabel.toLocaleLowerCase())
    ) {
      return {
        status: "invalid",
        message: "Chaque unité doit avoir un nom distinct et une catégorie existante.",
      };
    }
    normalizedLabels.add(displayLabel.toLocaleLowerCase());
    newUnits.push({ category_external_key: categoryExternalKey, display_label: displayLabel });
  }

  const propertyId = resolution.workspace.snapshot.property.id;
  const supabase = await createSupabaseServerClient();
  const { data, error } = await supabase.rpc("property_expand_inventory", {
    p_new_units: newUnits,
    p_request_identifier: requestId,
    p_target_property_id: propertyId,
  });

  if (error?.code === "23505") {
    return {
      status: "conflict",
      message:
        "Une unité porte déjà ce nom. Actualisez l’inventaire puis utilisez un nom distinct.",
    };
  }
  if (error?.code === "22023" || error?.code === "22000") {
    return {
      status: "invalid",
      message: "La capacité ou l’une des catégories n’est plus valide. Actualisez puis réessayez.",
    };
  }
  if (error?.code === "55000") {
    return {
      status: "unavailable",
      message:
        "L’ajout est temporairement indisponible. Aucun hébergement ni total n’a été modifié.",
    };
  }
  if (error?.code === "42501") {
    return {
      status: "unavailable",
      message: "L’établissement doit être actif et la commande doit venir de son propriétaire.",
    };
  }
  if (error || !isCapacityReceipt(data, propertyId, newUnits.length)) {
    return {
      status: "unavailable",
      message: "Aucune unité n’a été ajoutée. Réessayez après avoir actualisé la page.",
    };
  }

  revalidatePath("/");
  revalidatePath("/inventory");
  revalidatePath("/inventory/add");
  redirect(`/inventory/add?added=${newUnits.length}`);
}
