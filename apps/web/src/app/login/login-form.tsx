"use client";

import { Eye, EyeOff } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import { type LoginActionState, loginAction } from "@/app/login/actions";

const initialState: LoginActionState = { status: "idle" };

export function LoginForm() {
  const [state, formAction, isPending] = useActionState(loginAction, initialState);
  const [showPassword, setShowPassword] = useState(false);
  const errorSummary = useRef<HTMLDivElement>(null);
  const hasError = state.status === "invalid" || state.status === "unavailable";

  useEffect(() => {
    if (state.status === "invalid" || state.status === "unavailable") {
      errorSummary.current?.focus();
    }
  }, [state]);

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending} noValidate>
      {hasError ? (
        <div className="auth-error-summary" ref={errorSummary} role="alert" tabIndex={-1}>
          <strong>Connexion impossible</strong>
          <p id="login-error-message">{state.message}</p>
        </div>
      ) : null}

      <div className="form-field">
        <label htmlFor="email">Adresse e-mail professionnelle</label>
        <input
          autoComplete="email"
          autoCapitalize="none"
          aria-describedby={hasError ? "login-error-message" : undefined}
          id="email"
          inputMode="email"
          maxLength={254}
          name="email"
          required
          spellCheck={false}
          type="email"
          dir="ltr"
          disabled={isPending}
          aria-invalid={state.status === "invalid" ? "true" : undefined}
        />
      </div>

      <div className="form-field">
        <div className="form-label-row">
          <label htmlFor="password">Mot de passe</label>
          <a className="field-link" href="/forgot-password">
            Mot de passe oublié&nbsp;?
          </a>
        </div>
        <div className="password-field">
          <input
            aria-describedby={hasError ? "login-error-message" : undefined}
            autoComplete="current-password"
            id="password"
            maxLength={256}
            name="password"
            required
            type={showPassword ? "text" : "password"}
            dir="ltr"
            disabled={isPending}
            aria-invalid={state.status === "invalid" ? "true" : undefined}
          />
          <button
            aria-label={showPassword ? "Masquer le mot de passe" : "Afficher le mot de passe"}
            aria-pressed={showPassword}
            className="password-visibility"
            disabled={isPending}
            onClick={() => setShowPassword((current) => !current)}
            type="button"
          >
            {showPassword ? (
              <EyeOff aria-hidden="true" size={19} />
            ) : (
              <Eye aria-hidden="true" size={19} />
            )}
          </button>
        </div>
      </div>

      <button className="auth-submit" disabled={isPending} type="submit">
        {isPending ? "Connexion en cours…" : "Se connecter"}
      </button>
    </form>
  );
}
