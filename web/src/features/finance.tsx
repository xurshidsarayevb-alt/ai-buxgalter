"use client";
import { useState } from "react";
import { useOptions, useWorkspace } from "@/components/workspace-context";
import { CommandForm } from "@/components/commands";
import {
  AddButton,
  Button,
  ErrorNotice,
  Tabs,
  type Field,
  type Values,
} from "@/components/ui";
import { decimal } from "@/lib/money";
import { ApiError, type Row } from "@/lib/api";
import {
  amountField,
  clean,
  columns,
  Detail,
  enumField,
  ResourceTable,
  selectField,
  str,
  textField,
  today,
} from "./common";
export function expenseBody(values: Values) {
  const body = clean(values);
  if (decimal(str(values, "paid_amount")).isZero())
    delete body.payment_account_id;
  if (decimal(str(values, "paid_amount")).eq(str(values, "amount")))
    delete body.due_date;
  return body;
}
export function ExpenseForm({
  onClose,
  path = "/expenses",
  initial = {},
  transform,
  onSuccess,
}: {
  onClose: () => void;
  path?: string;
  initial?: Record<string, string>;
  transform?: (body: Record<string, unknown>) => unknown;
  onSuccess?: (data: unknown) => void;
}) {
  const { t, locale, can, company } = useWorkspace(),
    branches = useOptions("/branches"),
    categories = useOptions("/expense-categories"),
    accounts = useOptions("/financial-accounts"),
    suppliers = useOptions("/suppliers?is_active=true");
  const fields: Field[] = [
    selectField("branch_id", branches.data),
    selectField("category_id", categories.data),
    amountField("amount"),
    amountField("paid_amount", "0"),
    selectField("payment_account_id", accounts.data, false),
    selectField("supplier_id", suppliers.data, false),
    { key: "due_date", type: "date" as const },
    {
      key: "date",
      type: "date" as const,
      value: today(),
      required: true,
      min: today(),
      max: today(),
    },
    textField("description"),
  ].map((f) => ({
    ...f,
    value: initial[f.key] ?? ("value" in f ? f.value : undefined),
    readOnly: !!initial.branch_id && f.key === "branch_id",
  }));
  return (
    <CommandForm
      title={t(path === "/expenses" ? "expenses" : "reviewExpense")}
      path={path}
      financial={path === "/expenses"}
      fields={fields}
      build={(v) => {
        if (
          [branches, categories, accounts, suppliers].some((q) => !q.isSuccess)
        )
          throw new ApiError("API_UNAVAILABLE", 503, "");
        const body = expenseBody(v);
        return transform ? transform(body) : body;
      }}
      onClose={onClose}
      onSuccess={onSuccess}
    >
      {() => (
        <>
          {categories.isSuccess &&
            categories.data.length === 0 &&
            can("expenses.write") &&
            company.scope_mode === "ALL" && <DefaultCategories />}
          {[branches, categories, accounts, suppliers].map(
            (query, index) =>
              query.error && (
                <ErrorNotice key={index} error={query.error} locale={locale} />
              ),
          )}
          <p className="notice">
            {locale === "uz"
              ? "Tovar xaridi qoldiqqa bu yerda qo‘shilmaydi. Ombor kirimi va xarajatni bir xarid uchun takror hisoblamang."
              : "Покупка товара здесь не увеличивает остатки. Не учитывайте одну закупку дважды как приход и расход."}
          </p>
        </>
      )}
    </CommandForm>
  );
}
export function DefaultCategories() {
  const { api, t, locale, reload } = useWorkspace();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>(null);
  return (
    <div className="notice">
      <Button
        secondary
        disabled={busy}
        onClick={async () => {
          setBusy(true);
          setError(null);
          try {
            await api("/expense-categories/defaults", { method: "POST" });
            reload();
          } catch (e) {
            setError(e);
          } finally {
            setBusy(false);
          }
        }}
      >
        {t("defaultCategories")}
      </Button>
      {!!error && <ErrorNotice error={error} locale={locale} />}
    </div>
  );
}
export function Finance() {
  const { t, can, company } = useWorkspace(),
    [tab, setTab] = useState("accounts"),
    [form, setForm] = useState(""),
    [selected, setSelected] = useState<Row | null>(null),
    [target, setTarget] = useState<Row | null>(null),
    accounts = useOptions("/financial-accounts"),
    branches = useOptions("/branches"),
    members = useOptions(
      "/memberships",
      can("members.read") && company.scope_mode === "ALL",
    );
  const fieldMap: Record<string, Field[]> = {
    account: [
      textField("name"),
      enumField("type", ["CASH", "BANK", "CARD", "OTHER"], t, "CASH"),
      selectField("branch_id", branches.data, false),
      selectField(
        "cashier_membership_id",
        members.data
          ?.filter((m) => m.role === "CASHIER")
          .map((m) => ({ ...m, name: m.user_id })),
        false,
      ),
    ],
    opening: [amountField(), textField("reason")],
    transfer: [
      selectField("from_account_id", accounts.data),
      selectField("to_account_id", accounts.data),
      amountField(),
      textField("reason"),
    ],
    category: [textField("name")],
    edit: [
      {
        key: "is_active",
        type: "checkbox",
        value: target?.is_active as boolean,
      },
      selectField(
        "cashier_membership_id",
        members.data
          ?.filter((m) => m.role === "CASHIER")
          .map((m) => ({ ...m, name: m.user_id })),
        false,
        String(target?.cashier_membership_id ?? ""),
      ),
    ],
  };
  const pathMap: Record<string, string> = {
    account: "/financial-accounts",
    opening: "/financial-accounts/" + target?.id + "/opening",
    transfer: "/account-transfers",
    category: "/expense-categories",
    edit: "/financial-accounts/" + target?.id,
  };
  const config: Record<string, { path: string; cols: string[] }> = {
    accounts: {
      path: "/financial-accounts",
      cols: ["name", "type", "current_balance", "is_active"],
    },
    expenses: {
      path: "/expenses",
      cols: ["date", "description", "amount", "paid_amount", "debt_amount"],
    },
    movements: {
      path: "/money-transactions",
      cols: ["created_at", "direction", "kind", "amount"],
    },
    transfers: {
      path: "/account-transfers",
      cols: ["created_at", "amount", "reason"],
    },
    categories: { path: "/expense-categories", cols: ["name", "is_active"] },
  };
  return (
    <>
      <Tabs
        value={tab}
        onChange={setTab}
        tabs={[
          "accounts",
          ...(can("expenses.read") ? ["expenses"] : []),
          "movements",
          "transfers",
          ...(can("expenses.read") ? ["categories"] : []),
        ].map((key) => ({ key, label: t(key) }))}
      />
      <div className="toolbar">
        <span />
        {tab === "accounts" ? (
          <div className="toolbar-group">
            {can("cash.transfer") && (
              <Button secondary onClick={() => setForm("transfer")}>
                {t("transfers")}
              </Button>
            )}
            {can("cash.manage") && (
              <AddButton label={t("add")} onClick={() => setForm("account")} />
            )}
          </div>
        ) : tab === "expenses" && can("expenses.write") ? (
          <AddButton label={t("add")} onClick={() => setForm("expense")} />
        ) : tab === "categories" &&
          can("expenses.write") &&
          company.scope_mode === "ALL" ? (
          <AddButton label={t("add")} onClick={() => setForm("category")} />
        ) : null}
      </div>
      <ResourceTable
        key={tab}
        path={config[tab].path}
        columns={columns(config[tab].cols)}
        onSelect={setSelected}
      />
      {selected && (
        <Detail
          title={t(tab)}
          row={selected}
          onClose={() => setSelected(null)}
          actions={
            tab === "accounts" && (
              <>
                {can("cash.opening") && (
                  <Button
                    onClick={() => {
                      setTarget(selected);
                      setSelected(null);
                      setForm("opening");
                    }}
                  >
                    {t("opening")}
                  </Button>
                )}
                {can("cash.manage") && (
                  <Button
                    secondary
                    onClick={() => {
                      setTarget(selected);
                      setSelected(null);
                      setForm("edit");
                    }}
                  >
                    {t("edit")}
                  </Button>
                )}
              </>
            )
          }
        />
      )}{" "}
      {form === "expense" ? (
        <ExpenseForm onClose={() => setForm("")} />
      ) : (
        form && (
          <CommandForm
            title={t(
              form === "account"
                ? "accounts"
                : form === "category"
                  ? "categories"
                  : form === "transfer"
                    ? "transfers"
                    : form,
            )}
            path={pathMap[form]}
            method={form === "edit" ? "PATCH" : "POST"}
            fields={fieldMap[form]}
            financial={["opening", "transfer"].includes(form)}
            build={(v) => ({
              ...clean(v),
              ...(form === "edit"
                ? {
                    version: target?.version,
                    cashier_membership_id: v.cashier_membership_id || null,
                  }
                : {}),
            })}
            onClose={() => setForm("")}
          />
        )
      )}
    </>
  );
}
