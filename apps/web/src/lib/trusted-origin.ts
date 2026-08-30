import "server-only";

import { headers } from "next/headers";
import { getAvenixSiteUrl } from "@/lib/supabase/config";

export async function hasTrustedMutationOrigin() {
  const siteUrl = getAvenixSiteUrl();

  if (!siteUrl) {
    return false;
  }

  const requestHeaders = await headers();
  const origin = requestHeaders.get("origin");

  return origin === siteUrl.origin;
}
