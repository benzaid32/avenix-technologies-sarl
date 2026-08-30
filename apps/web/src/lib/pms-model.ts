export const reservationStatuses = [
  "confirmed",
  "checked_in",
  "checked_out",
  "cancelled",
  "no_show",
] as const;

export const unitOperationalStatuses = [
  "ready",
  "dirty",
  "cleaning",
  "inspection_required",
] as const;

export const bookingKinds = ["advance", "walk_in"] as const;

export const unitBlockReasonCodes = [
  "maintenance",
  "deep_cleaning",
  "safety_inspection",
  "owner_use",
  "operational_hold",
] as const;

export type ReservationStatus = (typeof reservationStatuses)[number];
export type UnitOperationalStatus = (typeof unitOperationalStatuses)[number];
export type BookingKind = (typeof bookingKinds)[number];
export type UnitBlockReasonCode = (typeof unitBlockReasonCodes)[number];

export type PmsProperty = {
  id: string;
  organizationId: string;
  displayName: string;
  city: string;
  countryCode: "MA";
  lifecycleStatus: "onboarding" | "active";
  timezoneName: string | null;
  confirmationStatus: "pending_customer_confirmation" | "confirmed_by_customer";
};

export type PmsCategory = {
  id: string;
  externalKey: string;
  displayName: string;
  declaredUnitCount: number;
  sortOrder: number;
  lifecycleStatus: "active" | "retired";
};

export type PmsUnit = {
  id: string;
  categoryId: string;
  externalKey: string;
  displayLabel: string;
  categoryExternalKey: string;
  lifecycleStatus: "active" | "out_of_service" | "retired";
  operationalStatus: UnitOperationalStatus | null;
  version: number | null;
};

export type ConfiguredPmsUnit = PmsUnit & {
  operationalStatus: UnitOperationalStatus;
  version: number;
};

export function isConfiguredUnit(unit: PmsUnit): unit is ConfiguredPmsUnit {
  return unit.operationalStatus !== null && unit.version !== null;
}

export type PmsReservation = {
  kind: "reservation";
  id: string;
  unitId: string;
  arrivalDate: string;
  departureDate: string;
  bookingKind: BookingKind;
  status: ReservationStatus;
  version: number;
};

export type PmsUnitBlock = {
  kind: "block";
  id: string;
  unitId: string;
  startDate: string;
  endDate: string;
  reasonCode: UnitBlockReasonCode;
  status: "blocked" | "released";
  version: number;
};

function isUnitBlockReasonCode(value: unknown): value is UnitBlockReasonCode {
  return unitBlockReasonCodes.includes(value as UnitBlockReasonCode);
}

export type PmsAllocation = PmsReservation | PmsUnitBlock;

export type PmsOccupant = {
  id: string;
  reservationId: string;
  givenNames: string;
  familyName: string;
  isPrimary: boolean;
  version: number;
};

export type PmsWorkspace = {
  property: PmsProperty;
  categories: readonly PmsCategory[];
  units: readonly PmsUnit[];
  allocations: readonly PmsAllocation[];
  unavailable: readonly string[];
};

export type PmsReservationDetail = {
  reservation: PmsReservation;
  occupants: readonly PmsOccupant[];
};

export class PmsWorkspaceDataError extends Error {
  override readonly name = "PmsWorkspaceDataError";
}

function rejectInvalidWorkspace(): never {
  throw new PmsWorkspaceDataError("The PMS workspace response is invalid.");
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function isUuid(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)
  );
}

export function isIsoDate(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    return false;
  }

  const [year, month, day] = value.split("-").map(Number);
  if (year === undefined || month === undefined || day === undefined) {
    return false;
  }
  const date = new Date(Date.UTC(year ?? 0, (month ?? 0) - 1, day ?? 0));

  return (
    date.getUTCFullYear() === year && date.getUTCMonth() === month - 1 && date.getUTCDate() === day
  );
}

