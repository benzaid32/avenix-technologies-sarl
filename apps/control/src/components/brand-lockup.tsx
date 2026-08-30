import logoHorizontal from "@/assets/brand/logo-horizontal-ink.png";

type BrandLockupProps = {
  preload?: boolean;
};

export function BrandLockup({ preload = false }: BrandLockupProps) {
  return (
    <span className="brand-lockup">
      {/* biome-ignore lint/performance/noImgElement: Next Image injects CSP-blocked inline styles; this local image has fixed dimensions. */}
      <img
        alt="Avenix"
        className="brand-logo-image"
        height={521}
        loading={preload ? "eager" : "lazy"}
        src={logoHorizontal.src}
        width={1600}
      />
      <span className="brand-product" aria-hidden="true">
        Control
      </span>
    </span>
  );
}
