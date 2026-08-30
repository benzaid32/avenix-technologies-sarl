"use client";

import { Eye, EyeOff } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import { type LoginActionState, loginAction } from "@/app/login/actions";
import { ControlTurnstile } from "@/components/control-turnstile";

const initialState: LoginActionState = { status: "idle" };

export function LoginForm({
  loginAvailable,
  turnstileSiteKey,
}: {
  loginAvailable: boolean;
  turnstileSiteKey: string | null;
}) {
  const [state, formAction, isPending] = useActionState(loginAction, initialState);
  const [showPassword, setShowPassword] = useState(false);
  const errorSummary = useRef<HTMLDivElement>(null);
  const hasError = state.status !== "idle";

  useEffect(() => {
    if (hasError) errorSummary.current?.focus();
  }, [hasError]);

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending} noValidate>
      {!loginAvailable ? (
        <div className="error-summary" role="status">
          <strong>Sign in unavailable</strong>
          <p>The security check is not configured.</p>
        </div>
      ) : null}
      {hasError ? (
        <div className="error-summary" ref={errorSummary} role="alert" tabIndex={-1}>
          <strong>Unable to sign in</strong>
          <p id="login-error">{state.message}</p>
        </div>
      ) : null}
      <div className="field">
        <label htmlFor="email">Avenix email</label>
        <input
          aria-describedby={hasError ? "login-error" : undefined}
          aria-invalid={state.status === "invalid" ? "true" : undefined}
          autoCapitalize="none"
          autoComplete="email"
          disabled={isPending || !loginAvailable}
          dir="ltr"
          id="email"
          inputMode="email"
          maxLength={254}
          name="email"
          required
          spellCheck={false}
          type="email"
        />
      </div>
      <div className="field">
        <label htmlFor="password">Password</label>
        <div className="password-field">
          <input
            aria-describedby={hasError ? "login-error" : undefined}
            aria-invalid={state.status === "invalid" ? "true" : undefined}
            autoComplete="current-password"
            disabled={isPending || !loginAvailable}
            dir="ltr"
            id="password"
            maxLength={256}
            name="password"
            required
            type={showPassword ? "text" : "password"}
          />
          <button
            aria-label={showPassword ? "Hide password" : "Show password"}
            aria-pressed={showPassword}
            className="password-toggle"
            disabled={isPending || !loginAvailable}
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
      </div>
      {turnstileSiteKey ? (
        <ControlTurnstile
          action="control-sign-in"
          isPending={isPending}
          siteKey={turnstileSiteKey}
        />
      ) : null}
      <button className="primary-button" disabled={isPending || !loginAvailable} type="submit">
        {isPending ? "Signing in…" : "Sign in"}
      </button>
      <a className="auth-recovery-link" href="/forgot-password">
        Forgot your password?
      </a>
    </form>
  );
}
