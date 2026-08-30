import type { Metadata } from "next";
import { redirect } from "next/navigation";
import {
  ReceptionInvitationActions,
  ReceptionInviteForm,
  ReceptionMemberActions,
} from "@/app/team/team-controls";
import { AppShell } from "@/components/app-shell";
import { resolveAuthorizedWorkspace } from "@/lib/property-workspace";
import { loadReceptionInvitations, loadReceptionTeam } from "@/lib/reception-team";

export const metadata: Metadata = { title: "Équipe" };
export const dynamic = "force-dynamic";

const statusLabels = {
  active: "Actif",
  suspended: "Suspendu",
  revoked: "Retiré",
} as const;

const dateFormatter = new Intl.DateTimeFormat("fr-MA", { dateStyle: "medium" });
const dateTimeFormatter = new Intl.DateTimeFormat("fr-MA", {
  dateStyle: "medium",
  timeStyle: "short",
});

export default async function TeamPage() {
  const resolution = await resolveAuthorizedWorkspace();

  if (resolution.status === "mfa_required") {
    redirect("/mfa");
  }

  if (resolution.status === "no_access" || resolution.status === "multiple_properties") {
    redirect("/access-pending");
  }

  if (resolution.status !== "authorized") {
    redirect("/service-unavailable");
  }

  const workspace = resolution.workspace;

  if (!workspace.actor.canManageReception) {
    redirect("/");
  }

  const team = await loadReceptionTeam(workspace);
  const invitations = await loadReceptionInvitations(workspace);

  if (team.status !== "loaded" || invitations.status !== "loaded") {
    redirect("/service-unavailable");
  }

  const pendingInvitations = invitations.invitations.filter(
    (invitation) => invitation.status === "pending",
  );

  return (
    <AppShell
      active="team"
      canManageReception
      property={workspace.snapshot.property}
      provenance={workspace.snapshot.provenance}
    >
      <div className="page-canvas team-page">
        <header className="page-heading team-heading">
          <div>
            <p className="eyebrow">Accès à l’établissement</p>
            <h1>Équipe</h1>
            <p className="page-lead">Invitez et gérez les comptes individuels de la réception.</p>
          </div>
        </header>

        <div className="team-layout">
          <section className="workspace-section" aria-labelledby="team-list-title">
            <header className="section-heading">
              <div>
                <p className="eyebrow">Réception</p>
                <h2 id="team-list-title">Accès attribués</h2>
              </div>
            </header>

            {team.members.length === 0 ? (
              <div className="team-empty-state">
                <h3>Aucun accès réception</h3>
                <p>
                  Aucun réceptionniste n’a encore accepté une invitation pour cet établissement.
                </p>
              </div>
            ) : (
              <ul className="team-member-list">
                {team.members.map((member) => (
                  <li className="team-member-row" key={member.userId}>
                    <div className="member-identity">
                      <strong>{member.emailHint}</strong>
                      <span>Ajouté le {dateFormatter.format(new Date(member.createdAt))}</span>
                    </div>
                    <span className="member-status" data-status={member.status}>
                      {statusLabels[member.status]}
                    </span>
                    <ReceptionMemberActions member={member} />
                  </li>
                ))}
              </ul>
            )}

            {pendingInvitations.length > 0 ? (
              <section className="team-pending" aria-labelledby="pending-invitations-title">
                <h3 id="pending-invitations-title">Invitations en attente</h3>
                <ul className="team-member-list">
                  {pendingInvitations.map((invitation) => (
                    <li className="team-member-row" key={invitation.id}>
                      <div className="member-identity">
                        <strong>Invitation envoyée</strong>
                        <span>
                          Créée le {dateTimeFormatter.format(new Date(invitation.createdAt))} ·
                          expire le {dateTimeFormatter.format(new Date(invitation.expiresAt))}
                        </span>
                      </div>
                      <span className="member-status" data-status="pending">
                        En attente
                      </span>
                      <ReceptionInvitationActions invitation={invitation} />
                    </li>
                  ))}
                </ul>
              </section>
            ) : null}
          </section>

          <aside className="workspace-section team-invite-panel" aria-labelledby="invite-title">
            <header className="section-heading">
              <div>
                <p className="eyebrow">Nouvel accès</p>
                <h2 id="invite-title">Inviter un réceptionniste</h2>
              </div>
            </header>
            <p className="section-note">
              Le rôle est fixé à «&nbsp;Réception&nbsp;». Cette invitation ne peut pas accorder les
              droits du propriétaire.
            </p>
            <ReceptionInviteForm />
          </aside>
        </div>
      </div>
    </AppShell>
  );
}
