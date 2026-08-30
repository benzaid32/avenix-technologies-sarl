"use client";

import { useActionState, useEffect, useRef, useState } from "react";
import {
  type OwnerAccessActionState,
  prepareOwnerAccess,
  retryOwnerDelivery,
} from "@/app/properties/[id]/actions";
import type { ControlPropertyDetail } from "@/lib/control-plane";

const initialState: OwnerAccessActionState = { status: "idle" };

const statusCopy = {
  awaiting_owner: {
    title: "Owner acceptance pending",
    body: "The account is linked. The hotel owner must finish password and TOTP setup in the PMS.",
  },
  active: {
    title: "Hotel owner active",
    body: "The property has an active owner account. Reception team access is managed inside the PMS.",
  },
  needs_attention: {
    title: "Owner access needs review",
    body: "The authorization is not in a safe retryable state. Review the audit evidence before changing it.",
  },
} as const;

export function CaseActionPanel({
  ownerDeliveryConfigured,
  property,
  requestId,
}: {
  ownerDeliveryConfigured: boolean;
  property: ControlPropertyDetail;
  requestId: string;
}) {
  const action =
    property.ownerAccessStatus === "delivery_pending" ? retryOwnerDelivery : prepareOwnerAccess;
  const [state, formAction, isPending] = useActionState(action, initialState);
  const summary = useRef<HTMLDivElement>(null);
  const form = useRef<HTMLFormElement>(null);
  const reviewHeading = useRef<HTMLHeadingElement>(null);
  const [ownerEmail, setOwnerEmail] = useState("");
  const [reviewing, setReviewing] = useState(false);

  useEffect(() => {
    if (state.status !== "idle") summary.current?.focus();
  }, [state]);

  useEffect(() => {
    if (reviewing) reviewHeading.current?.focus();
  }, [reviewing]);

  if (
    property.ownerAccessStatus === "awaiting_owner" ||
    property.ownerAccessStatus === "active" ||
    property.ownerAccessStatus === "needs_attention"
  ) {
    const copy = statusCopy[property.ownerAccessStatus];
    return (
      <section className="case-action" aria-labelledby="case-action-heading">
        <header>
          <p className="eyebrow">Owner access</p>
          <h2 id="case-action-heading">{copy.title}</h2>
          <p>{copy.body}</p>
        </header>
      </section>
    );
  }

  if (!ownerDeliveryConfigured) {
    return (
      <section className="case-action" aria-labelledby="case-action-heading">
        <header>
          <p className="eyebrow">Owner access</p>
          <h2 id="case-action-heading">
            {property.ownerAccessStatus === "delivery_pending"
              ? "Invitation delivery paused"
              : "Invitation delivery unavailable"}
          </h2>
          <p>
            A verified SMTP path and server configuration are required before Control can send a
            hotel-owner invitation. No new invitation was created.
          </p>
        </header>
      </section>
    );
  }

  const isRetry = property.ownerAccessStatus === "delivery_pending";
  return (
    <section className="case-action" aria-labelledby="case-action-heading">
      <header>
        <p className="eyebrow">Owner access</p>
        <h2 id="case-action-heading">
          {isRetry ? "Retry secure delivery" : "Invite the hotel owner"}
        </h2>
        <p>
          {isRetry
            ? "The authorization exists, but delivery has not completed. Retry without changing the recipient."
            : "Use the separate email address confirmed directly with the hotel owner. Avenix never creates or displays their password."}
        </p>
      </header>
      {state.status !== "idle" ? (
        <div
          className={state.status === "success" ? "success-summary" : "error-summary"}
          ref={summary}
          role="status"
          tabIndex={-1}
        >
          <strong>
            {state.status === "success" ? "Owner access updated" : "Command incomplete"}
          </strong>
          <p>{state.message}</p>
        </div>
      ) : null}
      <form action={formAction} aria-busy={isPending} ref={form}>
        <input name="property_id" type="hidden" value={property.propertyId} />
        <input name="request_id" type="hidden" value={requestId} />
        {!isRetry && !reviewing ? (
          <div className="field owner-email-field">
            <label htmlFor="owner-email">Hotel-owner email</label>
            <input
              autoCapitalize="none"
              autoComplete="off"
              disabled={isPending || state.status === "success"}
              dir="ltr"
              id="owner-email"
              inputMode="email"
              maxLength={254}
              name="owner_email"
              onChange={(event) => setOwnerEmail(event.target.value)}
              required
              spellCheck={false}
              type="email"
              value={ownerEmail}
            />
            <small>You will review this address before anything is sent.</small>
          </div>
        ) : null}
        {!isRetry && reviewing ? (
          <div className="invitation-confirmation">
            <h3 ref={reviewHeading} tabIndex={-1}>
              Confirm the recipient
            </h3>
            <p>
              The invitation will be sent to <strong dir="ltr">{ownerEmail.trim()}</strong>.
            </p>
            <input name="owner_email" type="hidden" value={ownerEmail} />
            <input name="owner_email_confirmation" type="hidden" value={ownerEmail} />
            <div className="confirmation-actions">
              <button
                className="secondary-button"
                disabled={isPending}
                onClick={() => setReviewing(false)}
                type="button"
              >
                Edit address
              </button>
              <button
                className="primary-button"
                disabled={isPending || state.status === "success"}
                type="submit"
              >
                {isPending ? "Sending…" : "Confirm and send"}
              </button>
            </div>
          </div>
        ) : isRetry ? (
          <button
            className="primary-button"
            disabled={isPending || state.status === "success"}
            type="submit"
          >
            {isPending ? "Working…" : "Retry delivery"}
          </button>
        ) : (
          <button
            className="primary-button"
            disabled={isPending || state.status === "success"}
            onClick={() => {
              if (form.current?.reportValidity()) setReviewing(true);
            }}
            type="button"
          >
            Review invitation
          </button>
        )}
      </form>
    </section>
  );
}
