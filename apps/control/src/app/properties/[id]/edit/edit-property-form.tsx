"use client";

import { Plus, Trash2 } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import { type UpdatePropertyActionState, updateProperty } from "@/app/properties/[id]/edit/actions";
import type { ControlPropertyDetail } from "@/lib/control-plane";

type CategoryInput = {
  count: string;
  externalKey: string;
  id: string;
  name: string;
};

const initialState: UpdatePropertyActionState = { status: "idle" };

export function EditPropertyForm({
  property,
  requestId,
}: {
  property: ControlPropertyDetail;
  requestId: string;
}) {
  const [state, formAction, isPending] = useActionState(updateProperty, initialState);
  const [reviewing, setReviewing] = useState(false);
  const [reviewIssue, setReviewIssue] = useState<string | null>(null);
  const [dirty, setDirty] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [organizationName, setOrganizationName] = useState(property.organizationName);
  const [propertyName, setPropertyName] = useState(property.propertyName);
  const [factsConfirmed, setFactsConfirmed] = useState(false);
  const [categories, setCategories] = useState<CategoryInput[]>(
    property.categoryDeclarations.map((category) => ({
      count: String(category.declaredUnitCount),
      externalKey: category.externalKey,
      id: category.externalKey,
      name: category.displayName,
    })),
  );
  const form = useRef<HTMLFormElement>(null);
  const statusSummary = useRef<HTMLDivElement>(null);
  const reviewHeading = useRef<HTMLHeadingElement>(null);

  useEffect(() => {
    if (state.status !== "idle") {
      setSubmitting(false);
      statusSummary.current?.focus();
    }
  }, [state]);

  useEffect(() => {
    if (reviewing) reviewHeading.current?.focus();
  }, [reviewing]);

  useEffect(() => {
    const warnBeforeLeaving = (event: BeforeUnloadEvent) => {
      if (!dirty || submitting) return;
      event.preventDefault();
    };
    window.addEventListener("beforeunload", warnBeforeLeaving);
    return () => window.removeEventListener("beforeunload", warnBeforeLeaving);
  }, [dirty, submitting]);

  const declaredTotal = categories.reduce((sum, category) => {
    const count = Number(category.count);
    return sum + (Number.isSafeInteger(count) && count > 0 ? count : 0);
  }, 0);

  function updateCategory(id: string, field: "name" | "count", value: string) {
    setDirty(true);
    setCategories((current) =>
      current.map((category) => (category.id === id ? { ...category, [field]: value } : category)),
    );
  }

  return (
    <form
      action={formAction}
      aria-busy={isPending}
      className="onboarding-form"
      onInput={() => {
        setDirty(true);
        setReviewIssue(null);
      }}
      onSubmit={() => setSubmitting(true)}
      ref={form}
    >
      <input name="request_id" type="hidden" value={requestId} />
      <input name="property_id" type="hidden" value={property.propertyId} />
      <input name="expected_updated_at" type="hidden" value={property.updatedAt} />

      {state.status !== "idle" ? (
        <div className="error-summary" ref={statusSummary} role="alert" tabIndex={-1}>
          <strong>
            {state.status === "conflict"
              ? "Reload required"
              : state.status === "verification_required"
                ? "Verification required"
                : "Change not saved"}
          </strong>
          <p>{state.message}</p>
          {state.status === "verification_required" ? (
            <a
              className="text-link"
              href={`/mfa?returnTo=${encodeURIComponent(`/properties/${property.propertyId}/edit`)}`}
              rel="noreferrer"
              target="_blank"
            >
              Verify in a new tab
            </a>
          ) : null}
        </div>
      ) : null}

      {reviewIssue ? (
        <div className="error-summary" role="alert">
          <strong>Review required</strong>
          <p>{reviewIssue}</p>
        </div>
      ) : null}

      <div hidden={reviewing}>
        <section className="form-section" aria-labelledby="edit-identity-heading">
          <header>
            <h2 id="edit-identity-heading">Property identity</h2>
            <p>Use the operating and property names confirmed by the customer.</p>
          </header>
          <div className="form-grid">
            <div className="field">
              <label htmlFor="organization-name">Company or operator</label>
              <input
                autoComplete="organization"
                id="organization-name"
                maxLength={160}
                name="organization_name"
                onChange={(event) => setOrganizationName(event.target.value)}
                required
                value={organizationName}
              />
            </div>
            <div className="field">
              <label htmlFor="property-name">Property name</label>
              <input
                id="property-name"
                maxLength={160}
                name="property_name"
                onChange={(event) => setPropertyName(event.target.value)}
                required
                value={propertyName}
              />
            </div>
            <div className="field">
              <label htmlFor="city">City</label>
              <input id="city" name="city" readOnly value="Ouarzazate" />
            </div>
            <div className="field">
              <label htmlFor="country">Country</label>
              <input id="country" readOnly value="Morocco (MA)" />
            </div>
            <div className="field full-width">
              <label htmlFor="timezone">Time zone</label>
              <input id="timezone" readOnly value="Africa/Casablanca" />
            </div>
          </div>
        </section>

        <section className="form-section" aria-labelledby="edit-capacity-heading">
          <header>
            <h2 id="edit-capacity-heading">Declared capacity</h2>
            <p>Count every sellable room or suite once.</p>
          </header>
          <div className="category-list">
            {categories.map((category, index) => (
              <fieldset className="category-row" key={category.id}>
                <legend>Category {index + 1}</legend>
                <input name="category_external_key" type="hidden" value={category.externalKey} />
                <div className="field">
                  <label htmlFor={`category-name-${category.id}`}>Category name</label>
                  <input
                    id={`category-name-${category.id}`}
                    maxLength={120}
                    name="category_name"
                    onChange={(event) => updateCategory(category.id, "name", event.target.value)}
                    required
                    value={category.name}
                  />
                </div>
                <div className="field category-count">
                  <label htmlFor={`category-count-${category.id}`}>Units</label>
                  <input
                    id={`category-count-${category.id}`}
                    inputMode="numeric"
                    max={10000}
                    min={1}
                    name="category_count"
                    onChange={(event) => updateCategory(category.id, "count", event.target.value)}
                    required
                    type="number"
                    value={category.count}
                  />
                </div>
                <button
                  aria-label={`Remove category ${index + 1}`}
                  className="icon-button"
                  disabled={categories.length === 1}
                  onClick={() => {
                    setDirty(true);
                    setCategories((current) =>
                      current.filter((candidate) => candidate.id !== category.id),
                    );
                  }}
                  type="button"
                >
                  <Trash2 aria-hidden="true" size={18} />
                </button>
              </fieldset>
            ))}
          </div>
          <button
            className="secondary-button add-category"
            disabled={categories.length >= 20}
            onClick={() => {
              const id = crypto.randomUUID();
              setDirty(true);
              setCategories((current) => [
                ...current,
                { count: "", externalKey: `category-${id}`, id, name: "" },
              ]);
            }}
            type="button"
          >
            <Plus aria-hidden="true" size={17} />
            Add category
          </button>
        </section>

        <section className="form-section" aria-labelledby="subscription-basis-heading">
          <header>
            <h2 id="subscription-basis-heading">Subscription basis</h2>
            <p>
              The current commercial basis is the total number of sellable accommodation units.
              Pricing and charging are not enabled by this change.
            </p>
          </header>
          <dl className="review-facts subscription-basis-facts">
            <div>
              <dt>Recorded</dt>
              <dd>{property.declaredUnitCount} units</dd>
            </div>
            <div>
              <dt>After correction</dt>
              <dd>{declaredTotal} units</dd>
            </div>
          </dl>
          <label className="attestation">
            <input
              checked={factsConfirmed}
              name="facts_confirmed"
              onChange={(event) => setFactsConfirmed(event.target.checked)}
              required
              type="checkbox"
              value="yes"
            />
            <span>
              I confirm these corrections reflect facts supplied by the property owner or an
              authorized representative.
            </span>
          </label>
        </section>
      </div>

      {reviewing ? (
        <section className="review-panel" aria-labelledby="edit-review-heading">
          <header>
            <p className="eyebrow">Final review</p>
            <h2 id="edit-review-heading" ref={reviewHeading} tabIndex={-1}>
              Save these property facts?
            </h2>
            <p>
              This correction changes no owner account, subscription price, invoice, or payment.
            </p>
          </header>
          <dl className="review-facts">
            <div>
              <dt>Company or operator</dt>
              <dd>{organizationName.trim()}</dd>
            </div>
            <div>
              <dt>Property</dt>
              <dd>{propertyName.trim()}</dd>
            </div>
            <div>
              <dt>Location</dt>
              <dd>Ouarzazate, Morocco</dd>
            </div>
            <div>
              <dt>Subscription basis</dt>
              <dd>{declaredTotal} units</dd>
            </div>
          </dl>
          <div className="table-scroll">
            <table className="category-table">
              <thead>
                <tr>
                  <th>Category</th>
                  <th>Units</th>
                </tr>
              </thead>
              <tbody>
                {categories.map((category) => (
                  <tr key={category.id}>
                    <th scope="row">{category.name.trim()}</th>
                    <td>{category.count}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      ) : null}

      <div className="form-actions">
        <p>
          Corrections are allowed only before hotel operations begin. Every accepted command is
          immutable in the audit ledger.
        </p>
        <div className="confirmation-actions">
          {reviewing ? (
            <button
              className="secondary-button"
              disabled={isPending}
              onClick={() => setReviewing(false)}
              type="button"
            >
              Edit facts
            </button>
          ) : null}
          <button
            className="primary-button"
            disabled={isPending}
            onClick={
              reviewing
                ? undefined
                : () => {
                    if (!form.current?.reportValidity()) return;
                    const names = categories.map((category) =>
                      category.name.trim().replace(/\s+/g, " ").toLocaleLowerCase(),
                    );
                    if (new Set(names).size !== names.length) {
                      setReviewIssue("Each category needs a distinct name.");
                      return;
                    }
                    if (declaredTotal < 1 || declaredTotal > 10_000) {
                      setReviewIssue("Declared capacity must be between 1 and 10,000 units.");
                      return;
                    }
                    setReviewIssue(null);
                    setReviewing(true);
                  }
            }
            type={reviewing ? "submit" : "button"}
          >
            {isPending ? "Saving…" : reviewing ? "Save property" : "Review changes"}
          </button>
        </div>
      </div>
    </form>
  );
}
