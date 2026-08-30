"use client";

import { UserPlus } from "lucide-react";
import { useActionState, useEffect, useRef, useState } from "react";
import {
  inviteReceptionist,
  manageReceptionistAccess,
  revokeReceptionInvitation,
  type TeamActionState,
} from "@/app/team/actions";
import type { ReceptionInvitation, ReceptionTeamMember } from "@/lib/reception-team";

const initialState: TeamActionState = { status: "idle" };

function ActionMessage({ state }: { state: TeamActionState }) {
  const message = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (state.status !== "idle") {
      message.current?.focus();
    }
  }, [state]);

  if (state.status === "idle") {
    return null;
  }

  const isSuccess = state.status === "accepted";

  return (
    <div
      className={isSuccess ? "team-action-success" : "auth-error-summary"}
      ref={message}
      role={isSuccess ? "status" : "alert"}
      tabIndex={-1}
    >
      <p>{state.message}</p>
      {state.status === "step_up_required" ? (
        <a href="/mfa?step_up=team">Vérifier maintenant</a>
      ) : null}
    </div>
  );
}

export function ReceptionInviteForm() {
  const [state, formAction, isPending] = useActionState(inviteReceptionist, initialState);

  return (
    <form className="team-invite-form" action={formAction} aria-busy={isPending} noValidate>
      <ActionMessage state={state} />
      <div className="form-field">
        <label htmlFor="reception-email">Adresse e-mail professionnelle</label>
        <p className="field-hint" id="reception-email-hint">
          Un compte individuel de réception sera créé. L’invitation expire après 24 heures.
        </p>
        <input
          aria-describedby="reception-email-hint"
          autoCapitalize="none"
          autoComplete="email"
          disabled={isPending}
          id="reception-email"
          inputMode="email"
          maxLength={254}
          name="email"
          required
          spellCheck={false}
          type="email"
          dir="ltr"
        />
      </div>
      <button className="auth-submit team-invite-submit" disabled={isPending} type="submit">
        <UserPlus aria-hidden="true" size={17} />
        {isPending ? "Envoi en cours…" : "Inviter à la réception"}
      </button>
    </form>
  );
}

function MemberActionForm({
  action,
  label,
  userId,
  variant = "secondary",
}: {
  action: "suspend" | "reactivate" | "revoke";
  label: string;
  userId: string;
  variant?: "secondary" | "danger";
}) {
  const [state, formAction, isPending] = useActionState(manageReceptionistAccess, initialState);

  return (
    <form action={formAction} className="member-action-form">
      <input name="user_id" type="hidden" value={userId} />
      <input name="requested_action" type="hidden" value={action} />
      <button
        className={variant === "danger" ? "team-danger-action" : "team-secondary-action"}
        disabled={isPending}
        type="submit"
      >
        {isPending ? "Mise à jour…" : label}
      </button>
      <ActionMessage state={state} />
    </form>
  );
}

export function ReceptionMemberActions({ member }: { member: ReceptionTeamMember }) {
  const [confirmingRevoke, setConfirmingRevoke] = useState(false);

  if (member.status === "revoked") {
    return <span className="member-terminal-state">Accès retiré</span>;
  }

  return (
    <div className="member-actions">
      {member.status === "active" ? (
        <MemberActionForm action="suspend" label="Suspendre" userId={member.userId} />
      ) : (
        <MemberActionForm action="reactivate" label="Réactiver" userId={member.userId} />
      )}

      {confirmingRevoke ? (
        <div className="revoke-confirmation">
          <p>Retirer définitivement cet accès réception&nbsp;?</p>
          <div className="revoke-confirmation-actions">
            <MemberActionForm
              action="revoke"
              label="Confirmer le retrait"
              userId={member.userId}
              variant="danger"
            />
            <button
              className="team-tertiary-action"
              onClick={() => setConfirmingRevoke(false)}
              type="button"
            >
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <button
          className="team-tertiary-action"
          onClick={() => setConfirmingRevoke(true)}
          type="button"
        >
          Retirer l’accès
        </button>
      )}
    </div>
  );
}

export function ReceptionInvitationActions({ invitation }: { invitation: ReceptionInvitation }) {
  const [state, formAction, isPending] = useActionState(revokeReceptionInvitation, initialState);

  return (
    <form action={formAction} className="member-actions">
      <input name="invitation_id" type="hidden" value={invitation.id} />
      <button className="team-tertiary-action" disabled={isPending} type="submit">
        {isPending ? "Annulation…" : "Annuler l’invitation"}
      </button>
      <ActionMessage state={state} />
    </form>
  );
}
