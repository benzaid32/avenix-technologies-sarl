"use server";

import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import {
  getControlSiteUrl,
  getControlTurnstileSiteKey,
  isControlCaptchaRequired,
} from "@/lib/supabase/config";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

export type ForgotPasswordState = { status: "idle" | "sent" | "unavailable"; message?: string };

const sentMessage =
  "If this address is eligible, recovery instructions may be sent. Request another link later if none arrives.";

export async function requestPasswordReset(
  _previousState: ForgotPasswordState,
  formData: FormData,
): Promise<ForgotPasswordState> {
  if (!(await hasTrustedMutationOrigin())) {
    return { status: "unavailable", message: "Password recovery is unavailable." };
  }

  const submitted = formData.get("email");
  const submittedCaptcha = formData.get("cf-turnstile-response");
  const email = typeof submitted === "string" ? submitted.trim().toLowerCase() : "";
  const captchaToken = typeof submittedCaptcha === "string" ? submittedCaptcha : "";

  const siteUrl = getControlSiteUrl();
  const turnstileSiteKey = getControlTurnstileSiteKey();
  const captchaRequired = isControlCaptchaRequired() || Boolean(turnstileSiteKey);
  if (!siteUrl || (isControlCaptchaRequired() && !turnstileSiteKey)) {
    return { status: "unavailable", message: "Password recovery is not configured." };
  }
  if (captchaRequired && (captchaToken.length < 20 || captchaToken.length > 4096)) {
    return { status: "unavailable", message: "Complete the security check and try again." };
  }

  const isWellFormed = email.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
  if (!isWellFormed) return { status: "sent", message: sentMessage };

  try {
    const admin = createSupabaseAdminClient();
    const { data: eligible, error: eligibilityError } = await admin.rpc(
      "control_recovery_target_is_owner",
      { candidate_email: email },
    );
    if (eligibilityError || eligible !== true) return { status: "sent", message: sentMessage };

    const supabase = await createSupabaseServerClient();
    const callback = new URL("/auth/callback", siteUrl);
    callback.searchParams.set("flow", "recovery");
    const { error } = await supabase.auth.resetPasswordForEmail(email, {
      ...(captchaRequired ? { captchaToken } : {}),
      redirectTo: callback.toString(),
    });
    if (error) return { status: "sent", message: sentMessage };
  } catch {
    return { status: "sent", message: sentMessage };
  }

  return { status: "sent", message: sentMessage };
}
