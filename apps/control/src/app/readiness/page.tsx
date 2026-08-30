import type { Metadata } from "next";
import { ControlShell } from "@/components/control-shell";
import { PropertyWorkQueue } from "@/components/property-work-queue";
import { listControlProperties, requireOperator } from "@/lib/control-plane";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Pilot readiness" };

export default async function ReadinessPage() {
  const { operator, supabase } = await requireOperator();
  const properties = await listControlProperties(supabase);

  return (
    <ControlShell operator={operator}>
      <PropertyWorkQueue
        properties={properties}
        description="Open a property to review its verified facts and current owner-access state. This is not a launch or compliance approval."
        eyebrow="Pre-pilot controls"
        heading="Readiness"
      />
    </ControlShell>
  );
}
