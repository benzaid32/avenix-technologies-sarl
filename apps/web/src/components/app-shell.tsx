import {
  BedDouble,
  Building2,
  CalendarDays,
  CheckCircle2,
  ClipboardList,
  FileClock,
  House,
  LogOut,
  UserRound,
  Users,
} from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import { BrandLockup } from "@/components/brand-lockup";
import type { PropertyWorkspaceSnapshot } from "@/lib/property-workspace";

const navigation = [
  { key: "today", href: "/", label: "Aujourd’hui", icon: House },
  {
    key: "calendar",
    href: "/calendar",
    label: "Calendrier",
    icon: CalendarDays,
  },
  { key: "reservations", href: "/reservations", label: "Réservations", icon: ClipboardList },
  { key: "guests", href: "/guests", label: "Voyageurs", icon: UserRound },
  { key: "inventory", href: "/inventory", label: "Chambres", icon: BedDouble },
  { key: "team", href: "/team", label: "Équipe", icon: Users },
] as const;

type AppShellProps = {
  active: (typeof navigation)[number]["key"];
  canManageReception: boolean;
  property: PropertyWorkspaceSnapshot["property"];
  provenance: PropertyWorkspaceSnapshot["provenance"];
  children: ReactNode;
};

export function AppShell({
  active,
  canManageReception,
  property,
  provenance,
  children,
}: AppShellProps) {
  const visibleNavigation = canManageReception
    ? navigation
    : navigation.filter((item) => item.key !== "team");

  return (
    <div className="app-shell">
      <a className="skip-link" href="#main-content">
        Aller au contenu principal
      </a>

      <aside className="side-nav" aria-label="Navigation principale">
        <Link className="wordmark" href="/" aria-label="Avenix Desk, accueil">
          <BrandLockup preload />
        </Link>

        <nav className="desktop-navigation">
          <p className="nav-label">Gestion de l’établissement</p>
          {visibleNavigation.map((item) => {
            const Icon = item.icon;
            const isActive = active === item.key;

            return (
              <Link
                className="nav-link"
                data-active={isActive ? "true" : undefined}
                href={item.href}
                key={item.key}
                aria-current={isActive ? "page" : undefined}
              >
                <Icon aria-hidden="true" size={18} strokeWidth={1.8} />
                <span>{item.label}</span>
              </Link>
            );
          })}
        </nav>

        <section className="property-summary" aria-label="Établissement sélectionné">
          <div className="property-summary-heading">
            <Building2 aria-hidden="true" size={18} />
            <span>
              <small>Établissement</small>
              <strong>{property.name}</strong>
            </span>
          </div>
          <dl>
            <div>
              <dt>Ville</dt>
              <dd>{property.city}</dd>
            </div>
            <div>
              <dt>Capacité déclarée</dt>
              <dd>{property.inventory.total} unités</dd>
            </div>
          </dl>
          <form action="/auth/sign-out" method="post">
            <button className="nav-sign-out" type="submit">
              <LogOut aria-hidden="true" size={17} />
              Se déconnecter
            </button>
          </form>
        </section>
      </aside>

      <div className="main-column">
        <header className="utility-bar">
          <div className="property-context">
            <span>
              <strong>{property.name}</strong>
              <small>{property.city}</small>
            </span>
            <span
              className={
                provenance.kind === "customer_confirmed" ? "verified-source" : "pending-source"
              }
            >
              {provenance.kind === "customer_confirmed" ? (
                <CheckCircle2 aria-hidden="true" size={15} />
              ) : (
                <FileClock aria-hidden="true" size={15} />
              )}
              {provenance.label}
            </span>
          </div>
        </header>

        <main id="main-content">{children}</main>

        <footer className="app-footer">
          <span>Avenix Desk</span>
          <span>
            {property.name} · {property.city}
          </span>
        </footer>
      </div>
    </div>
  );
}
