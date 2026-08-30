"use server";

import { redirect } from "next/navigation";
import { acceptPendingAccessInvitation } from "@/lib/access-invitations";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type PasswordActionState = {
  status: "idle" | "invalid" | "unavailable";
  message?: string;
};

export async function setPasswordAction(
  _previousState: PasswordActionState,
  formData: FormData,
): Promise<PasswordActionState> {
  const password = formData.get("password");
  const confirmation = formData.get("password_confirmation");

  if (
    typeof password !== "string" ||
    typeof confirmation !== "string" ||
    password.length < 12 ||
    password.length > 128 ||
    password !== confirmation
  ) {
    return {
      status: "invalid",
      message: "Saisissez deux fois le même mot de passe d’au moins 12 caractères.",
    };
  }

  if (!(await hasTrustedMutationOrigin())) {
    return {
      status: "unavailable",
      message: "Cette demande n’est pas valide. Rechargez la page et réessayez.",
    };
  }

  let destination = "/mfa";

  try {
    const supabase = await createSupabaseServerClient();
    const { data: claimsData, error: claimsError } = await supabase.auth.getClaims();

    if (claimsError || typeof claimsData?.claims?.sub !== "string") {
      return {
        status: "unavailable",
        message: "Cette session n’est plus valide. Demandez un nouveau lien.",
      };
    }

    const { error } = await supabase.auth.updateUser({ password });

    if (error) {
      return {
        status: "invalid",
        message: "Ce mot de passe ne respecte pas la politique du compte. Choisissez-en un autre.",
      };
    }

    const { data: assurance, error: assuranceError } =
      await supabase.auth.mfa.getAuthenticatorAssuranceLevel();

    if (assuranceError) {
      return {
        status: "unavailable",
        message: "La vérification renforcée est indisponible. Réessayez plus tard.",
      };
    }

    if (assurance.currentLevel === "aal2") {
      const acceptance = await acceptPendingAccessInvitation(supabase);

      if (acceptance === "unavailable") {
        return {
          status: "unavailable",
          message: "L’accès ne peut pas être vérifié maintenant. Réessayez plus tard.",
        };
      }

      destination = "/";
    }
  } catch {
    return {
      status: "unavailable",
      message: "Le mot de passe ne peut pas être enregistré maintenant. Réessayez plus tard.",
    };
  }

  redirect(destination);
}
