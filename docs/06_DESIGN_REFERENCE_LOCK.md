# Product Design Reference Lock

Status: research direction; high-fidelity design waits for pilot observation  
Method: installed Refero research-first methodology; live Refero MCP was unavailable, so current official product/help and standards sources were used directly

## Brief

Design a compliance-first Moroccan PMS for reception teams and owners of independent 5–30-room properties. The primary surface is a desktop-first responsive web/PWA; the owner phone view is a focused status/action list.

Goal: complete daily front-desk work and prepare a valid, human-reviewed compliance export with minimal searching, re-entry, and hidden error.

Tone: precise, calm, trustworthy, operational.  
Memorable idea: **today's desk and STDN readiness in one glance**.  
Main risk: dense UI hiding a guest, room, financial, or compliance mistake.

## Dominant reference

[Mews Operations Timeline](https://help.mews.com/s/article/timeline) is the primary interaction reference.

Preserve as principles, not visual copying:

- room-by-date grid organized by category/room;
- strong current-day marker, date jump, search, filters, and density choices;
- selection opens persistent contextual detail;
- unassigned and overbooked situations are explicit;
- assignment locks and constrained movement prevent accidental change;
- statuses express required action rather than decoration.

## Supporting references

- [Cloudbeds Calendar](https://myfrontdesk.cloudbeds.com/hc/en-us/articles/235146587-Calendar-Everything-you-need-to-know): per-day occupancy/inventory/unassigned summaries and a discoverable legend.
- [Cloudbeds reservation changes](https://myfrontdesk.cloudbeds.com/hc/en-us/articles/18387139910939-Manage-reservations-on-the-calendar): concise booking context and impact confirmation.
- [Amenitiz dashboard](https://support.amenitiz.com/en/articles/571065-how-to-understand-the-dashboard): separate front-desk action work from owner/performance analytics and define metrics.
- [Mews check-in](https://help.mews.com/s/article/check-in-a-reservation): visible readiness prerequisites before check-in.
- [Mews identity-document guidance](https://help.mews.com/s/article/How-to-activate-identity-documents-scans-and-verification-photos-in-kiosk-and-online-check-in): separate extraction from image retention, explain purpose, control retention, log deletion.
- [STDN operational guide](https://www.mgh-association.com/wp-content/uploads/2024/12/Guide-Teledeclaration-def.pdf): validation/import, zero-night reporting, history, and outage recovery; current official details still need confirmation.
- [WCAG 2.2](https://www.w3.org/TR/WCAG22/), [WAI grid pattern](https://www.w3.org/WAI/ARIA/apg/patterns/grid/), [WAI dialog pattern](https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/), and [W3C bidirectional text](https://www.w3.org/International/tutorials/bidi-xhtml/Overview.en): accessibility, keyboard, focus, destructive actions, and RTL.
- [Noto usage guidance](https://notofonts.github.io/noto-docs/website/use/): coherent Latin/Arabic UI typography.

## Direction: Calm Command Desk

- Cool near-white canvas, dark ink text, thin neutral borders, one provisional deep-teal accent.
- Accent marks the primary action, selection, or navigation; it is not decoration.
- Red = blocking/destructive; amber = warning; green = verified/complete; blue = due/current. Always pair color with text/icon/shape.
- Square-to-soft geometry with restrained 6–8px radii; no pill-shaped-everything interface.
- Minimal shadow, reserved for menus, side sheets, and dialogs.
- Noto Sans plus Noto Sans Arabic UI; exact weights and metrics validated in both scripts.
- 8px spacing foundation; compact and standard density modes for the calendar.
- Sticky dates/room names and a contextual side sheet for inspection; complex edits use a full page.
- Phone layout is a role-specific summary and action list, never a squeezed room matrix.
- Operational screens use icons/data only: no stock hotel photography, decorative zellige, pseudo-luxury imagery, or gradients.

Provisional navigation: Today, Calendar, Reservations, Guests, Compliance, Reports, Settings.

Top utility bar: property, property local time, online/offline, last confirmed save, help, and user.

## Local PMS asset lock

**Project-lead decision:** the project-lead-supplied Avenix asset package may be used for the PMS where an asset has a specific product job. Selected files are app-owned under `apps/web/src/assets` and the Next metadata-icon routes. Their external origin and licensing history are not independently verified in this dossier, so Avenix makes no external provenance claim.

| Asset | Decision | Product job |
|---|---|---|
| Horizontal ink lockup | Use | Replace the placeholder letter mark across authentication and the PMS shell |
| Favicon, application icon, and Apple touch icon | Use | Browser and installed-link identity without introducing a manifest |
| Empty reservations illustration | Use only when the loaded result is exactly empty | Reinforce the reservation empty state without implying inventory or guest facts |
| Empty guest records illustration | Use only when the loaded result is exactly empty | Reinforce the guest-access empty state without exposing or inventing names |
| Connection unavailable illustration | Use only on the full service-unavailable route | Distinguish a failed data load from a valid empty result |
| Login hero | Do not use | Decorative, visually dominant, and unnecessary for the invitation-only sign-in task |
| Export-review illustration | Do not use yet | The governed compliance export flow is not an approved shipped surface |
| Social preview and PWA manifest icons | Do not use yet | The private PMS has no approved public marketing page, domain, or offline/PWA contract |

Illustrations remain secondary to the state title and explanation, use empty alternative text, and never replace an actionable error or recovery control.

## Signature operational pulse

One always-visible actionable strip:

`Online · Saved 14:32 · 3 arrivals remaining · 2 rooms not ready · STDN 14/17 ready · due before 08:00`

It uses real states only. Each item opens the corresponding exception list. "Export created" and "submitted/accepted" are separate states.

## Critical flow principles

### Reservation/calendar

- Show inventory conflicts, unassigned stays, locks, and unresolved changes explicitly.
- Drag is constrained and never the only interaction; provide a keyboard/touch "Move room/dates" command.
- Before a change, preview availability, price/folio effect, occupants, and whether a prior compliance export is affected.
- Every save shows confirmed, pending, offline, failed, or conflicted state.

### Check-in preflight

Before check-in, show and explain:

- room assignment and readiness;
- required guest/occupant fields;
- identity fields reviewed by staff;
- compliance validation;
- balance/policy state if finance is approved in scope.

Never hide why an action is unavailable.

### Identity entry

Explain purpose -> select document type -> manual entry or legally approved scan -> field-by-field review -> highlight low-confidence/invalid values -> human confirms -> record verification -> prove any transient-image deletion.

No document image or full identifier appears in shared operational views.

### Compliance

Reporting date -> Missing/Invalid/Ready/Exported/Submitted states -> fix exact exceptions -> validate against named template version -> freeze reviewed snapshot -> generate XLSX -> human uploads through approved channel -> record submission evidence -> immutable/superseded history.

The interface never equates file generation with government acceptance.

### Destructive and historical changes

- Use exact language: Cancel reservation, Void invoice, Correct guest record, Purge image—not generic Delete.
- Show affected stay/guest/document/downstream export and whether the operation is reversible.
- Require reason, permission, and step-up authentication for high-risk actions.
- Correct exported/historical records by revision; do not silently rewrite.
- Put focus on the safest dialog action and restore focus after closure.

## Accessibility and localization contract

- WCAG 2.2 AA from the first prototype.
- Full keyboard operation, visible focus, error summary with field links, non-color cues, announced save/export results, adequate pointer targets, and non-drag alternatives.
- Calendar interaction follows a tested grid model with a short tab sequence and documented arrow/Home/End/Enter behavior.
- French/Arabic copy is designed, not mechanically translated; legally sensitive text has an accountable reviewer.
- Use semantic direction, logical layout properties, and `dir="auto"` for user-entered names/addresses.
- Keep references, passport numbers, email, telephone, dates, and other LTR sequences isolated correctly inside RTL.
- Validate with Arabic-speaking receptionists whether chronological time itself should remain LTR even when surrounding chrome is RTL.
- Test older laptop resolutions, 200% zoom, Windows high contrast, touch, screen reader, slow network, and interrupted saves.

## Rejected patterns

- generic purple/blue gradient SaaS styling and large rounded-card dashboards;
- decorative Moroccan motifs in dense working screens;
- charts or owner metrics as the receptionist homepage;
- auto-check-in or compliance submission from OCR output;
- full ID numbers/thumbnails in common views;
- drag-only editing, icon-only unfamiliar controls, or color-only status;
- silent autosave, last-write-wins, ambiguous numeric dates, and hidden timezone;
- a disabled button with no reason;
- hard deletion of stays/invoices/exports;
- partial RTL achieved by right-aligning text;
- copying a competitor's exact components, colors, or layout.

## Design decision ledger

| Decision | Evidence | Reason |
|---|---|---|
| Calendar is the main desktop workspace | Mews + Cloudbeds | Matches room allocation and makes conflicts spatially visible |
| Side sheet for inspection, page for complex edit | Mews | Preserves context without large unsafe modal forms |
| Compliance has its own exception queue | STDN workflow | Daily operational job, not a generic report |
| Export and submission are different states | STDN workflow | Prevents false confirmation |
| Check-in uses readiness gates | Mews | Makes blockers explicit before state transition |
| Front desk and owner views differ | Amenitiz + Cloudbeds | Operators need action queues; owners need summarized definitions |
| OCR always has human review | identity risk + Mews | Extraction is assistance, never authoritative truth |
| Mobile uses lists/actions, not the full grid | task/device constraint | Preserves clarity and reduces accidental mutation |
| Semantic color and Noto multilingual type | WCAG + Noto | Stable meaning and coherent Latin/Arabic rendering |
| Product assets appear only in brand, exact-empty, and full-unavailable states | project-lead asset package + operational screen rule | Adds identity and state recognition without decorative dashboard imagery or invented capability |

## Research gate before high fidelity

Observe target shifts and test a reference-locked low/mid-fidelity prototype with real operators using synthetic data on five tasks:

1. find availability;
2. create a walk-in;
3. correct and verify guest identity fields;
4. move/change a booking safely;
5. resolve and export the compliance queue.

Record task completion, material errors, terminology failures, help requests, keyboard/RTL issues, and operator confidence. Update this reference lock before visual design or implementation.
