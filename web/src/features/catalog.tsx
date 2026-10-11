"use client";
import { useState } from "react";
import { useOptions, useWorkspace } from "@/components/workspace-context";
import { CommandForm } from "@/components/commands";
import { AddButton, Button, Tabs, type Field } from "@/components/ui";
import { type Row } from "@/lib/api";
import {
  amountField,
  clean,
  columns,
  Detail,
  enumField,
  ResourceTable,
  selectField,
  textField,
} from "./common";
export function Products() {
  const { t, can, company } = useWorkspace(),
    [tab, setTab] = useState("products"),
    [form, setForm] = useState<Row | "new" | null>(null),
    [selected, setSelected] = useState<Row | null>(null);
  const categories = useOptions("/product-categories");
  const writable = can("products.write") && company.scope_mode === "ALL";
  const fields: Field[] =
    tab === "categories"
      ? [textField("name")]
      : [
          ...(form === "new"
            ? [
                textField("sku"),
                enumField(
                  "unit",
                  ["dona", "kg", "gram", "litr", "metr", "quti", "paket"],
                  t,
                  "dona",
                ),
              ]
            : []),
          textField("name"),
          textField("barcode", false),
          selectField("category_id", categories.data, false),
          amountField("sale_price", "0"),
          ...(can("inventory.cost.read")
            ? [amountField("purchase_price", "0")]
            : []),
          { ...amountField("minimum_stock", "0"), step: "0.000001" },
          textField("description", false),
          ...(form && form !== "new"
            ? [{ key: "is_active", type: "checkbox" as const, value: true }]
            : []),
        ];
  const filled = fields.map((f) => ({
    ...f,
    value:
      form && form !== "new"
        ? ((form[f.key] as string | boolean) ?? f.value)
        : f.value,
  }));
  return (
    <>
      <Tabs
        tabs={[
          { key: "products", label: t("products") },
          { key: "categories", label: t("categories") },
        ]}
        value={tab}
        onChange={setTab}
      />
      <ResourceTable
        key={tab}
        title={t(tab)}
        path={tab === "products" ? "/products" : "/product-categories"}
        search={tab === "products"}
        columns={columns(
          tab === "products"
            ? [
                "sku",
                "name",
                "unit",
                "sale_price",
                ...(can("inventory.cost.read") ? ["purchase_price"] : []),
                "is_active",
              ]
            : ["name"],
        )}
        action={
          writable && (
            <AddButton label={t("add")} onClick={() => setForm("new")} />
          )
        }
        onSelect={(row) => setSelected(row)}
      />
      {selected && (
        <Detail
          title={String(selected.name)}
          row={selected}
          onClose={() => setSelected(null)}
          actions={
            writable &&
            tab === "products" && (
              <Button
                onClick={() => {
                  setForm(selected);
                  setSelected(null);
                }}
              >
                {t("edit")}
              </Button>
            )
          }
        />
      )}{" "}
      {form && (
        <CommandForm
          title={t(form === "new" ? "add" : "edit") + " · " + t(tab)}
          fields={filled}
          path={
            (tab === "products" ? "/products" : "/product-categories") +
            (form === "new" ? "" : "/" + form.id)
          }
          method={form === "new" ? "POST" : "PATCH"}
          build={(v) => ({
            ...clean(v),
            ...(form !== "new"
              ? {
                  version: form.version,
                  category_id: v.category_id || null,
                  barcode: v.barcode || null,
                  description: v.description || null,
                }
              : {}),
          })}
          onClose={() => setForm(null)}
        />
      )}
    </>
  );
}
export function Customers() {
  const { t, can, company } = useWorkspace(),
    [tab, setTab] = useState("customers"),
    [form, setForm] = useState<Row | "new" | null>(null),
    [selected, setSelected] = useState<Row | null>(null);
  const writable = can(
    tab === "customers" ? "customers.write" : "suppliers.write",
  );
  const fields: Field[] = [
    textField("name"),
    { key: "phone", type: "tel" as const, hint: "+998901234567" },
    ...(can("customers.private.read")
      ? [
          textField("address", false),
          { key: "notes", type: "textarea" as const },
        ]
      : []),
    ...(form !== "new" && company.role !== "CASHIER"
      ? [{ key: "is_active", type: "checkbox" as const, value: true }]
      : []),
  ].map((f) => ({
    ...f,
    value:
      form && form !== "new"
        ? ((form[f.key] as string | boolean) ?? "")
        : "value" in f
          ? f.value
          : undefined,
  }));
  return (
    <>
      <Tabs
        value={tab}
        onChange={setTab}
        tabs={[
          { key: "customers", label: t("buyers") },
          ...(can("suppliers.read")
            ? [{ key: "suppliers", label: t("suppliers") }]
            : []),
        ]}
      />
      <ResourceTable
        key={tab}
        path={"/" + tab}
        title={t(tab === "customers" ? "buyers" : tab)}
        search
        columns={columns([
          "name",
          "phone",
          ...(can("customers.private.read") ? ["address"] : []),
          "is_active",
        ])}
        action={
          writable && (
            <AddButton label={t("add")} onClick={() => setForm("new")} />
          )
        }
        onSelect={(row) => setSelected(row)}
      />
      {selected && (
        <Detail
          title={String(selected.name)}
          row={selected}
          onClose={() => setSelected(null)}
          actions={
            writable &&
            company.scope_mode === "ALL" && (
              <Button
                onClick={() => {
                  setForm(selected);
                  setSelected(null);
                }}
              >
                {t("edit")}
              </Button>
            )
          }
        />
      )}{" "}
      {form && (
        <CommandForm
          title={t(form === "new" ? "add" : "edit")}
          path={"/" + tab + (form === "new" ? "" : "/" + form.id)}
          method={form === "new" ? "POST" : "PATCH"}
          fields={fields}
          build={(v) => ({
            ...clean(v),
            ...(form !== "new"
              ? {
                  version: form.version,
                  phone: v.phone || null,
                  ...(can("customers.private.read")
                    ? { address: v.address || null, notes: v.notes || null }
                    : {}),
                }
              : {}),
          })}
          onClose={() => setForm(null)}
        />
      )}
    </>
  );
}
