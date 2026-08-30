import { ChevronRight, ClipboardList, UserRound } from "lucide-react";
import type { Metadata } from "next";
import Link from "next/link";
import emptyReservationsIllustration from "@/assets/illustrations/empty-reservations.png";
import { AppShell } from "@/components/app-shell";
import {
  AddOccupantForm,
  CreateReservationForm,
  OccupantEditForm,
  ReservationTransitionForm,
  UpdateReservationForm,
} from "@/components/pms-forms";
import { PmsLoadFailure } from "@/components/pms-load-failure";
import { requireAuthorizedPageWorkspace } from "@/lib/authorized-page";
import {
  addDays,
  hasPmsPermission,
  resolvePmsReservationDetail,
  resolvePmsWorkspace,
  todayInCasablanca,
} from "@/lib/pms";
import {
  type ConfiguredPmsUnit,
  isConfiguredUnit,
  isIsoDate,
  isUuid,
  type PmsOccupant,
  type PmsReservation,
  type ReservationStatus,
  reservationStatuses,
  reservationStatusLabel,
} from "@/lib/pms-model";

export const metadata: Metadata = { title: "Réservations" };
export const dynamic = "force-dynamic";

type ReservationSearchParams = {
  from?: string | string[];
  to?: string | string[];
  status?: string | string[];
  q?: string | string[];
  selected?: string | string[];
};

function first(value: string | string[] | undefined) {
  return typeof value === "string" ? value : undefined;
}

function formatDate(date: string) {
  return new Intl.DateTimeFormat("fr-FR", {
    day: "2-digit",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  }).format(new Date(`${date}T00:00:00Z`));
}

export default async function ReservationsPage({
  searchParams,
}: {
  searchParams: Promise<ReservationSearchParams>;
}) {
  const authorized = await requireAuthorizedPageWorkspace();
  const params = await searchParams;
  const today = todayInCasablanca();
  const requestedFrom = first(params.from);
  const requestedTo = first(params.to);
  const rangeStart = isIsoDate(requestedFrom) ? requestedFrom : addDays(today, -7);
  const rangeEnd =
    isIsoDate(requestedTo) && requestedTo > rangeStart && requestedTo <= addDays(rangeStart, 366)
      ? requestedTo
      : addDays(today, 31);
  const statusValue = first(params.status);
  const status = reservationStatuses.includes(statusValue as ReservationStatus)
    ? (statusValue as ReservationStatus)
    : "all";
  const query = (first(params.q) ?? "").trim().slice(0, 120);
  const selectedId = first(params.selected);
  const operations = await resolvePmsWorkspace(authorized, rangeStart, rangeEnd);

  return (
    <AppShell
      active="reservations"
      canManageReception={authorized.actor.canManageReception}
      property={authorized.snapshot.property}
      provenance={authorized.snapshot.provenance}
    >
      <div className="page-canvas reservations-page">
        <header className="page-heading">
          <div>
            <p className="eyebrow">Séjours</p>
            <h1>Réservations</h1>
            <p className="page-lead">
              Créer, retrouver et faire avancer chaque séjour sans masquer les conflits.
            </p>
          </div>
        </header>

        {operations.status !== "ready" ? (
          <PmsLoadFailure />
        ) : (
          <ReservationsContent
            authorized={authorized}
            operations={operations.workspace}
            query={query}
            rangeEnd={rangeEnd}
            rangeStart={rangeStart}
            selectedId={isUuid(selectedId) ? selectedId : null}
            status={status}
            today={today}
          />
        )}
      </div>
    </AppShell>
  );
}

