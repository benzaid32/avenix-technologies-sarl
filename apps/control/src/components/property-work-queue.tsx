import { ArrowRight, Plus } from "lucide-react";
import type { ControlPropertySummary } from "@/lib/control-plane";

const accessLabels: Record<string, string> = {
  not_configured: "Owner not invited",
  delivery_pending: "Delivery pending",
  awaiting_owner: "Owner acceptance pending",
  active: "Owner active",
  needs_attention: "Needs review",
};

function formatDate(value: string) {
  return new Intl.DateTimeFormat("en-GB", {
    dateStyle: "medium",
    timeStyle: "short",
    timeZone: "Africa/Casablanca",
  }).format(new Date(value));
}

export function PropertyWorkQueue({
  properties,
  description = "Client access and verified onboarding facts. Hotel operational data never appears here.",
  eyebrow = "Client registry",
  heading = "Properties",
}: {
  properties: readonly ControlPropertySummary[];
  description?: string;
  eyebrow?: string;
  heading?: string;
}) {
  return (
    <main id="main-content" className="page-content">
      <header className="page-header">
        <div>
          <p className="eyebrow">{eyebrow}</p>
          <h1>{heading}</h1>
          <p>{description}</p>
        </div>
        <a className="primary-button" href="/properties/new">
          <Plus aria-hidden="true" size={17} />
          Add property
        </a>
      </header>
      {properties.length === 0 ? (
        <section className="empty-state" aria-labelledby="empty-title">
          <h2 id="empty-title">No client properties</h2>
          <p>A property appears only after its verified tenant shell exists in the database.</p>
          <a href="/properties/new">Add the first property</a>
        </section>
      ) : (
        <div className="table-scroll">
          <table className="property-table">
            <thead>
              <tr>
                <th>Property</th>
                <th>Location</th>
                <th>Capacity</th>
                <th>Owner access</th>
                <th>Updated</th>
                <th>
                  <span className="sr-only">Open</span>
                </th>
              </tr>
            </thead>
            <tbody>
              {properties.map((property) => (
                <tr key={property.propertyId}>
                  <th scope="row">
                    <strong>{property.propertyName}</strong>
                    <span>{property.organizationName}</span>
                  </th>
                  <td>
                    {property.city}, {property.countryCode}
                  </td>
                  <td>{property.declaredUnitCount} units</td>
                  <td>
                    <span className="stage-label" data-state={property.ownerAccessStatus}>
                      {accessLabels[property.ownerAccessStatus] ?? "Needs review"}
                    </span>
                  </td>
                  <td>
                    <time dateTime={property.updatedAt}>{formatDate(property.updatedAt)}</time>
                  </td>
                  <td>
                    <a
                      className="row-link"
                      href={`/properties/${property.propertyId}`}
                      aria-label={`Open ${property.propertyName}`}
                    >
                      <ArrowRight aria-hidden="true" size={17} />
                    </a>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </main>
  );
}
