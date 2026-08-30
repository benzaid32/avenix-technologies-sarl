"use server";

import { redirect } from "next/navigation";
import { acceptPendingAccessInvitation } from "@/lib/access-invitations";
import { SupabaseConfigurationError } from "@/lib/supabase/config";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type LoginActionState = {
  status: "idle" | "invalid" | "unavailable";
  message?: string;
};

const invalidCredentialsMessage = "Vérifiez l’adresse e-mail et le mot de passe, puis réessayez.";

export async function loginAction(
  _previousState: LoginActionState,
  formData: FormData,
): Promise<LoginActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return {
      status: "unavailable",
      message: "Le service de connexion est indisponible. Réessayez plus tard.",
    };
  }

  const email = formData.get("email");
  const password = formData.get("password");

  if (
    typeof email !== "string" ||
    typeof password !== "string" ||
    email.length > 254 ||
    password.length > 256 ||
    !email.includes("@") ||
    password.length === 0
  ) {
    return { status: "invalid", message: invalidCredentialsMessage };
  }

  let supabase: Awaited<ReturnType<typeof createSupabaseServerClient>>;

  try {
    supabase = await createSupabaseServerClient();
  } catch (error) {
    if (error instanceof SupabaseConfigurationError) {
      return {
        status: "unavailable",
        message: "Le service de connexion n’est pas encore configuré. Réessayez plus tard.",
      };
    }

    return {
      status: "unavailable",
      message: "Le service de connexion est indisponible. Réessayez plus tard.",
    };
  }

  const { error: signInError } = await supabase.auth.signInWithPassword({ email, password });

  if (signInError) {
    return { status: "invalid", message: invalidCredentialsMessage };
  }

  const { data, error: claimsError } = await supabase.auth.getClaims();

  if (claimsError || typeof data?.claims?.sub !== "string") {
    await supabase.auth.signOut({ scope: "local" });
    return { status: "invalid", message: invalidCredentialsMessage };
  }

  const { data: assurance, error: assuranceError } =
    await supabase.auth.mfa.getAuthenticatorAssuranceLevel();

  if (assuranceError) {
    await supabase.auth.signOut({ scope: "local" });
    return {
      status: "unavailable",
      message: "Le service de connexion est indisponible. Réessayez plus tard.",
    };
  }

  if (assurance.currentLevel !== "aal2") {
    redirect("/mfa");
  }

  const acceptance = await acceptPendingAccessInvitation(supabase);

  if (acceptance === "unavailable") {
    redirect("/service-unavailable");
  }

  redirect("/");
}
