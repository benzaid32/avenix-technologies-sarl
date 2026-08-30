const expectedProjectReference = "sqdwouelegomxcodahak";
const expectedProjectHostname = `${expectedProjectReference}.supabase.co`;
const expectedPmsProductionOrigin = "https://avenix-pms.vercel.app";
const turnstileTestSiteKeys = new Set([
  "1x00000000000000000000AA",
  "2x00000000000000000000AB",
  "1x00000000000000000000BB",
  "2x00000000000000000000BB",
  "3x00000000000000000000FF",
]);

export type SupabasePublicConfig = {
  url: string;
  publishableKey: string;
};

export type SupabaseAdminConfig = SupabasePublicConfig & {
  secretKey: string;
};

export class SupabaseConfigurationError extends Error {
  override readonly name = "SupabaseConfigurationError";
}

function isPublishableKey(value: string) {
  return (
    value.startsWith("sb_publishable_") &&
    value.length >= 32 &&
    value.length <= 512 &&
    !/\s/.test(value)
  );
}

function isSecretKey(value: string | undefined): value is string {
  return (
    typeof value === "string" &&
    value.startsWith("sb_secret_") &&
    value.length >= 32 &&
    value.length <= 512 &&
    !/\s/.test(value)
  );
}

export function getSupabasePublicConfig(): SupabasePublicConfig | null {
  const urlValue = process.env.NEXT_PUBLIC_SUPABASE_URL?.trim();
  const publishableKey = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY?.trim();

  if (!urlValue || !publishableKey || !isPublishableKey(publishableKey)) {
    return null;
  }

  try {
    const url = new URL(urlValue);

    if (
      url.protocol !== "https:" ||
      url.hostname !== expectedProjectHostname ||
      url.pathname !== "/" ||
      url.search !== "" ||
      url.hash !== ""
    ) {
      return null;
    }

    return { url: url.origin, publishableKey };
  } catch {
    return null;
  }
}

export const supabaseCookieOptions = {
  name: "avenix-control-auth",
  path: "/",
  sameSite: "lax" as const,
  httpOnly: true,
  secure: process.env.NODE_ENV === "production",
};

export function requireSupabasePublicConfig(): SupabasePublicConfig {
  const config = getSupabasePublicConfig();

  if (!config) {
    throw new SupabaseConfigurationError("Supabase public configuration is unavailable.");
  }

  return config;
}

export function getSupabaseAdminConfig(): SupabaseAdminConfig | null {
  const publicConfig = getSupabasePublicConfig();
  const secretKey = process.env.SUPABASE_SECRET_KEY?.trim();

  if (!publicConfig || !isSecretKey(secretKey)) return null;
  return { ...publicConfig, secretKey };
}

export function getControlSiteUrl(): URL | null {
  const value = process.env.AVENIX_CONTROL_SITE_URL?.trim();

  if (!value) {
    return null;
  }

  try {
    const url = new URL(value);
    const isLocalDevelopment =
      url.protocol === "http:" && (url.hostname === "localhost" || url.hostname === "127.0.0.1");

    if (
      (url.protocol !== "https:" && !isLocalDevelopment) ||
      url.pathname !== "/" ||
      url.search !== "" ||
      url.hash !== ""
    ) {
      return null;
    }

    return url;
  } catch {
    return null;
  }
}

export function getControlTurnstileSiteKey(): string | null {
  const value = process.env.NEXT_PUBLIC_AVENIX_CONTROL_TURNSTILE_SITE_KEY?.trim();
  if (!value || !/^[A-Za-z0-9_-]{20,128}$/.test(value)) return null;
  if (process.env.NODE_ENV === "production" && turnstileTestSiteKeys.has(value)) return null;
  return value;
}

export function isControlCaptchaRequired() {
  return process.env.NODE_ENV === "production";
}

export function getPmsSiteUrl(): URL | null {
  const value = process.env.AVENIX_PMS_SITE_URL?.trim();
  if (!value) return null;

  try {
    const url = new URL(value);
    const isLocalDevelopment =
      process.env.NODE_ENV !== "production" &&
      url.protocol === "http:" &&
      (url.hostname === "localhost" || url.hostname === "127.0.0.1");
    const isPinnedProductionOrigin = url.origin === expectedPmsProductionOrigin;
    if (
      (!isPinnedProductionOrigin && !isLocalDevelopment) ||
      url.pathname !== "/" ||
      url.search !== "" ||
      url.hash !== ""
    ) {
      return null;
    }
    return url;
  } catch {
    return null;
  }
}

export function isOwnerInvitationDeliveryEnabled() {
  return process.env.AVENIX_OWNER_INVITATION_DELIVERY_ENABLED === "true";
}
