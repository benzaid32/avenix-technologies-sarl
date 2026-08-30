import type { Metadata } from "next";
import { ControlShell } from "@/components/control-shell";
import { requireOperator } from "@/lib/control-plane";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Control audit" };

export default async function AuditPage() {
  const { operator } = await requireOperator();

  return (
    <ControlShell operator={operator}>
      <main className="page-content" id="main-content">
        <header className="page-header">
          <div>
            <p className="eyebrow">Control journal</p>
            <h1>Audit</h1>
            <p>
              Control commands are recorded in an append-only journal. Detailed reading remains
              unavailable until its filtering and export have been independently verified.
            </p>
          </div>
        </header>
        <section className="empty-state" aria-labelledby="audit-unavailable">
          <h2 id="audit-unavailable">Audit view unavailable</h2>
          <p>
            Use the property registry for client-access work. This unavailable view does not disable
            event recording.
          </p>
        </section>
      </main>
    </ControlShell>
  );
}
