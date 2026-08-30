import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import sharp from "sharp";

const appRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const sourceRoot = resolve(appRoot, "avenix-landing-assets/brand");
const outputRoot = resolve(appRoot, "src/assets/corporate");
const runtimeBrandRoot = resolve(appRoot, "src/assets/brand");

const variants = [
	{ name: "reverse", source: "logo-horizontal-reverse.png", ink: "#f4f0e7" },
	{ name: "dark", source: "logo-horizontal-ink.png", ink: "#142622" },
	{
		name: "monochrome",
		source: "logo-horizontal-ink.png",
		ink: "#000000",
		monochrome: true,
	},
];

const layouts = [
	{
		suffix: "",
		width: 1320,
		subtitleSize: 56,
		letterSpacing: 10,
		pngWidth: 1600,
	},
	{
		suffix: "-compact",
		width: 720,
		subtitleSize: 32,
		letterSpacing: 5,
		pngWidth: 960,
	},
];

function makeSvg({ dataUri, imageRatio, ink, layout, monochrome }) {
	const imageHeight = Math.round(layout.width / imageRatio);
	const subtitleX = Math.round(layout.width * 0.29);
	const subtitleY = imageHeight + Math.round(layout.subtitleSize * 1.2);
	const height = subtitleY + Math.round(layout.subtitleSize * 0.34);
	const filter = monochrome
		? `
  <defs>
    <filter id="monochrome" color-interpolation-filters="sRGB">
      <feColorMatrix type="matrix" values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 1 0" />
    </filter>
  </defs>`
		: "";
	const filterAttribute = monochrome ? ' filter="url(#monochrome)"' : "";

	return `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" role="img" aria-labelledby="title" viewBox="0 0 ${layout.width} ${height}">
  <title id="title">Avenix Technologies SARL</title>${filter}
  <image href="${dataUri}" xlink:href="${dataUri}" width="${layout.width}" height="${imageHeight}" preserveAspectRatio="xMidYMid meet"${filterAttribute} />
  <text x="${subtitleX}" y="${subtitleY}" fill="${ink}" font-family="Arial, Helvetica, sans-serif" font-size="${layout.subtitleSize}" font-weight="700" letter-spacing="${layout.letterSpacing}">TECHNOLOGIES SARL</text>
</svg>
`;
}

await mkdir(outputRoot, { recursive: true });
await mkdir(runtimeBrandRoot, { recursive: true });

for (const sourceName of [
	"logo-horizontal-ink.png",
	"logo-horizontal-reverse.png",
]) {
	const source = resolve(sourceRoot, sourceName);
	const outputName = sourceName.replace(".png", "-trimmed.png");
	await sharp(source)
		.trim({ background: { r: 0, g: 0, b: 0, alpha: 0 } })
		.png({ compressionLevel: 9 })
		.toFile(resolve(runtimeBrandRoot, outputName));
}

for (const variant of variants) {
	const source = await readFile(resolve(sourceRoot, variant.source));
	const { data, info } = await sharp(source)
		.trim({ background: { r: 0, g: 0, b: 0, alpha: 0 } })
		.png()
		.toBuffer({ resolveWithObject: true });
	const dataUri = `data:image/png;base64,${data.toString("base64")}`;
	const imageRatio = info.width / info.height;

	for (const layout of layouts) {
		const basename = `avenix-technologies-sarl-${variant.name}${layout.suffix}`;
		const svg = makeSvg({
			dataUri,
			imageRatio,
			ink: variant.ink,
			layout,
			monochrome: variant.monochrome,
		});
		const svgPath = resolve(outputRoot, `${basename}.svg`);
		await writeFile(svgPath, svg, "utf8");
		await sharp(Buffer.from(svg))
			.resize({ width: layout.pngWidth })
			.png({ compressionLevel: 9 })
			.toFile(resolve(outputRoot, `${basename}.png`));
	}
}

console.log(
	`Generated ${variants.length * layouts.length * 2} corporate lockups and 2 trimmed brand signatures.`,
);
