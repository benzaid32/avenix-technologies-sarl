import { expect, test } from "@playwright/test";

test.describe("public authentication boundary", () => {
  test("login is tenant-neutral, operable, and fits the viewport", async ({ page }) => {
    const browserErrors: string[] = [];
    page.on("console", (message) => {
      if (message.type() === "error") browserErrors.push(message.text());
    });
    page.on("pageerror", (error) => browserErrors.push(error.message));

    const response = await page.goto("/login");

    expect(response).not.toBeNull();
    expect(response?.headers()["cache-control"]).toContain("private");
    expect(response?.headers()["cache-control"]).toContain("no-store");
    expect(response?.headers()["content-security-policy"]).toContain("script-src 'self' 'nonce-");
    expect(response?.headers()["content-security-policy"]).toContain("frame-ancestors 'none'");
    expect(response?.headers()["x-content-type-options"]).toBe("nosniff");
    expect(response?.headers()["x-frame-options"]).toBe("DENY");

    await expect(page).toHaveTitle(/Connexion/);
    await expect(page.getByRole("img", { name: "Avenix" })).toBeVisible();
    await expect(page.getByRole("heading", { level: 1, name: "Se connecter" })).toBeVisible();
    await expect(page.getByLabel("Adresse e-mail professionnelle")).toBeVisible();
    await expect(page.getByLabel("Mot de passe", { exact: true })).toBeVisible();
    await expect(page.getByRole("button", { name: "Se connecter" })).toBeVisible();
    await expect(page.getByText("Riad Tifawt")).toHaveCount(0);

    const viewportFits = await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    );
    expect(viewportFits).toBe(true);

    await page.keyboard.press("Tab");
    await expect(page.getByRole("link", { name: "Avenix Desk, connexion" })).toBeFocused();

    const password = page.getByLabel("Mot de passe", { exact: true });
    await expect(password).toHaveAttribute("type", "password");
    await page.getByRole("button", { name: "Afficher le mot de passe" }).click();
    await expect(password).toHaveAttribute("type", "text");

    expect(browserErrors).toEqual([]);
  });

  test("service failure is explicit, branded, and fits the viewport", async ({ page }) => {
    await page.goto("/service-unavailable");

    await expect(page.getByRole("img", { name: "Avenix" })).toBeVisible();
    await expect(page.locator(".service-state-illustration")).toBeVisible();
    await expect(
      page.getByRole("heading", { level: 1, name: "Données indisponibles" }),
    ).toBeVisible();
    await expect(page.getByRole("link", { name: "Réessayer" })).toBeVisible();

    const viewportFits = await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    );
    expect(viewportFits).toBe(true);
  });

  test("protected workspace does not render before authentication", async ({ page }) => {
    await page.goto("/");
    await expect(page).toHaveURL(/\/login(?:\?|$)/);
    await expect(page.getByText("Riad Tifawt")).toHaveCount(0);
  });

  test("invitation verification is scanner-safe and clears the native bearer fragment", async ({
    page,
  }) => {
    const tokenHash = "a".repeat(48);

    await page.goto(`/accept-invite#flow=invite&token_hash=${tokenHash}&type=invite`);

    await expect(
      page.getByRole("heading", { level: 1, name: "Activer votre accès" }),
    ).toBeVisible();
    await expect(page.getByRole("button", { name: "Continuer" })).toBeVisible();
    await expect.poll(() => page.url()).not.toContain("token_hash");
    await expect.poll(() => page.url()).not.toContain("#flow=invite");
  });

  test("an invitation page load without a native token does not consume anything", async ({
    page,
  }) => {
    await page.goto("/accept-invite");

    await expect(
      page.getByRole("heading", { level: 1, name: "Activer votre accès" }),
    ).toBeVisible();
    await expect(page.getByText("Invitation non valide", { exact: true })).toBeVisible();
    await expect(page.getByRole("button", { name: "Continuer" })).toHaveCount(0);
  });
});
