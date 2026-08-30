import type { Metadata } from "next";
import serviceUnavailableIllustration from "@/assets/illustrations/state-connection-unavailable.png";
import { BrandLockup } from "@/components/brand-lockup";

export const metadata: Metadata = {
  title: "Service indisponible",
  robots: { index: false, follow: false },
};

export default function ServiceUnavailablePage() {
  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="service-title">
        <div className="auth-wordmark">
          <BrandLockup preload />
        </div>
        {/* biome-ignore lint/performance/noImgElement: Next Image injects CSP-blocked inline styles; this local image has fixed dimensions. */}
        <img
          alt=""
          aria-hidden="true"
          className="service-state-illustration"
          height={675}
          loading="eager"
          src={serviceUnavailableIllustration.src}
          width={1200}
        />
        <header className="auth-heading">
          <p className="eyebrow">État du service</p>
          <h1 id="service-title">Données indisponibles</h1>
          <p>
            Le service ne répond pas. Aucune donnée n’a été affichée. Réessayez dans quelques
            instants.
          </p>
        </header>
        <a className="auth-secondary-action" href="/">
          Réessayer
        </a>
      </section>
    </main>
  );
}