async function ReservationsContent({
  authorized,
  operations,
  query,
  rangeEnd,
  rangeStart,
  selectedId,
  status,
  today,
}: {
  authorized: Awaited<ReturnType<typeof requireAuthorizedPageWorkspace>>;
  operations: Extract<
    Awaited<ReturnType<typeof resolvePmsWorkspace>>,
    { status: "ready" }
  >["workspace"];
  query: string;
  rangeEnd: string;
  rangeStart: string;
  selectedId: string | null;
  status: ReservationStatus | "all";
  today: string;
}) {
  const units = operations.units.filter(isConfiguredUnit);
  const unitById = new Map(units.map((unit) => [unit.id, unit]));
  const normalizedQuery = query.toLocaleLowerCase("fr");
  const reservations = operations.allocations
    .filter((allocation): allocation is PmsReservation => allocation.kind === "reservation")
    .filter((reservation) => status === "all" || reservation.status === status)
    .filter((reservation) => {
      if (!normalizedQuery) return true;
      const unit = unitById.get(reservation.unitId)?.displayLabel ?? "";
      return `${reservation.id} ${reservation.id.slice(0, 8)} ${unit}`
        .toLocaleLowerCase("fr")
        .includes(normalizedQuery);
    })
    .sort((a, b) => a.arrivalDate.localeCompare(b.arrivalDate));
  const selected = selectedId
    ? operations.allocations.find(
        (allocation): allocation is PmsReservation =>
          allocation.kind === "reservation" && allocation.id === selectedId,
      )
    : null;
  const detail = selected
    ? await resolvePmsReservationDetail(authorized, selected.id)
    : ({ status: "unavailable" } as const);
  const canManageReservations = hasPmsPermission(authorized, "pms.reservation.manage");
  const canManageOccupants = hasPmsPermission(authorized, "pms.occupant.manage");
  const canTransition = hasPmsPermission(authorized, "pms.stay.transition");

  return (
    <>
      <form className="operations-filter-bar" method="get">
        <div className="form-field compact-field filter-search">
          <label htmlFor="reservation-search">Recherche</label>
          <input
            defaultValue={query}
            id="reservation-search"
            maxLength={120}
            name="q"
            placeholder="Chambre ou référence"
          />
        </div>
        <div className="form-field compact-field">
          <label htmlFor="reservation-from">Du</label>
          <input defaultValue={rangeStart} id="reservation-from" name="from" type="date" />
        </div>
        <div className="form-field compact-field">
          <label htmlFor="reservation-to">Au</label>
          <input defaultValue={rangeEnd} id="reservation-to" name="to" type="date" />
        </div>
        <div className="form-field compact-field">
          <label htmlFor="reservation-status">État</label>
          <select defaultValue={status} id="reservation-status" name="status">
            <option value="all">Tous les états</option>
            {reservationStatuses.map((entry) => (
              <option key={entry} value={entry}>
                {reservationStatusLabel(entry)}
              </option>
            ))}
          </select>
        </div>
        <button className="pms-button pms-filter-submit" type="submit">
          Appliquer
        </button>
      </form>

      <div className="reservation-workspace" data-detail-open={selected ? "true" : undefined}>
        <section className="reservation-list-panel" aria-labelledby="reservation-list-title">
          <header className="section-heading">
            <div>
              <p className="eyebrow">Période chargée</p>
              <h2 id="reservation-list-title">
                {reservations.length} réservation{reservations.length === 1 ? "" : "s"}
              </h2>
            </div>
            <ClipboardList aria-hidden="true" size={21} />
          </header>
          {reservations.length === 0 ? (
            <div className="honest-empty-state">
              {/* biome-ignore lint/performance/noImgElement: Next Image injects CSP-blocked inline styles; this local image has fixed dimensions. */}
              <img
                alt=""
                aria-hidden="true"
                className="empty-state-illustration empty-state-illustration-wide"
                height={800}
                loading="lazy"
                src={emptyReservationsIllustration.src}
                width={1200}
              />
              <h3>Aucune réservation trouvée</h3>
              <p>
                La base a répondu pour cette période. Modifiez les filtres ou créez un nouveau
                séjour.
              </p>
            </div>
          ) : (
            <ul className="reservation-list">
              {reservations.map((reservation) => {
                const href = `/reservations?from=${rangeStart}&to=${rangeEnd}&status=${status}&q=${encodeURIComponent(query)}&selected=${reservation.id}`;
                return (
                  <li key={reservation.id}>
                    <Link
                      aria-current={selected?.id === reservation.id ? "true" : undefined}
                      href={href}
                    >
                      <div className="reservation-date-block">
                        <strong>{formatDate(reservation.arrivalDate)}</strong>
                        <span>→ {formatDate(reservation.departureDate)}</span>
                      </div>
                      <div className="reservation-identity">
                        <strong>Réf. {reservation.id.slice(0, 8).toUpperCase()}</strong>
                        <span>
                          {unitById.get(reservation.unitId)?.displayLabel ?? "Chambre inaccessible"}
                        </span>
                      </div>
                      <span className="status-badge" data-status={reservation.status}>
                        {reservationStatusLabel(reservation.status)}
                      </span>
                      <ChevronRight aria-hidden="true" size={18} />
                    </Link>
                  </li>
                );
              })}
            </ul>
          )}
        </section>

        <aside className="reservation-detail-panel" aria-label="Détail de la réservation">
          {selected && detail.status === "ready" ? (
            <ReservationDetail
              canManageOccupants={canManageOccupants}
              canManageReservations={canManageReservations}
              canTransition={canTransition}
              occupants={detail.detail.occupants}
              reservation={detail.detail.reservation}
              today={today}
              unit={unitById.get(detail.detail.reservation.unitId)}
              units={units}
            />
          ) : selected ? (
            <div className="detail-placeholder" role="alert">
              <UserRound aria-hidden="true" size={22} />
              <h2>Détail indisponible</h2>
              <p>
                Les occupants n’ont pas pu être chargés par la lecture contrôlée. Les actions sur ce
                séjour restent fermées; actualisez avant de réessayer.
              </p>
            </div>
          ) : (
            <div className="detail-placeholder">
              <ClipboardList aria-hidden="true" size={22} />
              <h2>Sélectionnez une réservation</h2>
              <p>Le détail, les occupants et les actions de séjour apparaîtront ici.</p>
            </div>
          )}
        </aside>
      </div>

      {canManageReservations ? (
        <section
          className="workspace-section create-reservation-section"
          aria-labelledby="create-reservation-title"
        >
          <header className="section-heading">
            <div>
              <p className="eyebrow">Nouveau séjour</p>
              <h2 id="create-reservation-title">Créer une réservation</h2>
            </div>
          </header>
          {units.length > 0 ? (
            <CreateReservationForm units={units} />
          ) : (
            <p className="honest-inline-empty">
              Configurez les chambres avant de créer une réservation.
            </p>
          )}
        </section>
      ) : null}
    </>
  );
}

