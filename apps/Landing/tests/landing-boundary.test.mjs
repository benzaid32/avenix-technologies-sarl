import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import test from "node:test";
import { fileURLToPath } from "node:url";

const appRoot = fileURLToPath(new URL("..", import.meta.url));
const pageSource = readFileSync(`${appRoot}/src/app/[locale]/page.tsx`, "utf8");
const contentSource = readFileSync(`${appRoot}/src/lib/content.ts`, "utf8");
const footerSource = readFileSync(
	`${appRoot}/src/components/site-footer.tsx`,
	"utf8",
);
const headerSource = readFileSync(
	`${appRoot}/src/components/site-header.tsx`,
	"utf8",
);
const transitionSource = readFileSync(
	`${appRoot}/src/components/desk-mobile-transition.tsx`,
	"utf8",
);

test("runtime imports the founder-approved product, hardware, and hospitality media", () => {
	for (const asset of [
		"hero-desktop.webp",
		"hero-mobile.webp",
		"scanner-transparent.webp",
		"hardware-detail-strip.webp",
		"scanner-five-view.webp",
		"checkin-workflow.webp",
		"hospitality-reception.webp",
		"trust-architecture.webp",
		"pms-overview-concept.webp",
		"reservation-timeline-concept.webp",
		"guest-record-concept.webp",
		"export-review-concept.webp",
	]) {
		assert.match(pageSource, new RegExp(asset.replace(".", "\\.")));
	}

	for (const asset of [
		"desk-today.webp",
		"attention-card.webp",
		"phone-today.webp",
		"phone-operations.webp",
		"phone-exception.webp",
		"phones-final.webp",
	]) {
		assert.match(transitionSource, new RegExp(asset.replace(".", "\\.")));
	}
});

test("visual provenance stays visible without prototype narration", () => {
	assert.match(contentSource, /\u00c9tablissement de d\u00e9monstration/);
	assert.match(contentSource, /Demo property/);
	assert.match(contentSource, /Étude matérielle/);
	assert.match(contentSource, /Hardware study/);
	assert.match(contentSource, /Modèle système/);
	assert.match(contentSource, /System model/);
	assert.doesNotMatch(contentSource, /Données synthétiques|Synthetic data/);
	assert.doesNotMatch(
		contentSource,
		/interface concept|concept d'interface|not a production capture|pas une capture de production|not production evidence|pas une preuve de mise en production/i,
	);
	assert.doesNotMatch(
		`${contentSource}\n${footerSource}`,
		/product in development|produit en développement|pre-launch introduction|introduction pré-lancement|restore must be tested|restauration à tester|approved working boundary|périmètre de travail approuvé|future direction|direction future/i,
	);
});

test("public copy does not contain prohibited assurance or affiliation language", () => {
	assert.doesNotMatch(
		contentSource,
		/google[- ]level|google-secure|unbreachable|zero[- ]leak|automatically compliant|production-ready/i,
	);
	assert.doesNotMatch(
		contentSource,
		/trusted by|customers served|hours saved|%|\$\d|€\d/i,
	);
});

test("every selected runtime asset exists", () => {
	const assets = [
		"src/assets/brand/logo-horizontal-ink.png",
		"src/assets/brand/logo-horizontal-ink-trimmed.png",
		"src/assets/brand/logo-horizontal-reverse.png",
		"src/assets/brand/logo-horizontal-reverse-trimmed.png",
		"src/assets/media/hospitality-reception.webp",
		"src/assets/media/trust-architecture.webp",
		"src/assets/media/desk-mobile-transition/desk-today.webp",
		"src/assets/media/desk-mobile-transition/attention-card.webp",
		"src/assets/media/desk-mobile-transition/phone-today.webp",
		"src/assets/media/desk-mobile-transition/phone-operations.webp",
		"src/assets/media/desk-mobile-transition/phone-exception.webp",
		"src/assets/media/desk-mobile-transition/phones-final.webp",
		"src/assets/media/hero-desktop.webp",
		"src/assets/media/hero-mobile.webp",
		"src/assets/media/scanner-transparent.webp",
		"src/assets/media/hardware-detail-strip.webp",
		"src/assets/media/scanner-five-view.webp",
		"src/assets/media/checkin-workflow.webp",
		"src/assets/media/pms-overview-concept.webp",
		"src/assets/media/reservation-timeline-concept.webp",
		"src/assets/media/guest-record-concept.webp",
		"src/assets/media/export-review-concept.webp",
		"src/app/icon.png",
		...[
			"dark",
			"dark-compact",
			"reverse",
			"reverse-compact",
			"monochrome",
			"monochrome-compact",
		].flatMap((variant) => [
			`src/assets/corporate/avenix-technologies-sarl-${variant}.svg`,
			`src/assets/corporate/avenix-technologies-sarl-${variant}.png`,
		]),
	];

	for (const asset of assets) {
		assert.equal(
			existsSync(`${appRoot}/${asset}`),
			true,
			`${asset} must exist`,
		);
	}
});

test("the official company name is accessible text outside the corporate artwork", () => {
	assert.match(footerSource, /© 2026 Avenix Technologies SARL/);
	assert.match(footerSource, /alt="Avenix Technologies SARL"/);
	assert.match(footerSource, /footer-identity/);
	assert.match(footerSource, /footer-body/);
	assert.match(footerSource, /footer-supergraphic/);
	assert.match(footerSource, /logo-horizontal-ink-trimmed\.png/);
	const reverseSvg = readFileSync(
		`${appRoot}/src/assets/corporate/avenix-technologies-sarl-reverse.svg`,
		"utf8",
	);
	assert.match(reverseSvg, /TECHNOLOGIES SARL/);
	assert.doesNotMatch(reverseSvg, /©|2026/);
});

test("the mobile transition stays visibly planned without internal release narration", () => {
	assert.match(contentSource, /Compagnon mobile · Prévu/);
	assert.match(contentSource, /Mobile companion · Planned/);
	assert.match(contentSource, /données synthétiques/i);
	assert.match(contentSource, /synthetic data/i);
	assert.doesNotMatch(
		`${pageSource}\n${contentSource}\n${headerSource}\n${footerSource}\n${transitionSource}`,
		/01 Command desk|01 Poste de réception|Release 1|One property\. One front desk\.|Un établissement\. Une réception\.|#boundary/,
	);
});

test("the scroll scene is bounded, reversible, and progressively enhanced", () => {
	assert.match(transitionSource, /^"use client";/);
	assert.equal(
		(transitionSource.match(/className="transition-provenance"/g) ?? []).length,
		1,
	);
	assert.match(transitionSource, /requestAnimationFrame/);
	assert.match(transitionSource, /style\.setProperty/);
	assert.match(transitionSource, /prefers-reduced-motion: reduce/);
	assert.match(
		transitionSource,
		/removeEventListener\("scroll", handleScroll\)/,
	);
	assert.doesNotMatch(transitionSource, /useState|<canvas|<video|gsap/i);
});
