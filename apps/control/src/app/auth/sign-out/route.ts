import { type NextRequest, NextResponse } from "next/server";
import { getControlSiteUrl, supabaseCookieOptions } from "@/lib/supabase/config";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { hasTrustedMutationOrigin } from "@/lib/trusted-origin";

function isControlAuthCookie(name: string) {
  const baseName = supabaseCookieOptions.name;
  return name === baseName || name.startsWith(`${baseName}.`) || name.startsWith(`${baseName}-`);
}

function reportSignOutFailure(error: unknown) {
  const candidate = error && typeof error === "object" ? (error as Record<string, unknown>) : {};
  console.error("[avenix-control:sign-out]", {
    code: typeof candidate.code === "string" ? candidate.code.slice(0, 80) : undefined,
    name: typeof candidate.name === "string" ? candidate.name.slice(0, 80) : undefined,
    status: typeof candidate.status === "number" ? candidate.status : undefined,
  });
}

function isLocalDevelopmentOrigin(url: URL) {
  return (
    process.env.NODE_ENV !== "production" &&
    url.protocol === "http:" &&
    (url.hostname === "localhost" || url.hostname === "127.0.0.1")
  );
}

async function hasTrustedSignOutOrigin(request: NextRequest) {
  if (await hasTrustedMutationOrigin()) return true;

  const configuredUrl = getControlSiteUrl();
  if (!configuredUrl) return false;
  const originHeader = request.headers.get("origin");
  if (originHeader === null) {
    return (
      request.headers.get("sec-fetch-site") === "same-origin" &&
      request.nextUrl.origin === configuredUrl.origin
    );
  }

  if (!isLocalDevelopmentOrigin(configuredUrl)) return false;
  try {
    const candidate = new URL(originHeader);
    return isLocalDevelopmentOrigin(candidate) && candidate.port === configuredUrl.port;
  } catch {
    return false;
  }
}

export async function POST(request: NextRequest) {
  if (!(await hasTrustedSignOutOrigin(request))) return new NextResponse(null, { status: 403 });

  try {
    const supabase = await createSupabaseServerClient();
    const { error } = await supabase.auth.signOut({ scope: "local" });
    if (error) reportSignOutFailure(error);
  } catch (error) {
    reportSignOutFailure(error);
  }

  const response = NextResponse.redirect(new URL("/login", request.url), 303);
  for (const cookie of request.cookies.getAll()) {
    if (!isControlAuthCookie(cookie.name)) continue;
    response.cookies.set({
      ...supabaseCookieOptions,
      name: cookie.name,
      value: "",
      expires: new Date(0),
      maxAge: 0,
    });
  }
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}
