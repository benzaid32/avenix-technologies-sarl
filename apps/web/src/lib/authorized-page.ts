import "server-only";

import { redirect } from "next/navigation";
import { resolveAuthorizedWorkspace } from "@/lib/property-workspace";

export async function requireAuthorizedPageWorkspace() {
  const resolution = await resolveAuthorizedWorkspace();

  if (resolution.status === "mfa_required") {
    redirect("/mfa");
  }

  if (resolution.status === "no_access" || resolution.status === "multiple_properties") {
    redirect("/access-pending");
  }

  if (resolution.status !== "authorized") {
    redirect("/service-unavailable");
  }

  return resolution.workspace;
}
