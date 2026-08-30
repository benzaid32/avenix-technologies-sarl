"use server";

import { redirect } from "next/navigation";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type AcceptLinkActionState = {
  status: "idle" | "invalid" | "unavailable";
  message?: string;
};

function isTokenHash(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.length >= 32 &&
    value.length <= 512 &&
    /^[A-Za-z0-9_-]+$/.test(value)
  );
}

export async function continueInvitation(
  _previousState: AcceptLinkActionState,
  formData: FormData,
): Promise<AcceptLinkActionState> {
  const tokenHash = formData.get("token_hash");

  if (!(await hasTrustedMutationOrigin()) || !isTokenHash(tokenHash)) {
    return {
      status: "invalid",
      message: "Cette invitation n’est plus valide. Demandez au propriétaire de la renvoyer.",
    };
  }

  try {
    const supabase = await createSupabaseServerClient();
    const { data: existingClaims } = await supabase.auth.getClaims();

    if (typeof existingClaims?.claims?.sub === "string") {
      return {
        status: "invalid",
        message: "Déconnectez-vous avant d’activer une invitation destinée à un autre compte.",
      };
    }

    const { error } = await supabase.auth.verifyOtp({ token_hash: tokenHash, type: "invite" });

    if (error) {
      return {
        status: "invalid",
        message: "Cette invitation n’est plus valide. Demandez au propriétaire de la renvoyer.",
      };
    }
  } catch {
    return {
      status: "unavailable",
      message: "L’invitation ne peut pas être activée maintenant. Réessayez plus tard.",
    };
  }

  redirect("/set-password?mode=invite");
}
