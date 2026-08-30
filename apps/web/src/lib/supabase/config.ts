const expectedProjectReference = "sqdwouelegomxcodahak";
const expectedProjectHostname = `${expectedProjectReference}.supabase.co`;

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

  let url: URL;

  try {
    url = new URL(urlValue);
  } catch {
    return null;
  }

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
}

export const supabaseCookieOptions = {
  name: "avenix-pms-auth",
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

  if (!publicConfig || !isSecretKey(secretKey)) {
    return null;
  }

  return { ...publicConfig, secretKey };
}

export function getAvenixSiteUrl(): URL | null {
  const value = process.env.AVENIX_SITE_URL?.trim();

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
