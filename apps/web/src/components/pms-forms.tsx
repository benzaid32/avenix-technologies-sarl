"use client";

import { AlertTriangle, CheckCircle2, LoaderCircle } from "lucide-react";
import Link from "next/link";
import { useActionState, useEffect, useId, useRef, useState } from "react";
import { useFormStatus } from "react-dom";
import {
  activateProperty,
  addOccupant,
  configurePropertyUnits,
  createReservation,
  createUnitBlock,
  idleActionState,
  type PmsActionState,
  releaseUnitBlock,
  removeOccupant,
  setUnitStatus,
  transitionReservation,
  updateOccupant,
  updateReservation,
} from "@/app/pms-actions";
import {
  type ConfiguredPmsUnit,
  type PmsCategory,
  type PmsOccupant,
  type PmsReservation,
  type PmsUnit,
  type PmsUnitBlock,
  unitBlockReasonCodes,
  unitBlockReasonLabel,
  unitOperationalStatuses,
  unitStatusLabel,
} from "@/lib/pms-model";

function SubmitButton({
  children,
  danger = false,
}: {
  children: React.ReactNode;
  danger?: boolean;
}) {
  const { pending } = useFormStatus();

  return (
    <button
      className={danger ? "pms-button pms-button-danger" : "pms-button"}
      disabled={pending}
      type="submit"
    >
      {pending ? <LoaderCircle aria-hidden="true" className="spin" size={17} /> : null}
      {pending ? "Enregistrement…" : children}
    </button>
  );
}

function ActionFeedback({ state }: { state: PmsActionState }) {
  const feedbackRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (state.status !== "idle") {
      feedbackRef.current?.focus();
    }
  }, [state]);

  if (state.status === "idle" || !state.message) {
    return null;
  }

  const accepted = state.status === "accepted";
  return (
    <div
      className="pms-feedback"
      data-state={state.status}
      ref={feedbackRef}
      role={accepted ? "status" : "alert"}
      tabIndex={-1}
    >
      {accepted ? (
        <CheckCircle2 aria-hidden="true" size={18} />
      ) : (
        <AlertTriangle aria-hidden="true" size={18} />
      )}
      <span>{state.message}</span>
      {state.reservationId && state.reservationStart && state.reservationEnd ? (
        <Link
          href={`/reservations?from=${state.reservationStart}&to=${state.reservationEnd}&selected=${state.reservationId}`}
        >
          Ouvrir la réservation
        </Link>
      ) : null}
    </div>
  );
}

function useMutationRequestId(state: PmsActionState) {
  const requestIdRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (state.status !== "idle" && state.status !== "unavailable" && requestIdRef.current) {
      requestIdRef.current.value = "";
    }
  }, [state]);

  function prepareRequestId(event: React.FormEvent<HTMLFormElement>) {
    const requestIdInput = requestIdRef.current;
    if (!requestIdInput) {
      event.preventDefault();
      return;
    }

    if (!requestIdInput.value) {
      requestIdInput.value = crypto.randomUUID();
    }
  }

  return { prepareRequestId, requestIdRef };
}

function MutationRequestIdField({
  requestIdRef,
}: {
  requestIdRef: React.RefObject<HTMLInputElement | null>;
}) {
  return <input name="request_id" ref={requestIdRef} type="hidden" />;
}

