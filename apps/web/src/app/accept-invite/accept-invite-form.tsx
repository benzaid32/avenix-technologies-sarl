"use client";

import { useActionState, useEffect, useRef, useState } from "react";
import { type AcceptLinkActionState, continueInvitation } from "@/app/accept-invite/actions";

const initialState: AcceptLinkActionState = { status: "idle" };

type LinkState =
  | { status: "checking" }
  | { status: "invalid" }
  | { status: "ready"; tokenHash: string };

function readAndClearInvitationFragment(): LinkState {
  const fragment = window.location.hash.startsWith("#") ? window.location.hash.slice(1) : "";
  window.history.replaceState(null, "", `${window.location.pathname}${window.location.search}`);

  const parameters = new URLSearchParams(fragment);
  const tokenHash = parameters.get("token_hash") ?? "";

  if (
    parameters.get("flow") !== "invite" ||
    parameters.get("type") !== "invite" ||
    tokenHash.length < 32 ||
    tokenHash.length > 512 ||
    !/^[A-Za-z0-9_-]+$/.test(tokenHash)
  ) {
    return { status: "invalid" };
  }

  return { status: "ready", tokenHash };
}

export function AcceptInviteForm() {
  const [state, formAction, isPending] = useActionState(continueInvitation, initialState);
  const [link, setLink] = useState<LinkState>({ status: "checking" });
  const fragmentRead = useRef(false);
  const errorSummary = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (fragmentRead.current) {
      return;
    }

    fragmentRead.current = true;
    setLink(readAndClearInvitationFragment());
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
        <strong>Invitation non valide</strong>
        <p>Demandez au propriétaire de renvoyer une invitation.</p>
      </div>
    );
  }

  return (
    <form className="auth-form" action={formAction} aria-busy={isPending}>
      {state.status !== "idle" ? (
        <div className="auth-error-summary" ref={errorSummary} role="alert" tabIndex={-1}>
          <strong>Activation impossible</strong>
          <p>{state.message}</p>
        </div>
      ) : null}
      <input name="token_hash" type="hidden" value={link.tokenHash} />
      <div className="auth-service-notice">
        <strong>Accès réception</strong>
        <p>
          Cette invitation crée un compte individuel. Elle ne donne pas le droit de gérer les autres
          membres de l’équipe.
        </p>
      </div>
      <button className="auth-submit" disabled={isPending} type="submit">
        {isPending ? "Vérification en cours…" : "Continuer"}
      </button>
    </form>
  );
}
