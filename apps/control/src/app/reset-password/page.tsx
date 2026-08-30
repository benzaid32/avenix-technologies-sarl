import { LockKeyhole } from "lucide-react";
import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { ResetPasswordForm } from "@/app/reset-password/reset-password-form";
import { BrandLockup } from "@/components/brand-lockup";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Set new password" };

export default async function ResetPasswordPage() {
  const supabase = await createSupabaseServerClient();
  const { data: eligible, error } = await supabase.rpc("control_recovery_identity_can_reset");
  if (error || eligible !== true) redirect("/login?recovery=invalid");

  return (
    <main className="auth-page" id="main-content">
      <section className="auth-column" aria-labelledby="reset-title">
        <div className="wordmark">
          <BrandLockup preload />
        </div>
        <header className="auth-heading">
          <p className="eyebrow">
            <LockKeyhole aria-hidden="true" size={15} /> Verified recovery
          </p>
          <h1 id="reset-title">Choose a new password</h1>
          <p>After the update, you will return to sign in with the new password.</p>
        </header>
        <ResetPasswordForm />
      </section>
    </main>
  );
}
