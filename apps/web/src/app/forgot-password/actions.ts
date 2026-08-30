"use server";

import { getAvenixSiteUrl, SupabaseConfigurationError } from "@/lib/supabase/config";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type RecoveryActionState = {
  status: "idle" | "accepted" | "unavailable";
  message?: string;
};

const neutralRecoveryMessage =
  "Si cette adresse correspond à un compte Avenix, un lien de réinitialisation sera envoyé.";

export async function requestPasswordRecovery(
  _previousState: RecoveryActionState,
  formData: FormData,
): Promise<RecoveryActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return {
      status: "unavailable",
      message: "Le service de récupération est indisponible. Réessayez plus tard.",
    };
  }

  const email = formData.get("email");

  if (typeof email !== "string" || email.length > 254 || !email.includes("@")) {
    return { status: "accepted", message: neutralRecoveryMessage };
  }

  const siteUrl = getAvenixSiteUrl();

  if (!siteUrl) {
    return {
      status: "unavailable",
      message: "Le service de récupération n’est pas encore configuré. Réessayez plus tard.",
    };
  }

  try {
    const supabase = await createSupabaseServerClient();
    const redirectUrl = new URL("/auth/confirm", siteUrl);
    redirectUrl.hash = "flow=recovery";
    await supabase.auth.resetPasswordForEmail(email, { redirectTo: redirectUrl.toString() });
  } catch (error) {
    if (error instanceof SupabaseConfigurationError) {
      return {
        status: "unavailable",
        message: "Le service de récupération n’est pas encore configuré. Réessayez plus tard.",
      };
    }
  }

  return { status: "accepted", message: neutralRecoveryMessage };
}
