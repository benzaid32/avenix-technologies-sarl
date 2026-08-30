import Image from "next/image";
import Link from "next/link";
import logoInkSignature from "@/assets/brand/logo-horizontal-ink-trimmed.png";
import corporateDark from "@/assets/corporate/avenix-technologies-sarl-dark.png";
import corporateDarkCompact from "@/assets/corporate/avenix-technologies-sarl-dark-compact.png";
import type { Locale } from "@/lib/content";

type SiteFooterProps = {
	locale: Locale;
	navigation: {
		product: string;
		workflow: string;
		access: string;
	};
	accessHref: string | null;
	statement: string;
	routes: string;
};

export function SiteFooter({
	locale,
	navigation,
	accessHref,
	statement,
	routes,
}: SiteFooterProps) {
	const labels =
		locale === "fr"
			? {
					explore: "Explorer",
					access: "Accès",
					language: "Langue",
					location: "Ouarzazate, Maroc",
					invitation: "Accès nominatif, sur invitation.",
				}
			: {
					explore: "Explore",
					access: "Access",
					language: "Language",
					location: "Ouarzazate, Morocco",
					invitation: "Named access, by invitation.",
				};

	return (
		<footer className="site-footer">
			<div className="footer-identity">
				<picture>
					<source
						media="(max-width: 620px)"
						srcSet={corporateDarkCompact.src}
					/>
					<Image
						className="footer-corporate-lockup"
						src={corporateDark}
						alt="Avenix Technologies SARL"
						sizes="(max-width: 620px) 205px, 250px"
					/>
				</picture>
				<div className="footer-identity-meta">
					<p className="footer-location">{labels.location}</p>
					<fieldset className="footer-language-switch">
						<legend className="visually-hidden">{labels.language}</legend>
						<Link
							href="/fr"
							lang="fr"
							aria-current={locale === "fr" ? "page" : undefined}
						>
							FR
						</Link>
						<Link
							href="/en"
							lang="en"
							aria-current={locale === "en" ? "page" : undefined}
						>
							EN
						</Link>
						<span className="visually-hidden">{routes}</span>
					</fieldset>
				</div>
			</div>

			<div className="footer-body">
				<div className="footer-message">
					<p className="footer-statement">{statement}</p>
				</div>
				<div className="footer-directory">
					<nav className="footer-column" aria-label={labels.explore}>
						<h2>{labels.explore}</h2>
						<a href="#product">{navigation.product}</a>
						<a href="#workflow">{navigation.workflow}</a>
						<a href="#trust">{locale === "fr" ? "Confiance" : "Trust"}</a>
					</nav>
					<div className="footer-column footer-access">
						<h2>{labels.access}</h2>
						{accessHref ? (
							<a className="footer-access-link" href={accessHref}>
								<span>{navigation.access}</span>
								<span aria-hidden="true">↗</span>
							</a>
						) : null}
						<p>{labels.invitation}</p>
					</div>
				</div>
			</div>

			<div className="footer-supergraphic" aria-hidden="true">
				<Image
					src={logoInkSignature}
					alt=""
					sizes="(max-width: 620px) calc(100vw - 52px), 1160px"
				/>
			</div>

			<div className="footer-bottom">
				<p>© 2026 Avenix Technologies SARL</p>
			</div>
		</footer>
	);
}
