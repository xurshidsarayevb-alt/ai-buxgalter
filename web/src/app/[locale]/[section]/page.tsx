import { notFound } from "next/navigation";
import { App } from "@/components/app";
export default async function Page({
  params,
}: {
  params: Promise<{ locale: string; section: string }>;
}) {
  const { locale, section } = await params;
  if (
    !["uz", "ru"].includes(locale) ||
    ![
      "dashboard",
      "sales",
      "products",
      "inventory",
      "finance",
      "debts",
      "customers",
      "reports",
      "ai",
      "documents",
      "settings",
    ].includes(section)
  )
    notFound();
  return <App locale={locale as "uz" | "ru"} section={section} />;
}
