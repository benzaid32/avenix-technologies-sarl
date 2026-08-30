import { ShieldCheck } from "lucide-react";
import type { Metadata } from "next";
import { LoginForm } from "@/app/login/login-form";
import { BrandLockup } from "@/components/brand-lockup";
import { getControlTurnstileSiteKey, isControlCaptchaRequired } from "@/lib/supabase/config";

export const metadata: Metadata = { title: "Sign in" };

export default async function LoginPage({
  searchParams,
}: {
  searchParams: Promise<{ recovery?: string }>;
}) {
  const recovery = (await searchParams).recovery;
  const turnstileSiteKey = getControlTurnstileSiteKey();
  const loginAvailable = !isControlCaptchaRequired() || Boolean(turnstileSiteKey);

  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="login-title">
        <div className="wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">
            <ShieldCheck aria-hidden="true" size={15} /> Internal access
          </p>
          <h1 id="login-title">Manage client access</h1>
          <p>Platform-owner access. Password and authenticator verification are required.</p>
        </header>
        {recovery === "complete" ? (
          <div className="success-summary auth-notice" role="status">
            <strong>Password updated</strong>
            <p>Sign in with your new password.</p>
          </div>
        ) : null}
        {recovery === "invalid" ? (
          <div className="error-summary auth-notice" role="alert">
            <strong>Recovery link unavailable</strong>
            <p>Request a new recovery email and use its link promptly.</p>
          </div>
        ) : null}
        <LoginForm loginAvailable={loginAvailable} turnstileSiteKey={turnstileSiteKey} />
        <p className="security-note">No customer data is accessible from this screen.</p>
      </section>
    </main>
  );
}
