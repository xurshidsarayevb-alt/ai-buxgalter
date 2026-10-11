import type { Metadata } from "next";
import { headers } from "next/headers";
import "./globals.css";
export const metadata: Metadata = {
  title: "AI Buxgalter · Biznes hisobi",
  description: "Savdo, ombor va moliyani bir joyda boshqaring.",
  robots: { index: false, follow: false },
};
export default async function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  await headers();
  return (
    <html lang="uz">
      <body>{children}</body>
    </html>
  );
}
