import { expect, test } from "@playwright/test";

test("renders a clean credential-free operator login", async ({ page }, testInfo) => {
  const browserErrors: string[] = [];
  page.on("console", (message) => {
    if (message.type() === "error") browserErrors.push(message.text());
  });
  page.on("pageerror", (error) => browserErrors.push(error.message));
  const response = await page.goto("/login");
  expect(response?.status()).toBe(200);
  await expect(page).toHaveTitle("Sign in · Avenix Control");
  await expect(page.getByRole("img", { name: "Avenix" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Manage client access" })).toBeVisible();
  const email = page.getByLabel("Avenix email");
  const password = page.getByLabel("Password", { exact: true });
  await expect(email).toHaveValue("");
  await expect(password).toHaveValue("");
  await expect(page.getByText("No customer data is accessible from this screen.")).toBeVisible();

  await page.keyboard.press("Tab");
  await expect(email).toBeFocused();
  await page.screenshot({
    fullPage: true,
    path: testInfo.outputPath(`login-${testInfo.project.name}.png`),
  });
  expect(browserErrors).toEqual([]);
});

test("renders an explicit branded service failure without viewport overflow", async ({
  page,
}, testInfo) => {
  const response = await page.goto("/service-unavailable");
  expect(response?.status()).toBe(200);
  await expect(page.getByRole("img", { name: "Avenix" })).toBeVisible();
  await expect(page.locator(".control-state-illustration")).toBeVisible();
  await expect(page.getByRole("heading", { name: "Client control is closed" })).toBeVisible();
  await expect(page.getByRole("link", { name: "Return to sign in" })).toBeVisible();

  const viewportFits = await page.evaluate(
    () => document.documentElement.scrollWidth <= window.innerWidth,
  );
  expect(viewportFits).toBe(true);
  await page.screenshot({
    fullPage: true,
    path: testInfo.outputPath(`service-unavailable-${testInfo.project.name}.png`),
  });
});

test("renders a founder recovery request without exposing the account", async ({
  page,
}, testInfo) => {
  const response = await page.goto("/forgot-password");
  expect(response?.status()).toBe(200);
  await expect(page).toHaveTitle("Recover password · Avenix Control");
  await expect(page.getByRole("heading", { name: "Reset your password" })).toBeVisible();
  await expect(page.getByLabel("Avenix email")).toHaveValue("");
  await expect(page.locator('a[href^="mailto:"]')).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Send recovery email" })).toBeEnabled();
  await expect(page.getByText("Account recovery is temporarily unavailable.")).toHaveCount(0);
  await page.screenshot({
    fullPage: true,
    path: testInfo.outputPath(`recovery-${testInfo.project.name}.png`),
  });
});

test("redirects an anonymous operator away from the protected client registry", async ({
  page,
}) => {
  await page.goto("/");
  expect(["/login", "/service-unavailable"]).toContain(new URL(page.url()).pathname);
});

test("redirects an anonymous operator away from property creation", async ({ page }) => {
  await page.goto("/properties/new");
  expect(["/login", "/service-unavailable"]).toContain(new URL(page.url()).pathname);
});

test("redirects an anonymous operator away from property editing", async ({ page }) => {
  await page.goto("/properties/66000000-0000-4000-8000-000000000102/edit");
  expect(["/login", "/service-unavailable"]).toContain(new URL(page.url()).pathname);
});

test("serves restrictive browser headers", async ({ request }) => {
  const response = await request.get("/login");
  expect(response.headers()["x-frame-options"]).toBe("DENY");
  expect(response.headers()["x-robots-tag"]).toContain("noindex");
  expect(response.headers()["permissions-policy"]).toContain("camera=()");
  expect(response.headers()["content-security-policy"]).toContain("frame-ancestors 'none'");
  expect(response.headers()["content-security-policy"]).toContain(
    "frame-src https://challenges.cloudflare.com",
  );
});

test("rejects an invalid recovery code on the pinned local origin", async ({ request }) => {
  const response = await request.get("/auth/callback?flow=recovery&code=untrusted", {
    maxRedirects: 0,
  });
  expect(response.status()).toBe(303);
  expect(response.headers().location).toBe("http://localhost:3100/login?recovery=invalid");
});

test("sign-out clears Control cookie chunks and preserves the PMS cookie", async ({ request }) => {
  const response = await request.post("/auth/sign-out", {
    headers: {
      cookie:
        "avenix-control-auth=fake; avenix-control-auth.0=fake; avenix-control-auth-code-verifier=fake; avenix-pms-auth=keep",
      origin: "http://localhost:3100",
    },
    maxRedirects: 0,
  });

  expect(response.status()).toBe(303);
  expect(response.headers().location).toBe("http://localhost:3100/login");
  const setCookies = response
    .headersArray()
    .filter((header) => header.name.toLowerCase() === "set-cookie")
    .map((header) => header.value)
    .join("\n");
  expect(setCookies).toContain("avenix-control-auth=");
  expect(setCookies).toContain("avenix-control-auth.0=");
  expect(setCookies).toContain("avenix-control-auth-code-verifier=");
  expect(setCookies).not.toContain("avenix-pms-auth=");
});

test("sign-out rejects a cross-origin POST without changing cookies", async ({ request }) => {
  const response = await request.post("/auth/sign-out", {
    headers: {
      cookie: "avenix-control-auth=fake",
      origin: "https://example.invalid",
    },
    maxRedirects: 0,
  });

  expect(response.status()).toBe(403);
  expect(
    response.headersArray().filter((header) => header.name.toLowerCase() === "set-cookie"),
  ).toEqual([]);
});

test("sign-out accepts a same-origin browser POST when Origin is omitted", async ({ request }) => {
  const response = await request.post("/auth/sign-out", {
    headers: {
      cookie: "avenix-control-auth=fake; avenix-pms-auth=keep",
      "sec-fetch-site": "same-origin",
    },
    maxRedirects: 0,
  });

  expect(response.status()).toBe(303);
  const setCookies = response
    .headersArray()
    .filter((header) => header.name.toLowerCase() === "set-cookie")
    .map((header) => header.value)
    .join("\n");
  expect(setCookies).toContain("avenix-control-auth=");
  expect(setCookies).not.toContain("avenix-pms-auth=");
});
