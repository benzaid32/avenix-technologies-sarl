import { ClipboardCheck, FileClock, Hotel, ScrollText } from "lucide-react";
import type { ReactNode } from "react";
import { BrandLockup } from "@/components/brand-lockup";
import type { OperatorContext } from "@/lib/control-plane";

const navigation = [
  { href: "/", label: "Properties", icon: Hotel },
  { href: "/invitations", label: "Invitations", icon: FileClock },
  { href: "/readiness", label: "Readiness", icon: ClipboardCheck },
  { href: "/audit", label: "Audit", icon: ScrollText },
] as const;

const operatorRoleLabels = {
  platform_owner: "Platform owner",
} as const;

export function ControlShell({
  children,
  operator,
}: {
  children: ReactNode;
  operator: OperatorContext;
}) {
  return (
    <div className="control-layout">
      <a className="skip-link" href="#main-content">
        Skip to content
      </a>
      <aside className="control-sidebar">
        <a className="wordmark" href="/" aria-label="Avenix Control, properties">
          <BrandLockup preload />
        </a>
        <nav aria-label="Primary navigation">
          <ul>
            {navigation.map(({ href, label, icon: Icon }) => (
              <li key={href}>
                <a href={href}>
                  <Icon aria-hidden="true" size={17} />
                  {label}
                </a>
              </li>
            ))}
          </ul>
        </nav>
        <div className="operator-block">
          <span>Account role</span>
          <strong>{operatorRoleLabels[operator.role]}</strong>
          <form action="/auth/sign-out" method="post">
            <button type="submit">Sign out</button>
          </form>
        </div>
      </aside>
      <div className="control-main">{children}</div>
    </div>
  );
}
