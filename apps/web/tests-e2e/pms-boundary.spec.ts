import { expect, test } from "@playwright/test";

const protectedPmsRoutes = [
  "/",
  "/calendar",
  "/reservations",
  "/guests",
  "/inventory",
  "/inventory/add",
  "/team",
  "/mfa",
  "/set-password",
  "/access-pending",
];

test.describe("PMS authentication boundary", () => {
  for (const route of protectedPmsRoutes) {
    test(`${route} does not disclose property operations without a session`, async ({ page }) => {
      await page.goto(route);
      await expect(page).toHaveURL(/\/login(?:\?|$)/);
      await expect(page.getByText("Riad Tifawt")).toHaveCount(0);
    });
  }
});
