import "server-only";

import { redirect } from "next/navigation";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export type OperatorRole = "platform_owner";

export type OperatorContext = {
  operatorId: string;
  role: OperatorRole;
  principalExpiresAt: string;
  recentTotp: boolean;
};

export const ownerAccessStates = [
  "not_configured",
  "delivery_pending",
  "awaiting_owner",
  "active",
  "needs_attention",
] as const;

export type OwnerAccessState = (typeof ownerAccessStates)[number];

export type ControlPropertySummary = {
  organizationId: string;
  propertyId: string;
  organizationName: string;
  propertyName: string;
  city: string;
  countryCode: string;
  declaredUnitCount: number;
  lifecycleStatus: string;
  ownerAccessStatus: OwnerAccessState;
  updatedAt: string;
};

export type CategoryDeclaration = {
  externalKey: string;
  displayName: string;
  declaredUnitCount: number;
};

export type ControlPropertyDetail = ControlPropertySummary & {
  organizationExternalKey: string;
  propertyExternalKey: string;
  timezoneName: string | null;
  sourceReference: string;
  assertedOn: string;
  categoryDeclarations: readonly CategoryDeclaration[];
};

type ControlSupabaseClient = Awaited<ReturnType<typeof createSupabaseServerClient>>;

type RpcOperatorRow = {
  operator_user_id?: unknown;
  operator_role?: unknown;
  principal_status?: unknown;
  assurance_level?: unknown;
  recent_totp?: unknown;
  principal_expires_at?: unknown;
};

type RpcPropertyRow = {
  organization_id?: unknown;
  property_id?: unknown;
  organization_name?: unknown;
  property_name?: unknown;
  city?: unknown;
  country_code?: unknown;
  declared_unit_count?: unknown;
  lifecycle_status?: unknown;
  owner_access_status?: unknown;
  updated_at?: unknown;
};

type RpcPropertyDetailRow = RpcPropertyRow & {
  organization_external_key?: unknown;
  property_external_key?: unknown;
  timezone_name?: unknown;
  source_reference?: unknown;
  asserted_on?: unknown;
  category_declarations?: unknown;
};

function isUuid(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)
  );
}

function isDateTime(value: unknown): value is string {
  return typeof value === "string" && !Number.isNaN(Date.parse(value));
}

function isDate(value: unknown): value is string {
  return typeof value === "string" && /^\d{4}-\d{2}-\d{2}$/.test(value);
}

function isOwnerAccessState(value: unknown): value is OwnerAccessState {
  return typeof value === "string" && ownerAccessStates.includes(value as OwnerAccessState);
}

function parseOperatorRow(row: RpcOperatorRow | undefined): OperatorContext | null {
  if (
    !row ||
    !isUuid(row.operator_user_id) ||
    row.operator_role !== "platform_owner" ||
    row.principal_status !== "active" ||
    row.assurance_level !== "aal2" ||
    typeof row.recent_totp !== "boolean" ||
    !isDateTime(row.principal_expires_at)
  ) {
    return null;
  }

  return {
    operatorId: row.operator_user_id,
    role: "platform_owner",
    principalExpiresAt: row.principal_expires_at,
    recentTotp: row.recent_totp,
  };
}

function parsePropertyRow(row: RpcPropertyRow): ControlPropertySummary | null {
  if (
    !isUuid(row.organization_id) ||
    !isUuid(row.property_id) ||
    typeof row.organization_name !== "string" ||
    typeof row.property_name !== "string" ||
    typeof row.city !== "string" ||
    typeof row.country_code !== "string" ||
    typeof row.declared_unit_count !== "number" ||
    !Number.isSafeInteger(row.declared_unit_count) ||
    typeof row.lifecycle_status !== "string" ||
    !isOwnerAccessState(row.owner_access_status) ||
    !isDateTime(row.updated_at)
  ) {
    return null;
  }

  return {
    organizationId: row.organization_id,
    propertyId: row.property_id,
    organizationName: row.organization_name,
    propertyName: row.property_name,
    city: row.city,
    countryCode: row.country_code,
    declaredUnitCount: row.declared_unit_count,
    lifecycleStatus: row.lifecycle_status,
    ownerAccessStatus: row.owner_access_status,
    updatedAt: row.updated_at,
  };
}

