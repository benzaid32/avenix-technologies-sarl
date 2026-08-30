"use client";

import { useActionState, useEffect, useRef } from "react";
import { type RecoveryActionState, requestPasswordRecovery } from "@/app/forgot-password/actions";

const initialState: RecoveryActionState = { status: "idle" };

export function RecoveryForm() {
  const [state, formAction, isPending] = useActionState(requestPasswordRecovery, initialState);
  const statusMessage = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (state.status !== "idle") {
      statusMessage.current?.focus();
    }
  }, [state]);

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending} noValidate>
      {state.status !== "idle" ? (
        <div
          className="auth-service-notice"
          ref={statusMessage}
          role={state.status === "unavailable" ? "alert" : "status"}
          tabIndex={-1}
        >
          <p>{state.message}</p>
        </div>
      ) : null}

      <div className="form-field">
        <label htmlFor="recovery-email">Adresse e-mail professionnelle</label>
        <input
          autoComplete="email"
          autoCapitalize="none"
          id="recovery-email"
          inputMode="email"
          maxLength={254}
          name="email"
          required
          spellCheck={false}
          type="email"
          dir="ltr"
          disabled={isPending}
        />
      </div>

      <button className="auth-submit" disabled={isPending} type="submit">
        {isPending ? "Envoi en cours…" : "Envoyer le lien"}
      </button>

      <a className="auth-text-link" href="/login">
        Retour à la connexion
      </a>
    </form>
  );
}
