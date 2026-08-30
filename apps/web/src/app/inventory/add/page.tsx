import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { CapacityExpansionForm } from "@/app/inventory/add/capacity-expansion-form";
import { AppShell } from "@/components/app-shell";
import { requireAuthorizedPageWorkspace } from "@/lib/authorized-page";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export const metadata: Metadata = { title: "Ajouter des hébergements" };
export const dynamic = "force-dynamic";

export default async function CapacityExpansionPage({
  searchParams,
}: {
  searchParams: Promise<{ added?: string }>;
}) {
  const authorized = await requireAuthorizedPageWorkspace();
  if (!authorized.actor.canManageReception) redirect("/inventory");

  const supabase = await createSupabaseServerClient();
  const { data: property, error } = await supabase
    .from("properties")
    .select("lifecycle_status")
    .eq("organization_id", authorized.snapshot.property.organizationId)
    .eq("id", authorized.snapshot.property.id)
    .maybeSingle();

  if (error) redirect("/service-unavailable");
  if (property?.lifecycle_status !== "active") redirect("/inventory");

  const added = Number((await searchParams).added);
  const addedCount = Number.isSafeInteger(added) && added > 0 && added <= 100 ? added : null;

  return (
    <AppShell
      active="inventory"
      canManageReception={authorized.actor.canManageReception}
      property={authorized.snapshot.property}
      provenance={authorized.snapshot.provenance}
    >
      <main className="page-canvas capacity-change-page" id="main-content">
        <header className="page-heading">
          <div>
            <a className="pms-back-link" href="/inventory">
              ← Chambres
            </a>
            <p className="eyebrow">Inventaire physique</p>
            <h1>Ajouter des hébergements</h1>
            <p className="page-lead">
              Ajoutez uniquement les nouvelles chambres ou suites avec le nom exact utilisé par
              l’équipe.
            </p>
          </div>
        </header>

        {addedCount ? (
          <div className="pms-success-summary" role="status">
            <strong>Capacité mise à jour</strong>
            <p>
              {addedCount} {addedCount === 1 ? "unité a été ajoutée" : "unités ont été ajoutées"} à
              l’inventaire et à la base d’abonnement.
            </p>
          </div>
        ) : null}

        <CapacityExpansionForm
          categories={authorized.snapshot.property.inventory.categories}
          currentTotal={authorized.snapshot.property.inventory.total}
          requestId={crypto.randomUUID()}
        />
      </main>
    </AppShell>
  );
}
