"use server";

import { revalidatePath } from "next/cache";
import {
  bookingKinds,
  isIsoDate,
  isUuid,
  reservationStatuses,
  unitBlockReasonCodes,
  unitOperationalStatuses,
} from "@/lib/pms-model";
import { type AuthorizedWorkspace, resolveAuthorizedWorkspace } from "@/lib/property-workspace";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type PmsActionState = {
  status: "idle" | "accepted" | "invalid" | "conflict" | "unavailable";
  message?: string;
  reservationId?: string;
  reservationStart?: string;
  reservationEnd?: string;
  fieldErrors?: Record<string, string>;
};

const idleActionState: PmsActionState = { status: "idle" };

export { idleActionState };

function boundedText(value: FormDataEntryValue | null, maximumLength: number) {
  if (typeof value !== "string") {
    return null;
  }
  const normalized = value.trim().replace(/\s+/g, " ");
  return normalized.length >= 1 && normalized.length <= maximumLength ? normalized : null;
}

function integer(value: FormDataEntryValue | null) {
  if (typeof value !== "string" || !/^\d+$/.test(value)) {
    return null;
  }
  const parsed = Number(value);
  return Number.isSafeInteger(parsed) && parsed >= 1 ? parsed : null;
}

function mutationRequestId(formData: FormData) {
  const requestId = formData.get("request_id");
  return isUuid(requestId) ? requestId : null;
}

async function requirePmsActor(permission: string): Promise<AuthorizedWorkspace | null> {
  if (!(await hasTrustedMutationOrigin())) {
    return null;
  }

  const resolution = await resolveAuthorizedWorkspace();
  if (
    resolution.status !== "authorized" ||
    !resolution.workspace.actor.permissions.includes(permission)
  ) {
    return null;
  }

  return resolution.workspace;
}

function refreshOperations() {
  for (const path of ["/", "/calendar", "/reservations", "/guests", "/inventory"]) {
    revalidatePath(path);
  }
}

