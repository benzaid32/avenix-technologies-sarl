import { BedDouble, LockKeyhole, Wrench } from "lucide-react";
import type { Metadata } from "next";
import { AppShell } from "@/components/app-shell";
import {
  CreateUnitBlockForm,
  InventoryConfigurationForm,
  PropertyActivationForm,
  ReleaseUnitBlockForm,
  UnitStatusForm,
} from "@/components/pms-forms";
import { PmsLoadFailure } from "@/components/pms-load-failure";
import { requireAuthorizedPageWorkspace } from "@/lib/authorized-page";
import { addDays, hasPmsPermission, resolvePmsWorkspace, todayInCasablanca } from "@/lib/pms";
import {
  isConfiguredUnit,
  type PmsUnitBlock,
  type PmsWorkspace,
  unitBlockReasonLabel,
  unitStatusLabel,
} from "@/lib/pms-model";

export const metadata: Metadata = { title: "Chambres" };
export const dynamic = "force-dynamic";

export default async function InventoryPage() {
  const authorized = await requireAuthorizedPageWorkspace();
  const start = todayInCasablanca();
  const operations = await resolvePmsWorkspace(authorized, start, addDays(start, 366));
  const canConfigure = hasPmsPermission(authorized, "pms.inventory.configure");
  const canManageStatus = hasPmsPermission(authorized, "pms.unit_status.manage");
  const canManageBlocks = hasPmsPermission(authorized, "pms.unit_block.manage");

  return (
    <AppShell
      active="inventory"
      canManageReception={authorized.actor.canManageReception}
      property={authorized.snapshot.property}
      provenance={authorized.snapshot.provenance}
    >
      <div className="page-canvas inventory-page">
        <header className="page-heading">
          <div>
            <p className="eyebrow">Inventaire physique</p>
            <h1>Chambres</h1>
            <p className="page-lead">
              Noms exacts, état de préparation et indisponibilités de chaque unité.
            </p>
          </div>
          {authorized.actor.canManageReception ? (
            <a className="pms-button" href="/inventory/add">
              Ajouter des hébergements
            </a>
          ) : null}
        </header>

        {operations.status !== "ready" ? (
          <PmsLoadFailure />
        ) : (
          <InventoryContent
            canConfigure={canConfigure}
            canManageBlocks={canManageBlocks}
            canManageStatus={canManageStatus}
            operations={operations.workspace}
          />
        )}
      </div>
    </AppShell>
  );
}

function InventoryContent({
  canConfigure,
  canManageBlocks,
  canManageStatus,
  operations,
}: {
  canConfigure: boolean;
  canManageBlocks: boolean;
  canManageStatus: boolean;
  operations: PmsWorkspace;
}) {
  const configuredUnits = operations.units.filter(isConfiguredUnit);
  const isExact =
    configuredUnits.length ===
    operations.categories.reduce((sum, category) => sum + category.declaredUnitCount, 0);
  const activeBlocks = operations.allocations.filter(
    (allocation): allocation is PmsUnitBlock =>
      allocation.kind === "block" && allocation.status === "blocked",
  );
  const unitById = new Map(configuredUnits.map((unit) => [unit.id, unit]));

  return (
    <>
      <section
        className="workspace-section inventory-reconciliation"
        aria-labelledby="inventory-reconciliation-title"
      >
        <header className="section-heading">
          <div>
            <p className="eyebrow">Réconciliation obligatoire</p>
            <h2 id="inventory-reconciliation-title">
              {operations.categories
                .map((category) => `${category.declaredUnitCount} ${category.displayName}`)
                .join(" + ")}{" "}
              ={" "}
              {operations.categories.reduce((sum, category) => sum + category.declaredUnitCount, 0)}
            </h2>
          </div>
          <BedDouble aria-hidden="true" size={22} />
        </header>
        <p className="section-note">
          La base refuse toute liste partielle, tout doublon et toute répartition différente de la
          capacité déclarée.
        </p>
        {canConfigure ? (
          <InventoryConfigurationForm categories={operations.categories} units={operations.units} />
        ) : (
          <p className="permission-note">
            Seul le propriétaire peut remplacer la liste exacte des chambres.
          </p>
        )}
      </section>

      <section
        className="workspace-section room-status-section"
        aria-labelledby="room-status-title"
      >
        <header className="section-heading">
          <div>
            <p className="eyebrow">Préparation</p>
            <h2 id="room-status-title">État des chambres</h2>
          </div>
          <Wrench aria-hidden="true" size={21} />
        </header>
        {!isExact ? (
          <div className="honest-empty-state">
            <h3>Aucune chambre configurée</h3>
            <p>
              Enregistrez d’abord la liste exacte ci-dessus. Aucun nom de chambre n’est généré
              automatiquement.
            </p>
          </div>
        ) : (
          <ul className="room-status-list">
            {configuredUnits.map((unit) => (
              <li key={unit.id}>
                <div>
                  <strong dir="auto">{unit.displayLabel}</strong>
                  <small>{unitStatusLabel(unit.operationalStatus)}</small>
                </div>
                {canManageStatus ? <UnitStatusForm unit={unit} /> : null}
              </li>
            ))}
          </ul>
        )}
      </section>

      <div className="inventory-secondary-grid">
        <section className="workspace-section" aria-labelledby="block-title">
          <header className="section-heading">
            <div>
              <p className="eyebrow">Hors vente</p>
              <h2 id="block-title">Indisponibilités</h2>
            </div>
          </header>
          {activeBlocks.length === 0 ? (
            <p className="honest-inline-empty">
              Aucune indisponibilité active dans la période chargée.
            </p>
          ) : (
            <ul className="block-list">
              {activeBlocks.map((block) => (
                <li key={block.id}>
                  <div>
                    <strong>
                      {unitById.get(block.unitId)?.displayLabel ?? "Unité inaccessible"}
                    </strong>
                    <span>
                      {block.startDate} → {block.endDate}
                    </span>
                    <small>{unitBlockReasonLabel(block.reasonCode)}</small>
                  </div>
                  {canManageBlocks ? <ReleaseUnitBlockForm block={block} /> : null}
                </li>
              ))}
            </ul>
          )}
          {canManageBlocks && configuredUnits.length > 0 ? (
            <CreateUnitBlockForm units={configuredUnits} />
          ) : null}
        </section>

        <section className="workspace-section activation-panel" aria-labelledby="activation-title">
          <header className="section-heading">
            <div>
              <p className="eyebrow">Mise en service</p>
              <h2 id="activation-title">Activation de l’établissement</h2>
            </div>
            <LockKeyhole aria-hidden="true" size={21} />
          </header>
          {operations.property.lifecycleStatus === "active" ? (
            <div className="verified-panel">
              <strong>Établissement actif</strong>
              <span>Fuseau : {operations.property.timezoneName ?? "non disponible"}</span>
            </div>
          ) : canConfigure && isExact ? (
            <PropertyActivationForm />
          ) : (
            <p className="honest-inline-empty">
              L’activation exige la liste exacte des chambres et l’autorisation du propriétaire.
            </p>
          )}
          <p className="scope-exclusion">
            Les pièces d’identité brutes, exports STDN et champs de facturation fiscale ne sont pas
            activés dans ce périmètre.
          </p>
        </section>
      </div>
    </>
  );
}
