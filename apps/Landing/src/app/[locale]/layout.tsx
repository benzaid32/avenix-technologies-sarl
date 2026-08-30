import type { Metadata } from "next";
import { notFound } from "next/navigation";
import "../globals.css";
import { content, isLocale, locales } from "@/lib/content";

type LocaleLayoutProps = Readonly<{
	children: React.ReactNode;
	params: Promise<{ locale: string }>;
}>;

export function generateStaticParams() {
	return locales.map((locale) => ({ locale }));
}

export async function generateMetadata({
	params,
}: LocaleLayoutProps): Promise<Metadata> {
	const { locale } = await params;

	if (!isLocale(locale)) {
		return {};
	}

	const isFrench = locale === "fr";
	const indexingApproved = process.env.AVENIX_PUBLIC_INDEXING === "true";

	return {
		title: isFrench
			? "Avenix — La réception repensée"
			: "Avenix — The front desk, rebuilt",
		description: content[locale].hero.copy,
		applicationName: "Avenix",
		category: "hospitality software",
		robots: indexingApproved
			? { index: true, follow: true }
			: { index: false, follow: false, noarchive: true },
		alternates: {
			languages: {
				fr: "/fr",
				en: "/en",
			},
		},
		openGraph: {
			type: "website",
			locale: isFrench ? "fr_MA" : "en_MA",
			title: isFrench
				? "Avenix — La réception repensée"
				: "Avenix — The front desk, rebuilt",
			description: content[locale].hero.copy,
			siteName: "Avenix",
		},
	};
}

export default async function LocaleLayout({
	children,
	params,
}: LocaleLayoutProps) {
	const { locale } = await params;

	if (!isLocale(locale)) {
		notFound();
	}

	return (
		<html lang={locale}>
			<body>{children}</body>
		</html>
	);
}
