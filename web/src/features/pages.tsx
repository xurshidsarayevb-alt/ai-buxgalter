"use client";
import { Dashboard, Reports } from "./reports";
import { Products, Customers } from "./catalog";
import { Sales } from "./sales";
import { Inventory } from "./inventory";
import { Finance } from "./finance";
import { Debts } from "./debts";
import { Assistant } from "./assistant";
import { Documents } from "./documents";
import { Settings } from "./settings";
const pages: Record<string, React.ComponentType> = {
  dashboard: Dashboard,
  reports: Reports,
  products: Products,
  customers: Customers,
  sales: Sales,
  inventory: Inventory,
  finance: Finance,
  debts: Debts,
  ai: Assistant,
  documents: Documents,
  settings: Settings,
};
export function PageContent({ section }: { section: string }) {
  const Page = pages[section];
  return Page ? <Page /> : null;
}