function isWriteConflict(error: { code?: string; message?: string }) {
  return (
    error.code === "23P01" ||
    error.code === "40001" ||
    error.message?.toLowerCase().includes("overlap") === true ||
    error.message?.toLowerCase().includes("version") === true ||
    error.message?.toLowerCase().includes("conflict") === true
  );
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function mutationResponse(
  rpcName: string,
  data: unknown,
): {
  valid: boolean;
  reservationId?: string;
  reservationStart?: string;
  reservationEnd?: string;
} {
  if (!isRecord(data)) {
    return { valid: false };
  }

  if (rpcName === "pms_configure_property_units") {
    const configuredCount = Number(data.configured_unit_count);
    return {
      valid:
        isUuid(data.property_id) &&
        Number.isSafeInteger(data.configured_unit_count) &&
        configuredCount > 0 &&
        Object.keys(data).length === 2,
    };
  }

  if (rpcName === "pms_activate_property") {
    return {
      valid:
        isUuid(data.organization_id) &&
        isUuid(data.property_id) &&
        data.lifecycle_status === "active" &&
        data.timezone_name === "Africa/Casablanca" &&
        data.onboarding_confirmation_status === "confirmed_by_customer",
    };
  }

  if (
    rpcName === "pms_create_reservation" ||
    rpcName === "pms_update_reservation" ||
    rpcName === "pms_transition_reservation"
  ) {
    const valid =
      isUuid(data.id) &&
      isUuid(data.unit_id) &&
      data.allocation_kind === "reservation" &&
      typeof data.status === "string" &&
      reservationStatuses.includes(data.status as (typeof reservationStatuses)[number]) &&
      isIsoDate(data.start_date) &&
      isIsoDate(data.end_date) &&
      data.end_date > data.start_date &&
      Number.isSafeInteger(data.version);
    return valid
      ? {
          valid: true,
          reservationId: data.id as string,
          reservationStart: data.start_date as string,
          reservationEnd: data.end_date as string,
        }
      : { valid: false };
  }

  if (rpcName === "pms_create_unit_block" || rpcName === "pms_release_unit_block") {
    return {
      valid:
        isUuid(data.id) &&
        isUuid(data.unit_id) &&
        data.allocation_kind === "block" &&
        (data.status === "blocked" || data.status === "released") &&
        isIsoDate(data.start_date) &&
        isIsoDate(data.end_date) &&
        data.end_date > data.start_date &&
        Number.isSafeInteger(data.version),
    };
  }

  if (rpcName === "pms_set_unit_status") {
    return {
      valid:
        isUuid(data.unit_id) &&
        typeof data.operational_status === "string" &&
        unitOperationalStatuses.includes(
          data.operational_status as (typeof unitOperationalStatuses)[number],
        ) &&
        Number.isSafeInteger(data.version),
    };
  }

  if (rpcName === "pms_add_occupant" || rpcName === "pms_update_occupant") {
    return {
      valid:
        isUuid(data.id) &&
        isUuid(data.reservation_id) &&
        typeof data.is_primary === "boolean" &&
        Number.isSafeInteger(data.version),
    };
  }

  if (rpcName === "pms_remove_occupant") {
    return {
      valid: isUuid(data.occupant_id) && isUuid(data.reservation_id) && data.removed === true,
    };
  }

  return { valid: false };
}

async function invokeMutation(
  rpcName: string,
  args: Record<string, unknown>,
  successMessage: string,
): Promise<PmsActionState> {
  try {
    const supabase = await createSupabaseServerClient();
    const { data, error } = await supabase.rpc(rpcName, args);

    if (error) {
      if (isWriteConflict(error)) {
        return {
          status: "conflict",
          message:
            "Cette opération entre en conflit avec une modification récente ou une autre occupation. Actualisez puis vérifiez les dates et la chambre.",
        };
      }

      return {
        status: "unavailable",
        message: "La modification n’a pas été enregistrée. Réessayez sans quitter cette page.",
      };
    }

    const response = mutationResponse(rpcName, data);
    if (!response.valid) {
      return {
        status: "unavailable",
        message: "La base n’a pas confirmé la modification. Actualisez avant de réessayer.",
      };
    }

    refreshOperations();

    return response.reservationId && response.reservationStart && response.reservationEnd
      ? {
          status: "accepted",
          message: successMessage,
          reservationId: response.reservationId,
          reservationStart: response.reservationStart,
          reservationEnd: response.reservationEnd,
        }
      : { status: "accepted", message: successMessage };
  } catch {
    return {
      status: "unavailable",
      message: "La modification n’a pas été enregistrée. Réessayez sans quitter cette page.",
    };
  }
}

export async function configurePropertyUnits(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.inventory.configure");
  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès à cette configuration." };
  }

  const externalKeys = formData.getAll("external_key");
  const displayLabels = formData.getAll("display_label");
  const categoryKeys = formData.getAll("category_external_key");
  const statuses = formData.getAll("operational_status");
  const requestId = mutationRequestId(formData);
  const expectedTotal = workspace.snapshot.property.inventory.total;

  if (
    externalKeys.length !== expectedTotal ||
    displayLabels.length !== expectedTotal ||
    categoryKeys.length !== expectedTotal ||
    statuses.length !== expectedTotal ||
    !requestId
  ) {
    return {
      status: "invalid",
      message: `La liste doit contenir exactement ${expectedTotal} unités.`,
    };
  }

  const allowedCategoryCounts = new Map(
    workspace.snapshot.property.inventory.categories.map((category) => [
      category.key,
      category.count,
    ]),
  );
  const observedCategoryCounts = new Map<string, number>();
  const observedKeys = new Set<string>();
  const exactUnits: Array<Record<string, string>> = [];

  for (let index = 0; index < expectedTotal; index += 1) {
    const externalKey = boundedText(externalKeys[index] ?? null, 128);
    const displayLabel = boundedText(displayLabels[index] ?? null, 120);
    const categoryExternalKey = boundedText(categoryKeys[index] ?? null, 128);
    const operationalStatus = statuses[index];

    if (
      !externalKey ||
      !/^[a-z0-9][a-z0-9:_-]{1,127}$/.test(externalKey) ||
      observedKeys.has(externalKey) ||
      !displayLabel ||
      !categoryExternalKey ||
      !allowedCategoryCounts.has(categoryExternalKey) ||
      typeof operationalStatus !== "string" ||
      !unitOperationalStatuses.includes(
        operationalStatus as (typeof unitOperationalStatuses)[number],
      )
    ) {
      return {
        status: "invalid",
        message:
          "Vérifiez chaque nom, identifiant interne, catégorie et état. Les identifiants doivent être uniques et utiliser des minuscules, chiffres, tirets ou underscores.",
      };
    }

    observedKeys.add(externalKey);
    observedCategoryCounts.set(
      categoryExternalKey,
      (observedCategoryCounts.get(categoryExternalKey) ?? 0) + 1,
    );
    exactUnits.push({
      external_key: externalKey,
      display_label: displayLabel,
      category_external_key: categoryExternalKey,
      operational_status: operationalStatus,
    });
  }

  for (const [categoryKey, requiredCount] of allowedCategoryCounts) {
    if (observedCategoryCounts.get(categoryKey) !== requiredCount) {
      return {
        status: "invalid",
        message: "La répartition par catégorie ne correspond pas à la capacité déclarée.",
      };
    }
  }

  return invokeMutation(
    "pms_configure_property_units",
    {
      p_target_property_id: workspace.snapshot.property.id,
      p_exact_units: exactUnits,
      p_request_identifier: requestId,
    },
    `${expectedTotal} unités enregistrées avec leur répartition exacte.`,
  );
}

