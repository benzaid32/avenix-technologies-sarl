import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { ExistingMfaChallenge, MfaEnrollment } from "@/app/mfa/mfa-forms";
import { BrandLockup } from "@/components/brand-lockup";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export const metadata: Metadata = {
  title: "Vérification du compte",
  robots: { index: false, follow: false },
};
export const dynamic = "force-dynamic";

export default async function MfaPage({
  searchParams,
}: {
  searchParams: Promise<{ step_up?: string }>;
}) {
  const parameters = await searchParams;
  const isTeamStepUp = parameters.step_up === "team";
  const supabase = await createSupabaseServerClient();
  const { data: claims, error: claimsError } = await supabase.auth.getClaims();

  if (claimsError || typeof claims?.claims?.sub !== "string") {
    redirect("/login");
  }

  const [{ data: assurance, error: assuranceError }, { data: factors, error: factorError }] =
    await Promise.all([
      supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
      supabase.auth.mfa.listFactors(),
    ]);

  if (assuranceError || factorError) {
    redirect("/service-unavailable");
  }

  if (assurance.currentLevel === "aal2" && !isTeamStepUp) {
    redirect("/");
  }

  const verifiedTotp = factors.totp.find((factor) => factor.status === "verified");

  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="mfa-title">
        <div className="auth-wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">{isTeamStepUp ? "Action sensible" : "Vérification du compte"}</p>
          <h1 id="mfa-title">
            {isTeamStepUp
              ? "Confirmez que c’est bien vous"
              : verifiedTotp
                ? "Saisissez votre code"
                : "Protégez votre compte"}
          </h1>
          <p>
            {verifiedTotp
              ? "Ouvrez votre application d’authentification et saisissez le code actuel."
              : "Configurez une application d’authentification avant de continuer."}
          </p>
        </header>
        {verifiedTotp ? (
          <ExistingMfaChallenge
            destination={isTeamStepUp ? "/team" : "/"}
            factorId={verifiedTotp.id}
          />
        ) : (
          <MfaEnrollment />
        )}
      </section>
    </main>
  );
}
