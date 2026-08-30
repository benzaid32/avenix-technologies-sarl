import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import {
  assertPropertyWorkspaceSnapshot,
  PropertyWorkspaceDataError,
} from "../src/lib/property-workspace-model.ts";

const syntheticBoundaryFixture = {
  provenance: {
    kind: "customer_confirmation_pending",
    label: "Synthetic boundary test",
  },
  property: {
    id: "10000000-0000-4000-8000-000000000001",
    organizationId: "10000000-0000-4000-8000-000000000002",
    name: "Synthetic Test Property",
    city: "Test City",
    countryCode: "MA",
    inventory: {
      total: 3,
      categories: [
        { key: "test-room", label: "Test rooms", count: 2 },
        { key: "test-suite", label: "Test suites", count: 1 },
      ],
    },
  },
  datasets: [
    {
      key: "units",
      label: "Synthetic units",
      status: "summary_only",
      explanation: "Synthetic test state only.",
    },
    {
      key: "reservations",
      label: "Synthetic reservations",
      status: "not_loaded",
      explanation: "Synthetic test state only.",
    },
    {
      key: "housekeeping",
      label: "Synthetic housekeeping",
      status: "not_loaded",
      explanation: "Synthetic test state only.",
    },
    {
      key: "compliance",
      label: "Synthetic compliance",
      status: "not_loaded",
      explanation: "Synthetic test state only.",
    },
  ],
};

test("accepts a structurally consistent authorized workspace response", () => {
  assert.doesNotThrow(() => assertPropertyWorkspaceSnapshot(syntheticBoundaryFixture));
});

test("rejects an inconsistent inventory total", () => {
  const invalid = structuredClone(syntheticBoundaryFixture);
  invalid.property.inventory.total = 4;

  assert.throws(() => assertPropertyWorkspaceSnapshot(invalid), PropertyWorkspaceDataError);
});

test("rejects duplicate category identities", () => {
  const invalid = structuredClone(syntheticBoundaryFixture);
  invalid.property.inventory.categories[1].key = "test-room";

  assert.throws(() => assertPropertyWorkspaceSnapshot(invalid), PropertyWorkspaceDataError);
});

test("production resolver has no hardcoded property fallback", async () => {
  const source = await readFile(
    new URL("../src/lib/property-workspace.ts", import.meta.url),
    "utf8",
  );

  assert.doesNotMatch(source, /Riad Tifawt|onboardingRepository|findByProperty/);
  assert.match(source, /\.eq\("user_id", userId\)/);
  assert.match(source, /\.eq\("membership_status", "active"\)/);
  assert.match(source, /claimsData\?\.claims\?\.aal !== "aal2"/);
  assert.match(source, /permissions\.has\("property\.read"\)/);
  assert.match(source, /permissions\.has\("inventory\.read"\)/);
});
