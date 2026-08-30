import { createServerClient } from "@supabase/ssr";
import { type NextRequest, NextResponse } from "next/server";
import { getSupabasePublicConfig, supabaseCookieOptions } from "@/lib/supabase/config";

const publicPaths = new Set([
  "/login",
  "/forgot-password",
  "/accept-invite",
  "/auth/confirm",
  "/service-unavailable",
]);

function isPublicPath(pathname: string) {
  return publicPaths.has(pathname);
}

type CookieToSet = {
  name: string;
  value: string;
  options: Parameters<NextResponse["cookies"]["set"]>[2];
};

function redirect(
  request: NextRequest,
  pathname: string,
  reason?: string,
  cookiesToCopy: readonly CookieToSet[] = [],
  contentSecurityPolicy?: string,
) {
  const url = request.nextUrl.clone();
  url.pathname = pathname;
  url.search = "";

  if (reason) {
    url.searchParams.set("reason", reason);
  }

  const status = request.method === "GET" || request.method === "HEAD" ? 307 : 303;
  const result = NextResponse.redirect(url, status);

  for (const { name, value, options } of cookiesToCopy) {
    if (options) {
      result.cookies.set(name, value, options);
    } else {
      result.cookies.set(name, value);
    }
  }

  result.headers.set("Cache-Control", "private, no-store");

  if (contentSecurityPolicy) {
    result.headers.set("Content-Security-Policy", contentSecurityPolicy);
  }

  return result;
}

function createContentSecurityPolicy(nonce: string) {
  const isDevelopment = process.env.NODE_ENV === "development";

  return [
    "default-src 'self'",
    `script-src 'self' 'nonce-${nonce}' 'strict-dynamic'${isDevelopment ? " 'unsafe-eval'" : ""}`,
    `style-src 'self' ${isDevelopment ? "'unsafe-inline'" : `'nonce-${nonce}'`}`,
    "img-src 'self' data: blob:",
    "font-src 'self'",
    "connect-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
    "script-src-attr 'none'",
    ...(isDevelopment ? [] : ["upgrade-insecure-requests"]),
  ].join("; ");
}

function applyContentSecurityPolicy(response: NextResponse, contentSecurityPolicy: string) {
  response.headers.set("Content-Security-Policy", contentSecurityPolicy);
  return response;
}

export async function updateSupabaseSession(request: NextRequest) {
  const nonce = Buffer.from(crypto.randomUUID()).toString("base64");
  const contentSecurityPolicy = createContentSecurityPolicy(nonce);
  const requestHeaders = new Headers(request.headers);
  requestHeaders.set("x-nonce", nonce);
  requestHeaders.set("Content-Security-Policy", contentSecurityPolicy);

  const config = getSupabasePublicConfig();
  const pathname = request.nextUrl.pathname;

  if (!config) {
    return isPublicPath(pathname)
      ? applyContentSecurityPolicy(
          NextResponse.next({ request: { headers: requestHeaders } }),
          contentSecurityPolicy,
        )
      : redirect(request, "/login", "service_unavailable", [], contentSecurityPolicy);
  }

  let response = applyContentSecurityPolicy(
    NextResponse.next({ request: { headers: requestHeaders } }),
    contentSecurityPolicy,
  );
  let refreshedCookies: CookieToSet[] = [];
  const supabase = createServerClient(config.url, config.publishableKey, {
    cookieOptions: supabaseCookieOptions,
    cookies: {
      getAll() {
        return request.cookies.getAll();
      },
      setAll(cookiesToSet, headersToSet) {
        refreshedCookies = cookiesToSet;

        for (const { name, value } of cookiesToSet) {
          request.cookies.set(name, value);
        }

        response = applyContentSecurityPolicy(
          NextResponse.next({ request: { headers: requestHeaders } }),
          contentSecurityPolicy,
        );

        for (const { name, value, options } of cookiesToSet) {
          response.cookies.set(name, value, options);
        }

        for (const [name, value] of Object.entries(headersToSet)) {
          response.headers.set(name, value);
        }
      },
    },
  });

  const { data, error } = await supabase.auth.getClaims();
  const hasVerifiedIdentity = !error && typeof data?.claims?.sub === "string";

  if (!hasVerifiedIdentity && !isPublicPath(pathname)) {
    return redirect(
      request,
      "/login",
      "authentication_required",
      refreshedCookies,
      contentSecurityPolicy,
    );
  }

  if (hasVerifiedIdentity && (pathname === "/login" || pathname === "/forgot-password")) {
    return redirect(request, "/", undefined, refreshedCookies, contentSecurityPolicy);
  }

  response.headers.set("Cache-Control", "private, no-store");
  return response;
}
