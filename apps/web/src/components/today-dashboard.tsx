import { ArrowRight, BedDouble, CalendarCheck2, LogIn, LogOut } from "lucide-react";
import Link from "next/link";
import {
  isConfiguredUnit,
  type PmsReservation,
  type PmsWorkspace,
  reservationStatusLabel,
} from "@/lib/pms-model";

type TodayDashboardProps = {
  today: string;
  workspace: PmsWorkspace;
};

export function TodayDashboard({ today, workspace }: TodayDashboardProps) {
  const units = workspace.units.filter(isConfiguredUnit);
  const unitById = new Map(units.map((unit) => [unit.id, unit]));
  const reservations = workspace.allocations.filter(
    (allocation): allocation is PmsReservation => allocation.kind === "reservation",
  );
  const arrivals = reservations.filter(
    (reservation) => reservation.arrivalDate === today && reservation.status === "confirmed",
  );
  const departures = reservations.filter(
    (reservation) => reservation.departureDate === today && reservation.status === "checked_in",
  );
  const inHouse = reservations.filter((reservation) => reservation.status === "checked_in");
  const roomsRequiringAction = units.filter((unit) => unit.operationalStatus !== "ready");

  return (
    <div className="page-canvas today-page">
      <header className="page-heading">
        <div>
          <p className="eyebrow">Poste de réception</p>
          <h1>Aujourd’hui</h1>
          <p className="page-lead">
            {workspace.property.displayName} · <time dateTime={today}>{today}</time>
          </p>
        </div>
        <Link className="primary-link" href="/calendar">
          Ouvrir le calendrier <ArrowRight aria-hidden="true" size={16} />
        </Link>
      </header>

      <nav className="operational-pulse" aria-label="Résumé opérationnel">
        <Link href="/reservations?status=confirmed">
          <strong>{arrivals.length}</strong>
          <span>
            arrivée{arrivals.length === 1 ? "" : "s"} restante{arrivals.length === 1 ? "" : "s"}
          </span>
        </Link>
        <Link href="/reservations?status=checked_in">
          <strong>{departures.length}</strong>
          <span>
            départ{departures.length === 1 ? "" : "s"} attendu{departures.length === 1 ? "" : "s"}
          </span>
        </Link>
        <Link href="/inventory">
          <strong>{roomsRequiringAction.length}</strong>
          <span>chambre{roomsRequiringAction.length === 1 ? "" : "s"} à préparer</span>
        </Link>
        <span>
          <strong>{inHouse.length}</strong>
          <span>séjour{inHouse.length === 1 ? "" : "s"} en cours</span>
        </span>
      </nav>

      {units.length === 0 ? (
        <section
          className="calendar-empty today-onboarding-empty"
          aria-labelledby="today-empty-title"
        >
          <div className="empty-state-icon" aria-hidden="true">
            <BedDouble size={25} />
          </div>
          <p className="eyebrow">Première étape</p>
          <h2 id="today-empty-title">Enregistrer les chambres exactes</h2>
          <p>
            Le poste quotidien reste vide tant que la liste réelle des chambres n’est pas
            enregistrée.
          </p>
          <Link className="primary-link inline-primary-link" href="/inventory">
            Configurer les chambres
          </Link>
        </section>
      ) : (
        <div className="today-operations-grid">
          <OperationQueue
            empty="Aucune arrivée restante dans les données chargées."
            icon={<LogIn aria-hidden="true" size={20} />}
            items={arrivals}
            label="Arrivées"
            unitById={unitById}
          />
          <OperationQueue
            empty="Aucun départ attendu dans les données chargées."
            icon={<LogOut aria-hidden="true" size={20} />}
            items={departures}
            label="Départs"
            unitById={unitById}
          />
        </div>
      )}

      <section className="workspace-section today-room-section" aria-labelledby="today-room-title">
        <header className="section-heading">
          <div>
            <p className="eyebrow">Préparation</p>
            <h2 id="today-room-title">Chambres nécessitant une action</h2>
          </div>
          <CalendarCheck2 aria-hidden="true" size={21} />
        </header>
        {roomsRequiringAction.length === 0 ? (
          <p className="honest-inline-empty">
            Toutes les chambres configurées sont marquées prêtes.
          </p>
        ) : (
          <ul className="room-action-list">
            {roomsRequiringAction.map((unit) => (
              <li key={unit.id}>
                <strong dir="auto">{unit.displayLabel}</strong>
                <span>
                  {unit.operationalStatus === "dirty"
                    ? "À nettoyer"
                    : unit.operationalStatus === "cleaning"
                      ? "Nettoyage en cours"
                      : "Contrôle requis"}
                </span>
                <Link href="/inventory">Mettre à jour</Link>
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}

function OperationQueue({
  empty,
  icon,
  items,
  label,
  unitById,
}: {
  empty: string;
  icon: React.ReactNode;
  items: readonly PmsReservation[];
  label: string;
  unitById: Map<string, PmsWorkspace["units"][number]>;
}) {
  return (
    <section className="workspace-section operation-queue" aria-labelledby={`queue-${label}`}>
      <header className="section-heading">
        <div>
          <p className="eyebrow">Aujourd’hui</p>
          <h2 id={`queue-${label}`}>
            {label} ({items.length})
          </h2>
        </div>
        {icon}
      </header>
      {items.length === 0 ? (
        <p className="honest-inline-empty">{empty}</p>
      ) : (
        <ul>
          {items.map((reservation) => (
            <li key={reservation.id}>
              <Link
                href={`/reservations?from=${reservation.arrivalDate}&to=${reservation.departureDate}&selected=${reservation.id}`}
              >
                <span>
                  <strong>Réf. {reservation.id.slice(0, 8).toUpperCase()}</strong>
                  <small>
                    {unitById.get(reservation.unitId)?.displayLabel ?? "Chambre inaccessible"}
                  </small>
                </span>
                <span className="status-badge" data-status={reservation.status}>
                  {reservationStatusLabel(reservation.status)}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
