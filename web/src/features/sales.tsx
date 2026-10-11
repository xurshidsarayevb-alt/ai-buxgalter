"use client";
import { useEffect, useRef, useState } from "react";
import { Trash2 } from "lucide-react";
import {
  useOptions,
  useResource,
  useWorkspace,
} from "@/components/workspace-context";
import { useCommands } from "@/components/commands";
import {
  AddButton,
  Button,
  DataTable,
  ErrorNotice,
  FormFields,
  Modal,
  Money,
  Spinner,
  Summary,
  type Values,
} from "@/components/ui";
import { ApiError, type Input, type Row } from "@/lib/api";
import { decimal, money, saleTotals } from "@/lib/money";
import { columns, ResourceTable, selectField, str } from "./common";
type Line = {
  product_id: string;
  quantity: string;
  price: string;
  discount_amount: string;
  version: number;
};
type Payment = { account_id: string; amount: string };
export function Sales() {
  const { t, can } = useWorkspace(),
    [creating, setCreating] = useState(false),
    [selected, setSelected] = useState<string | null>(null);
  return (
    <>
      <ResourceTable
        path="/sales"
        title={t("sales")}
        columns={columns([
          "document_number",
          "created_at",
          "total_amount",
          "paid_amount",
          "debt_amount",
          "payment_status",
        ])}
        action={
          can("sales.create") && (
            <AddButton label={t("newSale")} onClick={() => setCreating(true)} />
          )
        }
        onSelect={(r) => setSelected(r.id)}
      />
      {creating && (
        <SaleForm
          onClose={() => setCreating(false)}
          onSuccess={(id) => setSelected(id)}
        />
      )}{" "}
      {selected && (
        <SaleDetail id={selected} onClose={() => setSelected(null)} />
      )}
    </>
  );
}
function SaleDetail({ id, onClose }: { id: string; onClose: () => void }) {
  const { t, locale } = useWorkspace(),
    query = useResource("/sales/" + id),
    row = query.data as Row | undefined;
  return (
    <Modal title={t("sales")} onClose={onClose}>
      {query.isPending ? (
        <Spinner />
      ) : query.error ? (
        <ErrorNotice error={query.error} locale={locale} />
      ) : (
        row && (
          <>
            <Summary
              values={Object.fromEntries(
                [
                  "document_number",
                  "created_at",
                  "total_amount",
                  "paid_amount",
                  "debt_amount",
                  "payment_status",
                  "gross_profit",
                ].map((k) => [k, row[k]]),
              )}
            />
            <DataTable
              rows={row.items as Row[]}
              columns={columns([
                "product_name",
                "quantity",
                "price",
                "discount_amount",
                "total_amount",
              ])}
            />
            <p className="notice">
              {locale === "uz"
                ? "To‘langan summa savdo vaqtidagi holat. Keyingi to‘lovlar Qarzlar bo‘limida ko‘rsatiladi."
                : "Оплаченная сумма отражает момент продажи. Последующие оплаты показаны в разделе Долги."}
            </p>
          </>
        )
      )}
    </Modal>
  );
}
export function SaleForm({
  onClose,
  onSuccess,
}: {
  onClose: () => void;
  onSuccess: (id: string) => void;
}) {
  const { t, locale, can } = useWorkspace(),
    commands = useCommands(),
    products = useOptions("/products?is_active=true"),
    warehouses = useOptions("/warehouses"),
    customers = useOptions("/customers?is_active=true"),
    accounts = useOptions("/financial-accounts");
  const [values, setValues] = useState<Values>({
      warehouse_id: "",
      customer_id: "",
      due_date: "",
      discount_amount: "0",
    }),
    [lines, setLines] = useState<Line[]>([]),
    [payments, setPayments] = useState<Payment[]>([]),
    [preview, setPreview] = useState<Input<"SaleCreate"> | null>(null),
    [checked, setChecked] = useState(false),
    [error, setError] = useState<unknown>(),
    lock = useRef(false);
  useEffect(() => {
    const warn = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, []);
  let totals = {
    total_amount: "0.00",
    paid_amount: "0.00",
    debt_amount: "0.00",
  };
  try {
    totals = saleTotals(lines, str(values, "discount_amount"), payments);
  } catch {
    /* Browser numeric fields remain editable while invalid. */
  }
  const ready = [products, warehouses, customers, accounts].every(
    (q) => q.isSuccess,
  );
  function setLine(index: number, update: Partial<Line>) {
    setLines(
      lines.map((line, i) => (i === index ? { ...line, ...update } : line)),
    );
  }
  function prepare() {
    setError(undefined);
    try {
      if (
        !lines.length ||
        lines.some((l) => !l.product_id || decimal(l.quantity).lte(0)) ||
        new Set(lines.map((l) => l.product_id)).size !== lines.length ||
        decimal(totals.total_amount).lt(0) ||
        decimal(totals.debt_amount).lt(0) ||
        payments.some((p) => !p.account_id || decimal(p.amount).lte(0))
      )
        throw new ApiError("VALIDATION_ERROR", 422, "");
      if (decimal(totals.debt_amount).gt(0) && !values.customer_id)
        throw new ApiError("VALIDATION_ERROR", 422, "");
      setPreview({
        warehouse_id: str(values, "warehouse_id"),
        customer_id: str(values, "customer_id") || null,
        due_date: decimal(totals.debt_amount).gt(0)
          ? str(values, "due_date") || null
          : null,
        discount_amount: str(values, "discount_amount") || "0",
        items: lines.map((l) => ({
          product_id: l.product_id,
          expected_product_version: l.version,
          quantity: l.quantity,
          price: l.price,
          discount_amount: l.discount_amount || "0",
        })),
        payments,
      });
      setChecked(false);
    } catch (e) {
      setError(e);
    }
  }
  async function confirm() {
    if (!preview || lock.current) return;
    lock.current = true;
    setError(undefined);
    try {
      const human: Record<string, unknown> = {
        warehouse_id: warehouses.data?.find(
          (w) => w.id === preview.warehouse_id,
        )?.name,
        customer_id: customers.data?.find((c) => c.id === preview.customer_id)
          ?.name,
        ...totals,
        ...Object.fromEntries(
          lines.map((l) => [
            String(products.data?.find((p) => p.id === l.product_id)?.name) +
              " · " +
              l.product_id.slice(0, 6),
            l.quantity + " × " + l.price,
          ]),
        ),
        ...Object.fromEntries(
          payments.map((p, i) => [
            t("payments") +
              " " +
              (i + 1) +
              " · " +
              accounts.data?.find((a) => a.id === p.account_id)?.name,
            p.amount,
          ]),
        ),
      };
      const result = (await commands.execute({
        path: "/sales",
        body: preview,
        title: t("newSale"),
        preview: human,
      })) as Row;
      onClose();
      onSuccess(result.id);
    } catch (e) {
      setError(e);
      if (e instanceof ApiError && e.status === 409) {
        setPreview(null);
        const fresh = await products.refetch();
        setLines((current) =>
          current.map((line) => {
            const product = fresh.data?.find((p) => p.id === line.product_id);
            return product
              ? {
                  ...line,
                  price: String(product.sale_price),
                  version: Number(product.version),
                }
              : line;
          }),
        );
      }
    } finally {
      lock.current = false;
    }
  }
  return (
    <Modal
      title={t("newSale")}
      onClose={() => {
        if (!commands.busy) onClose();
      }}
    >
      {!ready && <Spinner />}
      {[products, warehouses, customers, accounts]
        .filter((q) => q.error)
        .map((q, i) => (
          <ErrorNotice key={i} error={q.error} locale={locale} />
        ))}
      {preview ? (
        <>
          <Summary
            values={{
              warehouse_id: warehouses.data?.find(
                (w) => w.id === preview.warehouse_id,
              )?.name,
              customer_id: customers.data?.find(
                (c) => c.id === preview.customer_id,
              )?.name,
              due_date: preview.due_date,
            }}
          />
          <DataTable
            rows={lines.map((l) => ({
              id: l.product_id,
              ...l,
              name: products.data?.find((p) => p.id === l.product_id)?.name,
            }))}
            columns={columns(["name", "quantity", "price", "discount_amount"])}
          />
          <Summary values={totals} />
          <DataTable
            rows={payments.map((p, i) => ({
              id: String(i),
              account: accounts.data?.find((a) => a.id === p.account_id)?.name,
              amount: p.amount,
            }))}
            columns={columns(["account", "amount"])}
          />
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
              onClick={() => setPreview(null)}
              disabled={commands.busy}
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
          <FormFields
            fields={[
              selectField("warehouse_id", warehouses.data),
              selectField("customer_id", customers.data, false),
            ]}
            values={values}
            setValues={setValues}
          />
          <div className="line-items">
            {lines.map((line, index) => (
              <div className="line-item" key={index}>
                <label className="field">
                  <span>{t("product_id")}</span>
                  <select
                    required
                    aria-label={t("product_id")}
                    value={line.product_id}
                    onChange={(e) => {
                      const p = products.data?.find(
                        (p) => p.id === e.target.value,
                      );
                      setLine(index, {
                        product_id: e.target.value,
                        price: String(p?.sale_price ?? "0"),
                        version: Number(p?.version ?? 0),
                      });
                    }}
                  >
                    <option value="">{t("none")}</option>
                    {products.data?.map((p) => (
                      <option key={p.id} value={p.id}>
                        {String(p.name)} · {String(p.sku)}
                      </option>
                    ))}
                  </select>
                </label>
                <label className="field">
                  <span>{t("quantity")}</span>
                  <input
                    type="number"
                    required
                    min="0.000001"
                    step="0.000001"
                    value={line.quantity}
                    onChange={(e) =>
                      setLine(index, { quantity: e.target.value })
                    }
                  />
                </label>
                <label className="field">
                  <span>{t("price")}</span>
                  <input
                    type="number"
                    required
                    min="0"
                    step="0.01"
                    readOnly={!can("sales.price_override")}
                    value={line.price}
                    onChange={(e) => setLine(index, { price: e.target.value })}
                  />
                </label>
                <button
                  type="button"
                  className="icon-button"
                  aria-label={t("remove")}
                  onClick={() => setLines(lines.filter((_, i) => i !== index))}
                >
                  <Trash2 size={16} />
                </button>
                {can("sales.discount") && (
                  <label className="field">
                    <span>{t("discount_amount")}</span>
                    <input
                      type="number"
                      min="0"
                      step="0.01"
                      value={line.discount_amount}
                      onChange={(e) =>
                        setLine(index, { discount_amount: e.target.value })
                      }
                    />
                  </label>
                )}
              </div>
            ))}
          </div>
          <Button
            secondary
            disabled={!ready || lines.length >= 100}
            onClick={() =>
              setLines([
                ...lines,
                {
                  product_id: "",
                  quantity: "1",
                  price: "0",
                  discount_amount: "0",
                  version: 0,
                },
              ])
            }
          >
            {t("addLine")}
          </Button>
          <div className="line-items">
            {payments.map((payment, index) => (
              <div className="line-item payment-row" key={index}>
                <label className="field">
                  <span>{t("account_id")}</span>
                  <select
                    required
                    aria-label={t("account_id")}
                    value={payment.account_id}
                    onChange={(e) =>
                      setPayments(
                        payments.map((p, i) =>
                          i === index
                            ? { ...p, account_id: e.target.value }
                            : p,
                        ),
                      )
                    }
                  >
                    <option value="">{t("none")}</option>
                    {accounts.data
                      ?.filter((a) => a.is_active !== false)
                      .map((a) => (
                        <option key={a.id} value={a.id}>
                          {String(a.name)}
                        </option>
                      ))}
                  </select>
                </label>
                <label className="field">
                  <span>{t("amount")}</span>
                  <input
                    type="number"
                    min="0.01"
                    step="0.01"
                    required
                    value={payment.amount}
                    onChange={(e) =>
                      setPayments(
                        payments.map((p, i) =>
                          i === index ? { ...p, amount: e.target.value } : p,
                        ),
                      )
                    }
                  />
                </label>
                <button
                  type="button"
                  className="icon-button"
                  aria-label={t("remove")}
                  onClick={() =>
                    setPayments(payments.filter((_, i) => i !== index))
                  }
                >
                  <Trash2 size={16} />
                </button>
              </div>
            ))}
          </div>
          <Button
            secondary
            disabled={!ready || payments.length >= 10}
            onClick={() =>
              setPayments([
                ...payments,
                {
                  account_id: "",
                  amount: decimal(totals.debt_amount).gt(0)
                    ? money(totals.debt_amount)
                    : "0",
                },
              ])
            }
          >
            {t("addPayment")}
          </Button>
          <div className="panel-body">
            <FormFields
              fields={[
                ...(can("sales.discount")
                  ? [{ key: "discount_amount", type: "number" as const }]
                  : []),
                { key: "due_date", type: "date" },
              ]}
              values={values}
              setValues={setValues}
            />
          </div>
          <Summary values={totals} />
          <div className="actions">
            <Button
              type="submit"
              disabled={!ready || !lines.length || !!commands.pending}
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
