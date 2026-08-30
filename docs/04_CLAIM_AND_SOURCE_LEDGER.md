# Claim and Source Ledger

Fact-check date: 2026-08-13  
Purpose: determine what may be said internally or externally. Absence of evidence is not evidence that a capability or right exists.

Verdicts:

- **Verified**: supported by a current primary/official source for the stated scope.
- **Partially verified**: a narrower statement is supported; qualifiers matter.
- **Unverified**: no adequate current evidence found.
- **Contradicted**: reliable evidence or arithmetic conflicts with the claim.
- **Decision**: not a fact; requires founder/professional authority.

## Government, compliance, and tax

| Claim inherited from Gemini | Verdict | Evidence and safe replacement | Action |
|---|---|---|---|
| Law 80-14 requires daily electronic guest reporting. | Verified, with scope | [Law 80-14](https://mtaess.gov.ma/wp-content/uploads/2025/06/Loi-n%C2%B080-14-Fr.pdf) Article 36 establishes daily electronic declarations; [Decree 2-15-865](https://mtaess.gov.ma/wp-content/uploads/2025/06/Decret-n%C2%B02-15-865-teledec.pdf) specifies transmission before 08:00 following arrivals/departures. | Model scope and fields only from the current authorized specification. |
| Hotels only send aggregate guest counts. | Contradicted | The law concerns client identity/data and arrival/departure information, not merely counts. | Model every legally required occupant and obtain the current field contract. |
| Hotels must still physically deposit police forms every day. | Misleading | Law 80-14 replaced the old physical register/deposit process, while signed individual accommodation bulletins remain subject to retention/authority access requirements. | Confirm the exact pilot workflow and any dispensation with an authorized source. |
| The transcript's CSV/JSON columns are the exact STDN interface. | Contradicted/unverified | No official source reviewed supports the generated schema. Available operational guidance describes an Excel template/import flow. | Delete the generated format; obtain the current template and technical specification from pilot/authority. |
| There is no API, therefore a browser bot may submit directly. | Unverified and high risk | Public absence does not prove nonexistence, and it grants no authority to automate. [Order 3171-16](https://mtaess.gov.ma/wp-content/uploads/2025/06/Arrete-n%C2%B03171.16.pdf) governs the teledeclaration system; the exact supported interface requires written confirmation. | No portal scraping, credential storage, or "direct DGSN" claim without written technical/security authorization. |
| EU/Frankfurt hosting automatically satisfies CNDP. | Contradicted | CNDP requires an approved/declared underlying processing and a separate foreign-transfer procedure where applicable. [CNDP conditions](https://www.cndp.ma/conditions/), [foreign transfers](https://www.cndp.ma/transfert-de-donnees-a-letranger/) | Complete data map, filing/authorization, contracts, and transfer review before real data. |
| CIN processing needs only an ordinary declaration. | Misleading/likely false | CNDP states that processing involving the CIN number requires authorization. [CNDP conditions](https://www.cndp.ma/conditions/) | Obtain qualified CNDP/privacy guidance before implementing identity processing. |
| Deleting ID photos after 72 hours guarantees compliance. | Unverified/false guarantee | CNDP requires purpose limitation and no-longer-than-necessary retention; no universal 72-hour rule was established. The accommodation bulletin has a distinct legal retention requirement. | Prefer no raw-image storage; approve retention separately by record type. |
| Hotel accommodation VAT is 10%. | Verified, subject to exact scope | Article 99 of the [2026 General Tax Code](https://www.finances.gov.ma/Publication/dgi/2025/CGI-2026-FR.pdf) lists accommodation and restaurant operations at 10% with deduction. | Accountant confirms taxable base, packages, exemptions, commissions, rounding, and invoice treatment. |
| Taxe de séjour/TPT can be hardcoded as MAD 10/MAD 5. | Contradicted/unsafe | Local stay tax varies by municipality and accommodation category/range under local-tax instruments. [Official territorial-tax guide](https://www.collectivites-territoriales.gov.ma/sites/default/files/pnct/2025-05/Fiscalit%C3%A9%20des%20CTs%20VF%2019%2012%202024.pdf), [Law 07-20](https://www.collectivites-territoriales.gov.ma/sites/default/files/2025-06/Loi%20n%2007-20%20version_Fr.pdf) | Use versioned, effective-dated rules approved by a Moroccan accountant. |
| Law 80-14 is the source for VAT and local stay tax. | Contradicted | It regulates tourist accommodation; tax obligations arise from separate national/local tax instruments. | Maintain a legal register by authority, instrument, effective date, and product rule. |
| ICE, IF, RC, CNSS, and capital are the complete invoice rule. | Misleading/incomplete | The 2026 tax code contains additional invoice requirements including continuous numbering, identities, date, itemization, tax, and payment information; SARL disclosure requirements arise separately. | Accountant and company counsel approve invoice/credit templates and numbering lifecycle. |

## Market and tourism

| Claim inherited from Gemini | Verdict | Evidence and safe replacement | Action |
|---|---|---|---|
| Morocco received 17.4M tourists in 2024. | Verified | [Ministry key figures](https://mtaess.gov.ma/fr/key-figures/) report 17.4M arrivals and MAD 112B tourism receipts in 2024. | Safe with year/source; it is not software TAM. |
| Morocco received 19.8M tourists in 2025. | Verified | [Ministry 2025 report](https://mtaess.gov.ma/fr/tourisme-le-maroc-atteint-un-seuil-historique-de-pres-de-20-millions-de-touristes-en-2025/) reports 19.8M arrivals. | Safe with year/source; do not convert to hotel count or revenue without evidence. |
| The government targets 26M tourists by 2030. | Verified as a target | [Official tourism roadmap](https://mtaess.gov.ma/fr/tourisme/feuille-de-route/) | Say "government target," not forecast or guaranteed demand. |
| Morocco has 4,500–5,500 licensed accommodation establishments. | Unverified | The Ministry publishes an [official directory](https://mtaess.gov.ma/fr/annuaires/annuaire-des-etablissements-dhebergements-touristique/), but the asserted national range was not confirmed. | Obtain a dated extract; define licensed/classified/operational/informal. |
| Morocco has 25,000 addressable properties. | Unverified | No sourced inclusion method or official count supports it. | Build bottom-up TAM/SAM from the directory, verified segments, and price tests. |
| Marrakech Medina has about 1,500 licensed riads. | Contradicted/misleading | A current official regional dataset does not support that licensed-riads claim; informal listings are not equivalent to licensed/classified properties. [Marrakech-Safi open data](https://data.visitmarrakech.com/api/3/action/datastore_search?limit=5&resource_id=fce1fa58-fbec-46a8-b657-7d92db6d46ac) | Remove until a scoped registry extract supports it. |
| 60% of the market is in five cities and segment mix is 15/45/40. | Unverified | No authoritative distribution found. | Compute from a reproducible property dataset. |
| Compliance consumes 1–2 hours daily or 15 hours weekly. | Unverified | No observation data, definition, sample, or distribution. | Time real workflows; publish median/range/sample/method. |
| AFCON/CAF 2025 is an upcoming catalyst. | Contradicted/stale | It is already past as of 2026-08-13. | Re-date every event claim immediately before presentation. |

## Platforms, payments, and integrations

| Claim inherited from Gemini | Verdict | Evidence and safe replacement | Action |
|---|---|---|---|
| Supabase is secure/compliant out of the box. | Contradicted | Supabase assigns architecture, data, access, schema, secrets, and third-party controls to the customer. [Shared responsibility](https://supabase.com/docs/guides/deployment/shared-responsibility-model) | Use the connected platform only behind reviewed architecture, recovery, tenant-isolation, and legal gates. |
| Supabase backups alone provide complete recovery. | Contradicted/incomplete | Backup scope, retention, PITR cost, restore downtime, and object-storage recovery require explicit design. [Supabase backups](https://supabase.com/docs/guides/platform/backups) | Test database, object, keys, config, audit, and tenant-level recovery. |
| A Moroccan SARL can launch billing with Stripe. | Contradicted as stated | Morocco is not listed on [Stripe global availability](https://stripe.com/global) as a supported merchant country. | Do not present Stripe as confirmed; a foreign entity is a separate legal/tax/FX decision. |
| CMI is a potential local acquiring route. | Partially verified | CMI publicly offers Moroccan e-commerce payment services. [CMI e-commerce](https://www.cmi.co.ma/fr/solutions-paiement-ecommerce) | Obtain underwriting, API, recurring-billing, settlement, security, PCI, and merchant-role terms. |
| Avenix can collect hotel money through CMI/Fatourati without regulatory analysis. | Unverified/high risk | [CMI Fatourati Aggregator](https://www.cmi.co.ma/fr/nos-actualites/le-cmi-lance-fatourati-agregateur-et-ouvre-sa-plateforme-aux-fintechs-et-editeurs-de) may let software vendors integrate references/QR/tracking without holding funds. | Prefer direct hotel settlement; confirm structure with CMI and, if needed, Bank Al-Maghrib/counsel. |
| Booking.com direct connectivity is immediately available. | Contradicted/current blocker | [Booking connectivity docs](https://developers.booking.com/connectivity/docs) require partner onboarding; the [connectivity portal](https://connect.booking.com/?lang=en) currently says new provider integrations are paused. | Use a certified channel-manager partner or defer; monitor status. |
| iCalendar is real-time two-way channel management. | Contradicted | [Airbnb calendar sync](https://www.airbnb.com/help/article/99) says imported calendars refresh automatically every three hours. | Describe as best-effort availability blocking with stale-risk, not rates/reservation/reconciliation protection. |
| OTA commissions are universally 18–25%/25%. | Misleading | [Airbnb fee documentation](https://www.airbnb.com/help/article/1857) describes multiple fee structures; Booking.com does not publish one universal percentage. | Calculate effective cost from actual property statements. |
| Local competitors lack mobile, OTA, ID scanning, and STDN capability. | Contradicted as a blanket claim | [GoHotel](https://gohotel.ma/) and [Welcomax](https://www.welcomax.com/) publicly advertise several of those capabilities. Vendor claims are not independent proof of quality. | Run dated demos, task benchmarks, security/support diligence, and customer references. |
| Local competitors are "Windows 98" and slow. | Unverified/disparaging | No benchmark or service evidence. | Remove; compare measured workflows, reliability, support terms, security, and total cost. |
| Global PMS universally costs $50–250+ monthly. | Contradicted/misleading | [Sirvoy pricing](https://sirvoy.com/pricing/) has lower public entry tiers; Cloudbeds/Mews are quote-based. | Normalize quotes by rooms, modules, onboarding, integrations, support, tax, and hardware. |

## Brand, company, and funding

| Claim inherited from Gemini | Verdict | Evidence and safe replacement | Action |
|---|---|---|---|
| "Avenix" is unique with a clean trademark/domain runway. | Contradicted/unverified | Exact-name technology businesses operate at [avenix.com](https://avenix.com/) and [Avenix Technologies](https://www.avenixtechnologies.com/), among others. This proves collision risk, not the outcome of a Moroccan trademark analysis. | Working codename only; run formal OMPIC/WIPO/class/confusion clearance through counsel. |
| A Moroccan commercial-name certificate proves trademark availability. | Contradicted | OMPIC treats commercial names and trademarks as distinct rights/processes. [OMPIC databases](https://www.ompic.ma/fr/content/recherche-dans-les-bases-de-donees-ompic), [WIPO Brand Database](https://www.wipo.int/en/web/global-brand-database) | Search national and international rights, variants, owners, classes, status, domains, and common-law/commercial use. |
| Adding "Technologies" to the name authorizes software, payments, hardware, and consulting. | Contradicted/misleading | Corporate object, declared activities, contracts, and regulated roles matter; a name does not expand authority. [OMPIC company lifecycle](https://www.ompic.ma/fr/content/creation-et-vie-de-lentreprise) | Counsel/accountant align statutes, activities, tax, contracts, and any regulated payment role. |
| $200K for 10% equals $2M post-money. | Verified arithmetic only | $200,000 / 10% = $2,000,000 post-money for a priced equity round before other effects. | Founder/counsel decision; do not equate automatically with a SAFE cap. |
| A $2M-cap SAFE is the same as a $2M valuation today. | Misleading | [YC SAFE documents](https://www.ycombinator.com/documents/) explain conversion and dilution mechanics; Moroccan SARL use requires counsel. | Do not reuse US financing templates or terms blindly. |
| 500 properties at $75/month equals $450K ARR. | Arithmetic verified; inputs unverified | 500 × 75 × 12 = 450,000. | Label property count and ARPU as hypotheses until contracts/cohorts support them. |
| 800 properties at $75/month equals $1.2M ARR. | Contradicted | It equals $720,000; $1.2M would require $125 monthly ARPU. | Correct every model/deck dependency. |
| MAD 149–199 launch pricing supports $75 ARPU. | Internally inconsistent | The transcript introduces incompatible price systems without a customer/tier mix. | Test real offers and model weighted net ARPU after VAT/discounts/churn. |
| CAC $220, LTV $3,600, churn <1.2%, 82–93% margin, month-12 break-even, 500 properties in 18 months. | Unverified | No cohort, funnel, staffing, infrastructure, support, or signed-pipeline evidence. | Use explicit base/downside/upside assumptions; replace with measured results. |
| Calling the product an "OS" changes valuation multiples from 4–6× to 10–15×. | Unverified/misleading | Naming does not create retention, recurring revenue, defensibility, or comparable transactions. | Remove. Commission dated comparable analysis only if fundraising requires it. |

## Presentation rule

Every externally presented number needs a visible source, date, definition, geography, sample/method where relevant, and owner. Every forecast must be labeled as a forecast and linked to its assumption register. Vendor self-description must be labeled as such. Legal/tax/compliance statements require professional approval, not just a URL.
