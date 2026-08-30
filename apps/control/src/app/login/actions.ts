"use server";

import { redirect } from "next/navigation";
import {
  getControlTurnstileSiteKey,
  isControlCaptchaRequired,
  SupabaseConfigurationError,
} from "@/lib/supabase/config";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type LoginActionState = {
  status: "idle" | "invalid" | "unavailable";
  message?: string;
};

const invalidMessage = "Check your credentials and try again.";

export async function loginAction(
  _previousState: LoginActionState,
  formData: FormData,
): Promise<LoginActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "Sign in is unavailable." };
  }

  const email = formData.get("email");
  const password = formData.get("password");
  const submittedCaptcha = formData.get("cf-turnstile-response");
  const captchaToken = typeof submittedCaptcha === "string" ? submittedCaptcha : "";
  const turnstileSiteKey = getControlTurnstileSiteKey();
  const captchaRequired = isControlCaptchaRequired() || Boolean(turnstileSiteKey);
  if (
    typeof email !== "string" ||
    typeof password !== "string" ||
    email.length > 254 ||
    password.length > 256 ||
    !email.includes("@") ||
    password.length === 0
  ) {
    return { status: "invalid", message: invalidMessage };
  }

  if (isControlCaptchaRequired() && !turnstileSiteKey) {
    return { status: "unavailable", message: "Sign in is not configured." };
  }
  if (captchaRequired && (captchaToken.length < 20 || captchaToken.length > 4096)) {
    return { status: "invalid", message: "Complete the security check and try again." };
  }

  let requiresMfa = false;
  try {
    const supabase = await createSupabaseServerClient();
    const { error } = await supabase.auth.signInWithPassword({
      email,
      password,
      ...(captchaRequired ? { options: { captchaToken } } : {}),
    });
    if (error) return { status: "invalid", message: invalidMessage };

    const [{ data: claims, error: claimsError }, { data: assurance, error: assuranceError }] =
      await Promise.all([
        supabase.auth.getClaims(),
        supabase.auth.mfa.getAuthenticatorAssuranceLevel(),
      ]);

    if (claimsError || typeof claims?.claims?.sub !== "string" || assuranceError) {
      await supabase.auth.signOut({ scope: "local" });
      return { status: "unavailable", message: "Sign in is unavailable." };
    }

    requiresMfa = assurance.currentLevel !== "aal2";
  } catch (error) {
    if (error instanceof SupabaseConfigurationError) {
      return { status: "unavailable", message: "The service is not configured." };
    }
    return { status: "unavailable", message: "Sign in is unavailable." };
  }

  redirect(requiresMfa ? "/mfa" : "/");
}
