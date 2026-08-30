import type { Metadata } from "next";
import { BrandLockup } from "@/components/brand-lockup";

export const metadata: Metadata = {
  title: "Accès à vérifier",
  robots: { index: false, follow: false },
};
export const dynamic = "force-dynamic";

export default function AccessPendingPage() {
  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="access-title">
        <div className="auth-wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">Compte authentifié</p>
          <h1 id="access-title">Aucun établissement attribué</h1>
          <p>
            Votre compte est actif, mais aucun établissement ne lui est encore attribué. Demandez au
            propriétaire de vérifier votre accès.
          </p>
        </header>
        <div className="auth-service-notice">
          <strong>Aucun accès automatique</strong>
          <p>Un compte sans adhésion active ne peut lire aucune donnée d’établissement.</p>
        </div>
        <form action="/auth/sign-out" method="post">
          <button className="auth-secondary-action" type="submit">
            Se déconnecter
          </button>
        </form>
      </section>
    </main>
  );
}
