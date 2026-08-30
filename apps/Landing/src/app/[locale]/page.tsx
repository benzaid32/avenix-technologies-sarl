import Image from "next/image";
import { notFound } from "next/navigation";
import checkinWorkflow from "@/assets/media/checkin-workflow.webp";
import exportReview from "@/assets/media/export-review-concept.webp";
import guestRecord from "@/assets/media/guest-record-concept.webp";
import hardwareDetail from "@/assets/media/hardware-detail-strip.webp";
import heroDesktop from "@/assets/media/hero-desktop.webp";
import heroMobile from "@/assets/media/hero-mobile.webp";
import hospitalityReception from "@/assets/media/hospitality-reception.webp";
import overviewConcept from "@/assets/media/pms-overview-concept.webp";
import reservationTimeline from "@/assets/media/reservation-timeline-concept.webp";
import scannerFiveView from "@/assets/media/scanner-five-view.webp";
import scannerTransparent from "@/assets/media/scanner-transparent.webp";
import trustArchitecture from "@/assets/media/trust-architecture.webp";
import { DeskMobileTransition } from "@/components/desk-mobile-transition";
import { SiteFooter } from "@/components/site-footer";
import { SiteHeader } from "@/components/site-header";
import { content, getClientAccessUrl, isLocale } from "@/lib/content";

type LandingPageProps = { params: Promise<{ locale: string }> };