export function InventoryConfigurationForm({
  categories,
  units,
}: {
  categories: readonly PmsCategory[];
  units: readonly PmsUnit[];
}) {
  const [state, action] = useActionState(configurePropertyUnits, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  const [isDirty, setIsDirty] = useState(false);
  const total = categories.reduce((sum, category) => sum + category.declaredUnitCount, 0);
  const unitsByCategory = new Map<string, PmsUnit[]>();
  for (const unit of units) {
    unitsByCategory.set(unit.categoryExternalKey, [
      ...(unitsByCategory.get(unit.categoryExternalKey) ?? []),
      unit,
    ]);
  }

  useEffect(() => {
    if (state.status === "accepted") setIsDirty(false);
  }, [state]);

  useEffect(() => {
    if (!isDirty) return;
    const warnBeforeUnload = (event: BeforeUnloadEvent) => {
      event.preventDefault();
    };
    window.addEventListener("beforeunload", warnBeforeUnload);
    return () => window.removeEventListener("beforeunload", warnBeforeUnload);
  }, [isDirty]);

  return (
    <form
      action={action}
      className="inventory-config-form"
      onChange={() => setIsDirty(true)}
      onSubmit={prepareRequestId}
    >
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <ActionFeedback state={state} />
      <span className="unsaved-indicator" role="status">
        {isDirty ? "Modifications non enregistrées" : "Liste synchronisée avec la dernière lecture"}
      </span>
      <section className="reconciliation-line" aria-label={`Réconciliation de ${total} unités`}>
        <strong>{total} unités attendues</strong>
        <span>
          {categories
            .map((category) => `${category.declaredUnitCount} ${category.displayName}`)
            .join(" + ")}
        </span>
      </section>

      {categories.map((category) => {
        const existing = unitsByCategory.get(category.externalKey) ?? [];
        return (
          <fieldset className="unit-category-fieldset" key={category.externalKey}>
            <legend>
              {category.displayName} <span>{category.declaredUnitCount} requises</span>
            </legend>
            <div className="unit-entry-list">
              {Array.from({ length: category.declaredUnitCount }, (_, index) => {
                const unit = existing[index];
                const fieldKey = unit?.id ?? `${category.externalKey}-${index}`;
                return (
                  <div className="unit-entry-row" key={fieldKey}>
                    <span className="unit-entry-number" aria-hidden="true">
                      {index + 1}
                    </span>
                    <div className="form-field compact-field">
                      <label htmlFor={`label-${fieldKey}`}>Nom affiché</label>
                      <input
                        defaultValue={unit?.displayLabel}
                        id={`label-${fieldKey}`}
                        maxLength={120}
                        name="display_label"
                        placeholder="Nom inscrit sur la porte…"
                        required
                      />
                    </div>
                    <div className="form-field compact-field">
                      <label htmlFor={`key-${fieldKey}`}>Identifiant interne</label>
                      <input
                        autoCapitalize="none"
                        defaultValue={unit?.externalKey}
                        id={`key-${fieldKey}`}
                        maxLength={128}
                        name="external_key"
                        pattern="[a-z0-9][a-z0-9:_-]{1,127}"
                        placeholder="identifiant-stable…"
                        required
                        spellCheck={false}
                      />
                    </div>
                    <div className="form-field compact-field">
                      <label htmlFor={`status-${fieldKey}`}>État</label>
                      <select
                        defaultValue={unit?.operationalStatus ?? "inspection_required"}
                        id={`status-${fieldKey}`}
                        name="operational_status"
                      >
                        {unitOperationalStatuses.map((status) => (
                          <option key={status} value={status}>
                            {unitStatusLabel(status)}
                          </option>
                        ))}
                      </select>
                    </div>
                    <input
                      name="category_external_key"
                      type="hidden"
                      value={category.externalKey}
                    />
                  </div>
                );
              })}
            </div>
          </fieldset>
        );
      })}

      <div className="form-footer">
        <p>
          L’enregistrement remplace la liste complète dans une seule transaction. Une catégorie
          manquante ou un doublon est refusé.
        </p>
        <SubmitButton>Enregistrer les {total} unités</SubmitButton>
      </div>
    </form>
  );
}

export function PropertyActivationForm() {
  const [state, action] = useActionState(activateProperty, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  return (
    <form action={action} className="pms-form activation-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <ActionFeedback state={state} />
      <div className="form-field">
        <label htmlFor="timezone_name">Fuseau horaire</label>
        <select defaultValue="Africa/Casablanca" id="timezone_name" name="timezone_name">
          <option value="Africa/Casablanca">Africa/Casablanca</option>
        </select>
      </div>
      <div className="form-field">
        <label htmlFor="confirmation_reference">Référence de confirmation client</label>
        <input
          id="confirmation_reference"
          maxLength={200}
          name="confirmation_reference"
          placeholder="Compte-rendu ou accord daté…"
          required
        />
        <small>Ne saisissez ni numéro d’identité ni donnée de paiement.</small>
      </div>
      <SubmitButton>Confirmer et activer</SubmitButton>
    </form>
  );
}

export function CreateReservationForm({ units }: { units: readonly ConfiguredPmsUnit[] }) {
  const [state, action] = useActionState(createReservation, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  return (
    <form action={action} className="pms-form reservation-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <ActionFeedback state={state} />
      <div className="form-grid two-columns">
        <div className="form-field">
          <label htmlFor="new-unit">Chambre</label>
          <select id="new-unit" name="unit_id" required>
            <option value="">Sélectionner</option>
            {units.map((unit) => (
              <option key={unit.id} value={unit.id}>
                {unit.displayLabel} · {unitStatusLabel(unit.operationalStatus)}
              </option>
            ))}
          </select>
        </div>
        <div className="form-field">
          <label htmlFor="booking-kind">Type de réservation</label>
          <select defaultValue="advance" id="booking-kind" name="booking_kind">
            <option value="advance">Réservation à l’avance</option>
            <option value="walk_in">Arrivée sans réservation</option>
          </select>
        </div>
        <div className="form-field">
          <label htmlFor="arrival-date">Arrivée</label>
          <input id="arrival-date" name="arrival_date" required type="date" />
        </div>
        <div className="form-field">
          <label htmlFor="departure-date">Départ</label>
          <input id="departure-date" name="departure_date" required type="date" />
        </div>
      </div>
      <p className="form-scope-note">
        Les dates sont vérifiées transactionnellement contre les réservations et indisponibilités.
        Les occupants sont ajoutés après création du séjour.
      </p>
      <SubmitButton>Créer la réservation</SubmitButton>
    </form>
  );
}

export function UpdateReservationForm({
  reservation,
  units,
}: {
  reservation: PmsReservation;
  units: readonly ConfiguredPmsUnit[];
}) {
  const [state, action] = useActionState(updateReservation, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  return (
    <form action={action} className="pms-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <ActionFeedback state={state} />
      <input name="reservation_id" type="hidden" value={reservation.id} />
      <input name="version" type="hidden" value={reservation.version} />
      <div className="form-grid two-columns">
        <div className="form-field">
          <label htmlFor={`unit-${reservation.id}`}>Chambre</label>
          <select defaultValue={reservation.unitId} id={`unit-${reservation.id}`} name="unit_id">
            {units.map((unit) => (
              <option key={unit.id} value={unit.id}>
                {unit.displayLabel}
              </option>
            ))}
          </select>
        </div>
        <div />
        <div className="form-field">
          <label htmlFor={`arrival-${reservation.id}`}>Arrivée</label>
          <input
            defaultValue={reservation.arrivalDate}
            id={`arrival-${reservation.id}`}
            name="arrival_date"
            type="date"
          />
        </div>
        <div className="form-field">
          <label htmlFor={`departure-${reservation.id}`}>Départ</label>
          <input
            defaultValue={reservation.departureDate}
            id={`departure-${reservation.id}`}
            name="departure_date"
            type="date"
          />
        </div>
      </div>
      <SubmitButton>Enregistrer les changements</SubmitButton>
    </form>
  );
}

export function ReservationTransitionForm({
  reservation,
  transition,
  label,
  danger = false,
  confirmation,
}: {
  reservation: PmsReservation;
  transition: "check_in" | "check_out" | "cancel" | "no_show";
  label: string;
  danger?: boolean;
  confirmation?: string;
}) {
  const [state, action] = useActionState(transitionReservation, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  const form = (
    <form action={action} className="inline-action-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <input name="reservation_id" type="hidden" value={reservation.id} />
      <input name="transition" type="hidden" value={transition} />
      <input name="version" type="hidden" value={reservation.version} />
      <SubmitButton danger={danger}>{label}</SubmitButton>
    </form>
  );

  return (
    <div className="transition-control">
      <ActionFeedback state={state} />
      {confirmation ? (
        <details className="confirm-action">
          <summary>{label}</summary>
          <div>
            <p>{confirmation}</p>
            {form}
          </div>
        </details>
      ) : (
        form
      )}
    </div>
  );
}

export function UnitStatusForm({ unit }: { unit: ConfiguredPmsUnit }) {
  const [state, action] = useActionState(setUnitStatus, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  const id = useId();
  return (
    <form action={action} className="unit-status-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <input name="unit_id" type="hidden" value={unit.id} />
      <input name="version" type="hidden" value={unit.version} />
      <label className="sr-only" htmlFor={id}>
        État de {unit.displayLabel}
      </label>
      <select defaultValue={unit.operationalStatus} id={id} name="operational_status">
        {unitOperationalStatuses.map((status) => (
          <option key={status} value={status}>
            {unitStatusLabel(status)}
          </option>
        ))}
      </select>
      <SubmitButton>Mettre à jour</SubmitButton>
      <ActionFeedback state={state} />
    </form>
  );
}

export function CreateUnitBlockForm({ units }: { units: readonly ConfiguredPmsUnit[] }) {
  const [state, action] = useActionState(createUnitBlock, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  return (
    <form action={action} className="pms-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <ActionFeedback state={state} />
      <div className="form-grid two-columns">
        <div className="form-field">
          <label htmlFor="block-unit">Chambre</label>
          <select id="block-unit" name="unit_id" required>
            <option value="">Sélectionner</option>
            {units.map((unit) => (
              <option key={unit.id} value={unit.id}>
                {unit.displayLabel}
              </option>
            ))}
          </select>
        </div>
        <div className="form-field">
          <label htmlFor="block-reason">Motif opérationnel</label>
          <select defaultValue="" id="block-reason" name="reason_code" required>
            <option value="">Sélectionner</option>
            {unitBlockReasonCodes.map((reasonCode) => (
              <option key={reasonCode} value={reasonCode}>
                {unitBlockReasonLabel(reasonCode)}
              </option>
            ))}
          </select>
          <small>Utilisez uniquement la catégorie prévue, sans nom de client ni note libre.</small>
        </div>
        <div className="form-field">
          <label htmlFor="block-start">Début</label>
          <input id="block-start" name="start_date" required type="date" />
        </div>
        <div className="form-field">
          <label htmlFor="block-end">Fin</label>
          <input id="block-end" name="end_date" required type="date" />
        </div>
      </div>
      <SubmitButton>Bloquer la chambre</SubmitButton>
    </form>
  );
}

export function ReleaseUnitBlockForm({ block }: { block: PmsUnitBlock }) {
  const [state, action] = useActionState(releaseUnitBlock, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  return (
    <form action={action} className="inline-action-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <input name="block_id" type="hidden" value={block.id} />
      <input name="version" type="hidden" value={block.version} />
      <SubmitButton>Lever l’indisponibilité</SubmitButton>
      <ActionFeedback state={state} />
    </form>
  );
}

export function AddOccupantForm({
  reservationId,
  hasPrimary,
}: {
  reservationId: string;
  hasPrimary: boolean;
}) {
  const [state, action] = useActionState(addOccupant, idleActionState);
  const { prepareRequestId, requestIdRef } = useMutationRequestId(state);
  return (
    <form action={action} className="pms-form occupant-form" onSubmit={prepareRequestId}>
      <MutationRequestIdField requestIdRef={requestIdRef} />
      <ActionFeedback state={state} />
      <input name="reservation_id" type="hidden" value={reservationId} />
      <div className="form-grid two-columns">
        <div className="form-field">
          <label htmlFor={`given-${reservationId}`}>Prénoms</label>
          <input
            autoComplete="off"
            dir="auto"
            id={`given-${reservationId}`}
            maxLength={120}
            name="given_names"
            required
          />
        </div>
        <div className="form-field">
          <label htmlFor={`family-${reservationId}`}>Nom</label>
          <input
            autoComplete="off"
            dir="auto"
            id={`family-${reservationId}`}
            maxLength={120}
            name="family_name"
            required
          />
        </div>
      </div>
      <label className="checkbox-field">
        <input defaultChecked={!hasPrimary} name="is_primary" type="checkbox" value="true" />
        Occupant principal
      </label>
      <SubmitButton>Ajouter l’occupant</SubmitButton>
    </form>
  );
}

export function OccupantEditForm({ occupant }: { occupant: PmsOccupant }) {
  const [updateState, updateAction] = useActionState(updateOccupant, idleActionState);
  const [removeState, removeAction] = useActionState(removeOccupant, idleActionState);
  const { prepareRequestId: prepareUpdateRequestId, requestIdRef: updateRequestIdRef } =
    useMutationRequestId(updateState);
  const { prepareRequestId: prepareRemoveRequestId, requestIdRef: removeRequestIdRef } =
    useMutationRequestId(removeState);
  return (
    <div className="occupant-editor">
      <form
        action={updateAction}
        className="pms-form compact-pms-form"
        onSubmit={prepareUpdateRequestId}
      >
        <MutationRequestIdField requestIdRef={updateRequestIdRef} />
        <ActionFeedback state={updateState} />
        <input name="occupant_id" type="hidden" value={occupant.id} />
        <input name="version" type="hidden" value={occupant.version} />
        <div className="form-grid two-columns">
          <div className="form-field compact-field">
            <label htmlFor={`given-${occupant.id}`}>Prénoms</label>
            <input
              defaultValue={occupant.givenNames}
              dir="auto"
              autoComplete="off"
              id={`given-${occupant.id}`}
              name="given_names"
            />
          </div>
          <div className="form-field compact-field">
            <label htmlFor={`family-${occupant.id}`}>Nom</label>
            <input
              defaultValue={occupant.familyName}
              dir="auto"
              autoComplete="off"
              id={`family-${occupant.id}`}
              name="family_name"
            />
          </div>
        </div>
        <label className="checkbox-field">
          <input
            defaultChecked={occupant.isPrimary}
            name="is_primary"
            type="checkbox"
            value="true"
          />
          Occupant principal
        </label>
        <SubmitButton>Mettre à jour</SubmitButton>
      </form>
      <details className="confirm-action occupant-remove">
        <summary>Retirer du séjour</summary>
        <div>
          <p>
            Cette action retire uniquement cet occupant de la réservation. Elle ne supprime pas le
            séjour.
          </p>
          <form action={removeAction} onSubmit={prepareRemoveRequestId}>
            <MutationRequestIdField requestIdRef={removeRequestIdRef} />
            <input name="occupant_id" type="hidden" value={occupant.id} />
            <input name="version" type="hidden" value={occupant.version} />
            <SubmitButton danger>Confirmer le retrait</SubmitButton>
          </form>
          <ActionFeedback state={removeState} />
        </div>
      </details>
    </div>
  );
}
