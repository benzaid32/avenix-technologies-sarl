import { type NextRequest, NextResponse } from "next/server";
import { getControlSiteUrl } from "@/lib/supabase/config";
import { createSupabaseServerClient } from "@/lib/supabase/server";

function loginRedirect(siteUrl: URL) {
  return NextResponse.redirect(new URL("/login?recovery=invalid", siteUrl), 303);
}

export async function GET(request: NextRequest) {
  const siteUrl = getControlSiteUrl();
  if (!siteUrl || request.nextUrl.origin !== siteUrl.origin) {
    return new NextResponse("Service unavailable", {
      status: 503,
      headers: {
        "Cache-Control": "private, no-store",
        "Content-Type": "text/plain; charset=utf-8",
      },
    });
  }

  const code = request.nextUrl.searchParams.get("code");
  const flow = request.nextUrl.searchParams.get("flow");
  if (!code || code.length > 2048 || flow !== "recovery") return loginRedirect(siteUrl);

  const supabase = await createSupabaseServerClient();
  const { error } = await supabase.auth.exchangeCodeForSession(code);
  if (error) return loginRedirect(siteUrl);

  const { data: eligibility, error: eligibilityError } = await supabase.rpc(
    "control_recovery_identity_is_owner",
  );
  if (eligibilityError || eligibility !== true) {
    await supabase.auth.signOut({ scope: "local" });
    return loginRedirect(siteUrl);
  }

  return NextResponse.redirect(new URL("/mfa?recovery=1", siteUrl), 303);
}
