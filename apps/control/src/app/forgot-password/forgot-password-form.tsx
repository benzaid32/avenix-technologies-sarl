"use client";

import { useActionState, useEffect, useRef } from "react";
import { type ForgotPasswordState, requestPasswordReset } from "@/app/forgot-password/actions";
import { ControlTurnstile } from "@/components/control-turnstile";

const initialState: ForgotPasswordState = { status: "idle" };

export function ForgotPasswordForm({
  recoveryAvailable,
  turnstileSiteKey,
}: {
  recoveryAvailable: boolean;
  turnstileSiteKey: string | null;
}) {
  const [state, formAction, isPending] = useActionState(requestPasswordReset, initialState);
  const message = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (state.status !== "idle") message.current?.focus();
  }, [state]);

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending} noValidate>
      {!recoveryAvailable ? (
        <div className="error-summary" role="status">
          <strong>Recovery unavailable</strong>
          <p>Account recovery is temporarily unavailable.</p>
        </div>
      ) : null}
      {state.status !== "idle" ? (
        <div
          className={state.status === "sent" ? "success-summary" : "error-summary"}
          ref={message}
          role="status"
          tabIndex={-1}
        >
          <strong>{state.status === "sent" ? "Request received" : "Recovery unavailable"}</strong>
          <p>{state.message}</p>
        </div>
      ) : null}
      <div className="field">
        <label htmlFor="recovery-email">Avenix email</label>
        <input
          autoCapitalize="none"
          autoComplete="email"
          disabled={isPending || state.status === "sent" || !recoveryAvailable}
          dir="ltr"
          id="recovery-email"
          inputMode="email"
          maxLength={254}
          name="email"
          required
          spellCheck={false}
          type="email"
        />
      </div>
      {turnstileSiteKey ? (
        <ControlTurnstile
          action="control-password-recovery"
          isPending={isPending}
          siteKey={turnstileSiteKey}
        />
      ) : null}
      <button
        className="primary-button"
        disabled={isPending || state.status === "sent" || !recoveryAvailable}
        type="submit"
      >
        {isPending ? "Sending…" : "Send recovery email"}
      </button>
    </form>
  );
}
