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

function ChallengeForm({ factorId, returnTo = "/" }: { factorId: string; returnTo?: string }) {
  const [state, formAction, isPending] = useActionState(verifyMfaChallenge, initialChallengeState);
  const summary = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (state.status !== "idle") summary.current?.focus();
  }, [state]);

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending} noValidate>
      {state.status !== "idle" ? (
        <div className="error-summary" ref={summary} role="alert" tabIndex={-1}>
          <strong>Verification failed</strong>
          <p id="mfa-error">{state.message}</p>
        </div>
      ) : null}
      <input name="factor_id" type="hidden" value={factorId} />
      <input name="return_to" type="hidden" value={returnTo} />
      <div className="field">
        <label htmlFor="mfa-code">6-digit code</label>
        <input
          aria-describedby={state.status === "idle" ? undefined : "mfa-error"}
          autoComplete="one-time-code"
          className="verification-code"
          disabled={isPending}
          dir="ltr"
          id="mfa-code"
          inputMode="numeric"
          maxLength={6}
          minLength={6}
          name="code"
          pattern="[0-9]{6}"
          required
          type="text"
        />
      </div>
      <button className="primary-button" disabled={isPending} type="submit">
        {isPending ? "Verifying…" : "Verify and continue"}
      </button>
    </form>
  );
}

export function ExistingMfaChallenge({
  factorId,
  returnTo,
}: {
  factorId: string;
  returnTo?: string;
}) {
  return returnTo ? (
    <ChallengeForm factorId={factorId} returnTo={returnTo} />
  ) : (
    <ChallengeForm factorId={factorId} />
  );
}

export function MfaEnrollment({ returnTo = "/" }: { returnTo?: string }) {
  const [state, formAction, isPending] = useActionState(startMfaEnrollment, initialEnrollmentState);
  if (state.status === "ready") {
    return (
      <div className="mfa-enrollment">
        <ol>
          <li>Open your authenticator app.</li>
          <li>Scan the QR code.</li>
          <li>Enter the generated code.</li>
        </ol>
        <div className="qr-frame">
          <Image alt="Code QR TOTP" height={184} src={state.qrCode} unoptimized width={184} />
        </div>
        <details>
          <summary>Enter the key manually</summary>
          <code dir="ltr">{state.secret}</code>
        </details>
        <ChallengeForm factorId={state.factorId} returnTo={returnTo} />
      </div>
    );
  }
  return (
    <form className="auth-form" action={formAction} aria-busy={isPending}>
      {state.status !== "idle" ? (
        <div className="error-summary" role="alert">
          <strong>Setup failed</strong>
          <p>{state.message}</p>
        </div>
      ) : null}
      <p className="form-explanation">Client control requires a TOTP second factor.</p>
      <button className="primary-button" disabled={isPending} type="submit">
        {isPending ? "Preparing…" : "Set up TOTP"}
      </button>
    </form>
  );
}
