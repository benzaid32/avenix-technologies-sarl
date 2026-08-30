import Image from "next/image";
import Link from "next/link";
import logo from "@/assets/brand/logo-horizontal-ink.png";
import type { Locale } from "@/lib/content";

type SiteHeaderProps = {
	locale: Locale;
	labels: {
		product: string;
		workflow: string;
		access: string;
	};
	accessHref: string | null;
};

export function SiteHeader({ locale, labels, accessHref }: SiteHeaderProps) {
	return (
		<header className="site-header">
			<div className="header-inner">
				<Link
					className="brand-link"
					href={`/${locale}`}
					aria-label="Avenix — home"
				>
					<Image
						className="brand-logo"
						src={logo}
						alt="Avenix"
						priority
						sizes="144px"
					/>
				</Link>

				<nav
					className="primary-nav"
					aria-label={
						locale === "fr" ? "Navigation principale" : "Primary navigation"
					}
				>
					<a href="#product">{labels.product}</a>
					<a href="#workflow">{labels.workflow}</a>
				</nav>

				<div className="header-actions">
					<fieldset className="language-switch">
						<legend className="visually-hidden">
							{locale === "fr" ? "Choisir la langue" : "Choose language"}
						</legend>
						<Link
							href="/fr"
							lang="fr"
							aria-current={locale === "fr" ? "page" : undefined}
						>
							FR
						</Link>
						<span aria-hidden="true">/</span>
						<Link
							href="/en"
							lang="en"
							aria-current={locale === "en" ? "page" : undefined}
						>
							EN
						</Link>
					</fieldset>
					{accessHref ? (
						<a className="header-access" href={accessHref}>
							{labels.access}
							<span aria-hidden="true">↗</span>
						</a>
					) : null}
				</div>
			</div>
		</header>
	);
}