function isBoundedText(value: unknown, maximumLength: number): value is string {
  return typeof value === "string" && value.trim().length > 0 && value.length <= maximumLength;
}

function isSafeVersion(value: unknown): value is number {
  return Number.isSafeInteger(value) && Number(value) >= 1;
}

function isReservationStatus(value: unknown): value is ReservationStatus {
  return reservationStatuses.includes(value as ReservationStatus);
}

function isOperationalStatus(value: unknown): value is UnitOperationalStatus {
  return unitOperationalStatuses.includes(value as UnitOperationalStatus);
}

function isBookingKind(value: unknown): value is BookingKind {
  return bookingKinds.includes(value as BookingKind);
}

function parseProperty(value: unknown): PmsProperty {
  if (
    !isRecord(value) ||
    !isUuid(value.id) ||
    !isBoundedText(value.display_name, 160) ||
    (value.lifecycle_status !== "onboarding" && value.lifecycle_status !== "active") ||
    !isUuid(value.organization_id) ||
    !isBoundedText(value.city, 120) ||
    value.country_code !== "MA" ||
    (value.timezone_name !== null && !isBoundedText(value.timezone_name, 100)) ||
    (value.onboarding_confirmation_status !== "pending_customer_confirmation" &&
      value.onboarding_confirmation_status !== "confirmed_by_customer")
  ) {
    rejectInvalidWorkspace();
  }

  return {
    id: value.id,
    organizationId: value.organization_id,
    displayName: value.display_name,
    city: value.city,
    countryCode: value.country_code,
    lifecycleStatus: value.lifecycle_status,
    timezoneName: value.timezone_name,
    confirmationStatus: value.onboarding_confirmation_status,
  };
}

function parseCategory(value: unknown): PmsCategory {
  if (
    !isRecord(value) ||
    !isUuid(value.id) ||
    !isBoundedText(value.external_key, 128) ||
    !/^[a-z0-9][a-z0-9:_-]{1,127}$/.test(value.external_key) ||
    !isBoundedText(value.display_name, 120) ||
    !Number.isSafeInteger(value.declared_unit_count) ||
    Number(value.declared_unit_count) < 1 ||
    Number(value.declared_unit_count) > 10_000 ||
    !Number.isSafeInteger(value.sort_order) ||
    Number(value.sort_order) < 0 ||
    (value.lifecycle_status !== "active" && value.lifecycle_status !== "retired")
  ) {
    rejectInvalidWorkspace();
  }

  return {
    id: value.id,
    externalKey: value.external_key,
    displayName: value.display_name,
    declaredUnitCount: Number(value.declared_unit_count),
    sortOrder: Number(value.sort_order),
    lifecycleStatus: value.lifecycle_status,
  };
}

function parseUnit(value: unknown): PmsUnit {
  if (
    !isRecord(value) ||
    !isUuid(value.id) ||
    !isUuid(value.category_id) ||
    !isBoundedText(value.external_key, 128) ||
    !isBoundedText(value.display_label, 120) ||
    !isBoundedText(value.category_external_key, 128) ||
    (value.lifecycle_status !== "active" &&
      value.lifecycle_status !== "out_of_service" &&
      value.lifecycle_status !== "retired") ||
    (value.operational_status !== null && !isOperationalStatus(value.operational_status)) ||
    (value.status_version !== null && !isSafeVersion(value.status_version)) ||
    (value.operational_status === null) !== (value.status_version === null)
  ) {
    rejectInvalidWorkspace();
  }

  return {
    id: value.id,
    categoryId: value.category_id,
    externalKey: value.external_key,
    displayLabel: value.display_label,
    categoryExternalKey: value.category_external_key,
    lifecycleStatus: value.lifecycle_status,
    operationalStatus: value.operational_status,
    version: value.status_version,
  };
}