export async function activateProperty(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.inventory.configure");
  const timezoneName = formData.get("timezone_name");
  const confirmationReference = boundedText(formData.get("confirmation_reference"), 200);
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès à cette activation." };
  }

  if (timezoneName !== "Africa/Casablanca" || !confirmationReference || !requestId) {
    return {
      status: "invalid",
      message: "Sélectionnez le fuseau et saisissez la référence de confirmation client.",
    };
  }

  return invokeMutation(
    "pms_activate_property",
    {
      p_target_property_id: workspace.snapshot.property.id,
      p_timezone_name: timezoneName,
      p_confirmation_reference: confirmationReference,
      p_request_identifier: requestId,
    },
    "Établissement activé avec la référence de confirmation enregistrée.",
  );
}

export async function createReservation(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.reservation.manage");
  const unitId = formData.get("unit_id");
  const arrivalDate = formData.get("arrival_date");
  const departureDate = formData.get("departure_date");
  const bookingKind = formData.get("booking_kind");
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux réservations." };
  }

  if (
    !isUuid(unitId) ||
    !isIsoDate(arrivalDate) ||
    !isIsoDate(departureDate) ||
    departureDate <= arrivalDate ||
    typeof bookingKind !== "string" ||
    !bookingKinds.includes(bookingKind as (typeof bookingKinds)[number]) ||
    !requestId
  ) {
    return {
      status: "invalid",
      message: "Sélectionnez une chambre et une période valide. Le départ doit suivre l’arrivée.",
    };
  }

  return invokeMutation(
    "pms_create_reservation",
    {
      p_target_property_id: workspace.snapshot.property.id,
      p_target_unit_id: unitId,
      p_arrival_date: arrivalDate,
      p_departure_date: departureDate,
      p_booking_kind: bookingKind,
      p_request_identifier: requestId,
    },
    "Réservation créée. Ajoutez maintenant les occupants du séjour.",
  );
}

export async function updateReservation(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.reservation.manage");
  const reservationId = formData.get("reservation_id");
  const unitId = formData.get("unit_id");
  const arrivalDate = formData.get("arrival_date");
  const departureDate = formData.get("departure_date");
  const version = integer(formData.get("version"));
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux réservations." };
  }

  if (
    !isUuid(reservationId) ||
    !isUuid(unitId) ||
    !isIsoDate(arrivalDate) ||
    !isIsoDate(departureDate) ||
    departureDate <= arrivalDate ||
    !version ||
    !requestId
  ) {
    return { status: "invalid", message: "Les nouvelles dates ou la chambre sont invalides." };
  }

  return invokeMutation(
    "pms_update_reservation",
    {
      p_target_reservation_id: reservationId,
      p_target_unit_id: unitId,
      p_arrival_date: arrivalDate,
      p_departure_date: departureDate,
      p_expected_version: version,
      p_request_identifier: requestId,
    },
    "Réservation mise à jour.",
  );
}

export async function transitionReservation(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.stay.transition");
  const reservationId = formData.get("reservation_id");
  const transition = formData.get("transition");
  const version = integer(formData.get("version"));
  const requestId = mutationRequestId(formData);
  const transitions = new Set(["check_in", "check_out", "cancel", "no_show"]);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès à cette opération." };
  }

  if (
    !isUuid(reservationId) ||
    typeof transition !== "string" ||
    !transitions.has(transition) ||
    !version ||
    !requestId
  ) {
    return { status: "invalid", message: "Cette opération n’est pas valide." };
  }

  const labels = {
    check_in: "Arrivée enregistrée.",
    check_out: "Départ enregistré.",
    cancel: "Réservation annulée.",
    no_show: "Réservation marquée non-présentée.",
  } as const;

  return invokeMutation(
    "pms_transition_reservation",
    {
      p_target_reservation_id: reservationId,
      p_transition: transition,
      p_expected_version: version,
      p_request_identifier: requestId,
    },
    labels[transition as keyof typeof labels],
  );
}

