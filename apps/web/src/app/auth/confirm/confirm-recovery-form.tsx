"use client";

import { useActionState, useEffect, useRef, useState } from "react";
import { type ConfirmRecoveryState, confirmRecovery } from "@/app/auth/confirm/actions";

const initialState: ConfirmRecoveryState = { status: "idle" };

type LinkState =
  | { status: "checking" }
  | { status: "invalid" }
  | { status: "ready"; tokenHash: string };

function readAndClearRecoveryFragment(): LinkState {
  const fragment = window.location.hash.startsWith("#") ? window.location.hash.slice(1) : "";
  window.history.replaceState(null, "", `${window.location.pathname}${window.location.search}`);

  const parameters = new URLSearchParams(fragment);
  const tokenHash = parameters.get("token_hash") ?? "";

  if (
    parameters.get("type") !== "recovery" ||
    tokenHash.length < 32 ||
    tokenHash.length > 512 ||
    !/^[A-Za-z0-9_-]+$/.test(tokenHash)
  ) {
    return { status: "invalid" };
  }

  return { status: "ready", tokenHash };
}

export function ConfirmRecoveryForm() {
  const [state, formAction, isPending] = useActionState(confirmRecovery, initialState);
  const [link, setLink] = useState<LinkState>({ status: "checking" });
  const fragmentRead = useRef(false);
  const errorSummary = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (fragmentRead.current) {
      return;
    }

    fragmentRead.current = true;
    setLink(readAndClearRecoveryFragment());
  }, []);

  useEffect(() => {
    if (state.status !== "idle") {
      errorSummary.current?.focus();
    }
  }, [state]);

  if (link.status === "checking") {
    return (
      <div className="auth-service-notice" role="status">
        <strong>Vérification du lien</strong>
        <p>Patientez quelques instants.</p>
      </div>
    );
  }

  if (link.status === "invalid") {
    return (
      <div className="auth-error-summary" role="alert">
        <strong>Lien non valide</strong>
        <p>Demandez un nouveau lien de réinitialisation.</p>
      </div>
    );
  }

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending}>
      {state.status !== "idle" ? (
        <div className="auth-error-summary" ref={errorSummary} role="alert" tabIndex={-1}>
          <strong>Vérification impossible</strong>
          <p>{state.message}</p>
        </div>
      ) : null}
      <input name="token_hash" type="hidden" value={link.tokenHash} />
      <button className="auth-submit" disabled={isPending} type="submit">
        {isPending ? "Vérification en cours…" : "Continuer"}
      </button>
    </form>
  );
}
