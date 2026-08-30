import { AppShell } from "@/components/app-shell";
import { PmsLoadFailure } from "@/components/pms-load-failure";
import { TodayDashboard } from "@/components/today-dashboard";
import { requireAuthorizedPageWorkspace } from "@/lib/authorized-page";
import { addDays, resolvePmsWorkspace, todayInCasablanca } from "@/lib/pms";

export const dynamic = "force-dynamic";

export default async function TodayPage() {
  const authorized = await requireAuthorizedPageWorkspace();
  const today = todayInCasablanca();
  const operations = await resolvePmsWorkspace(authorized, addDays(today, -1), addDays(today, 1));

  return (
    <AppShell
      active="today"
      canManageReception={authorized.actor.canManageReception}
      property={authorized.snapshot.property}
      provenance={authorized.snapshot.provenance}
    >
      {operations.status === "ready" ? (
        <TodayDashboard today={today} workspace={operations.workspace} />
      ) : (
        <div className="page-canvas">
          <PmsLoadFailure />
        </div>
      )}
    </AppShell>
  );
}
