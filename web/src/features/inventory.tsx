"use client";
import { useEffect, useState } from "react";
import { useOptions, useWorkspace } from "@/components/workspace-context";
import { CommandForm, useCommands } from "@/components/commands";
import {
  AddButton,
  Button,
  ErrorNotice,
  FormFields,
  Modal,
  Summary,
  Tabs,
  type Field,
  type Values,
} from "@/components/ui";
import { ApiError, type Row } from "@/lib/api";
import {
  amountField,
  clean,
  columns,
  Detail,
  ResourceTable,
  selectField,
  str,
  textField,
} from "./common";
const operations = [
  { key: "opening", path: "openings", permission: "opening" },
  { key: "receipts", path: "receipts", permission: "receipt" },
  { key: "write_offs", path: "write-offs", permission: "write_off" },
  { key: "transfers", path: "transfers", permission: "transfer" },
  { key: "adjustments", path: "adjustments", permission: "adjustment" },
];
export function Inventory() {
  const { t, can } = useWorkspace(),
    warehouses = useOptions("/warehouses"),
    branches = useOptions("/branches"),
    [warehouse, setWarehouse] = useState(""),
    [tab, setTab] = useState("stocks"),
    [kind, setKind] = useState(""),
    [newWarehouse, setNewWarehouse] = useState(false),
    [selected, setSelected] = useState<Row | null>(null),
    [edit, setEdit] = useState<Row | null>(null);
  useEffect(() => {
    if (!warehouse && warehouses.data?.length)
      setWarehouse(warehouses.data[0].id);
  }, [warehouse, warehouses.data]);
  const names = new Map(warehouses.data?.map((w) => [w.id, w.name]));
  const stockColumns = columns([
    "sku",
    "name",
    "quantity",
    "unit",
    ...(can("inventory.cost.read") ? ["inventory_value"] : []),
  ]);
  return (
    <>
      <div className="toolbar">
        <select
          aria-label={t("warehouse_id")}
          value={warehouse}
          onChange={(e) => setWarehouse(e.target.value)}
          style={{ maxWidth: 270 }}
        >
          <option value="">{t("warehouse_id")}</option>
          {warehouses.data?.map((w) => (
            <option key={w.id} value={w.id}>
              {String(w.name)}
            </option>
          ))}
        </select>
        <div className="toolbar-group">
          {operations
            .filter((op) => can("inventory." + op.permission))
            .map((op) => (
              <Button secondary key={op.key} onClick={() => setKind(op.key)}>
                {t(op.key)}
              </Button>
            ))}
        </div>
      </div>
      <Tabs
        value={tab}
        onChange={setTab}
        tabs={["stocks", "movements", "warehouses"].map((key) => ({
          key,
          label: t(key),
        }))}
      />
      {tab === "stocks" ? (
        <ResourceTable
          key={warehouse}
          path={"/inventory/stocks?warehouse_id=" + warehouse}
          enabled={!!warehouse}
          columns={stockColumns}
        />
      ) : tab === "movements" ? (
        <ResourceTable
          path={
            "/inventory/transactions" +
            (warehouse ? "?warehouse_id=" + warehouse : "")
          }
          columns={columns([
            "created_at",
            "type",
            "quantity_delta",
            ...(can("inventory.cost.read") ? ["value_delta"] : []),
          ])}
          onSelect={setSelected}
        />
      ) : (
        <ResourceTable
          path="/warehouses"
          columns={columns(["name", "is_active"])}
          action={
            can("warehouses.write") && (
              <AddButton
                label={t("add")}
                onClick={() => setNewWarehouse(true)}
              />
            )
          }
          onSelect={setSelected}
        />
      )}{" "}
      {selected && (
        <Detail
          title={t(tab)}
          row={selected}
          onClose={() => setSelected(null)}
          actions={
            tab === "warehouses" &&
            can("warehouses.write") && (
              <Button
                onClick={() => {
                  setEdit(selected);
                  setSelected(null);
                }}
              >
                {t("edit")}
              </Button>
            )
          }
        />
      )}{" "}
      {edit && (
        <CommandForm
          title={t("edit")}
          path={"/warehouses/" + edit.id}
          method="PATCH"
          fields={[
            {
              key: "is_active",
              type: "checkbox",
              value: edit.is_active as boolean,
            },
          ]}
          onClose={() => setEdit(null)}
        />
      )}{" "}
      {newWarehouse && (
        <CommandForm
          title={t("warehouses")}
          path="/warehouses"
          fields={[textField("name"), selectField("branch_id", branches.data)]}
          onClose={() => setNewWarehouse(false)}
        />
      )}{" "}
      {kind && (
        <StockForm
          kind={kind}
          warehouse={warehouse}
          onClose={() => setKind("")}
        />
      )}
    </>
  );
}
function StockForm({
  kind,
  warehouse,
  onClose,
}: {
  kind: string;
  warehouse: string;
  onClose: () => void;
}) {
  const { t, locale } = useWorkspace(),
    commands = useCommands(),
    warehouses = useOptions("/warehouses"),
    products = useOptions("/products?is_active=true"),
    [values, setValues] = useState<Values>({
      warehouse_id: warehouse,
      product_id: "",
      quantity: "1",
      unit_cost: "0",
      reason: "",
      counted_quantity: "0",
      destination_warehouse_id: "",
    }),
    [preview, setPreview] = useState<Record<string, unknown> | null>(null),
    [checked, setChecked] = useState(false),
    [error, setError] = useState<unknown>();
  useEffect(() => {
    const warn = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, []);
  const stocks = useOptions(
    "/inventory/stocks?warehouse_id=" + str(values, "warehouse_id"),
    !!values.warehouse_id && kind === "adjustments",
  );
  const stock = stocks.data?.find((s) => s.product_id === values.product_id);
  const financialCost = ["opening", "receipts", "adjustments"].includes(kind),
    op = operations.find((o) => o.key === kind)!;
  const fields: Field[] = [
    selectField("warehouse_id", warehouses.data),
    selectField("product_id", products.data),
    ...(kind === "transfers"
      ? [selectField("destination_warehouse_id", warehouses.data)]
      : []),
    {
      ...amountField(kind === "adjustments" ? "counted_quantity" : "quantity"),
      step: "0.000001",
    },
    ...(financialCost ? [amountField("unit_cost")] : []),
    textField("reason"),
  ];
  const human = Object.fromEntries(
    fields.map((f) => [
      t(f.key),
      f.options?.find((o) => o.value === values[f.key])?.label ?? values[f.key],
    ]),
  );
  function prepare() {
    setError(undefined);
    try {
      if (kind === "adjustments" && (!stocks.isSuccess || !stock))
        throw new ApiError("VALIDATION_ERROR", 422, "");
      const item = {
        product_id: values.product_id,
        ...(kind === "adjustments"
          ? {
              counted_quantity: values.counted_quantity,
              expected_version: stock?.version,
            }
          : { quantity: values.quantity }),
        ...(financialCost ? { unit_cost: values.unit_cost } : {}),
      };
      setPreview({
        warehouse_id: values.warehouse_id,
        reason: values.reason,
        items: [item],
        ...(kind === "transfers"
          ? { destination_warehouse_id: values.destination_warehouse_id }
          : {}),
      });
      setChecked(false);
    } catch (e) {
      setError(e);
    }
  }
  async function confirm() {
    try {
      await commands.execute({
        path: "/inventory/" + op.path,
        body: preview,
        title: t(kind),
        preview: human,
      });
      onClose();
    } catch (e) {
      setError(e);
      if (e instanceof ApiError && e.status === 409) {
        setPreview(null);
        void stocks.refetch();
      }
    }
  }
  return (
    <Modal
      title={t(kind)}
      onClose={() => {
        if (!commands.busy) onClose();
      }}
    >
      {preview ? (
        <>
          <Summary values={human} />
          <p className="notice">{t("immutableHint")}</p>
          <label className="check">
            <input
              type="checkbox"
              checked={checked}
              onChange={(e) => setChecked(e.target.checked)}
            />
            {t("confirmHint")}
          </label>
          <div className="actions">
            <Button
              secondary
              disabled={commands.busy}
              onClick={() => setPreview(null)}
            >
              {t("edit")}
            </Button>
            <Button
              onClick={confirm}
              disabled={!checked || commands.busy || !!commands.pending}
            >
              {t("confirm")}
            </Button>
          </div>
        </>
      ) : (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            prepare();
          }}
        >
          <FormFields fields={fields} values={values} setValues={setValues} />
          {kind === "adjustments" && stock && (
            <Summary values={{ quantity: stock.quantity }} />
          )}
          <div className="actions">
            <Button
              type="submit"
              disabled={
                !products.isSuccess ||
                !warehouses.isSuccess ||
                !!commands.pending
              }
            >
              {t("review")}
            </Button>
          </div>
        </form>
      )}
      {!!error && <ErrorNotice error={error} locale={locale} />}
    </Modal>
  );
}
