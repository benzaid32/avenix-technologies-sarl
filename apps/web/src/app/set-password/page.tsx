import type { Metadata } from "next";
import { PasswordForm } from "@/app/set-password/password-form";
import { BrandLockup } from "@/components/brand-lockup";

export const metadata: Metadata = {
  title: "Définir le mot de passe",
  robots: { index: false, follow: false },
};
export const dynamic = "force-dynamic";

type SetPasswordPageProps = {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
};

export default async function SetPasswordPage({ searchParams }: SetPasswordPageProps) {
  const parameters = await searchParams;
  const isInvitation = parameters.mode === "invite";

  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="password-title">
        <div className="auth-wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">{isInvitation ? "Activation du compte" : "Récupération"}</p>
          <h1 id="password-title">Définir votre mot de passe</h1>
          <p>
            {isInvitation
              ? "Ce compte est personnel. Ne partagez jamais son mot de passe."
              : "Choisissez un nouveau mot de passe pour votre compte individuel."}
          </p>
        </header>
        <PasswordForm mode={isInvitation ? "invite" : "recovery"} />
      </section>
    </main>
  );
}
