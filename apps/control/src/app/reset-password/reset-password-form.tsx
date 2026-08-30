"use client";

import { Eye, EyeOff } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import { type ResetPasswordState, updateRecoveredPassword } from "@/app/reset-password/actions";

const initialState: ResetPasswordState = { status: "idle" };

export function ResetPasswordForm() {
  const [state, formAction, isPending] = useActionState(updateRecoveredPassword, initialState);
  const [showPassword, setShowPassword] = useState(false);
  const summary = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (state.status !== "idle") summary.current?.focus();
  }, [state]);

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending} noValidate>
      {state.status !== "idle" ? (
        <div
          className={state.status === "attention" ? "warning-summary" : "error-summary"}
          ref={summary}
          role="alert"
          tabIndex={-1}
        >
          <strong>
            {state.status === "attention" ? "Security follow-up required" : "Password not updated"}
          </strong>
          <p>{state.message}</p>
        </div>
      ) : null}
      <div className="field">
        <label htmlFor="new-password">New passphrase</label>
        <div className="password-field">
          <input
            autoComplete="new-password"
            disabled={isPending}
            id="new-password"
            maxLength={128}
            minLength={14}
            name="password"
            required
            type={showPassword ? "text" : "password"}
          />
          <button
            aria-label={showPassword ? "Hide passphrase" : "Show passphrase"}
            aria-pressed={showPassword}
            className="password-toggle"
            disabled={isPending}
            onClick={() => setShowPassword((current) => !current)}
            type="button"
          >
            {showPassword ? (
              <EyeOff aria-hidden="true" size={18} />
            ) : (
              <Eye aria-hidden="true" size={18} />
            )}
          </button>
        </div>
        <small>At least 14 characters. A long, unique passphrase is recommended.</small>
      </div>
      <div className="field">
        <label htmlFor="password-confirmation">Confirm passphrase</label>
        <input
          autoComplete="new-password"
          disabled={isPending}
          id="password-confirmation"
          maxLength={128}
          minLength={14}
          name="password_confirmation"
          required
          type={showPassword ? "text" : "password"}
        />
      </div>
      <button className="primary-button" disabled={isPending} type="submit">
        {isPending ? "Updating…" : "Set new password"}
      </button>
    </form>
  );
}
