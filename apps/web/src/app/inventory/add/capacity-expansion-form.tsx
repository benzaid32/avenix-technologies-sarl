"use client";

import { Plus, Trash2 } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import {
  type CapacityExpansionActionState,
  expandPropertyCapacity,
} from "@/app/inventory/add/actions";
import type { InventoryCategory } from "@/lib/property-workspace";

type UnitInput = { categoryKey: string; id: string; label: string };

const initialState: CapacityExpansionActionState = { status: "idle" };

export function CapacityExpansionForm({
  categories,
  currentTotal,
  requestId,
}: {
  categories: readonly InventoryCategory[];
  currentTotal: number;
  requestId: string;
}) {
  const firstCategory = categories[0]?.key ?? "";
  const [state, formAction, isPending] = useActionState(expandPropertyCapacity, initialState);
  const [units, setUnits] = useState<UnitInput[]>([
    { categoryKey: firstCategory, id: "unit-1", label: "" },
  ]);
  const [confirmed, setConfirmed] = useState(false);
  const status = useRef<HTMLDivElement>(null);
  const nextUnitId = useRef(2);

  useEffect(() => {
    if (state.status !== "idle") status.current?.focus();
  }, [state]);

  const nextTotal = currentTotal + units.length;

  return (
    <form action={formAction} aria-busy={isPending} className="capacity-change-form">
      <input name="request_id" type="hidden" value={requestId} />

      {state.status !== "idle" ? (
        <div className="auth-error-summary" ref={status} role="alert" tabIndex={-1}>
          <strong>{state.status === "conflict" ? "Nom déjà utilisé" : "Ajout impossible"}</strong>
          <p>{state.message}</p>
        </div>
      ) : null}

      <section className="workspace-section" aria-labelledby="new-units-title">
        <header className="section-heading">
          <div>
            <p className="eyebrow">Nouvelles unités</p>
            <h2 id="new-units-title">Noms et catégories</h2>
          </div>
        </header>
        <p className="section-note">
          Cette commande ajoute des unités. Elle ne renomme, ne retire et ne remplace aucune chambre
          existante.
        </p>

        <div className="capacity-unit-list">
          {units.map((unit, index) => (
            <fieldset className="capacity-unit-row" key={unit.id}>
              <legend>Unité {index + 1}</legend>
              <div className="form-field compact-field">
                <label htmlFor={`unit-label-${unit.id}`}>Nom exact</label>
                <input
                  id={`unit-label-${unit.id}`}
                  maxLength={120}
                  name="display_label"
                  onChange={(event) =>
                    setUnits((current) =>
                      current.map((candidate) =>
                        candidate.id === unit.id
                          ? { ...candidate, label: event.target.value }
                          : candidate,
                      ),
                    )
                  }
                  placeholder="Ex. Suite Atlas"
                  required
                  value={unit.label}
                />
              </div>
              <div className="form-field compact-field">
                <label htmlFor={`unit-category-${unit.id}`}>Catégorie</label>
                <select
                  id={`unit-category-${unit.id}`}
                  name="category_external_key"
                  onChange={(event) =>
                    setUnits((current) =>
                      current.map((candidate) =>
                        candidate.id === unit.id
                          ? { ...candidate, categoryKey: event.target.value }
                          : candidate,
                      ),
                    )
                  }
                  required
                  value={unit.categoryKey}
                >
                  {categories.map((category) => (
                    <option key={category.key} value={category.key}>
                      {category.label}
                    </option>
                  ))}
                </select>
              </div>
              <button
                aria-label={`Retirer l’unité ${index + 1}`}
                className="capacity-remove-button"
                disabled={units.length === 1}
                onClick={() =>
                  setUnits((current) => current.filter((candidate) => candidate.id !== unit.id))
                }
                type="button"
              >
                <Trash2 aria-hidden="true" size={17} />
              </button>
            </fieldset>
          ))}
        </div>

        <button
          className="pms-secondary-button capacity-add-button"
          disabled={units.length >= 100}
          onClick={() =>
            setUnits((current) => [
              ...current,
              { categoryKey: firstCategory, id: `unit-${nextUnitId.current++}`, label: "" },
            ])
          }
          type="button"
        >
          <Plus aria-hidden="true" size={17} />
          Ajouter une autre unité
        </button>
      </section>

      <section className="workspace-section capacity-basis-section" aria-labelledby="basis-title">
        <header className="section-heading">
          <div className="capacity-basis-item">
            <p className="eyebrow">Base d’abonnement</p>
            <h2 id="basis-title">Capacité après ajout</h2>
          </div>
        </header>
        <dl className="capacity-basis-facts">
          <div className="capacity-basis-item">
            <dt>Actuelle</dt>
            <dd>{currentTotal} unités</dd>
          </div>
          <div className="capacity-basis-item">
            <dt>Ajout</dt>
            <dd>+{units.length}</dd>
          </div>
          <div className="capacity-basis-item">
            <dt>Nouvelle base</dt>
            <dd>{nextTotal} unités</dd>
          </div>
        </dl>
        <p className="scope-exclusion">
          Cette commande ne déclenche aucun paiement et ne modifie aucun prix ou document financier.
        </p>
        <label className="checkbox-field capacity-confirmation">
          <input
            checked={confirmed}
            name="capacity_confirmed"
            onChange={(event) => setConfirmed(event.target.checked)}
            required
            type="checkbox"
            value="yes"
          />
          <span>Je confirme les noms, les catégories et la nouvelle capacité totale.</span>
        </label>
      </section>

      <footer className="form-footer">
        <p>
          L’ajout est atomique et audité. En cas d’échec, aucune unité ni capacité partielle n’est
          enregistrée.
        </p>
        <button className="pms-button" disabled={isPending || !confirmed} type="submit">
          {isPending
            ? "Ajout en cours…"
            : `Ajouter ${units.length} ${units.length === 1 ? "unité" : "unités"}`}
        </button>
      </footer>
    </form>
  );
}
