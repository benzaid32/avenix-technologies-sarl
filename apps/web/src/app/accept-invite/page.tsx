import type { Metadata } from "next";
import { AcceptInviteForm } from "@/app/accept-invite/accept-invite-form";
import { BrandLockup } from "@/components/brand-lockup";

export const metadata: Metadata = {
  title: "Activer une invitation",
  robots: { index: false, follow: false },
};
export const dynamic = "force-dynamic";

export default function AcceptInvitePage() {
  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="invite-title">
        <div className="auth-wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">Invitation</p>
          <h1 id="invite-title">Activer votre accès</h1>
          <p>Vérifiez l’invitation avant de définir votre mot de passe.</p>
        </header>
        <AcceptInviteForm />
      </section>
    </main>
  );
}
