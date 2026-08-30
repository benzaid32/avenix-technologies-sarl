import { UserRound } from "lucide-react";
import type { Metadata } from "next";
import Link from "next/link";
import emptyGuestsIllustration from "@/assets/illustrations/empty-guest-records.png";
import { AppShell } from "@/components/app-shell";
import { PmsLoadFailure } from "@/components/pms-load-failure";
import { requireAuthorizedPageWorkspace } from "@/lib/authorized-page";
import { addDays, resolvePmsWorkspace, todayInCasablanca } from "@/lib/pms";
import {
  isConfiguredUnit,
  isIsoDate,
  type PmsReservation,
  reservationStatusLabel,
} from "@/lib/pms-model";

export const metadata: Metadata = { title: "Voyageurs" };
export const dynamic = "force-dynamic";

function first(value: string | string[] | undefined) {
  return typeof value === "string" ? value : undefined;
}

export default async function GuestsPage({
  searchParams,
}: {
  searchParams: Promise<{
    from?: string | string[];
    to?: string | string[];
    q?: string | string[];
  }>;
}) {
  const authorized = await requireAuthorizedPageWorkspace();
  const params = await searchParams;
  const today = todayInCasablanca();
  const requestedFrom = first(params.from);
  const requestedTo = first(params.to);
  const rangeStart = isIsoDate(requestedFrom) ? requestedFrom : addDays(today, -30);
  const rangeEnd =
    isIsoDate(requestedTo) && requestedTo > rangeStart && requestedTo <= addDays(rangeStart, 366)
      ? requestedTo
      : addDays(today, 60);
  const query = (first(params.q) ?? "").trim().slice(0, 120);
  const operations = await resolvePmsWorkspace(authorized, rangeStart, rangeEnd);

  return (
    <AppShell
      active="guests"
      canManageReception={authorized.actor.canManageReception}
      property={authorized.snapshot.property}
      provenance={authorized.snapshot.provenance}
    >
      <div className="page-canvas guests-page">
        <header className="page-heading">
          <div>
            <p className="eyebrow">Accès par séjour</p>
            <h1>Voyageurs</h1>
            <p className="page-lead">
              Sélectionnez une réservation pour ouvrir ses occupants par une lecture journalisée.
            </p>
          </div>
        </header>
        {operations.status !== "ready" ? (
          <PmsLoadFailure />
        ) : (
          <GuestsContent
            operations={operations.workspace}
            query={query}
            rangeEnd={rangeEnd}
            rangeStart={rangeStart}
          />
        )}
      </div>
    </AppShell>
  );
}

function GuestsContent({
  operations,
  query,
  rangeEnd,
  rangeStart,
}: {
  operations: Extract<
    Awaited<ReturnType<typeof resolvePmsWorkspace>>,
    { status: "ready" }
  >["workspace"];
  query: string;
  rangeEnd: string;
  rangeStart: string;
}) {
  const units = operations.units.filter(isConfiguredUnit);
  const unitById = new Map(units.map((unit) => [unit.id, unit]));
  const normalizedQuery = query.toLocaleLowerCase("fr");
  const reservations = operations.allocations
    .filter((allocation): allocation is PmsReservation => allocation.kind === "reservation")
    .filter((reservation) => {
      if (!normalizedQuery) return true;
      const unit = unitById.get(reservation.unitId)?.displayLabel ?? "";
      return `${reservation.id} ${reservation.id.slice(0, 8)} ${unit}`
        .toLocaleLowerCase("fr")
        .includes(normalizedQuery);
    })
    .sort((a, b) => a.arrivalDate.localeCompare(b.arrivalDate));

  return (
    <>
      <form className="operations-filter-bar guest-filters" method="get">
        <div className="form-field compact-field filter-search">
          <label htmlFor="guest-search">Réservation ou chambre</label>
          <input
            defaultValue={query}
            dir="auto"
            id="guest-search"
            maxLength={120}
            name="q"
            placeholder="Référence ou chambre"
          />
        </div>
        <div className="form-field compact-field">
          <label htmlFor="guest-from">Du</label>
          <input defaultValue={rangeStart} id="guest-from" name="from" type="date" />
        </div>
        <div className="form-field compact-field">
          <label htmlFor="guest-to">Au</label>
          <input defaultValue={rangeEnd} id="guest-to" name="to" type="date" />
        </div>
        <button className="pms-button pms-filter-submit" type="submit">
          Appliquer
        </button>
      </form>

      <section
        className="workspace-section guests-list-section"
        aria-labelledby="guests-list-title"
      >
        <header className="section-heading">
          <div>
            <p className="eyebrow">Période chargée</p>
            <h2 id="guests-list-title">
              {reservations.length} séjour{reservations.length === 1 ? "" : "s"}
            </h2>
          </div>
          <UserRound aria-hidden="true" size={21} />
        </header>
        {reservations.length === 0 ? (
          <div className="honest-empty-state">
            {/* biome-ignore lint/performance/noImgElement: Next Image injects CSP-blocked inline styles; this local image has fixed dimensions. */}
            <img
              alt=""
              aria-hidden="true"
              className="empty-state-illustration"
              height={1024}
              loading="lazy"
              src={emptyGuestsIllustration.src}
              width={1024}
            />
            <h3>Aucun séjour trouvé</h3>
            <p>
              La base ne contient aucune réservation correspondante dans cette période. Aucun nom
              n’est préchargé dans cette liste.
            </p>
          </div>
        ) : (
          <section
            className="guest-table-scroll"
            aria-label="Réservations disponibles pour consulter leurs occupants"
          >
            <table className="guest-table">
              <thead>
                <tr>
                  <th scope="col">Réservation</th>
                  <th scope="col">Chambre</th>
                  <th scope="col">Séjour</th>
                  <th scope="col">État</th>
                  <th scope="col">
                    <span className="sr-only">Ouvrir</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {reservations.map((reservation) => {
                  const unit = unitById.get(reservation.unitId);
                  return (
                    <tr key={reservation.id}>
                      <th scope="row">Réf. {reservation.id.slice(0, 8).toUpperCase()}</th>
                      <td>{unit?.displayLabel ?? "Inaccessible"}</td>
                      <td>{`${reservation.arrivalDate} → ${reservation.departureDate}`}</td>
                      <td>{reservationStatusLabel(reservation.status)}</td>
                      <td>
                        <Link
                          className="table-link"
                          href={`/reservations?from=${rangeStart}&to=${rangeEnd}&selected=${reservation.id}`}
                        >
                          Ouvrir les occupants
                        </Link>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </section>
        )}
      </section>
      <p className="scope-exclusion guests-scope-note">
        Les noms ne sont pas exposés dans la liste opérationnelle. Ils sont rattachés à un séjour et
        ouverts sur demande; il n’existe pas de profil global réutilisable. Aucun scan de pièce
        d’identité n’est stocké.
      </p>
    </>
  );
}