function ReservationDetail({
  canManageOccupants,
  canManageReservations,
  canTransition,
  occupants,
  reservation,
  today,
  unit,
  units,
}: {
  canManageOccupants: boolean;
  canManageReservations: boolean;
  canTransition: boolean;
  occupants: readonly PmsOccupant[];
  reservation: PmsReservation;
  today: string;
  unit: ConfiguredPmsUnit | undefined;
  units: readonly ConfiguredPmsUnit[];
}) {
  const isReady = unit?.operationalStatus === "ready";
  const hasPrimary = occupants.some((occupant) => occupant.isPrimary);
  const stayDateReached = reservation.arrivalDate <= today && today < reservation.departureDate;
  const checkInReady = isReady && hasPrimary && stayDateReached;

  return (
    <div className="reservation-detail">
      <header>
        <div>
          <p className="eyebrow">Réservation</p>
          <h2>{unit?.displayLabel ?? "Chambre inaccessible"}</h2>
        </div>
        <span className="status-badge" data-status={reservation.status}>
          {reservationStatusLabel(reservation.status)}
        </span>
      </header>
      <dl className="detail-facts">
        <div>
          <dt>Arrivée</dt>
          <dd>{formatDate(reservation.arrivalDate)}</dd>
        </div>
        <div>
          <dt>Départ</dt>
          <dd>{formatDate(reservation.departureDate)}</dd>
        </div>
        <div>
          <dt>Origine</dt>
          <dd>{reservation.bookingKind === "walk_in" ? "Sans réservation" : "À l’avance"}</dd>
        </div>
        <div>
          <dt>Version</dt>
          <dd>{reservation.version}</dd>
        </div>
      </dl>

      <p className="permission-note">
        Les noms sont ouverts uniquement pour ce séjour; cette lecture est journalisée.
      </p>

      {reservation.status === "confirmed" && canManageReservations ? (
        <details className="detail-section">
          <summary>Modifier la chambre ou les dates</summary>
          <UpdateReservationForm reservation={reservation} units={units} />
        </details>
      ) : null}

      <section className="detail-section" aria-labelledby={`occupants-${reservation.id}`}>
        <header>
          <div>
            <p className="eyebrow">Séjour</p>
            <h3 id={`occupants-${reservation.id}`}>Occupants ({occupants.length})</h3>
          </div>
          <UserRound aria-hidden="true" size={19} />
        </header>
        {occupants.length === 0 ? (
          <p className="honest-inline-empty">Aucun occupant saisi pour ce séjour.</p>
        ) : (
          <div className="occupant-list">
            {occupants.map((occupant) =>
              canManageOccupants ? (
                <OccupantEditForm key={occupant.id} occupant={occupant} />
              ) : (
                <div className="occupant-readonly" key={occupant.id}>
                  <strong dir="auto">
                    {occupant.givenNames} {occupant.familyName}
                  </strong>
                  <span>{occupant.isPrimary ? "Principal" : "Accompagnant"}</span>
                </div>
              ),
            )}
          </div>
        )}
        {canManageOccupants &&
        reservation.status !== "cancelled" &&
        reservation.status !== "checked_out" ? (
          <AddOccupantForm hasPrimary={hasPrimary} reservationId={reservation.id} />
        ) : null}
      </section>

      {canTransition ? (
        <section
          className="detail-section stay-actions"
          aria-labelledby={`actions-${reservation.id}`}
        >
          <header>
            <div>
              <p className="eyebrow">État du séjour</p>
              <h3 id={`actions-${reservation.id}`}>Actions disponibles</h3>
            </div>
          </header>
          {reservation.status === "confirmed" ? (
            <>
              <div className="preflight-list">
                <span data-ready={isReady ? "true" : "false"}>
                  {isReady ? "Chambre prête" : "Chambre non prête"}
                </span>
                <span data-ready={hasPrimary ? "true" : "false"}>
                  {hasPrimary ? "Occupant principal saisi" : "Occupant principal manquant"}
                </span>
                <span data-ready={stayDateReached ? "true" : "false"}>
                  {stayDateReached ? "Date d’arrivée atteinte" : "Date d’arrivée non atteinte"}
                </span>
              </div>
              {checkInReady ? (
                <ReservationTransitionForm
                  label="Enregistrer l’arrivée"
                  reservation={reservation}
                  transition="check_in"
                />
              ) : (
                <p className="permission-note">
                  L’arrivée reste indisponible tant que les prérequis ci-dessus ne sont pas
                  satisfaits.
                </p>
              )}
              <ReservationTransitionForm
                confirmation="La réservation restera dans l’historique avec l’état Annulée. Vérifiez la chambre et les dates avant de confirmer."
                danger
                label="Annuler la réservation"
                reservation={reservation}
                transition="cancel"
              />
              {reservation.arrivalDate <= today ? (
                <ReservationTransitionForm
                  confirmation="Utilisez Non-présentée uniquement lorsque le voyageur ne s’est pas présenté."
                  danger
                  label="Marquer non-présentée"
                  reservation={reservation}
                  transition="no_show"
                />
              ) : null}
            </>
          ) : null}
          {reservation.status === "checked_in" ? (
            <ReservationTransitionForm
              label="Enregistrer le départ"
              reservation={reservation}
              transition="check_out"
            />
          ) : null}
          {["checked_out", "cancelled", "no_show"].includes(reservation.status) ? (
            <p className="honest-inline-empty">
              Ce séjour est dans un état terminal. Aucune transition supplémentaire n’est proposée.
            </p>
          ) : null}
        </section>
      ) : null}
    </div>
  );
}
