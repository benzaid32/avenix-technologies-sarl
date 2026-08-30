import { ControlShell } from "@/components/control-shell";
import { PropertyWorkQueue } from "@/components/property-work-queue";
import { listControlProperties, requireOperator } from "@/lib/control-plane";

export const dynamic = "force-dynamic";

export default async function PropertiesPage() {
  const { operator, supabase } = await requireOperator();
  const properties = await listControlProperties(supabase);

  return (
    <ControlShell operator={operator}>
      <PropertyWorkQueue properties={properties} />
    </ControlShell>
  );
}
