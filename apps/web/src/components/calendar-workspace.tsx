import { ArrowLeft, ArrowRight, CalendarDays, LockKeyhole } from "lucide-react";
import Link from "next/link";
import { addDays, todayInCasablanca } from "@/lib/pms";
import {
  isConfiguredUnit,
  type PmsAllocation,
  type PmsReservation,
  type PmsWorkspace,
  reservationStatusLabel,
  unitBlockReasonLabel,
} from "@/lib/pms-model";

type CalendarWorkspaceProps = {
  rangeStart: string;
  rangeEnd: string;
  workspace: PmsWorkspace;
};

function formatDay(date: string) {
  return new Intl.DateTimeFormat("fr-FR", {
    weekday: "short",
    day: "2-digit",
    month: "short",
    timeZone: "UTC",
  }).format(new Date(`${date}T00:00:00Z`));
}

function datesBetween(start: string, end: string) {
  const dates: string[] = [];
  for (let date = start; date < end; date = addDays(date, 1)) dates.push(date);
  return dates;
}

function allocationOccupiesDate(allocation: PmsAllocation, date: string) {
  const start = allocation.kind === "reservation" ? allocation.arrivalDate : allocation.startDate;
  const end = allocation.kind === "reservation" ? allocation.departureDate : allocation.endDate;
  const activelyOccupiesInventory =
    allocation.kind === "reservation"
      ? allocation.status === "confirmed" || allocation.status === "checked_in"
      : allocation.status === "blocked";
  return activelyOccupiesInventory && start <= date && date < end;
}

export function CalendarWorkspace({ rangeStart, rangeEnd, workspace }: CalendarWorkspaceProps) {
  const dates = datesBetween(rangeStart, rangeEnd);
  const today = todayInCasablanca();
  const units = workspace.units.filter(isConfiguredUnit);
  const allocationsByUnit = new Map<string, PmsAllocation[]>();
  for (const allocation of workspace.allocations) {
    allocationsByUnit.set(allocation.unitId, [
      ...(allocationsByUnit.get(allocation.unitId) ?? []),
      allocation,
    ]);
  }
  const previousStart = addDays(rangeStart, -dates.length);

  return (
    <div className="page-canvas calendar-page">
      <header className="page-heading calendar-heading">
        <div>
          <p className="eyebrow">Planification par chambre</p>
          <h1>Calendrier</h1>
          <p className="page-lead">Occupation et indisponibilités confirmées par la base.</p>
        </div>
        <Link className="primary-link" href="/reservations#create-reservation">
          Ajouter une réservation
        </Link>
      </header>

      <section className="calendar-toolbar" aria-label="Période du calendrier">
        <Link
          aria-label="Période précédente"
          className="calendar-nav-button"
          href={`/calendar?start=${previousStart}&days=${dates.length}`}
        >
          <ArrowLeft aria-hidden="true" size={18} />
        </Link>
        <form className="calendar-jump-form" method="get">
          <div className="form-field compact-field">
            <label htmlFor="calendar-start">À partir du</label>
            <input defaultValue={rangeStart} id="calendar-start" name="start" type="date" />
          </div>
          <div className="form-field compact-field">
            <label htmlFor="calendar-days">Affichage</label>
            <select defaultValue={String(dates.length)} id="calendar-days" name="days">
              <option value="7">7 jours</option>
              <option value="14">14 jours</option>
              <option value="28">28 jours</option>
            </select>
          </div>
          <button className="pms-button" type="submit">
            Afficher
          </button>
        </form>
        <Link
          className="calendar-today-link"
          href={`/calendar?start=${today}&days=${dates.length}`}
        >
          Aujourd’hui
        </Link>
        <Link
          aria-label="Période suivante"
          className="calendar-nav-button"
          href={`/calendar?start=${rangeEnd}&days=${dates.length}`}
        >
          <ArrowRight aria-hidden="true" size={18} />
        </Link>
      </section>

      {units.length === 0 ? (
        <section className="calendar-empty" aria-labelledby="calendar-empty-title">
          <div className="empty-state-icon" aria-hidden="true">
            <CalendarDays size={26} />
          </div>
          <p className="eyebrow">Inventaire incomplet</p>
          <h2 id="calendar-empty-title">Configurez les chambres avant de planifier</h2>
          <p>
            Aucune ligne de chambre n’est inventée. Le calendrier apparaîtra après l’enregistrement
            de la liste exacte.
          </p>
          <Link className="primary-link inline-primary-link" href="/inventory">
            Configurer les chambres
          </Link>
        </section>
      ) : (
        <section className="calendar-matrix-scroll" aria-label="Calendrier des chambres">
          <table className="calendar-matrix">
            <caption className="sr-only">
              Occupation des chambres du {rangeStart} au {rangeEnd}, dates de départ exclues
            </caption>
            <thead>
              <tr>
                <th className="calendar-unit-heading" scope="col">
                  Chambre
                </th>
                {dates.map((date) => (
                  <th data-today={date === today ? "true" : undefined} key={date} scope="col">
                    <time dateTime={date}>{formatDay(date)}</time>
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {units.map((unit) => {
                const allocations = allocationsByUnit.get(unit.id) ?? [];
                return (
                  <tr key={unit.id}>
                    <th className="calendar-unit-cell" scope="row">
                      <strong dir="auto">{unit.displayLabel}</strong>
                      <small>
                        {unit.operationalStatus === "ready" ? "Prête" : "Action requise"}
                      </small>
                    </th>
                    {dates.map((date) => {
                      const allocation = allocations.find((entry) =>
                        allocationOccupiesDate(entry, date),
                      );
                      return (
                        <td data-today={date === today ? "true" : undefined} key={date}>
                          {allocation ? (
                            allocation.kind === "reservation" ? (
                              <ReservationCell reservation={allocation} />
                            ) : (
                              <span
                                className="calendar-block"
                                title={unitBlockReasonLabel(allocation.reasonCode)}
                              >
                                <LockKeyhole aria-hidden="true" size={14} />
                                Indisponible
                              </span>
                            )
                          ) : (
                            <span className="calendar-available">Disponible</span>
                          )}
                        </td>
                      );
                    })}
                  </tr>
                );
              })}
            </tbody>
          </table>
        </section>
      )}

      <section className="calendar-legend" aria-label="Légende">
        <span>
          <i data-legend="confirmed" /> Confirmée
        </span>
        <span>
          <i data-legend="checked_in" /> En séjour
        </span>
        <span>
          <i data-legend="block" /> Indisponible
        </span>
        <span>
          <i data-legend="available" /> Disponible
        </span>
      </section>
    </div>
  );
}

function ReservationCell({ reservation }: { reservation: PmsReservation }) {
  return (
    <Link
      className="calendar-reservation"
      data-status={reservation.status}
      href={`/reservations?from=${reservation.arrivalDate}&to=${reservation.departureDate}&selected=${reservation.id}`}
      title={`${reservationStatusLabel(reservation.status)} · ${reservation.arrivalDate} → ${reservation.departureDate}`}
    >
      <strong>Réf. {reservation.id.slice(0, 8).toUpperCase()}</strong>
      <small>{reservationStatusLabel(reservation.status)}</small>
    </Link>
  );
}
