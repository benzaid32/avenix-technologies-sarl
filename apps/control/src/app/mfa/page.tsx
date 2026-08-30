import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { ExistingMfaChallenge, MfaEnrollment } from "@/app/mfa/mfa-forms";
import { BrandLockup } from "@/components/brand-lockup";
import { mustPresentMfaChallenge, safeMfaReturnTo } from "@/lib/mfa-return";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Strong verification" };

export default async function MfaPage({
  searchParams,
}: {
  searchParams: Promise<{ recovery?: string; returnTo?: string }>;
}) {
  const query = await searchParams;
  const recoveryFlow = query.recovery === "1";
  const returnTo = recoveryFlow ? "/reset-password" : safeMfaReturnTo(query.returnTo);
  const supabase = await createSupabaseServerClient();
  const { data: claims, error: claimsError } = await supabase.auth.getClaims();
  if (claimsError || typeof claims?.claims?.sub !== "string") redirect("/login");

  const [{ data: assurance, error: assuranceError }, { data: factors, error: factorError }] =
    await Promise.all([
      supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
      supabase.auth.mfa.listFactors(),
    ]);
  if (assuranceError || factorError) redirect("/service-unavailable");
  const verified = factors.totp.find((factor) => factor.status === "verified");
  const presentChallenge = mustPresentMfaChallenge(assurance.currentLevel, returnTo, recoveryFlow);
  if (recoveryFlow) {
    const { data: eligible, error } = await supabase.rpc("control_recovery_identity_is_owner");
    if (error || eligible !== true) redirect("/login?recovery=invalid");
    if (!verified) redirect("/service-unavailable");
    if (!presentChallenge) redirect("/reset-password");
  } else if (!presentChallenge) {
    redirect(returnTo);
  }

  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="mfa-title">
        <div className="wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">Strong verification</p>
          <h1 id="mfa-title">{verified ? "Enter your code" : "Protect your account"}</h1>
          <p>
            {verified
              ? "Use the current code from your authenticator app."
              : "Set up TOTP before continuing."}
          </p>
        </header>
        {verified ? (
          <ExistingMfaChallenge factorId={verified.id} returnTo={returnTo} />
        ) : (
          <MfaEnrollment returnTo={returnTo} />
        )}
      </section>
    </main>
  );
}
