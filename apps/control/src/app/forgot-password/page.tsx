import { KeyRound } from "lucide-react";
import type { Metadata } from "next";
import { ForgotPasswordForm } from "@/app/forgot-password/forgot-password-form";
import { BrandLockup } from "@/components/brand-lockup";
import {
  getControlSiteUrl,
  getControlTurnstileSiteKey,
  getSupabaseAdminConfig,
  isControlCaptchaRequired,
} from "@/lib/supabase/config";

export const metadata: Metadata = { title: "Recover password" };

export default async function ForgotPasswordPage() {
  const turnstileSiteKey = getControlTurnstileSiteKey();
  const recoveryAvailable = Boolean(
    getControlSiteUrl() &&
      getSupabaseAdminConfig() &&
      (!isControlCaptchaRequired() || turnstileSiteKey),
  );

  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="recovery-title">
        <a className="wordmark" href="/login" aria-label="Avenix Control, sign in">
          <BrandLockup preload />
        </a>
        <header className="auth-heading">
          <p className="eyebrow">
            <KeyRound aria-hidden="true" size={15} /> Account recovery
          </p>
          <h1 id="recovery-title">Reset your password</h1>
          <p>
            Enter the email assigned to your platform-owner account. Recovery links expire and can
            be used only once.
          </p>
        </header>
        <ForgotPasswordForm
          recoveryAvailable={recoveryAvailable}
          turnstileSiteKey={turnstileSiteKey}
        />
        <a className="auth-back-link" href="/login">
          Return to sign in
        </a>
      </section>
    </main>
  );
}
