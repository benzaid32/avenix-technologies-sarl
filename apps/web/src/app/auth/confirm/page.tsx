import type { Metadata } from "next";
import { ConfirmRecoveryForm } from "@/app/auth/confirm/confirm-recovery-form";
import { BrandLockup } from "@/components/brand-lockup";

export const metadata: Metadata = {
  title: "Vérifier la demande",
  robots: { index: false, follow: false },
};
export const dynamic = "force-dynamic";

export default function ConfirmPage() {
  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="confirm-title">
        <div className="auth-wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">Récupération du compte</p>
          <h1 id="confirm-title">Vérifier la demande</h1>
          <p>Continuez uniquement si vous avez demandé un nouveau mot de passe.</p>
        </header>
        <ConfirmRecoveryForm />
      </section>
    </main>
  );
}