function parseAllocation(value: unknown): PmsAllocation {
  if (!isRecord(value) || !isUuid(value.id) || !isUuid(value.unit_id)) {
    rejectInvalidWorkspace();
  }

  if (value.allocation_kind === "reservation") {
    if (
      !isIsoDate(value.start_date) ||
      !isIsoDate(value.end_date) ||
      value.end_date <= value.start_date ||
      !isBookingKind(value.booking_kind) ||
      !isReservationStatus(value.status) ||
      !isSafeVersion(value.version)
    ) {
      rejectInvalidWorkspace();
    }

    return {
      kind: "reservation",
      id: value.id,
      unitId: value.unit_id,
      arrivalDate: value.start_date,
      departureDate: value.end_date,
      bookingKind: value.booking_kind,
      status: value.status,
      version: value.version,
    };
  }

  if (value.allocation_kind === "block") {
    if (
      !isIsoDate(value.start_date) ||
      !isIsoDate(value.end_date) ||
      value.end_date <= value.start_date ||
      !isUnitBlockReasonCode(value.block_reason_code) ||
      (value.status !== "blocked" && value.status !== "released") ||
      !isSafeVersion(value.version)
    ) {
      rejectInvalidWorkspace();
    }

    return {
      kind: "block",
      id: value.id,
      unitId: value.unit_id,
      startDate: value.start_date,
      endDate: value.end_date,
      reasonCode: value.block_reason_code,
      status: value.status,
      version: value.version,
    };
  }

  rejectInvalidWorkspace();
}

function parseOccupant(value: unknown): PmsOccupant {
  if (
    !isRecord(value) ||
    !isUuid(value.id) ||
    !isUuid(value.reservation_id) ||
    !isBoundedText(value.given_names, 120) ||
    !isBoundedText(value.family_name, 120) ||
    typeof value.is_primary !== "boolean" ||
    !isSafeVersion(value.version)
  ) {
    rejectInvalidWorkspace();
  }

  return {
    id: value.id,
    reservationId: value.reservation_id,
    givenNames: value.given_names,
    familyName: value.family_name,
    isPrimary: value.is_primary,
    version: value.version,
  };
}

export function parsePmsWorkspace(value: unknown): PmsWorkspace {
  const payload = Array.isArray(value) && value.length === 1 ? value[0] : value;
  const workspaceKeys = ["property", "categories", "units", "allocations", "unavailable"];

  if (
    !isRecord(payload) ||
    Object.keys(payload).length !== workspaceKeys.length ||
    workspaceKeys.some((key) => !(key in payload)) ||
    !Array.isArray(payload.categories) ||
    !Array.isArray(payload.units) ||
    !Array.isArray(payload.allocations) ||
    !isRecord(payload.unavailable) ||
    "occupants" in payload
  ) {
    rejectInvalidWorkspace();
  }

  const property = parseProperty(payload.property);
  const categories = payload.categories
    .map(parseCategory)
    .sort((a, b) => a.sortOrder - b.sortOrder);
  const units = payload.units.map(parseUnit);
  const allocations = payload.allocations.map(parseAllocation);
  const unavailablePayload = payload.unavailable;
  const unavailableKeys = [
    "structured_identity_fields",
    "stdn_export",
    "tax_invoice_fields",
    "raw_identity_images",
  ] as const;
  if (
    Object.keys(unavailablePayload).length !== unavailableKeys.length ||
    unavailableKeys.some((key) => !(key in unavailablePayload)) ||
    unavailablePayload.structured_identity_fields !==
      "unavailable_pending_authoritative_requirements" ||
    unavailablePayload.stdn_export !== "unavailable_pending_authoritative_requirements" ||
    unavailablePayload.tax_invoice_fields !== "unavailable_pending_authoritative_requirements" ||
    unavailablePayload.raw_identity_images !== "not_supported"
  ) {
    rejectInvalidWorkspace();
  }
  const unavailable = [...unavailableKeys];

  if (categories.length === 0 || categories.length > 100 || units.length > 10_000) {
    rejectInvalidWorkspace();
  }

  const categoryKeys = new Set<string>();
  const categoryIds = new Map<string, string>();
  let declaredTotal = 0;

  for (const category of categories) {
    if (categoryKeys.has(category.externalKey) || categoryIds.has(category.id)) {
      rejectInvalidWorkspace();
    }
    categoryKeys.add(category.externalKey);
    categoryIds.set(category.id, category.externalKey);
    declaredTotal += category.declaredUnitCount;
  }

  const unitIds = new Set<string>();
  const externalKeys = new Set<string>();
  const observedCategoryCounts = new Map<string, number>();

  for (const unit of units) {
    if (
      unitIds.has(unit.id) ||
      externalKeys.has(unit.externalKey) ||
      !categoryKeys.has(unit.categoryExternalKey) ||
      categoryIds.get(unit.categoryId) !== unit.categoryExternalKey
    ) {
      rejectInvalidWorkspace();
    }

    unitIds.add(unit.id);
    externalKeys.add(unit.externalKey);
    observedCategoryCounts.set(
      unit.categoryExternalKey,
      (observedCategoryCounts.get(unit.categoryExternalKey) ?? 0) + 1,
    );
  }

  if (units.length !== 0) {
    if (units.length !== declaredTotal) {
      rejectInvalidWorkspace();
    }
    for (const category of categories) {
      if (observedCategoryCounts.get(category.externalKey) !== category.declaredUnitCount) {
        rejectInvalidWorkspace();
      }
    }
    if (units.some((unit) => unit.operationalStatus === null || unit.version === null)) {
      rejectInvalidWorkspace();
    }
  }

  const allocationIds = new Set<string>();
  for (const allocation of allocations) {
    if (allocationIds.has(allocation.id) || !unitIds.has(allocation.unitId)) {
      rejectInvalidWorkspace();
    }
    allocationIds.add(allocation.id);
  }

  return { property, categories, units, allocations, unavailable };
}

