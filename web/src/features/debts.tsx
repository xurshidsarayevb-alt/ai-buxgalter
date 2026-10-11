"use client";
import { useState } from "react";
import { useOptions, useWorkspace } from "@/components/workspace-context";
import { CommandForm } from "@/components/commands";
import {
  AddButton,
  Button,
  FormFields,
  Tabs,
  type Values,
} from "@/components/ui";
import { queryString, type Row } from "@/lib/api";
import { decimal } from "@/lib/money";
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
export function Debts() {
  const { t, can } = useWorkspace(),
    [tab, setTab] = useState("debts"),
    [filter, setFilter] = useState<Values>({
      type: "",
      settlement_status: "",
      overdue: false,
    }),
    [selected, setSelected] = useState<Row | null>(null),
    [target, setTarget] = useState<Row | null>(null),
    [form, setForm] = useState(""),
    [debtType, setDebtType] = useState("RECEIVABLE");
  const branches = useOptions("/branches"),
    accounts = useOptions("/financial-accounts"),
    customers = useOptions("/customers", can("customers.read")),
    suppliers = useOptions("/suppliers", can("suppliers.read"));
  const parties = new Map(
    [...(customers.data ?? []), ...(suppliers.data ?? [])].map((p) => [
      p.id,
      String(p.name),
    ]),
  );
  const debtCols = [
    {
      key: "party_id",
      render: (row: Row) =>
        parties.get(String(row.party_id)) ?? String(row.party_id),
    },
    ...columns([
      "type",
      "original_amount",
      "remaining_amount",
      "due_date",
      "settlement_status",
    ]),
  ];
  return (
    <>
      <Tabs
        value={tab}
        onChange={setTab}
        tabs={[
          { key: "debts", label: t("debts") },
          { key: "payments", label: t("payments") },
        ]}
      />
      <div className="toolbar">
        {tab === "debts" ? (
          <div className="filter-grid">
            <FormFields
              fields={[
                {
                  ...enumField("type", ["RECEIVABLE", "PAYABLE"], t),
                  required: false,
                },
                {
                  ...enumField(
                    "settlement_status",
                    ["OPEN", "PARTIAL", "PAID"],
                    t,
                  ),
                  required: false,
                },
                { key: "overdue", type: "checkbox" },
              ]}
              values={filter}
              setValues={setFilter}
            />
          </div>
        ) : (
          <span />
        )}
        {can("debts.opening") && (
          <AddButton
            label={t("debtOpening")}
            onClick={() => setForm("opening")}
          />
        )}
      </div>
      <ResourceTable
        key={tab}
        path={
          tab === "debts" ? "/debts" + queryString(filter) : "/debt-payments"
        }
        columns={
          tab === "debts"
            ? debtCols
            : columns([
                "created_at",
                "amount",
                "direction",
                "reason",
                "remaining_after",
              ])
        }
        onSelect={setSelected}
      />
      {selected && (
        <Detail
          title={t(tab)}
          row={selected}
          onClose={() => setSelected(null)}
          actions={
            tab === "debts" &&
            decimal(selected.remaining_amount).gt(0) &&
            (selected.type === "RECEIVABLE"
              ? can("debts.collect")
              : can("debts.pay")) ? (
              <Button
                onClick={() => {
                  setTarget(selected);
                  setSelected(null);
                  setForm("payment");
                }}
              >
                {t("collect")}
              </Button>
            ) : tab === "payments" && can("debts.reverse") ? (
              <Button
                secondary
                onClick={() => {
                  setTarget(selected);
                  setSelected(null);
                  setForm("reverse");
                }}
              >
                {t("reverse")}
              </Button>
            ) : null
          }
        />
      )}{" "}
      {form === "opening" && (
        <CommandForm
          title={t("debtOpening")}
          path="/debts/openings"
          financial
          fields={[
            selectField("branch_id", branches.data),
            enumField("type", ["RECEIVABLE", "PAYABLE"], t, "RECEIVABLE"),
            selectField(
              "party_id",
              debtType === "RECEIVABLE" ? customers.data : suppliers.data,
            ),
            amountField(),
            { key: "due_date", type: "date" },
            textField("reason"),
          ]}
          onClose={() => setForm("")}
        >
          {(values) => (
            <TypeObserver value={String(values.type)} onChange={setDebtType} />
          )}
        </CommandForm>
      )}
      {form === "payment" && target && (
        <CommandForm
          title={t("collect")}
          path={"/debts/" + target.id + "/payments"}
          financial
          fields={[
            selectField("account_id", accounts.data),
            {
              ...amountField("amount", String(target.remaining_amount)),
              max: String(target.remaining_amount),
            },
            textField("reason"),
          ]}
          onClose={() => setForm("")}
        />
      )}{" "}
      {form === "reverse" && target && (
        <CommandForm
          title={t("reverse")}
          path={"/debt-payments/" + target.id + "/reversals"}
          financial
          fields={[textField("reason")]}
          onClose={() => setForm("")}
        />
      )}
    </>
  );
}
import { useEffect } from "react";
function TypeObserver({
  value,
  onChange,
}: {
  value: string;
  onChange: (value: string) => void;
}) {
  useEffect(() => onChange(value), [value, onChange]);
  return null;
}
