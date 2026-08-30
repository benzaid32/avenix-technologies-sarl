import "server-only";

import {
  isIsoDate,
  isUuid,
  type PmsReservationDetail,
  type PmsWorkspace,
  parsePmsReservationDetail,
  parsePmsWorkspace,
} from "@/lib/pms-model";
import type { AuthorizedWorkspace } from "@/lib/property-workspace";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export type PmsResolution =
  | { status: "ready"; workspace: PmsWorkspace }
  | { status: "unavailable" };

export type PmsReservationDetailResolution =
  | { status: "ready"; detail: PmsReservationDetail }
  | { status: "unavailable" };

function daysBetween(start: string, end: string) {
  return Math.round(
    (Date.parse(`${end}T00:00:00Z`) - Date.parse(`${start}T00:00:00Z`)) / 86_400_000,
  );
}

export function hasPmsPermission(workspace: AuthorizedWorkspace, permission: string) {
  return workspace.actor.permissions.includes(permission);
}

export async function resolvePmsWorkspace(
  authorized: AuthorizedWorkspace,
  rangeStart: string,
  rangeEnd: string,
): Promise<PmsResolution> {
  if (
    !isIsoDate(rangeStart) ||
    !isIsoDate(rangeEnd) ||
    rangeEnd <= rangeStart ||
    daysBetween(rangeStart, rangeEnd) > 366 ||
    !hasPmsPermission(authorized, "pms.workspace.read")
  ) {
    return { status: "unavailable" };
  }

  try {
    const supabase = await createSupabaseServerClient();
    const { data, error } = await supabase.rpc("pms_get_workspace", {
      p_target_property_id: authorized.snapshot.property.id,
      p_range_start: rangeStart,
      p_range_end: rangeEnd,
    });

    if (error) {
      return { status: "unavailable" };
    }

    const workspace = parsePmsWorkspace(data);

    if (
      workspace.property.id !== authorized.snapshot.property.id ||
      workspace.property.organizationId !== authorized.snapshot.property.organizationId
    ) {
      return { status: "unavailable" };
    }

    return { status: "ready", workspace };
  } catch {
    return { status: "unavailable" };
  }
}

export async function resolvePmsReservationDetail(
  authorized: AuthorizedWorkspace,
  reservationId: string,
): Promise<PmsReservationDetailResolution> {
  if (!isUuid(reservationId) || !hasPmsPermission(authorized, "pms.occupant.read")) {
    return { status: "unavailable" };
  }

  try {
    const supabase = await createSupabaseServerClient();
    const { data, error } = await supabase.rpc("pms_get_reservation_detail", {
      p_target_reservation_id: reservationId,
      p_request_identifier: crypto.randomUUID(),
    });

    if (error) {
      return { status: "unavailable" };
    }

    const detail = parsePmsReservationDetail(data);
    if (detail.reservation.id !== reservationId) {
      return { status: "unavailable" };
    }

    return { status: "ready", detail };
  } catch {
    return { status: "unavailable" };
  }
}

export function todayInCasablanca() {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Casablanca",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date());
  const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  return `${values.year}-${values.month}-${values.day}`;
}

export function addDays(isoDate: string, days: number) {
  const date = new Date(`${isoDate}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}
