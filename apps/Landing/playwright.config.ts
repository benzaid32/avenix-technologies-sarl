import { defineConfig, devices } from "@playwright/test";

const baseURL = process.env.PLAYWRIGHT_BASE_URL ?? "http://localhost:3200";
const usesExternalServer = process.env.PLAYWRIGHT_BASE_URL !== undefined;

export default defineConfig({
	testDir: "./tests-e2e",
	outputDir: "./test-results",
	fullyParallel: false,
	forbidOnly: true,
	preserveOutput: "always",
	retries: 0,
	reporter: "list",
	use: {
		baseURL,
		trace: "retain-on-failure",
	},
	...(usesExternalServer
		? {}
		: {
				webServer: {
					command: "corepack pnpm start",
					port: 3200,
					reuseExistingServer: false,
					timeout: 120_000,
				},
			}),
	projects: [
		{ name: "desktop-chromium", use: { ...devices["Desktop Chrome"] } },
		{
			name: "mobile-chromium",
			use: {
				...devices["Desktop Chrome"],
				viewport: { width: 390, height: 844 },
			},
		},
	],
});
