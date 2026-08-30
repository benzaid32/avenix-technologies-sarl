import type { Metadata } from "next";
import { LoginForm } from "@/app/login/login-form";
import { BrandLockup } from "@/components/brand-lockup";
import { getSupabasePublicConfig } from "@/lib/supabase/config";

export const metadata: Metadata = {
  title: "Connexion",
  description: "Connexion sur invitation à Avenix Desk.",
  robots: { index: false, follow: false },
};

export const dynamic = "force-dynamic";

type LoginPageProps = {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
};

export default async function LoginPage({ searchParams }: LoginPageProps) {
  const parameters = await searchParams;
  const reason = typeof parameters.reason === "string" ? parameters.reason : undefined;
  const isConfigured = getSupabasePublicConfig() !== null;
  const canAttemptLogin = isConfigured && reason !== "service_unavailable";

  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="login-title">
        <a className="auth-wordmark" href="/login" aria-label="Avenix Desk, connexion">
          <BrandLockup preload />
        </a>

        <header className="auth-heading">
          <h1 id="login-title">Se connecter</h1>
          <p>Accédez à l’espace de votre établissement.</p>
        </header>

        {!isConfigured || reason === "service_unavailable" ? (
          <div className="auth-service-notice" role="status">
            <strong>Connexion non disponible</strong>
            <p>La connexion est temporairement indisponible. Réessayez dans quelques instants.</p>
          </div>
        ) : reason === "link_invalid" ? (
          <div className="auth-service-notice" role="status">
            <strong>Lien non valide</strong>
            <p>
              Ce lien n’est plus valide. Demandez un nouveau lien d’invitation ou de
              réinitialisation.
            </p>
          </div>
        ) : null}

        {canAttemptLogin ? (
          <LoginForm />
        ) : (
          <a className="auth-secondary-action" href="/login">
            Réessayer
          </a>
        )}

        <footer className="auth-policy-note">
          <span>Accès sur invitation. Chaque membre de l’équipe utilise son propre compte.</span>
        </footer>
      </section>
    </main>
  );
}