export default async function LandingPage({ params }: LandingPageProps) {
	const { locale } = await params;
	if (!isLocale(locale)) notFound();

	const copy = content[locale];
	const accessHref = getClientAccessUrl();
	const workflowImages = [
		reservationTimeline,
		guestRecord,
		exportReview,
	] as const;

	return (
		<>
			<a className="skip-link" href="#main-content">
				{copy.skip}
			</a>
			<div className="top-shell">
				<SiteHeader locale={locale} labels={copy.nav} accessHref={accessHref} />
			</div>

			<main id="main-content">
				<section className="hero-panel" aria-labelledby="hero-title">
					<div className="hero-copy">
						<p className="kicker kicker-light">{copy.hero.eyebrow}</p>
						<h1 id="hero-title">{copy.hero.title}</h1>
						<p className="hero-lead">{copy.hero.copy}</p>
						<div className="hero-actions">
							<a className="pill pill-light" href="#product">
								{copy.hero.cta}
							</a>
						</div>
					</div>
					<figure className="hero-media">
						<Image
							className="hero-desktop-art"
							src={heroDesktop}
							alt={copy.hero.imageAlt}
							priority
							sizes="(max-width: 720px) 1px, 96vw"
						/>
						<Image
							className="hero-mobile-art"
							src={heroMobile}
							alt={copy.hero.imageAlt}
							priority
							sizes="(max-width: 720px) 94vw, 1px"
						/>
						<figcaption>{copy.hero.disclosure}</figcaption>
					</figure>
				</section>

				<section className="audience-strip" aria-label={copy.audience.line}>
					<p>{copy.audience.line}</p>
					<ul>
						{copy.audience.items.map((item) => (
							<li key={item}>{item}</li>
						))}
					</ul>
				</section>

				<section className="content-section intro-section">
					<div className="intro-card">
						<div className="intro-copy">
							<p className="kicker">{copy.intro.eyebrow}</p>
							<h2>{copy.intro.title}</h2>
							<p>{copy.intro.copy}</p>
							<a className="pill pill-dark" href="#workflow">
								{copy.intro.button}
							</a>
						</div>
						<Image
							src={hospitalityReception}
							alt={copy.intro.imageAlt}
							sizes="(max-width: 760px) 94vw, 48vw"
						/>
					</div>
				</section>

				<section
					className="content-section workflow-section"
					id="workflow"
					aria-labelledby="workflow-title"
				>
					<div className="section-heading">
						<p className="kicker">{copy.workflow.eyebrow}</p>
						<h2 id="workflow-title">{copy.workflow.title}</h2>
						<p>{copy.workflow.copy}</p>
					</div>
					<div className="workflow-grid">
						{copy.workflow.steps.map((step, index) => {
							const src = workflowImages[index];
							if (!src) return null;

							return (
								<article key={step.number} className="workflow-card">
									<div className="workflow-card-copy">
										<span>{step.number}</span>
										<h3>{step.title}</h3>
										<p>{step.copy}</p>
									</div>
									<figure>
										<Image
											src={src}
											alt={step.imageAlt}
											sizes="(max-width: 760px) 90vw, 30vw"
										/>
										<figcaption>{copy.workflow.disclosure}</figcaption>
									</figure>
								</article>
							);
						})}
					</div>
				</section>

				<section
					className="content-section overview-section"
					id="product"
					aria-labelledby="overview-title"
				>
					<div className="overview-panel">
						<div className="overview-copy">
							<p className="kicker">{copy.overview.eyebrow}</p>
							<h2 id="overview-title">{copy.overview.title}</h2>
							<p>{copy.overview.copy}</p>
							<ul>
								{copy.overview.tags.map((tag) => (
									<li key={tag}>{tag}</li>
								))}
							</ul>
						</div>
						<figure>
							<Image
								src={overviewConcept}
								alt={copy.overview.imageAlt}
								sizes="(max-width: 760px) 90vw, 58vw"
							/>
							<figcaption>{copy.overview.disclosure}</figcaption>
						</figure>
					</div>
				</section>

				<section
					className="content-section hardware-section"
					aria-labelledby="hardware-title"
				>
					<div className="hardware-main">
						<div className="hardware-copy">
							<p className="kicker">{copy.hardware.eyebrow}</p>
							<h2 id="hardware-title">{copy.hardware.title}</h2>
							<p>{copy.hardware.copy}</p>
							<ul>
								{copy.hardware.points.map((point) => (
									<li key={point}>{point}</li>
								))}
							</ul>
						</div>
						<figure className="scanner-figure">
							<Image
								src={scannerTransparent}
								alt={copy.hardware.imageAlt}
								sizes="(max-width: 760px) 86vw, 44vw"
							/>
							<figcaption>{copy.hardware.disclosure}</figcaption>
						</figure>
					</div>
					<div className="hardware-gallery">
						<Image
							src={hardwareDetail}
							alt={copy.hardware.detailAlt}
							sizes="(max-width: 760px) 94vw, 60vw"
						/>
						<Image
							src={scannerFiveView}
							alt={copy.hardware.viewsAlt}
							sizes="(max-width: 760px) 94vw, 34vw"
						/>
					</div>
				</section>

				<section
					className="content-section checkin-section"
					aria-labelledby="checkin-title"
				>
					<div className="section-heading compact-heading">
						<p className="kicker">{copy.checkin.eyebrow}</p>
						<h2 id="checkin-title">{copy.checkin.title}</h2>
						<p>{copy.checkin.copy}</p>
					</div>
					<figure className="wide-visual">
						<Image
							src={checkinWorkflow}
							alt={copy.checkin.imageAlt}
							sizes="94vw"
						/>
						<figcaption>{copy.workflow.disclosure}</figcaption>
					</figure>
				</section>

				<DeskMobileTransition copy={copy.transition} />

				<section
					className="content-section trust-section"
					id="trust"
					aria-labelledby="trust-title"
				>
					<div className="trust-panel">
						<figure>
							<Image
								src={trustArchitecture}
								alt={copy.trust.imageAlt}
								sizes="(max-width: 760px) 90vw, 48vw"
							/>
							<figcaption>{copy.trust.disclosure}</figcaption>
						</figure>
						<div className="trust-copy">
							<p className="kicker">{copy.trust.eyebrow}</p>
							<h2 id="trust-title">{copy.trust.title}</h2>
							<p>{copy.trust.copy}</p>
							<ul>
								{copy.trust.points.map((point) => (
									<li key={point}>{point}</li>
								))}
							</ul>
						</div>
					</div>
				</section>

				<section className="pilot-section" aria-labelledby="pilot-title">
					<p className="kicker">{copy.pilot.eyebrow}</p>
					<h2 id="pilot-title">{copy.pilot.title}</h2>
					<p>{copy.pilot.copy}</p>
					{accessHref ? (
						<a className="pill pill-dark" href={accessHref}>
							{copy.pilot.cta}
						</a>
					) : null}
					<small>{copy.pilot.note}</small>
				</section>
			</main>

			<SiteFooter
				locale={locale}
				navigation={copy.nav}
				accessHref={accessHref}
				{...copy.footer}
			/>
		</>
	);
}
