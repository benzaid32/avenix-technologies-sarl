export type InventoryCategory = {
  key: string;
  label: string;
  count: number;
};

export type OperationalDatasetKey = "units" | "reservations" | "housekeeping" | "compliance";

export type OperationalDatasetState = {
  key: OperationalDatasetKey;
  label: string;
  status: "summary_only" | "not_loaded";
  explanation: string;
};

export type PropertyWorkspaceSnapshot = {
  provenance: {
    kind: "customer_confirmed" | "customer_confirmation_pending" | "system_record";
    label: string;
  };
  property: {
    id: string;
    organizationId: string;
    name: string;
    city: string;
    countryCode: "MA";
    inventory: {
      total: number;
      categories: readonly InventoryCategory[];
    };
  };
  datasets: readonly OperationalDatasetState[];
};

export class PropertyWorkspaceDataError extends Error {
  override readonly name = "PropertyWorkspaceDataError";
}

const expectedDatasetKeys = new Set<OperationalDatasetKey>([
  "units",
  "reservations",
  "housekeeping",
  "compliance",
]);

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null;
}

export function isBoundedText(value: unknown, maximumLength: number): value is string {
  return typeof value === "string" && value.trim().length > 0 && value.length <= maximumLength;
}

export function isUuid(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value)
  );
}

export function isSafeCount(value: unknown): value is number {
  return Number.isSafeInteger(value) && Number(value) >= 0 && Number(value) <= 10_000;
}

function rejectInvalidSnapshot(): never {
  throw new PropertyWorkspaceDataError("The property workspace response is invalid.");
}

export function assertPropertyWorkspaceSnapshot(
  value: unknown,
): asserts value is PropertyWorkspaceSnapshot {
  if (!isRecord(value) || !isRecord(value.provenance) || !isRecord(value.property)) {
    rejectInvalidSnapshot();
  }

  const { provenance, property } = value;

  if (
    (provenance.kind !== "customer_confirmed" &&
      provenance.kind !== "customer_confirmation_pending" &&
      provenance.kind !== "system_record") ||
    !isBoundedText(provenance.label, 160) ||
    !isUuid(property.id) ||
    !isUuid(property.organizationId) ||
    !isBoundedText(property.name, 160) ||
    !isBoundedText(property.city, 120) ||
    property.countryCode !== "MA" ||
    !isRecord(property.inventory) ||
    !isSafeCount(property.inventory.total) ||
    property.inventory.total === 0 ||
    !Array.isArray(property.inventory.categories) ||
    property.inventory.categories.length === 0 ||
    property.inventory.categories.length > 100 ||
    !Array.isArray(value.datasets) ||
    value.datasets.length !== expectedDatasetKeys.size
  ) {
    rejectInvalidSnapshot();
  }

  const categoryKeys = new Set<string>();
  let categoryTotal = 0;

  for (const category of property.inventory.categories) {
    if (
      !isRecord(category) ||
      !isBoundedText(category.key, 128) ||
      !/^[a-z0-9][a-z0-9:_-]{1,127}$/.test(category.key) ||
      categoryKeys.has(category.key) ||
      !isBoundedText(category.label, 120) ||
      !isSafeCount(category.count)
    ) {
      rejectInvalidSnapshot();
    }

    categoryKeys.add(category.key);
    categoryTotal += category.count;
  }

  if (categoryTotal !== property.inventory.total) {
    rejectInvalidSnapshot();
  }

  const datasetKeys = new Set<string>();

  for (const dataset of value.datasets) {
    if (
      !isRecord(dataset) ||
      !expectedDatasetKeys.has(dataset.key as OperationalDatasetKey) ||
      datasetKeys.has(String(dataset.key)) ||
      !isBoundedText(dataset.label, 100) ||
      (dataset.status !== "summary_only" && dataset.status !== "not_loaded") ||
      !isBoundedText(dataset.explanation, 500)
    ) {
      rejectInvalidSnapshot();
    }

    datasetKeys.add(String(dataset.key));
  }
}
