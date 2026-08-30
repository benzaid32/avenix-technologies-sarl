import { expect, test } from "@playwright/test";

test("the root selects the French experience", async ({ page }) => {
	await page.goto("/");
	await expect(page).toHaveURL(/\/fr$/);
	await expect(page.locator("html")).toHaveAttribute("lang", "fr");
	await expect(
		page.getByRole("heading", {
			level: 1,
			name: "Pilotez la réception. Depuis une seule vue claire.",
		}),
	).toBeVisible();
});

test("both languages use concise visual provenance labels", async ({
	page,
}) => {
	await page.goto("/en");
	await expect(page.locator("html")).toHaveAttribute("lang", "en");
	const transitionProvenance = page.locator(
		".desk-mobile-scene .transition-provenance",
	);
	await expect(transitionProvenance).toHaveCount(1);
	await expect(transitionProvenance).toHaveText("Demo property");
	await expect(transitionProvenance).toBeVisible();
	await expect(page.getByText("Hardware study", { exact: true })).toBeVisible();
	await expect(page.getByText("System model", { exact: true })).toBeVisible();
	await expect(
		page.getByText("Mobile companion · Planned", {
			exact: true,
		}),
	).toBeVisible();
	await expect(page.getByAltText("Avenix Technologies SARL")).toBeVisible();
	await expect(
		page.getByText("© 2026 Avenix Technologies SARL", { exact: true }),
	).toBeVisible();

	await page
		.getByRole("banner")
		.getByRole("link", { name: "FR", exact: true })
		.click();
	await expect(page).toHaveURL(/\/fr$/);
	await expect(
		page.locator(".desk-mobile-scene .transition-provenance"),
	).toHaveText("Établissement de démonstration");
	await expect(page.getByText("Release 1", { exact: true })).toHaveCount(0);
});

test("layout has no horizontal overflow and preserves keyboard entry", async ({
	page,
}, testInfo) => {
	await page.emulateMedia({ reducedMotion: "reduce" });
	await page.goto("/fr");

	const dimensions = await page.evaluate(() => ({
		clientWidth: document.documentElement.clientWidth,
		scrollWidth: document.documentElement.scrollWidth,
	}));
	expect(dimensions.scrollWidth).toBeLessThanOrEqual(
		dimensions.clientWidth + 1,
	);

	await page.keyboard.press("Tab");
	await expect(
		page.getByRole("link", { name: "Aller au contenu" }),
	).toBeFocused();

	for (const image of await page.locator("img:visible").all()) {
		await image.scrollIntoViewIfNeeded();
	}
	await page.waitForLoadState("networkidle");
	await page.evaluate(() => window.scrollTo(0, 0));

	await page.screenshot({
		path: testInfo.outputPath(`landing-fr-${testInfo.project.name}.png`),
		fullPage: true,
		animations: "disabled",
	});

	const footerFrenchLink = page
		.getByRole("contentinfo")
		.getByRole("link", { name: "FR", exact: true });
	await footerFrenchLink.focus();
	await expect(footerFrenchLink).toBeFocused();
	const focusOutlineWidth = await footerFrenchLink.evaluate((element) =>
		Number.parseFloat(getComputedStyle(element).outlineWidth),
	);
	expect(focusOutlineWidth).toBeGreaterThanOrEqual(2);
});

test("the desk-to-mobile scene follows scroll and reverses", async ({
	page,
}, testInfo) => {
	await page.goto("/en");
	const scene = page.locator(".desk-mobile-scene");
	await expect(scene).toHaveAttribute("data-motion", "enhanced");

	const seek = async (progress: number) => {
		await scene.evaluate((element, value) => {
			const top = window.scrollY + element.getBoundingClientRect().top;
			const travel = element.clientHeight - window.innerHeight;
			window.scrollTo({ top: top + travel * value, behavior: "instant" });
		}, progress);
		await expect
			.poll(async () =>
				Math.abs(
					Number.parseFloat(
						await scene.evaluate((element) =>
							element.style.getPropertyValue("--scene-progress"),
						),
					) - progress,
				),
			)
			.toBeLessThan(0.04);
	};

	await seek(0.53);
	const midpoint = Number.parseFloat(
		await scene.evaluate((element) =>
			element.style.getPropertyValue("--scene-progress"),
		),
	);
	await page.screenshot({
		path: testInfo.outputPath(`transition-mid-${testInfo.project.name}.png`),
		animations: "disabled",
	});

	await seek(0.26);
	const reversed = Number.parseFloat(
		await scene.evaluate((element) =>
			element.style.getPropertyValue("--scene-progress"),
		),
	);
	expect(reversed).toBeLessThan(midpoint);

	await seek(0.97);
	await expect(
		page.getByRole("heading", {
			level: 2,
			name: "The desk does not end at the desk.",
		}),
	).toBeVisible();
	await page.screenshot({
		path: testInfo.outputPath(`transition-final-${testInfo.project.name}.png`),
		animations: "disabled",
	});

	const dimensions = await page.evaluate(() => ({
		clientWidth: document.documentElement.clientWidth,
		scrollWidth: document.documentElement.scrollWidth,
	}));
	expect(dimensions.scrollWidth).toBeLessThanOrEqual(
		dimensions.clientWidth + 1,
	);
});

test("reduced motion renders the complete static mobile composition", async ({
	page,
}) => {
	await page.emulateMedia({ reducedMotion: "reduce" });
	await page.goto("/en");
	const scene = page.locator(".desk-mobile-scene");
	await expect(scene).toHaveAttribute("data-motion", "reduced");
	await expect(
		page.getByAltText(
			"Three planned Avenix mobile screens for Today, Operations, and a room exception",
		),
	).toBeVisible();
	await expect(
		page.getByRole("heading", {
			level: 2,
			name: "The desk does not end at the desk.",
		}),
	).toBeVisible();
	const sceneHeight = await scene.evaluate((element) => element.clientHeight);
	const viewportHeight = await page.evaluate(() => window.innerHeight);
	expect(sceneHeight).toBeLessThan(viewportHeight * 1.6);
});
