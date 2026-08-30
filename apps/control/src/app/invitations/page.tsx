import type { Metadata } from "next";
import { ControlShell } from "@/components/control-shell";
import { PropertyWorkQueue } from "@/components/property-work-queue";
import { listControlProperties, requireOperator } from "@/lib/control-plane";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Owner invitations" };

export default async function InvitationsPage() {
  const { operator, supabase } = await requireOperator();
  const properties = (await listControlProperties(supabase)).filter((property) =>
    ["delivery_pending", "awaiting_owner", "needs_attention"].includes(property.ownerAccessStatus),
  );

  return (
    <ControlShell operator={operator}>
      <PropertyWorkQueue
        properties={properties}
        description="Owner invitations awaiting delivery or acceptance. Recipient email addresses are never displayed in this queue."
        eyebrow="Owner access"
        heading="Invitations"
      />
    </ControlShell>
  );
}
