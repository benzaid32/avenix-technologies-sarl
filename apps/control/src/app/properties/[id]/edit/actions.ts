"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireOperator } from "@/lib/control-plane";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type UpdatePropertyActionState = {
  status: "idle" | "invalid" | "conflict" | "verification_required" | "unavailable";
  message?: string;
};

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const categoryKeyPattern = /^[a-z0-9][a-z0-9:_-]{1,127}$/;

function hasControlCharacter(value: string) {
  return Array.from(value).some((character) => {
    const codePoint = character.codePointAt(0) ?? 0;
    return codePoint <= 31 || (codePoint >= 127 && codePoint <= 159);
  });
}

function textValue(formData: FormData, name: string) {
  const entry = formData.get(name);
  return typeof entry === "string" ? entry.trim().replace(/\s+/g, " ") : "";
}

function validName(value: string, maximumLength: number) {
  return value.length >= 1 && value.length <= maximumLength && !hasControlCharacter(value);
}

function parseCategories(formData: FormData) {
  const keys = formData.getAll("category_external_key");
  const names = formData.getAll("category_name");
  const counts = formData.getAll("category_count");
  if (
    keys.length !== names.length ||
    names.length !== counts.length ||
    names.length < 1 ||
    names.length > 20
  ) {
    return null;
  }

  const categories = names.map((nameEntry, index) => {
    const keyEntry = keys[index];
    const countEntry = counts[index];
    const externalKey = typeof keyEntry === "string" ? keyEntry.trim().toLowerCase() : "";
    const displayName = typeof nameEntry === "string" ? nameEntry.trim().replace(/\s+/g, " ") : "";
    const countText = typeof countEntry === "string" ? countEntry.trim() : "";
    const declaredUnitCount = /^\d{1,5}$/.test(countText) ? Number(countText) : 0;
    return {
      declared_unit_count: declaredUnitCount,
      display_name: displayName,
      external_key: externalKey,
    };
  });

  const total = categories.reduce((sum, category) => sum + category.declared_unit_count, 0);
  const uniqueKeys = new Set(categories.map((category) => category.external_key));
  const uniqueNames = new Set(
    categories.map((category) => category.display_name.toLocaleLowerCase()),
  );
  if (
    categories.some(
      (category) =>
        !categoryKeyPattern.test(category.external_key) ||
        !validName(category.display_name, 120) ||
        !Number.isSafeInteger(category.declared_unit_count) ||
        category.declared_unit_count < 1 ||
        category.declared_unit_count > 10_000,
    ) ||
    uniqueKeys.size !== categories.length ||
    uniqueNames.size !== categories.length ||
    total < 1 ||
    total > 10_000
  ) {
    return null;
  }

  return categories;
}

function isTimestamp(value: string) {
  return value.length <= 40 && !Number.isNaN(Date.parse(value));
}

function isConfirmedReceipt(data: unknown, requestId: string, propertyId: string) {
  if (!Array.isArray(data) || data.length !== 1 || !data[0] || typeof data[0] !== "object") {
    return false;
  }
  const receipt = data[0] as Record<string, unknown>;
  return (
    receipt.request_id === requestId &&
    receipt.property_id === propertyId &&
    (receipt.result_status === "updated" || receipt.result_status === "unchanged") &&
    typeof receipt.property_updated_at === "string" &&
    isTimestamp(receipt.property_updated_at) &&
    Number.isSafeInteger(receipt.declared_unit_count) &&
    Number(receipt.declared_unit_count) >= 1
  );
}

export async function updateProperty(
  _previousState: UpdatePropertyActionState,
  formData: FormData,
): Promise<UpdatePropertyActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "The command could not be verified." };
  }

  const requestId = textValue(formData, "request_id");
  const propertyId = textValue(formData, "property_id");
  const expectedUpdatedAt = textValue(formData, "expected_updated_at");
  const organizationName = textValue(formData, "organization_name");
  const propertyName = textValue(formData, "property_name");
  const city = textValue(formData, "city");
  const categories = parseCategories(formData);

  if (
    !uuidPattern.test(requestId) ||
    !uuidPattern.test(propertyId) ||
    !isTimestamp(expectedUpdatedAt) ||
    !validName(organizationName, 160) ||
    !validName(propertyName, 160) ||
    city !== "Ouarzazate" ||
    formData.get("facts_confirmed") !== "yes" ||
    !categories
  ) {
    return {
      status: "invalid",
      message: "Review every required property fact and the declared capacity.",
    };
  }

  const { operator, supabase } = await requireOperator();
  if (!operator.recentTotp) {
    return {
      status: "verification_required",
      message: "Your recent verification expired. Verify again, then save these facts.",
    };
  }
  const { data, error } = await supabase.rpc("control_update_onboarding_property", {
    category_declarations: categories,
    expected_property_updated_at: expectedUpdatedAt,
    organization_name: organizationName,
    property_city: city,
    property_name: propertyName,
    property_timezone_name: "Africa/Casablanca",
    request_identifier: requestId,
    target_property_id: propertyId,
  });

  if (error?.code === "40001") {
    return {
      status: "conflict",
      message:
        "This property changed after the page loaded. Reload it and review the latest facts.",
    };
  }
  if (error?.code === "22023" || error?.code === "22000" || error?.code === "23505") {
    return {
      status: "invalid",
      message: "The submitted facts are invalid or conflict with an existing category.",
    };
  }
  if (error?.code === "42501") {
    return {
      status: "verification_required",
      message: "Your Control verification is no longer valid. Verify again, then retry.",
    };
  }
  if (error?.code === "55000") {
    return {
      status: "unavailable",
      message:
        "This property has entered hotel operations. Capacity changes must now be made by its owner in the PMS.",
    };
  }
  if (error?.code === "PGRST202" || error?.code === "42883") {
    return {
      status: "unavailable",
      message: "Property editing has not been released in this environment. No change was made.",
    };
  }
  if (error || !isConfirmedReceipt(data, requestId, propertyId)) {
    return {
      status: "unavailable",
      message: "The property was not changed. No partial update was kept.",
    };
  }

  revalidatePath("/");
  revalidatePath(`/properties/${propertyId}`);
  redirect(`/properties/${propertyId}?updated=1`);
}
