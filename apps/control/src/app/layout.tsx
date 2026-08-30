import type { Metadata, Viewport } from "next";
import { connection } from "next/server";
import type { ReactNode } from "react";
import "./globals.css";

export const metadata: Metadata = {
  title: { default: "Avenix Control", template: "%s · Avenix Control" },
  description: "Internal client onboarding and readiness control plane.",
  applicationName: "Avenix Control",
  robots: { index: false, follow: false, nocache: true },
};

export const viewport: Viewport = { colorScheme: "light", themeColor: "#f4f7f6" };

export default async function RootLayout({ children }: { children: ReactNode }) {
  await connection();
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
