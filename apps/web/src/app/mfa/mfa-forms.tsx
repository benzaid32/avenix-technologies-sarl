"use client";

import Image from "next/image";
import { useActionState, useEffect, useRef } from "react";
import {
  type ChallengeActionState,
  type EnrollmentActionState,
  startMfaEnrollment,
  verifyMfaChallenge,
} from "@/app/mfa/actions";

const initialEnrollmentState: EnrollmentActionState = { status: "idle" };
const initialChallengeState: ChallengeActionState = { status: "idle" };

function ChallengeForm({
  factorId,
  destination = "/",
}: {
  factorId: string;
  destination?: string;
}) {
  const [state, formAction, isPending] = useActionState(verifyMfaChallenge, initialChallengeState);
  const errorSummary = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (state.status !== "idle") {
      errorSummary.current?.focus();
    }
  }, [state]);

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending} noValidate>
      {state.status !== "idle" ? (
        <div className="auth-error-summary" ref={errorSummary} role="alert" tabIndex={-1}>
          <strong>Vérification impossible</strong>
          <p id="mfa-error-message">{state.message}</p>
        </div>
      ) : null}
      <input name="factor_id" type="hidden" value={factorId} />
      <input name="destination" type="hidden" value={destination === "/team" ? "/team" : "/"} />
      <div className="form-field">
        <label htmlFor="mfa-code">Code à 6 chiffres</label>
        <input
          aria-describedby={state.status === "idle" ? undefined : "mfa-error-message"}
          autoComplete="one-time-code"
          className="verification-code"
          disabled={isPending}
          id="mfa-code"
          inputMode="numeric"
          maxLength={6}
          minLength={6}
          name="code"
          pattern="[0-9]{6}"
          required
          type="text"
          dir="ltr"
        />
      </div>
      <button className="auth-submit" disabled={isPending} type="submit">
        {isPending ? "Vérification en cours…" : "Vérifier et continuer"}
      </button>
    </form>
  );
}

export function ExistingMfaChallenge({
  factorId,
  destination = "/",
}: {
  factorId: string;
  destination?: string;
}) {
  return <ChallengeForm destination={destination} factorId={factorId} />;
}

export function MfaEnrollment() {
  const [state, formAction, isPending] = useActionState(startMfaEnrollment, initialEnrollmentState);

  if (state.status === "ready") {
    return (
      <div className="mfa-enrollment">
        <ol className="mfa-steps">
          <li>Ouvrez votre application d’authentification.</li>
          <li>Scannez ce code QR ou saisissez la clé manuellement.</li>
          <li>Saisissez le code à 6 chiffres généré par l’application.</li>
        </ol>
        <div className="mfa-qr-frame">
          <Image
            alt="Code QR à scanner dans l’application d’authentification"
            height={184}
            src={state.qrCode}
            unoptimized
            width={184}
          />
        </div>
        <details className="mfa-manual-key">
          <summary>Saisir la clé manuellement</summary>
          <code dir="ltr">{state.secret}</code>
        </details>
        <ChallengeForm factorId={state.factorId} />
      </div>
    );
  }

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending}>
      {state.status !== "idle" ? (
        <div className="auth-error-summary" role="alert">
          <strong>Configuration impossible</strong>
          <p>{state.message}</p>
        </div>
      ) : null}
      <p className="auth-explanation">
        Une application d’authentification ajoute une vérification à votre mot de passe. Cette étape
        est requise avant l’accès aux données de l’établissement.
      </p>
      <button className="auth-submit" disabled={isPending} type="submit">
        {isPending ? "Préparation en cours…" : "Configurer l’application"}
      </button>
    </form>
  );
}
