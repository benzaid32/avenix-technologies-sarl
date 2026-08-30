import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { EditPropertyForm } from "@/app/properties/[id]/edit/edit-property-form";
import { ControlShell } from "@/components/control-shell";
import { getControlProperty, requireOperator } from "@/lib/control-plane";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Edit property" };

export default async function EditPropertyPage({ params }: { params: Promise<{ id: string }> }) {
  const { operator, supabase } = await requireOperator();
  const property = await getControlProperty(supabase, (await params).id);

  if (property.lifecycleStatus !== "onboarding") {
    redirect(`/properties/${property.propertyId}`);
  }
  if (!operator.recentTotp) {
    const returnTo = `/properties/${property.propertyId}/edit`;
    redirect(`/mfa?returnTo=${encodeURIComponent(returnTo)}`);
  }

  return (
    <ControlShell operator={operator}>
      <main className="page-content form-page" id="main-content">
        <header className="form-page-header">
          <a className="back-link" href={`/properties/${property.propertyId}`}>
            ← {property.propertyName}
          </a>
          <p className="eyebrow">Client registry</p>
          <h1>Edit property</h1>
          <p>
            Correct onboarding facts before hotel operations begin. The command is atomic and
            recorded in the Control audit trail.
          </p>
        </header>
        <EditPropertyForm property={property} requestId={crypto.randomUUID()} />
      </main>
    </ControlShell>
  );
}
