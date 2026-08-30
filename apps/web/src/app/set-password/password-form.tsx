"use client";

import { Eye, EyeOff } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import { type PasswordActionState, setPasswordAction } from "@/app/set-password/actions";

const initialState: PasswordActionState = { status: "idle" };

type PasswordFormProps = {
  mode: "invite" | "recovery";
};

export function PasswordForm({ mode }: PasswordFormProps) {
  const [state, formAction, isPending] = useActionState(setPasswordAction, initialState);
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirmation, setShowConfirmation] = useState(false);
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
          <strong>Mot de passe non enregistré</strong>
          <p id="password-error-message">{state.message}</p>
        </div>
      ) : null}

      <div className="form-field">
        <label htmlFor="new-password">Nouveau mot de passe</label>
        <p className="field-hint" id="password-hint">
          12 caractères minimum. Utilisez un mot de passe unique; un gestionnaire de mots de passe
          est recommandé.
        </p>
        <div className="password-field">
          <input
            aria-describedby={
              state.status === "idle" ? "password-hint" : "password-hint password-error-message"
            }
            autoComplete="new-password"
            id="new-password"
            maxLength={128}
            minLength={12}
            name="password"
            required
            type={showPassword ? "text" : "password"}
            dir="ltr"
            disabled={isPending}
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

      <div className="form-field">
        <label htmlFor="password-confirmation">Confirmer le mot de passe</label>
        <div className="password-field">
          <input
            autoComplete="new-password"
            aria-describedby={state.status === "idle" ? undefined : "password-error-message"}
            id="password-confirmation"
            maxLength={128}
            minLength={12}
            name="password_confirmation"
            required
            type={showConfirmation ? "text" : "password"}
            dir="ltr"
            disabled={isPending}
          />
          <button
            aria-label={showConfirmation ? "Masquer la confirmation" : "Afficher la confirmation"}
            aria-pressed={showConfirmation}
            className="password-visibility"
            disabled={isPending}
            onClick={() => setShowConfirmation((current) => !current)}
            type="button"
          >
            {showConfirmation ? (
              <EyeOff aria-hidden="true" size={19} />
            ) : (
              <Eye aria-hidden="true" size={19} />
            )}
          </button>
        </div>
      </div>

      <button className="auth-submit" disabled={isPending} type="submit">
        {isPending
          ? "Enregistrement en cours…"
          : mode === "invite"
            ? "Activer mon compte"
            : "Enregistrer le nouveau mot de passe"}
      </button>
    </form>
  );
}
