"use client";
import { useState } from "react";
import { useOptions, useWorkspace } from "@/components/workspace-context";
import { CommandForm } from "@/components/commands";
import {
  AddButton,
  Button,
  ErrorNotice,
  Panel,
  Summary,
  Tabs,
  type Field,
} from "@/components/ui";
import type { Row } from "@/lib/api";
import {
  clean,
  columns,
  Detail,
  enumField,
  options,
  ResourceTable,
  textField,
} from "./common";
const roles = [
  "OWNER",
  "DIRECTOR",
  "ACCOUNTANT",
  "MANAGER",
  "CASHIER",
  "WAREHOUSE_MANAGER",
  "VIEWER",
];
export function Settings() {
  const { api, t, locale, can, company, user, reload } = useWorkspace(),
    [tab, setTab] = useState("company"),
    [form, setForm] = useState(""),
    [selected, setSelected] = useState<Row | null>(null),
    [target, setTarget] = useState<Row | null>(null),
    [error, setError] = useState<unknown>();
  const branches = useOptions("/branches"),
    allScope = company.scope_mode === "ALL";
  const tabs = [
    "company",
    "branches",
    ...(can("members.read") && allScope ? ["members"] : []),
    "sessions",
    ...(can("audit.read") && allScope ? ["audit"] : []),
  ];
  const fields: Record<string, Field[]> = {
    company: [textField("name", true, String(company.name))],
    branches: [textField("name"), textField("address", false)],
    members: [textField("user_id"), enumField("role", roles, t, "VIEWER")],
    memberEdit: [
      enumField("role", roles, t, String(target?.role)),
      enumField("status", ["ACTIVE", "INACTIVE"], t, String(target?.status)),
    ],
    scope: [
      enumField(
        "scope_mode",
        ["ALL", "ASSIGNED"],
        t,
        String(target?.scope_mode ?? "ALL"),
      ),
      {
        key: "branch_ids",
        type: "multiselect",
        options: options(branches.data),
        value: (target?.branch_ids as string[]) ?? [],
      },
    ],
  };
  const paths: Record<string, string> = {
    company: "/companies/" + company.id,
    branches: "/branches",
    members: "/memberships",
    memberEdit: "/memberships/" + target?.id,
    scope: "/memberships/" + target?.id + "/scope",
  };
  async function revoke() {
    if (!selected) return;
    setError(undefined);
    try {
      await api("/auth/sessions/" + selected.id, { method: "DELETE" });
      if (selected.current) location.reload();
      setSelected(null);
      reload();
    } catch (e) {
      setError(e);
    }
  }
  return (
    <>
      <Tabs
        tabs={tabs.map((key) => ({ key, label: t(key) }))}
        value={tab}
        onChange={setTab}
      />
      {tab === "company" ? (
        <Panel
          title={t("company")}
          action={
            can("company.write") && (
              <Button secondary onClick={() => setForm("company")}>
                {t("edit")}
              </Button>
            )
          }
        >
          <div className="panel-body">
            <Summary
              values={{
                name: company.name,
                currency: company.currency,
                timezone: company.timezone,
                role: company.role,
                user_id: user.id,
              }}
            />
          </div>
        </Panel>
      ) : tab === "branches" ? (
        <ResourceTable
          path="/branches"
          columns={columns(["name", "address"])}
          action={
            can("branches.write") &&
            allScope && (
              <AddButton label={t("add")} onClick={() => setForm("branches")} />
            )
          }
        />
      ) : tab === "members" ? (
        <ResourceTable
          path="/memberships"
          columns={columns(["user_id", "role", "status", "scope_mode"])}
          action={
            can("members.manage") && (
              <AddButton label={t("add")} onClick={() => setForm("members")} />
            )
          }
          onSelect={setSelected}
        />
      ) : tab === "sessions" ? (
        <ResourceTable
          path="/auth/sessions"
          columns={columns([
            "created_at",
            "expires_at",
            "revoked_at",
            "current",
          ])}
          onSelect={setSelected}
        />
      ) : (
        <ResourceTable
          path="/audit-events"
          columns={columns(["created_at", "action", "actor_id"])}
          onSelect={setSelected}
        />
      )}{" "}
      {selected && (
        <Detail
          title={t(tab)}
          row={selected}
          onClose={() => setSelected(null)}
          actions={
            tab === "members" && can("members.manage") ? (
              <>
                <Button
                  onClick={() => {
                    setTarget(selected);
                    setSelected(null);
                    setForm("memberEdit");
                  }}
                >
                  {t("edit")}
                </Button>
                <Button
                  secondary
                  onClick={() => {
                    setTarget(selected);
                    setSelected(null);
                    setForm("scope");
                  }}
                >
                  {t("scope_mode")}
                </Button>
              </>
            ) : tab === "sessions" && !selected.revoked_at ? (
              <Button secondary onClick={revoke}>
                {t("revoke")}
              </Button>
            ) : null
          }
        />
      )}{" "}
      {form && (
        <CommandForm
          title={t(
            form === "memberEdit"
              ? "members"
              : form === "scope"
                ? "scope_mode"
                : form,
          )}
          path={paths[form]}
          fields={fields[form]}
          method={
            ["company", "memberEdit", "scope"].includes(form) ? "PATCH" : "POST"
          }
          build={(v) => ({
            ...clean(v),
            ...(form === "company" ? { version: company.version } : {}),
            ...(form === "scope" && v.scope_mode === "ALL"
              ? { branch_ids: [] }
              : {}),
          })}
          onClose={() => setForm("")}
        />
      )}{" "}
      {!!error && <ErrorNotice error={error} locale={locale} />}
    </>
  );
}
