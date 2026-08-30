"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { requireOperator } from "@/lib/control-plane";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type CreatePropertyActionState = {
  status: "idle" | "invalid" | "unavailable";
  message?: string;
};

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const datePattern = /^\d{4}-\d{2}-\d{2}$/;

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

function todayInCasablanca() {
  const parts = new Intl.DateTimeFormat("en", {
    day: "2-digit",
    month: "2-digit",
    timeZone: "Africa/Casablanca",
    year: "numeric",
  }).formatToParts(new Date());
  const part = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((candidate) => candidate.type === type)?.value ?? "";
  return `${part("year")}-${part("month")}-${part("day")}`;
}

function validName(value: string, maximumLength: number) {
  return value.length >= 1 && value.length <= maximumLength && !hasControlCharacter(value);
}

function isCalendarDate(value: string) {
  if (!datePattern.test(value)) return false;
  const [yearText = "", monthText = "", dayText = ""] = value.split("-");
  const year = Number(yearText);
  const month = Number(monthText);
  const day = Number(dayText);
  const candidate = new Date(Date.UTC(year, month - 1, day));
  return (
    candidate.getUTCFullYear() === year &&
    candidate.getUTCMonth() === month - 1 &&
    candidate.getUTCDate() === day
  );
}

function parseCategories(formData: FormData) {
  const names = formData.getAll("category_name");
  const counts = formData.getAll("category_count");
  if (names.length !== counts.length || names.length < 1 || names.length > 20) return null;

  const categories = names.map((nameEntry, index) => {
    const countEntry = counts[index];
    const displayName = typeof nameEntry === "string" ? nameEntry.trim().replace(/\s+/g, " ") : "";
    const countText = typeof countEntry === "string" ? countEntry.trim() : "";
    const declaredUnitCount = /^\d{1,5}$/.test(countText) ? Number(countText) : 0;
    return {
      declared_unit_count: declaredUnitCount,
      display_name: displayName,
      external_key: `category-${String(index + 1).padStart(3, "0")}`,
    };
  });

  const total = categories.reduce((sum, category) => sum + category.declared_unit_count, 0);
  const uniqueNames = new Set(
    categories.map((category) => category.display_name.toLocaleLowerCase()),
  );
  if (
    categories.some(
      (category) =>
        !validName(category.display_name, 120) ||
        !Number.isSafeInteger(category.declared_unit_count) ||
        category.declared_unit_count < 1 ||
        category.declared_unit_count > 10_000,
    ) ||
    uniqueNames.size !== categories.length ||
    total < 1 ||
    total > 10_000
  ) {
    return null;
  }
  return categories;
}

function propertyIdFromReceipt(data: unknown, requestId: string) {
  if (!Array.isArray(data) || data.length !== 1 || !data[0] || typeof data[0] !== "object") {
    return null;
  }
  const receipt = data[0] as Record<string, unknown>;
  return receipt.request_id === requestId &&
    uuidPattern.test(String(receipt.organization_id)) &&
    uuidPattern.test(String(receipt.property_id)) &&
    (receipt.result_status === "created" || receipt.result_status === "existing")
    ? String(receipt.property_id)
    : null;
}

export async function createProperty(
  _previousState: CreatePropertyActionState,
  formData: FormData,
): Promise<CreatePropertyActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "The command could not be verified." };
  }

  const requestId = textValue(formData, "request_id");
  const organizationName = textValue(formData, "organization_name");
  const propertyName = textValue(formData, "property_name");
  const city = textValue(formData, "city");
  const evidenceDate = textValue(formData, "evidence_date");
  const categories = parseCategories(formData);

  if (
    !uuidPattern.test(requestId) ||
    !validName(organizationName, 160) ||
    !validName(propertyName, 160) ||
    !validName(city, 120) ||
    city !== "Ouarzazate" ||
    !isCalendarDate(evidenceDate) ||
    evidenceDate < "2000-01-01" ||
    evidenceDate > todayInCasablanca() ||
    formData.get("source_acknowledged") !== "yes" ||
    !categories
  ) {
    return {
      status: "invalid",
      message: "Review every required property fact, the customer confirmation, and the capacity.",
    };
  }

  const evidenceReference = `operator-intake:${requestId}`;

  const { supabase } = await requireOperator();

  const { data, error } = await supabase.rpc("control_create_property_shell", {
    category_declarations: categories,
    evidence_asserted_on: evidenceDate,
    evidence_reference: evidenceReference,
    organization_name: organizationName,
    property_city: city,
    property_name: propertyName,
    property_timezone_name: "Africa/Casablanca",
    request_identifier: requestId,
  });

  if (error?.code === "23505") {
    return {
      status: "invalid",
      message: "A matching active property already exists. Open it from the registry.",
    };
  }
  if (error?.code === "22023" || error?.code === "22000") {
    return {
      status: "invalid",
      message: "The property facts are invalid or no longer match this request. Review and retry.",
    };
  }
  if (error?.code === "42501") {
    return {
      status: "unavailable",
      message: "Your Control authorization is no longer valid. Sign in again and retry.",
    };
  }
  if (error?.code === "42901") {
    return {
      status: "unavailable",
      message:
        "The daily property-creation limit was reached. Review the audit trail before retrying.",
    };
  }
  if (error?.code === "55000") {
    return {
      status: "unavailable",
      message: "Property creation is not enabled for this release.",
    };
  }

  const propertyId = propertyIdFromReceipt(data, requestId);
  if (error || !propertyId) {
    return {
      status: "unavailable",
      message: "The property was not created. No partial record was kept.",
    };
  }

  revalidatePath("/");
  revalidatePath(`/properties/${propertyId}`);
  redirect(`/properties/${propertyId}`);
}
