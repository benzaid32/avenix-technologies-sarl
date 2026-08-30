import serviceUnavailableIllustration from "@/assets/illustrations/state-connection-unavailable.png";
import { BrandLockup } from "@/components/brand-lockup";

export default function ServiceUnavailablePage() {
  return (
    <main className="centered-state">
      <div>
        <div className="wordmark">
          <BrandLockup preload />
        </div>
        {/* biome-ignore lint/performance/noImgElement: Next Image injects CSP-blocked inline styles; this local image has fixed dimensions. */}
        <img
          alt=""
          aria-hidden="true"
          className="control-state-illustration"
          height={675}
          loading="eager"
          src={serviceUnavailableIllustration.src}
          width={1200}
        />
        <p className="eyebrow">Service unavailable</p>
        <h1>Client control is closed</h1>
        <p>A required configuration or secure command is unavailable. No change was made.</p>
        <a className="secondary-button" href="/login">
          Return to sign in
        </a>
      </div>
    </main>
  );
}
