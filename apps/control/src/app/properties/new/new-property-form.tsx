"use client";

import { Plus, Trash2 } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import { type CreatePropertyActionState, createProperty } from "@/app/properties/new/actions";

type CategoryInput = {
  count: string;
  id: number;
  name: string;
};

const initialState: CreatePropertyActionState = { status: "idle" };

function formatReceivedDate(value: string) {
  const [year = "", month = "", day = ""] = value.split("-");
  const date = new Date(Date.UTC(Number(year), Number(month) - 1, Number(day)));
  return new Intl.DateTimeFormat("en-GB", {
    day: "numeric",
    month: "short",
    timeZone: "UTC",
    year: "numeric",
  }).format(date);
}

export function NewPropertyForm({
  currentDate,
  requestId,
}: {
  currentDate: string;
  requestId: string;
}) {
  const [state, formAction, isPending] = useActionState(createProperty, initialState);
  const [reviewing, setReviewing] = useState(false);
  const [reviewIssue, setReviewIssue] = useState<string | null>(null);
  const [dirty, setDirty] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [organizationName, setOrganizationName] = useState("");
  const [propertyName, setPropertyName] = useState("");
  const city = "Ouarzazate";
  const [evidenceDate, setEvidenceDate] = useState(currentDate);
  const [editingEvidenceDate, setEditingEvidenceDate] = useState(false);
  const [sourceAcknowledged, setSourceAcknowledged] = useState(false);
  const [categories, setCategories] = useState<CategoryInput[]>([{ count: "", id: 1, name: "" }]);
  const nextCategoryId = useRef(2);
  const form = useRef<HTMLFormElement>(null);
  const statusSummary = useRef<HTMLDivElement>(null);
  const reviewSummary = useRef<HTMLDivElement>(null);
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
    if (reviewIssue) reviewSummary.current?.focus();
  }, [reviewIssue]);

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

  function updateCategory(id: number, field: "name" | "count", value: string) {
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

      {state.status !== "idle" ? (
        <div className="error-summary" ref={statusSummary} role="alert" tabIndex={-1}>
          <strong>{state.status === "invalid" ? "Review required" : "Command unavailable"}</strong>
          <p>{state.message}</p>
        </div>
      ) : null}

      {reviewIssue ? (
        <div className="error-summary" ref={reviewSummary} role="alert" tabIndex={-1}>
          <strong>Review required</strong>
          <p>{reviewIssue}</p>
        </div>
      ) : null}

      <div hidden={reviewing}>
        <section className="form-section" aria-labelledby="identity-heading">
          <header>
            <h2 id="identity-heading">Property identity</h2>
            <p>
              Use the customer’s legal operating name and the public property name they confirmed.
            </p>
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
              <small>The business that owns or operates this property.</small>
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
              <small>The name staff and guests use for the hotel or riad.</small>
            </div>
            <div className="field">
              <label htmlFor="city">City</label>
              <input
                autoComplete="address-level2"
                id="city"
                maxLength={120}
                name="city"
                readOnly
                value={city}
              />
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

        <section className="form-section" aria-labelledby="capacity-heading">
          <header>
            <h2 id="capacity-heading">Declared capacity</h2>
            <p>Group the sellable rooms or suites exactly as the customer described them.</p>
          </header>
          <div className="category-list">
            {categories.map((category, index) => (
              <fieldset className="category-row" key={category.id}>
                <legend>Category {index + 1}</legend>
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
              setDirty(true);
              setCategories((current) => [
                ...current,
                { count: "", id: nextCategoryId.current++, name: "" },
              ]);
            }}
            type="button"
          >
            <Plus aria-hidden="true" size={17} />
            Add category
          </button>
        </section>

        <section className="form-section" aria-labelledby="confirmation-heading">
          <header>
            <h2 id="confirmation-heading">Customer confirmation</h2>
            <p>
              Confirm that the property supplied these onboarding facts. Avenix records the internal
              command reference automatically.
            </p>
          </header>
          <div className="confirmation-record">
            <label className="attestation">
              <input
                checked={sourceAcknowledged}
                name="source_acknowledged"
                onChange={(event) => {
                  setDirty(true);
                  setSourceAcknowledged(event.target.checked);
                }}
                required
                type="checkbox"
                value="yes"
              />
              <span>
                I confirm these property details were provided by the property owner or an
                authorized representative.
              </span>
            </label>
            <div className="confirmation-date" id="received-date-control">
              {editingEvidenceDate ? (
                <>
                  <div className="field">
                    <label htmlFor="evidence-date">Facts received on</label>
                    <input
                      id="evidence-date"
                      max={currentDate}
                      min="2000-01-01"
                      name="evidence_date"
                      onChange={(event) => setEvidenceDate(event.target.value)}
                      required
                      type="date"
                      value={evidenceDate}
                    />
                  </div>
                  <button
                    className="secondary-button"
                    disabled={!evidenceDate}
                    onClick={() => setEditingEvidenceDate(false)}
                    type="button"
                  >
                    Done
                  </button>
                </>
              ) : (
                <>
                  <input name="evidence_date" type="hidden" value={evidenceDate} />
                  <p>
                    <span>Facts received</span>
                    <strong>
                      {evidenceDate === currentDate
                        ? `Today, ${formatReceivedDate(evidenceDate)}`
                        : formatReceivedDate(evidenceDate)}
                    </strong>
                  </p>
                  <button
                    aria-controls="received-date-control"
                    aria-expanded={false}
                    className="secondary-button"
                    onClick={() => setEditingEvidenceDate(true)}
                    type="button"
                  >
                    Change date
                  </button>
                </>
              )}
            </div>
            <p className="automatic-audit-note">
              Your operator account, confirmation time, and command reference are recorded
              automatically.
            </p>
          </div>
        </section>
      </div>

      {reviewing ? (
        <section className="review-panel" aria-labelledby="review-heading">
          <header>
            <p className="eyebrow">Final review</p>
            <h2 id="review-heading" ref={reviewHeading} tabIndex={-1}>
              Create this property record?
            </h2>
            <p>No owner account or invitation will be created in this step.</p>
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
              <dd>{city.trim()}, Morocco</dd>
            </div>
            <div>
              <dt>Declared capacity</dt>
              <dd>{declaredTotal} units</dd>
            </div>
            <div>
              <dt>Customer confirmation</dt>
              <dd>Confirmed · {formatReceivedDate(evidenceDate)}</dd>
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
          Property creation is atomic. If any security or data rule fails, no partial tenant record
          is kept.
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
                    const categoryNames = categories.map((category) =>
                      category.name.trim().replace(/\s+/g, " ").toLocaleLowerCase(),
                    );
                    if (new Set(categoryNames).size !== categoryNames.length) {
                      setReviewIssue("Each category needs a distinct name.");
                      return;
                    }
                    if (declaredTotal > 10_000) {
                      setReviewIssue("Declared capacity cannot exceed 10,000 units.");
                      return;
                    }
                    setReviewIssue(null);
                    setReviewing(true);
                  }
            }
            type={reviewing ? "submit" : "button"}
          >
            {isPending ? "Creating…" : reviewing ? "Create property" : "Review property"}
          </button>
        </div>
      </div>
    </form>
  );
}