export function parsePmsReservationDetail(value: unknown): PmsReservationDetail {
  const payload = Array.isArray(value) && value.length === 1 ? value[0] : value;

  if (
    !isRecord(payload) ||
    Object.keys(payload).length !== 2 ||
    !("reservation" in payload) ||
    !Array.isArray(payload.occupants)
  ) {
    rejectInvalidWorkspace();
  }

  const allocation = parseAllocation(payload.reservation);
  if (allocation.kind !== "reservation") {
    rejectInvalidWorkspace();
  }

  const occupants = payload.occupants.map(parseOccupant);
  const occupantIds = new Set<string>();
  let hasPrimary = false;

  for (const occupant of occupants) {
    if (
      occupantIds.has(occupant.id) ||
      occupant.reservationId !== allocation.id ||
      (occupant.isPrimary && hasPrimary)
    ) {
      rejectInvalidWorkspace();
    }

    occupantIds.add(occupant.id);
    hasPrimary ||= occupant.isPrimary;
  }

  return { reservation: allocation, occupants };
}

export function reservationStatusLabel(status: ReservationStatus) {
  return {
    confirmed: "Confirmée",
    checked_in: "En séjour",
    checked_out: "Terminée",
    cancelled: "Annulée",
    no_show: "Non-présentée",
  }[status];
}

export function unitStatusLabel(status: UnitOperationalStatus) {
  return {
    ready: "Prête",
    dirty: "À nettoyer",
    cleaning: "Nettoyage en cours",
    inspection_required: "Contrôle requis",
  }[status];
}

export function unitBlockReasonLabel(reasonCode: UnitBlockReasonCode) {
  return {
    maintenance: "Maintenance",
    deep_cleaning: "Nettoyage approfondi",
    safety_inspection: "Contrôle de sécurité",
    owner_use: "Usage propriétaire",
    operational_hold: "Blocage opérationnel",
  }[reasonCode];
}

export function formatPmsDate(date: string) {
  return new Intl.DateTimeFormat("fr-FR", {
    day: "2-digit",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  }).format(new Date(`${date}T00:00:00Z`));
}
