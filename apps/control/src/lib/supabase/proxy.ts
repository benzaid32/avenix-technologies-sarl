import { createServerClient } from "@supabase/ssr";
import { type NextRequest, NextResponse } from "next/server";
import { getSupabasePublicConfig, supabaseCookieOptions } from "@/lib/supabase/config";

const publicPaths = new Set([
  "/login",
  "/forgot-password",
  "/auth/callback",
  "/auth/sign-out",
  "/mfa",
  "/service-unavailable",
  "/access-denied",
]);

function isPublicPath(pathname: string) {
  return publicPaths.has(pathname);
}

type CookieToSet = {
  name: string;
  value: string;
  options: Parameters<NextResponse["cookies"]["set"]>[2];
};

function createContentSecurityPolicy(nonce: string) {
  const isDevelopment = process.env.NODE_ENV === "development";

  return [
    "default-src 'self'",
    `script-src 'self' 'nonce-${nonce}' 'strict-dynamic'${isDevelopment ? " 'unsafe-eval'" : ""}`,
    `style-src 'self' ${isDevelopment ? "'unsafe-inline'" : `'nonce-${nonce}'`}`,
    "img-src 'self' data:",
    "font-src 'self'",
    "connect-src 'self' https://challenges.cloudflare.com",
    "frame-src https://challenges.cloudflare.com",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
    "script-src-attr 'none'",
    ...(isDevelopment ? [] : ["upgrade-insecure-requests"]),
  ].join("; ");
}

function redirect(
  request: NextRequest,
  pathname: string,
  cookiesToCopy: readonly CookieToSet[],
  contentSecurityPolicy: string,
) {
  const url = request.nextUrl.clone();
  url.pathname = pathname;
  url.search = "";
  const status = request.method === "GET" || request.method === "HEAD" ? 307 : 303;
  const response = NextResponse.redirect(url, status);

  for (const { name, value, options } of cookiesToCopy) {
    if (options) {
      response.cookies.set(name, value, options);
    } else {
      response.cookies.set(name, value);
    }
  }

  response.headers.set("Content-Security-Policy", contentSecurityPolicy);
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}

export async function updateControlSession(request: NextRequest) {
  const nonce = Buffer.from(crypto.randomUUID()).toString("base64");
  const contentSecurityPolicy = createContentSecurityPolicy(nonce);
  const requestHeaders = new Headers(request.headers);
  requestHeaders.set("x-nonce", nonce);
  requestHeaders.set("Content-Security-Policy", contentSecurityPolicy);

  const pathname = request.nextUrl.pathname;
  const config = getSupabasePublicConfig();

  if (!config) {
    if (!isPublicPath(pathname)) {
      return redirect(request, "/service-unavailable", [], contentSecurityPolicy);
    }

    const unavailableResponse = NextResponse.next({ request: { headers: requestHeaders } });
    unavailableResponse.headers.set("Content-Security-Policy", contentSecurityPolicy);
    unavailableResponse.headers.set("Cache-Control", "private, no-store");
    return unavailableResponse;
  }

  let response = NextResponse.next({ request: { headers: requestHeaders } });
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
        response = NextResponse.next({ request: { headers: requestHeaders } });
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
  const isSignedIn = !error && typeof data?.claims?.sub === "string";

  if (!isSignedIn && !isPublicPath(pathname)) {
    return redirect(request, "/login", refreshedCookies, contentSecurityPolicy);
  }

  if (isSignedIn && pathname === "/login") {
    return redirect(request, "/", refreshedCookies, contentSecurityPolicy);
  }

  response.headers.set("Content-Security-Policy", contentSecurityPolicy);
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}
