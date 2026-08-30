"use server";

import { redirect } from "next/navigation";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type ResetPasswordState = {
  status: "idle" | "invalid" | "unavailable" | "attention";
  message?: string;
};

export async function updateRecoveredPassword(
  _previousState: ResetPasswordState,
  formData: FormData,
): Promise<ResetPasswordState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "Password recovery is unavailable." };
  }

  const passwordValue = formData.get("password");
  const confirmationValue = formData.get("password_confirmation");
  const password = typeof passwordValue === "string" ? passwordValue : "";
  const confirmation = typeof confirmationValue === "string" ? confirmationValue : "";
  if (password.length < 14 || password.length > 128) {
    return { status: "invalid", message: "Use a passphrase between 14 and 128 characters." };
  }
  if (password !== confirmation) {
    return { status: "invalid", message: "The two passphrases do not match." };
  }

  const supabase = await createSupabaseServerClient();
  const { data: eligibility, error: eligibilityError } = await supabase.rpc(
    "control_recovery_identity_can_reset",
  );
  if (eligibilityError || eligibility !== true) {
    return { status: "invalid", message: "This recovery link is invalid or expired." };
  }

  const { error: updateError } = await supabase.auth.updateUser({ password });
  if (updateError) {
    return { status: "unavailable", message: "The password could not be updated." };
  }

  const { error: signOutError } = await supabase.auth.signOut({ scope: "global" });
  if (signOutError) {
    await supabase.auth.signOut({ scope: "local" });
    return {
      status: "attention",
      message:
        "Your password was updated, but remote session revocation could not be confirmed. Contact Avenix security before using the account.",
    };
  }
  redirect("/login?recovery=complete");
}
