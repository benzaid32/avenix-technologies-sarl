import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const appRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");

function source(path) {
  return readFileSync(join(appRoot, path), "utf8");
}

test("brand assets replace the placeholder mark across public and PMS shells", () => {
  const brand = source("src/components/brand-lockup.tsx");
  const login = source("src/app/login/page.tsx");
  const shell = source("src/components/app-shell.tsx");

  assert.match(brand, /logo-horizontal-ink\.png/);
  assert.match(login, /<BrandLockup preload \/>/);
  assert.match(shell, /<BrandLockup preload \/>/);
  assert.doesNotMatch(`${login}\n${shell}`, /wordmark-mark/);
  assert.equal(existsSync(join(appRoot, "src/app/favicon.ico")), true);
  assert.equal(existsSync(join(appRoot, "src/app/icon.png")), true);
  assert.equal(existsSync(join(appRoot, "src/app/apple-icon.png")), true);
  assert.equal(existsSync(join(appRoot, "src/app/icon.svg")), false);
});

test("illustrations are limited to honest empty and unavailable states", () => {
  const login = source("src/app/login/page.tsx");
  const reservations = source("src/app/reservations/page.tsx");
  const guests = source("src/app/guests/page.tsx");
  const unavailable = source("src/app/service-unavailable/page.tsx");
  const layout = source("src/app/layout.tsx");

  assert.doesNotMatch(login, /auth-login-hero/);
  assert.match(reservations, /empty-reservations\.png/);
  assert.match(reservations, /reservations\.length === 0/);
  assert.match(guests, /empty-guest-records\.png/);
  assert.match(guests, /reservations\.length === 0/);
  assert.match(unavailable, /state-connection-unavailable\.png/);
  assert.doesNotMatch(
    `${login}\n${reservations}\n${guests}\n${unavailable}`,
    /empty-export-review/,
  );
  assert.doesNotMatch(layout, /manifest|openGraph/);
});