function parseCategory(value: unknown): CategoryDeclaration | null {
  if (!value || typeof value !== "object") return null;
  const category = value as Record<string, unknown>;
  if (
    typeof category.external_key !== "string" ||
    typeof category.display_name !== "string" ||
    typeof category.declared_unit_count !== "number" ||
    !Number.isSafeInteger(category.declared_unit_count) ||
    category.declared_unit_count < 1
  ) {
    return null;
  }
  return {
    externalKey: category.external_key,
    displayName: category.display_name,
    declaredUnitCount: category.declared_unit_count,
  };
}

function parsePropertyDetail(row: RpcPropertyDetailRow): ControlPropertyDetail | null {
  const summary = parsePropertyRow(row);
  if (
    !summary ||
    typeof row.organization_external_key !== "string" ||
    typeof row.property_external_key !== "string" ||
    (row.timezone_name !== null && typeof row.timezone_name !== "string") ||
    typeof row.source_reference !== "string" ||
    !isDate(row.asserted_on) ||
    !Array.isArray(row.category_declarations)
  ) {
    return null;
  }

  const categories = row.category_declarations.map(parseCategory);
  if (categories.some((category) => category === null)) return null;

  return {
    ...summary,
    organizationExternalKey: row.organization_external_key,
    propertyExternalKey: row.property_external_key,
    timezoneName: row.timezone_name,
    sourceReference: row.source_reference,
    assertedOn: row.asserted_on,
    categoryDeclarations: categories as CategoryDeclaration[],
  };
}

function parseSingleRow<T>(data: unknown, parser: (row: never) => T | null): T | null {
  if (!Array.isArray(data) || data.length !== 1) return null;
  return parser(data[0] as never);
}

export async function requireOperator(): Promise<{
  supabase: ControlSupabaseClient;
  operator: OperatorContext;
}> {
  const supabase = await createSupabaseServerClient();
  const [{ data: claims, error: claimsError }, { data: assurance, error: assuranceError }] =
    await Promise.all([
      supabase.auth.getClaims(),
      supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
    ]);

  if (claimsError || typeof claims?.claims?.sub !== "string") redirect("/login");
  if (assuranceError) redirect("/service-unavailable");
  if (assurance.currentLevel !== "aal2") redirect("/mfa");

  const { data, error } = await supabase.rpc("control_operator_context");
  if (error) redirect("/service-unavailable");

  const operator = parseSingleRow(data, parseOperatorRow);
  if (!operator) redirect("/access-denied");

  return { supabase, operator };
}

export async function listControlProperties(
  supabase: ControlSupabaseClient,
): Promise<ControlPropertySummary[]> {
  const { data, error } = await supabase.rpc("control_list_properties", {
    request_identifier: crypto.randomUUID(),
    maximum_rows: 100,
  });
  if (error || !Array.isArray(data)) redirect("/service-unavailable");

  const parsed = (data as RpcPropertyRow[]).map(parsePropertyRow);
  if (parsed.some((row) => row === null)) redirect("/service-unavailable");
  return parsed as ControlPropertySummary[];
}

export async function getControlProperty(
  supabase: ControlSupabaseClient,
  propertyId: string,
): Promise<ControlPropertyDetail> {
  if (!isUuid(propertyId)) redirect("/");

  const { data, error } = await supabase.rpc("control_get_property", {
    target_property_id: propertyId,
    request_identifier: crypto.randomUUID(),
  });
  if (error) redirect("/service-unavailable");

  const property = parseSingleRow(data, parsePropertyDetail);
  if (!property) redirect("/service-unavailable");
  return property;
}
