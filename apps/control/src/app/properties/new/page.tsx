import type { Metadata } from "next";
import { NewPropertyForm } from "@/app/properties/new/new-property-form";
import { ControlShell } from "@/components/control-shell";
import { requireOperator } from "@/lib/control-plane";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Add property" };

function todayInCasablanca() {
  const parts = new Intl.DateTimeFormat("en", {
    day: "2-digit",
    month: "2-digit",
    timeZone: "Africa/Casablanca",
    year: "numeric",
  }).formatToParts(new Date());
  const value = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((part) => part.type === type)?.value ?? "";
  return `${value("year")}-${value("month")}-${value("day")}`;
}

export default async function NewPropertyPage() {
  const { operator } = await requireOperator();

  return (
    <ControlShell operator={operator}>
      <main className="page-content form-page" id="main-content">
        <header className="form-page-header">
          <a className="back-link" href="/">
            ← Properties
          </a>
          <p className="eyebrow">Client registry</p>
          <h1>Add property</h1>
          <p>
            Record only customer-supplied onboarding facts. After creation, review the property and
            invite its owner as a separate controlled action.
          </p>
        </header>
        <NewPropertyForm currentDate={todayInCasablanca()} requestId={crypto.randomUUID()} />
      </main>
    </ControlShell>
  );
}
