import type { Metadata, Viewport } from "next";
import { connection } from "next/server";
import type { ReactNode } from "react";
import "./globals.css";

export const metadata: Metadata = {
  title: {
    default: "Avenix Desk",
    template: "%s · Avenix Desk",
  },
  description: "Espace de gestion hôtelière accessible sur invitation.",
  applicationName: "Avenix Desk",
};

export const viewport: Viewport = {
  colorScheme: "light",
  themeColor: "#f4f7f6",
};

export default async function RootLayout({ children }: { children: ReactNode }) {
  await connection();

  return (
    <html lang="fr">
      <body>{children}</body>
    </html>
  );
}
