"use server";

import { redirect } from "next/navigation";
import { safeMfaReturnTo } from "@/lib/mfa-return";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

type EnrollmentIdle = { status: "idle" };
type EnrollmentReady = { status: "ready"; factorId: string; qrCode: string; secret: string };
type MfaFailure = { status: "invalid" | "unavailable"; message: string };

export type EnrollmentActionState = EnrollmentIdle | EnrollmentReady | MfaFailure;
export type ChallengeActionState = { status: "idle" } | MfaFailure;

const unavailableMessage = "Strong verification is unavailable.";

type MfaFailureStage =
  | "origin"
  | "session"
  | "list-factors"
  | "cleanup-factor"
  | "enroll"
  | "enroll-response"
  | "unexpected";

function safeAuthError(error: unknown) {
  if (!error || typeof error !== "object") return undefined;
  const candidate = error as { code?: unknown; name?: unknown; status?: unknown };
  return {
    code: typeof candidate.code === "string" ? candidate.code.slice(0, 80) : undefined,
    name: typeof candidate.name === "string" ? candidate.name.slice(0, 80) : undefined,
    status: typeof candidate.status === "number" ? candidate.status : undefined,
  };
}

function reportMfaFailure(
  stage: MfaFailureStage,
  error?: unknown,
  metadata?: Record<string, boolean | number>,
) {
  console.error("[avenix-control:mfa-enrollment]", {
    stage,
    error: safeAuthError(error),
    metadata,
  });
}

function validFactorId(value: unknown): value is string {
  return typeof value === "string" && /^[0-9a-f-]{20,80}$/i.test(value);
}

function validTotpCode(value: unknown): value is string {
  return typeof value === "string" && /^\d{6}$/.test(value.trim());
}

function validQrCode(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.length <= 512 * 1024 &&
    value.startsWith("data:image/svg+xml") &&
    !/[\r\n]/.test(value.slice(0, 40))
  );
}

async function requireSignedInClient() {
  const supabase = await createSupabaseServerClient();
  const { data, error } = await supabase.auth.getClaims();
  return error || typeof data?.claims?.sub !== "string" ? null : supabase;
}

export async function startMfaEnrollment(
  _previousState: EnrollmentActionState,
): Promise<EnrollmentActionState> {
  if (!(await hasTrustedMutationOrigin())) {
    reportMfaFailure("origin");
    return { status: "unavailable", message: unavailableMessage };
  }

  try {
    const supabase = await requireSignedInClient();
    if (!supabase) {
      reportMfaFailure("session");
      return { status: "unavailable", message: unavailableMessage };
    }

    const { data: factors, error: factorError } = await supabase.auth.mfa.listFactors();
    if (factorError) {
      reportMfaFailure("list-factors", factorError);
      return { status: "unavailable", message: unavailableMessage };
    }
    if (factors.totp.some((factor) => factor.status === "verified")) {
      return { status: "invalid", message: "A factor is already configured. Reload the page." };
    }

    for (const factor of factors.all.filter(
      (candidate) => candidate.factor_type === "totp" && candidate.status === "unverified",
    )) {
      const { error } = await supabase.auth.mfa.unenroll({ factorId: factor.id });
      if (error) {
        reportMfaFailure("cleanup-factor", error);
        return { status: "unavailable", message: unavailableMessage };
      }
    }

    const { data, error } = await supabase.auth.mfa.enroll({
      factorType: "totp",
      friendlyName: "Avenix Control",
    });
    if (error) {
      reportMfaFailure("enroll", error);
      return { status: "unavailable", message: unavailableMessage };
    }

    const qrCode =
      typeof data.totp.qr_code === "string" ? data.totp.qr_code.trimEnd() : data.totp.qr_code;

    if (
      !validFactorId(data.id) ||
      !validQrCode(qrCode) ||
      typeof data.totp.secret !== "string" ||
      data.totp.secret.length < 16 ||
      data.totp.secret.length > 256
    ) {
      reportMfaFailure("enroll-response", undefined, {
        factorIdValid: validFactorId(data.id),
        qrCodeValid: validQrCode(qrCode),
        qrCodeLength: typeof qrCode === "string" ? qrCode.length : -1,
        secretTypeValid: typeof data.totp.secret === "string",
        secretLength: typeof data.totp.secret === "string" ? data.totp.secret.length : -1,
      });
      return { status: "unavailable", message: unavailableMessage };
    }

    return {
      status: "ready",
      factorId: data.id,
      qrCode,
      secret: data.totp.secret,
    };
  } catch (error) {
    reportMfaFailure("unexpected", error);
    return { status: "unavailable", message: unavailableMessage };
  }
}

export async function verifyMfaChallenge(
  _previousState: ChallengeActionState,
  formData: FormData,
): Promise<ChallengeActionState> {
  if (!(await hasTrustedMutationOrigin()))
    return { status: "unavailable", message: unavailableMessage };
  const factorId = formData.get("factor_id");
  const code = formData.get("code");
  const requestedReturnTo = formData.get("return_to");
  const returnTo = safeMfaReturnTo(requestedReturnTo, true);
  if (!validFactorId(factorId) || !validTotpCode(code)) {
    return { status: "invalid", message: "Enter the current 6-digit code." };
  }

  try {
    const supabase = await requireSignedInClient();
    if (!supabase) return { status: "unavailable", message: unavailableMessage };
    const { error } = await supabase.auth.mfa.challengeAndVerify({ factorId, code: code.trim() });
    if (error) return { status: "invalid", message: "The code is incorrect or expired." };
  } catch {
    return { status: "unavailable", message: unavailableMessage };
  }

  redirect(returnTo);
}
