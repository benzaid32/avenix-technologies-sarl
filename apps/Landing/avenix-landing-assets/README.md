# Avenix.ma landing-page asset pack

Generated: 2026-08-29

## Usage status

- `01`, `02`, `03`, `04`, `05`, `06`, `07`, `08`, `13`, and `14` are marketing visuals.
- `09`, `10`, `11`, and `12` are **synthetic UI concepts**. They must not be described as shipped product screens. Replace them with captures from the rendered application before production launch.
- `avenix-galaxy-s24-ultra-three-screen-preview.png` is a future mobile-product preview using synthetic demo-property data. It is outside Release 1 and must not be described as a shipped native application or a device-maker partnership.
- All identity and reservation information shown is synthetic. No real guest, passport, payment, or production-property data is included.
- The scanner images are visualizations based on supplied factory photographs, not production CAD or final manufacturing evidence.

## Recommended page placement

| File | Placement | Suggested alt text |
| --- | --- | --- |
| `01-hero-desktop` | Desktop hero | Avenix reception workspace with passport scanner |
| `02-hero-mobile` | Mobile hero | Avenix scanner beside the reception workspace |
| `03-scanner-transparent` | Hardware product section | Avenix passport and identity-document scanner |
| `04-checkin-workflow` | Check-in workflow | Four-stage guest-record review workflow |
| `05-hardware-detail-strip` | Hardware details | Avenix scanner materials, scan area and connections |
| `06-hospitality-reception` | Moroccan hospitality context | Independent Moroccan riad reception desk |
| `07-trust-architecture` | Trust and controls section | Separated property workspaces and reviewed export boundary |
| `08-responsive-web-showcase` | Responsive web section | Avenix web application across desktop, tablet and phone |
| `09-pms-overview-concept` | Product overview concept | Avenix front-desk operations overview concept |
| `10-reservation-timeline-concept` | Reservations feature concept | Avenix reservation timeline with overlap warning concept |
| `11-guest-record-concept` | Guest records feature concept | Human-reviewed guest record concept with sample data |
| `12-export-review-concept` | Export feature concept | Human-approved export review concept with sample data |
| `13-og-share-1200x630` | Open Graph/social preview | Avenix property-management workspace and scanner |
| `14-scanner-five-view` | Hardware gallery | Avenix scanner shown from five exterior angles |
| `avenix-galaxy-s24-ultra-three-screen-preview.png` | Future mobile direction | Three Avenix mobile interface previews shown on phones |

## Formats

- `webp/` contains optimized website-delivery files.
- `png/` contains full-quality source renders.
- `brand/` contains the approved light and dark logo lockups and marks.
- `03-scanner-transparent.png` contains a real alpha channel.

## Implementation notes

- Use `<picture>` or responsive image tooling and set explicit width and height to prevent layout shift.
- Load the desktop hero eagerly; lazy-load below-the-fold imagery.
- Do not place text inside the hero image. Keep live HTML copy selectable, translatable and accessible.
- Do not describe the generated hospitality scene as Riad Tifawt or a real customer location.
- Do not claim a government integration, automatic submission, legal compliance, or production readiness from these visuals.
