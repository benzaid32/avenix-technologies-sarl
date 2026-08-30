# Landing design reference lock

Status: active implementation record  
Date: 2026-08-30  
Method: Refero research-first design workflow

## Product truth

This is a bilingual public product introduction for independent Moroccan riads, hotels, and guesthouses. It explains front-desk work and invitation-led access without exposing internal release labels or scope ledgers. It is not a production-readiness, legal-compliance, customer-success, or trademark claim.

## Locked references

| Reference | Pattern borrowed | Constraint |
| --- | --- | --- |
| Supplied Avenix asset system | Product, scanner, interface, and Moroccan-hospitality visuals carry the story | Product status and synthetic-data disclosures remain explicit |
| [Norma](https://nor.ma/) | Product-led section rhythm, short copy, calm spacing, neutral surfaces, and small pill actions | Inspiration only; no copied text, commerce claims, testimonials, logos, or statistics |
| [Linear](https://linear.app/) | Concise system positioning and restrained product rhythm | No borrowed copy, dark-gradient mimicry, or decorative feature grid |
| [Stripe](https://stripe.com/) | Clear information hierarchy and specific proof-oriented section labels | No invented metrics, customers, or market claims |
| [Mews](https://www.mews.com/en) | Explain hospitality work as an operating sequence | Do not imply parity, integration, or endorsement |
| [SiteMinder](https://www.siteminder.com/) | Ground product language in recognizable accommodation work | Do not inherit channel-manager or booking-engine claims |
| Founder-supplied footer reference, 2026-08-29 | Oversized brand signature beneath a disciplined link directory | Borrow structure only; omit its commerce navigation, payment marks, socials, and unapproved legal links |

## Visual direction

- White canvas, black product stage, soft neutral panels, compact type, and small pill actions.
- Product imagery carries each section; copy is deliberately short and literal.
- Layout follows a focused product-page rhythm: hero, context, split story, three-step flow, deep product sections, trust, and final action.
- The footer is one light architectural slab with three explicit layers: identity rail, statement plus utility directory, and one oversized brand signature.
- The statement is supporting content rather than a second hero. Its right side is occupied by the only two utility groups the public site can honestly support: page navigation and invitation-led access.
- Language selection lives in the identity rail, company/location information appears once, and the access note is not repeated.
- The footer ends with the complete existing Avenix primary wordmark. It is decorative, uses empty alternative text, and reinforces the primary brand without replacing the corporate lockup above it.
- Motion is limited to a short first-paint rise and is removed when reduced motion is requested.

## Asset decision

Runtime assets copied from the supplied pack:

- `01` and `02`: responsive hero art.
- `03`, `05`, and `14`: scanner product and detail sequence.
- `04`: assisted check-in workflow visual.
- `06`: Moroccan hospitality context.
- `07`: visibly labeled architecture illustration.
- `09`-`12`: visibly labeled interface concepts with synthetic data.
- `13`: social-share artwork.
- approved horizontal logo lockups and mark.
- selected desk-to-mobile transition layers: cropped desktop Today view, attention card, three transparent phone concepts, and final three-phone still, delivered at runtime as optimized WebP.

Founder decision on 2026-08-29: use the supplied hardware imagery and treat the asset set as authentic project material. The pre-existing asset provenance still classifies scanner renders as factory-photo-based visualisations rather than final CAD or manufacturing evidence. The landing therefore presents hardware direction without claiming shipment, manufacturing status, OCR performance, or government integration.

Founder decision on 2026-08-29, superseded for presentation on 2026-08-30: the supplied three-screen phone preview no longer ships as a separate static stage. The desk-to-mobile scene now carries that planned-mobile explanation, retains one plain demo-property provenance note, and still makes no shipped native-application or device-maker endorsement claim.

The complete original source pack remains under `avenix-landing-assets/` for provenance. `src/assets/` contains only production runtime imports.

Founder brand decision on 2026-08-29: `Avenix Technologies SARL` is the official company name. The existing Avenix artwork remains the primary product brand. One corporate footer lockup may combine the unchanged supplied mark and wordmark with the subordinate line `TECHNOLOGIES SARL`; it must not become a competing logo concept. Reverse, dark, compact, monochrome, SVG, and transparent PNG variants are generated deterministically in `src/assets/corporate/`. Because the supplied logo master is raster-only, each standalone SVG embeds the exact trimmed master rather than tracing or redrawing it. Vector source replacement remains a future asset-quality task.

## Footer rebuild lock — 2026-08-29

**Primary direction:** the founder-supplied footer reference owns the information architecture: one framed surface, a disciplined rail, an aligned directory, and a monumental closing wordmark.

**Preserve:** the light neutral canvas, hard typographic hierarchy, generous horizontal measure, complete Avenix signature, and precise divider rhythm.

**Borrow only:** Norma's short-copy restraint and the existing Avenix page's small pill treatment for a configured client-access action.

**Role rules:** green is reserved for brand and interaction feedback; the corporate lockup identifies the company; the oversized primary wordmark is decorative; muted text carries location and invitation limits; no unsupported legal, social, payment, or contact link is introduced.

**Media strategy:** use the exact supplied logo artwork. Generate only deterministic transparent trims from that source; do not trace, redraw, or create another logo concept.

**Reject:** a second hero inside the footer, four evenly weighted columns, repeated access/language/company content, floating cards, decorative gradients, generic social icons, and clipped logo artwork.

**Token commitments:** `#f4f4f1` surface, `#10110f` primary text, `#245f4c` interaction accent, one-pixel neutral dividers, an 18–20 px outer radius, no decorative shadow stack, and a single sans-serif family.

| Decision | Source | Source role | Why |
| --- | --- | --- | --- |
| Use a three-layer footer hierarchy | Founder-supplied footer reference | Structural foundation | Makes the reading order unambiguous and gives every element one job |
| Reduce the statement from hero scale | Current rendered Avenix footer review | Corrective constraint | Stops the statement from competing with the primary brand signature |
| Keep only Explore and Access utility groups | Product charter and claim ledger | Content boundary | Avoids fake legal, social, support, and commerce destinations |
| Move the bilingual switch into the identity rail | Current landing navigation pattern | Navigation role | Removes a redundant fourth directory column and makes locale switching easier to find |
| Render the complete ink wordmark as the final gesture | Supplied Avenix asset system | Brand media | Preserves the memorable oversized signature without clipping or inventing artwork |
| Collapse to identity → statement → utilities → signature on mobile | Refero responsive craft rules | Responsive behavior | Preserves hierarchy instead of shrinking the desktop grid into a crowded miniature |

## Copy and interaction decisions

- Public copy names reception work, records, and scope. Internal labels such as `Product in development` and `Pre-launch introduction` are not rendered as marketing copy.
- Synthetic product screens use the quiet provenance wording `Établissement de démonstration` / `Demo property`. The transition renders it exactly once, without a chapter rail or prototype narration. Truthful synthetic-data wording remains in image alternatives where it describes the media. Hardware and architecture visuals use the short labels `Étude matérielle` / `Hardware study` and `Modèle système` / `System model`.
- Long disclaimer sentences, prototype narration, self-referential anti-demo copy, and availability-date commentary are removed. Claim safety remains enforced through literal scope copy, the source ledger, tests, and disabled search indexing.
- Founder decision on 2026-08-30: remove the public Release 1 section and its header/footer anchors. The approved internal scope remains governed by the product charter and decision record; removing its marketing block does not expand product scope.
- Pilot access is founder-led and invitation-only. No non-functional lead form or embedded personal email address is shipped.
- The client-access link is configured server-side through `AVENIX_PMS_SITE_URL`; development may fall back to localhost.
- French is the default route (`/fr`); English is available at `/en`. Both routes set the document language correctly.
- The footer uses `© 2026 Avenix Technologies SARL` as accessible text outside the lockup. It does not invent a registration number, street address, legal page, or contact channel.
- The company name decision does not resolve product-brand clearance. The unresolved status remains in the internal decision record and search indexing stays gated; it is not repeated as footer marketing copy.
- Keyboard focus is always visible, anchors account for the sticky header, and logical CSS properties preserve a future RTL path.

## Desk-to-mobile transition lock — 2026-08-30

**Build target:** replace only the adjacent static responsive-web and mobile-direction stages with one reversible desk-to-mobile scene. The preceding product material, following trust section, global canvas, typography, and green/orange roles must not drift.

**Motion purpose:** continuity. The operational exception card is the shared object that connects the desktop Today view to the planned mobile Today view. The scene does not introduce a new capability, workflow, metric, or availability claim.

**Reference evidence:**

- The founder-supplied six-state storyboard and its separated desktop, attention-card, and phone layers define the visual states and the shared-object handoff.
- The founder-supplied implementation brief is design input, not product authority. Its 500–520vh duration, decorative `MOBILE` word, dual progress rails, grain, and exact copy are optional proposals.
- The existing Norma reference remains the restraint lock: product imagery leads, labels stay quiet, and the sequence resolves into calm editorial copy.
- [`requestAnimationFrame`](https://developer.mozilla.org/en-US/docs/Web/API/Window/requestAnimationFrame) supplies repaint-aligned updates; [`prefers-reduced-motion`](https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/At-rules/%40media/prefers-reduced-motion) receives a complete static composition; the warm aperture uses the broadly available [`circle()` basic shape](https://developer.mozilla.org/en-US/docs/Web/CSS/Reference/Values/basic-shape/circle).

**Interaction lock:** one normalized scroll value drives every phase and reverses with upward scrolling. A small client component writes CSS custom properties directly; it does not set React state per frame and adds no animation dependency. The frame loop stops when the smoothed value reaches its target and is removed with its listeners during cleanup.

**Responsive lock:** desktop receives the complete extraction, fold, reveal, and three-phone payoff. Narrow and short viewports keep the same sequence with smaller travel, no expensive blur, and no horizontal overflow. Reduced-motion mode removes the long scene and immediately renders the final limestone still with the planned label, concrete copy, and one quiet demo-property provenance note.

**Asset lock:** runtime uses optimized copies of `pms-today-desktop.png`, `pms-needs-attention-card.png`, the three transparent phone layers, and `fallback-final-three-phones.png`. The desktop runtime copy begins below the source asset's connection-status banner because the outage contract remains unresolved and must not be implied by public product imagery. The GLB is deliberately excluded: the supplied transparent layers already express the approved states, while a WebGL renderer would add weight and failure modes without improving the product truth.

**Reject:** autoplay, canvas UI, scroll-jacking, a long 500vh interlude, giant background typography, floating particles, glass panels, independent fade-ins, perpetual frame loops, hidden shipped-mobile implications, and any motion-only information.

| Decision | Source | Why |
| --- | --- | --- |
| Consolidate the two static handoff sections into one scene | Current rendered page and supplied storyboard | Removes repetition and gives the transition one clear narrative job |
| Remove the numbered chapter rail | Founder review on 2026-08-30 and Norma restraint | Lets the product transformation provide orientation without a decorative HUD |
| Use concrete screen content in the final copy | Supplied phone screens and product charter | Names arrivals, departures, room readiness, and exceptions without promising release status |
| Show `Planned` / `Prévu` in the mobile payoff | Approved mobile scope record | Prevents the mobile concept from being read as shipped functionality |
| Render the final supplied still for reduced motion | Supplied fallback asset and accessibility baseline | Preserves the complete information without large-scale panning, rotation, or scrubbing |

## Validation gate

Before handoff: lint, strict typecheck, boundary tests, production build, desktop render, mobile render, horizontal-overflow check, language-route check, and visible demo-property provenance.
