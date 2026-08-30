import "server-only";

import { headers } from "next/headers";
import { getControlSiteUrl } from "@/lib/supabase/config";

export async function hasTrustedMutationOrigin() {
  const siteUrl = getControlSiteUrl();
  if (!siteUrl) return false;

  const requestHeaders = await headers();
  return requestHeaders.get("origin") === siteUrl.origin;
}
