import type { Metadata } from "next";
import { CaseActionPanel } from "@/app/properties/[id]/case-action-panel";
import { ControlShell } from "@/components/control-shell";
import { getControlProperty, requireOperator } from "@/lib/control-plane";
import { isOwnerDeliveryConfigured } from "@/lib/owner-invitation-delivery";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Client property" };

const accessLabels: Record<string, string> = {
  not_configured: "Owner not invited",
  delivery_pending: "Delivery pending",
  awaiting_owner: "Owner acceptance pending",
  active: "Owner active",
  needs_attention: "Needs review",
};

export default async function PropertyPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ updated?: string }>;
}) {
  const { operator, supabase } = await requireOperator();
  const property = await getControlProperty(supabase, (await params).id);
  const wasUpdated = (await searchParams).updated === "1";

  return (
    <ControlShell operator={operator}>
      <main className="page-content case-page" id="main-content">
        <header className="case-header">
          <div>
            <a className="back-link" href="/">
              ← Properties
            </a>
            <p className="eyebrow">Client property</p>
            <h1>{property.propertyName}</h1>
            <p>
              {property.organizationName} · {property.city}
            </p>
          </div>
          <div className="case-header-actions">
            {property.lifecycleStatus === "onboarding" ? (
              <a className="secondary-button" href={`/properties/${property.propertyId}/edit`}>
                Edit property
              </a>
            ) : null}
            <span className="stage-label" data-state={property.ownerAccessStatus}>
              {accessLabels[property.ownerAccessStatus] ?? "Controlled state"}
            </span>
          </div>
        </header>

        {wasUpdated ? (
          <div className="success-summary" role="status">
            <strong>Property updated</strong>
            <p>The corrected facts and unit basis are now recorded in the audit trail.</p>
          </div>
        ) : null}

        <div className="case-grid">
          <div className="case-record">
            <section aria-labelledby="facts-heading">
              <header>
                <h2 id="facts-heading">Recorded facts</h2>
                <p>Operator and command provenance are retained in the audit trail.</p>
              </header>
              <dl className="fact-list">
                <div>
                  <dt>Property</dt>
                  <dd>{property.propertyName}</dd>
                </div>
                <div>
                  <dt>Company</dt>
                  <dd>{property.organizationName}</dd>
                </div>
                <div>
                  <dt>Location</dt>
                  <dd>
                    {property.city}, {property.countryCode}
                  </dd>
                </div>
                <div>
                  <dt>Time zone</dt>
                  <dd>{property.timezoneName ?? "Not confirmed"}</dd>
                </div>
                <div>
                  <dt>Subscription basis</dt>
                  <dd>{property.declaredUnitCount} units</dd>
                </div>
                <div>
                  <dt>Facts received on</dt>
                  <dd>
                    <time dateTime={property.assertedOn}>{property.assertedOn}</time>
                  </dd>
                </div>
              </dl>
            </section>

            <section aria-labelledby="categories-heading">
              <header>
                <h2 id="categories-heading">Declared categories</h2>
                <p>Each sellable room or suite counts once toward the current unit basis.</p>
              </header>
              <div className="table-scroll">
                <table className="category-table">
                  <thead>
                    <tr>
                      <th>Category</th>
                      <th>Internal key</th>
                      <th>Units</th>
                    </tr>
                  </thead>
                  <tbody>
                    {property.categoryDeclarations.map((category) => (
                      <tr key={category.externalKey}>
                        <th scope="row">{category.displayName}</th>
                        <td>
                          <code>{category.externalKey}</code>
                        </td>
                        <td>{category.declaredUnitCount}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </section>

            <section aria-labelledby="access-boundary-heading">
              <header>
                <h2 id="access-boundary-heading">Access boundary</h2>
              </header>
              <dl className="fact-list">
                <div>
                  <dt>Platform access</dt>
                  <dd>Onboarding metadata only</dd>
                </div>
                <div>
                  <dt>Hotel operations</dt>
                  <dd>Not accessible from Control</dd>
                </div>
                <div>
                  <dt>Capacity changes after activation</dt>
                  <dd>Owner-managed in the property PMS</dd>
                </div>
                <div>
                  <dt>Owner access</dt>
                  <dd>{accessLabels[property.ownerAccessStatus]}</dd>
                </div>
              </dl>
            </section>
          </div>

          <aside>
            <CaseActionPanel
              ownerDeliveryConfigured={isOwnerDeliveryConfigured()}
              property={property}
              requestId={crypto.randomUUID()}
            />
          </aside>
        </div>
      </main>
    </ControlShell>
  );
}
