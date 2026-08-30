import type { Metadata } from "next";
import { RecoveryForm } from "@/app/forgot-password/recovery-form";
import { BrandLockup } from "@/components/brand-lockup";

export const metadata: Metadata = {
  title: "Mot de passe oublié",
  robots: { index: false, follow: false },
};
export const dynamic = "force-dynamic";

export default function ForgotPasswordPage() {
  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="recovery-title">
        <a className="auth-wordmark" href="/login" aria-label="Avenix Desk, connexion">
          <BrandLockup preload />
        </a>
        <header className="auth-heading">
          <p className="eyebrow">Récupération du compte</p>
          <h1 id="recovery-title">Réinitialiser le mot de passe</h1>
          <p>Saisissez l’adresse liée à votre compte individuel.</p>
        </header>
        <RecoveryForm />
      </section>
    </main>
  );
}