export async function setUnitStatus(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.unit_status.manage");
  const unitId = formData.get("unit_id");
  const operationalStatus = formData.get("operational_status");
  const version = integer(formData.get("version"));
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux états de chambre." };
  }

  if (
    !isUuid(unitId) ||
    typeof operationalStatus !== "string" ||
    !unitOperationalStatuses.includes(
      operationalStatus as (typeof unitOperationalStatuses)[number],
    ) ||
    !version ||
    !requestId
  ) {
    return { status: "invalid", message: "L’état demandé n’est pas valide." };
  }

  return invokeMutation(
    "pms_set_unit_status",
    {
      p_target_unit_id: unitId,
      p_operational_status: operationalStatus,
      p_expected_version: version,
      p_request_identifier: requestId,
    },
    "État de la chambre mis à jour.",
  );
}

export async function createUnitBlock(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.unit_block.manage");
  const unitId = formData.get("unit_id");
  const startDate = formData.get("start_date");
  const endDate = formData.get("end_date");
  const reasonCode = formData.get("reason_code");
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux indisponibilités." };
  }

  if (
    !isUuid(unitId) ||
    !isIsoDate(startDate) ||
    !isIsoDate(endDate) ||
    endDate <= startDate ||
    typeof reasonCode !== "string" ||
    !unitBlockReasonCodes.includes(reasonCode as (typeof unitBlockReasonCodes)[number]) ||
    !requestId
  ) {
    return { status: "invalid", message: "Vérifiez la chambre, la période et le motif." };
  }

  return invokeMutation(
    "pms_create_unit_block",
    {
      p_target_unit_id: unitId,
      p_start_date: startDate,
      p_end_date: endDate,
      p_reason_code: reasonCode,
      p_request_identifier: requestId,
    },
    "Indisponibilité enregistrée.",
  );
}

export async function releaseUnitBlock(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.unit_block.manage");
  const blockId = formData.get("block_id");
  const version = integer(formData.get("version"));
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux indisponibilités." };
  }

  if (!isUuid(blockId) || !version || !requestId) {
    return { status: "invalid", message: "Cette indisponibilité n’est pas valide." };
  }

  return invokeMutation(
    "pms_release_unit_block",
    {
      p_target_block_id: blockId,
      p_expected_version: version,
      p_request_identifier: requestId,
    },
    "Indisponibilité levée.",
  );
}

export async function addOccupant(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.occupant.manage");
  const reservationId = formData.get("reservation_id");
  const givenNames = boundedText(formData.get("given_names"), 120);
  const familyName = boundedText(formData.get("family_name"), 120);
  const isPrimary = formData.get("is_primary") === "true";
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux occupants." };
  }

  if (!isUuid(reservationId) || !givenNames || !familyName || !requestId) {
    return { status: "invalid", message: "Saisissez les prénoms et le nom de l’occupant." };
  }

  return invokeMutation(
    "pms_add_occupant",
    {
      p_target_reservation_id: reservationId,
      p_given_names: givenNames,
      p_family_name: familyName,
      p_is_primary: isPrimary,
      p_request_identifier: requestId,
    },
    "Occupant ajouté au séjour.",
  );
}

export async function updateOccupant(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.occupant.manage");
  const occupantId = formData.get("occupant_id");
  const givenNames = boundedText(formData.get("given_names"), 120);
  const familyName = boundedText(formData.get("family_name"), 120);
  const isPrimary = formData.get("is_primary") === "true";
  const version = integer(formData.get("version"));
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux occupants." };
  }

  if (!isUuid(occupantId) || !givenNames || !familyName || !version || !requestId) {
    return { status: "invalid", message: "Les informations de l’occupant sont invalides." };
  }

  return invokeMutation(
    "pms_update_occupant",
    {
      p_target_occupant_id: occupantId,
      p_given_names: givenNames,
      p_family_name: familyName,
      p_is_primary: isPrimary,
      p_expected_version: version,
      p_request_identifier: requestId,
    },
    "Occupant mis à jour.",
  );
}

export async function removeOccupant(
  _previousState: PmsActionState,
  formData: FormData,
): Promise<PmsActionState> {
  const workspace = await requirePmsActor("pms.occupant.manage");
  const occupantId = formData.get("occupant_id");
  const version = integer(formData.get("version"));
  const requestId = mutationRequestId(formData);

  if (!workspace) {
    return { status: "unavailable", message: "Vous n’avez pas accès aux occupants." };
  }

  if (!isUuid(occupantId) || !version || !requestId) {
    return { status: "invalid", message: "Cet occupant n’est pas valide." };
  }

  return invokeMutation(
    "pms_remove_occupant",
    {
      p_target_occupant_id: occupantId,
      p_expected_version: version,
      p_request_identifier: requestId,
    },
    "Occupant retiré du séjour.",
  );
}

// Keeps this module's status vocabulary tied to the database contract at compile time.
void reservationStatuses;
