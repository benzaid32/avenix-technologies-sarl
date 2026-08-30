import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import {
  PmsWorkspaceDataError,
  parsePmsReservationDetail,
  parsePmsWorkspace,
} from "../src/lib/pms-model.ts";

const syntheticContractPayload = {
  property: {
    id: "10000000-0000-4000-8000-000000000001",
    organization_id: "10000000-0000-4000-8000-000000000002",
    display_name: "Synthetic contract property",
    city: "Test city",
    country_code: "MA",
    timezone_name: "Africa/Casablanca",
    lifecycle_status: "active",
    onboarding_confirmation_status: "confirmed_by_customer",
  },
  categories: [
    {
      id: "10000000-0000-4000-8000-000000000003",
      external_key: "test-room",
      display_name: "Test room",
      declared_unit_count: 1,
      sort_order: 1,
      lifecycle_status: "active",
    },
    {
      id: "10000000-0000-4000-8000-000000000004",
      external_key: "test-suite",
      display_name: "Test suite",
      declared_unit_count: 1,
      sort_order: 2,
      lifecycle_status: "active",
    },
  ],
  units: [
    {
      id: "10000000-0000-4000-8000-000000000005",
      category_id: "10000000-0000-4000-8000-000000000003",
      category_external_key: "test-room",
      external_key: "unit-one",
      display_label: "Test unit one",
      lifecycle_status: "active",
      operational_status: "ready",
      status_version: 1,
    },
    {
      id: "10000000-0000-4000-8000-000000000006",
      category_id: "10000000-0000-4000-8000-000000000004",
      category_external_key: "test-suite",
      external_key: "unit-two",
      display_label: "Test unit two",
      lifecycle_status: "active",
      operational_status: "inspection_required",
      status_version: 2,
    },
  ],
  allocations: [
    {
      id: "10000000-0000-4000-8000-000000000007",
      unit_id: "10000000-0000-4000-8000-000000000005",
      allocation_kind: "reservation",
      status: "confirmed",
      start_date: "2026-08-20",
      end_date: "2026-08-22",
      booking_kind: "advance",
      block_reason_code: null,
      version: 1,
    },
  ],
  unavailable: {
    structured_identity_fields: "unavailable_pending_authoritative_requirements",
    stdn_export: "unavailable_pending_authoritative_requirements",
    tax_invoice_fields: "unavailable_pending_authoritative_requirements",
    raw_identity_images: "not_supported",
  },
};

const syntheticReservationDetail = {
  reservation: structuredClone(syntheticContractPayload.allocations[0]),
  occupants: [
    {
      id: "10000000-0000-4000-8000-000000000008",
      reservation_id: "10000000-0000-4000-8000-000000000007",
      given_names: "Test",
      family_name: "Occupant",
      is_primary: true,
      version: 1,
    },
  ],
};

test("parses the exact public PMS workspace contract", () => {
  const parsed = parsePmsWorkspace(syntheticContractPayload);
  assert.equal(parsed.units.length, 2);
  assert.equal(parsed.allocations[0]?.kind, "reservation");
});

test("rejects a partial configured inventory", () => {
  const payload = structuredClone(syntheticContractPayload);
  payload.units.pop();
  assert.throws(() => parsePmsWorkspace(payload), PmsWorkspaceDataError);
});

test("rejects an allocation that points outside the returned inventory", () => {
  const payload = structuredClone(syntheticContractPayload);
  payload.allocations[0].unit_id = "20000000-0000-4000-8000-000000000001";
  assert.throws(() => parsePmsWorkspace(payload), PmsWorkspaceDataError);
});

test("accepts only controlled room-block reason codes", () => {
  const payload = structuredClone(syntheticContractPayload);
  payload.allocations[0] = {
    id: "10000000-0000-4000-8000-000000000007",
    unit_id: "10000000-0000-4000-8000-000000000005",
    allocation_kind: "block",
    status: "blocked",
    start_date: "2026-08-20",
    end_date: "2026-08-22",
    booking_kind: null,
    block_reason_code: "maintenance",
    version: 1,
  };

  assert.equal(parsePmsWorkspace(payload).allocations[0].reasonCode, "maintenance");
  payload.allocations[0].block_reason_code = "guest requested privacy";
  assert.throws(() => parsePmsWorkspace(payload), PmsWorkspaceDataError);
});

test("rejects occupant names in the broad workspace response", () => {
  const payload = structuredClone(syntheticContractPayload);
  payload.occupants = structuredClone(syntheticReservationDetail.occupants);
  assert.throws(() => parsePmsWorkspace(payload), PmsWorkspaceDataError);
});

test("parses occupants only through the reservation detail contract", () => {
  const parsed = parsePmsReservationDetail(syntheticReservationDetail);
  assert.equal(parsed.reservation.id, syntheticReservationDetail.reservation.id);
  assert.equal(parsed.occupants[0]?.isPrimary, true);
});

test("rejects two primary occupants for one reservation detail", () => {
  const payload = structuredClone(syntheticReservationDetail);
  payload.occupants.push({
    ...payload.occupants[0],
    id: "20000000-0000-4000-8000-000000000002",
  });
  assert.throws(() => parsePmsReservationDetail(payload), PmsWorkspaceDataError);
});

test("rejects an unsupported high-risk feature claim", () => {
  const payload = structuredClone(syntheticContractPayload);
  payload.unavailable.raw_identity_images = "supported";
  assert.throws(() => parsePmsWorkspace(payload), PmsWorkspaceDataError);
});

test("PMS mutations preserve a browser request ID through retries", async () => {
  const [actions, forms] = await Promise.all([
    readFile(new URL("../src/app/pms-actions.ts", import.meta.url), "utf8"),
    readFile(new URL("../src/components/pms-forms.tsx", import.meta.url), "utf8"),
  ]);
  assert.match(actions, /hasTrustedMutationOrigin/);
  assert.match(actions, /actor\.permissions\.includes\(permission\)/);
  assert.match(actions, /p_expected_version/);
  assert.match(actions, /const requestId = formData\.get\("request_id"\)/);
  assert.match(actions, /p_request_identifier: requestId/);
  assert.doesNotMatch(actions, /p_request_identifier: crypto\.randomUUID\(\)/);
  assert.match(forms, /name="request_id"/);
  assert.match(forms, /if \(!requestIdInput\.value\)/);
  assert.match(forms, /requestIdInput\.value = crypto\.randomUUID\(\)/);
  assert.match(forms, /state\.status !== "unavailable"/);
  assert.doesNotMatch(actions, /service_role|createSupabaseAdminClient/);
});

test("broad operational views do not render occupant names", async () => {
  const viewUrls = [
    "../src/components/calendar-workspace.tsx",
    "../src/components/today-dashboard.tsx",
    "../src/app/guests/page.tsx",
  ];

  for (const relativeUrl of viewUrls) {
    const source = await readFile(new URL(relativeUrl, import.meta.url), "utf8");
    assert.doesNotMatch(source, /givenNames|familyName|given_names|family_name/);
  }
});

test("reservation names use the narrow actor-authorized audited detail RPC", async () => {
  const source = await readFile(new URL("../src/lib/pms.ts", import.meta.url), "utf8");
  assert.match(source, /hasPmsPermission\(authorized, "pms\.occupant\.read"\)/);
  assert.match(source, /supabase\.rpc\("pms_get_reservation_detail"/);
  assert.match(source, /p_target_reservation_id: reservationId/);
  assert.match(source, /p_request_identifier: crypto\.randomUUID\(\)/);
});
