import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const appRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const repoRoot = resolve(appRoot, "..", "..");

function readFromApp(path) {
  return readFileSync(join(appRoot, path), "utf8");
}

function readFromRepo(path) {
  return readFileSync(join(repoRoot, path), "utf8");
}

test("capacity expansion is hotel-owner initiated and add-only", () => {
  const page = readFromApp("src/app/inventory/add/page.tsx");
  const form = readFromApp("src/app/inventory/add/capacity-expansion-form.tsx");
  const action = readFromApp("src/app/inventory/add/actions.ts");
  const migration = readFromRepo(
    "supabase/migrations/20260828000006_property_profile_and_capacity_changes.sql",
  );

  assert.match(page, /requireAuthorizedPageWorkspace/);
  assert.match(page, /actor\.canManageReception/);
  assert.match(page, /lifecycle_status !== "active"/);
  assert.match(form, /Cette commande ajoute des unités/);
  assert.match(form, /Base d’abonnement/);
  assert.match(form, /ne déclenche aucun paiement/);
  assert.match(action, /hasTrustedMutationOrigin/);
  assert.match(action, /resolveAuthorizedWorkspace/);
  assert.match(action, /property_expand_inventory/);
  assert.match(action, /actor\.canManageReception/);

  const expansionStart = migration.indexOf(
    "create or replace function public.property_expand_inventory",
  );
  const expansionEnd = migration.indexOf(
    "alter function public.property_expand_inventory",
    expansionStart,
  );
  const expansion = migration.slice(expansionStart, expansionEnd);

  assert.match(expansion, /property_record\.lifecycle_status <> 'active'/);
  assert.match(expansion, /app_private\.is_owner_for_property/);
  assert.match(expansion, /for update/);
  assert.match(expansion, /insert into public\.units/);
  assert.match(
    expansion,
    /declared_unit_count = category\.declared_unit_count \+ additions\.added_count/,
  );
  assert.match(expansion, /set constraints[\s\S]*units_inventory_total_check/);
  assert.match(expansion, /inventory\.capacity\.expand/);
  assert.doesNotMatch(expansion, /delete from public\.(?:units|unit_categories|properties)/);
  assert.doesNotMatch(`${action}\n${expansion}`, /unit_price|invoice_id|payment_intent/i);
});

test("capacity command receipts are private, append-only, and contain no unit labels", () => {
  const migration = readFromRepo(
    "supabase/migrations/20260828000006_property_profile_and_capacity_changes.sql",
  );
  const tableStart = migration.indexOf(
    "create table app_private.property_capacity_change_receipts",
  );
  const tableEnd = migration.indexOf(
    "create trigger property_capacity_change_receipts_append_only",
    tableStart,
  );
  const receiptTable = migration.slice(tableStart, tableEnd);

  assert.match(receiptTable, /input_digest bytea not null/);
  assert.match(receiptTable, /previous_unit_count integer not null/);
  assert.match(receiptTable, /current_unit_count integer not null/);
  assert.doesNotMatch(receiptTable, /display_label|email|price|amount/);
  assert.match(migration, /property_capacity_change_receipts_append_only/);
  assert.match(migration, /property_capacity_change_receipts_no_truncate/);
  assert.match(migration, /property_capacity_change_receipts force row level security/);
  assert.match(
    migration,
    /revoke all on table app_private\.property_capacity_change_receipts[\s\S]*authenticated, service_role/,
  );
});
