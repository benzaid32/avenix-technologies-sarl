import type { Metadata } from "next";
import { AppShell } from "@/components/app-shell";
import { CalendarWorkspace } from "@/components/calendar-workspace";
import { PmsLoadFailure } from "@/components/pms-load-failure";
import { requireAuthorizedPageWorkspace } from "@/lib/authorized-page";
import { addDays, resolvePmsWorkspace, todayInCasablanca } from "@/lib/pms";
import { isIsoDate } from "@/lib/pms-model";

export const metadata: Metadata = { title: "Calendrier" };
export const dynamic = "force-dynamic";

export default async function CalendarPage({
  searchParams,
}: {
  searchParams: Promise<{ start?: string | string[]; days?: string | string[] }>;
}) {
  const authorized = await requireAuthorizedPageWorkspace();
  const params = await searchParams;
  const requestedStart = typeof params.start === "string" ? params.start : undefined;
  const rangeStart = isIsoDate(requestedStart) ? requestedStart : todayInCasablanca();
  const requestedDays = typeof params.days === "string" ? Number(params.days) : 14;
  const days = [7, 14, 28].includes(requestedDays) ? requestedDays : 14;
  const rangeEnd = addDays(rangeStart, days);
  const operations = await resolvePmsWorkspace(authorized, rangeStart, rangeEnd);

  return (
    <AppShell
      active="calendar"
      canManageReception={authorized.actor.canManageReception}
      property={authorized.snapshot.property}
      provenance={authorized.snapshot.provenance}
    >
      {operations.status === "ready" ? (
        <CalendarWorkspace
          rangeEnd={rangeEnd}
          rangeStart={rangeStart}
          workspace={operations.workspace}
        />
      ) : (
        <div className="page-canvas">
          <PmsLoadFailure />
        </div>
      )}
    </AppShell>
  );
}
