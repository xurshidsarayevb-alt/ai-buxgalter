"use client";
import { useState, type ReactNode } from "react";
import { queryString, type Row } from "@/lib/api";
import {
  useDebounced,
  usePaged,
  useWorkspace,
} from "@/components/workspace-context";
import {
  Button,
  DataTable,
  ErrorNotice,
  Modal,
  Panel,
  Spinner,
  Summary,
  type Column,
  type Field,
  type Option,
  type Values,
} from "@/components/ui";
export const textField = (
  key: string,
  required = true,
  value?: string,
): Field => ({ key, required, value });
export const amountField = (key = "amount", value?: string): Field => ({
  key,
  type: "number",
  required: true,
  value,
  min: "0",
  step: "0.01",
});
export const options = (rows: Row[] | undefined, key = "name"): Option[] =>
  (rows ?? [])
    .filter((r) => r.is_active !== false)
    .map((r) => ({ value: r.id, label: String(r[key] ?? r.id) }));
export function selectField(
  key: string,
  rows: Row[] | undefined,
  required = true,
  value?: string,
): Field {
  return { key, type: "select", options: options(rows), required, value };
}
export function enumField(
  key: string,
  values: string[],
  t: (k: string) => string,
  value?: string,
): Field {
  return {
    key,
    type: "select",
    options: values.map((v) => ({ value: v, label: t(v) })),
    required: true,
    value,
  };
}
export function clean(values: Values): Record<string, unknown> {
  return Object.fromEntries(Object.entries(values).filter(([, v]) => v !== ""));
}
export function str(values: Values, key: string) {
  return String(values[key] ?? "");
}
export function columns(keys: string[]): Column[] {
  return keys.map((key) => ({ key }));
}
export function ResourceTable({
  path,
  title,
  columns: cols,
  action,
  onSelect,
  search = false,
  enabled = true,
}: {
  path: string;
  title?: string;
  columns: Column[];
  action?: ReactNode;
  onSelect?: (row: Row) => void;
  search?: boolean;
  enabled?: boolean;
}) {
  const { t, locale } = useWorkspace(),
    [q, setQ] = useState("");
  const debounced = useDebounced(q);
  const query = usePaged(
    path +
      (debounced
        ? (path.includes("?") ? "&" : "?") +
          "q=" +
          encodeURIComponent(debounced)
        : ""),
    enabled,
  );
  return (
    <Panel title={title} action={action}>
      {search && (
        <div className="panel-body">
          <input
            className="search"
            aria-label={t("search")}
            placeholder={t("search")}
            value={q}
            onChange={(e) => setQ(e.target.value)}
          />
        </div>
      )}
      {query.isPending && enabled ? (
        <Spinner />
      ) : query.error ? (
        <ErrorNotice
          error={query.error}
          locale={locale}
          retry={() => query.refetch()}
        />
      ) : (
        <DataTable rows={query.rows} columns={cols} onSelect={onSelect} />
      )}{" "}
      {query.hasNextPage && (
        <div className="pagination">
          <Button
            secondary
            disabled={query.isFetchingNextPage}
            onClick={() => query.fetchNextPage()}
          >
            {t("more")}
          </Button>
        </div>
      )}
    </Panel>
  );
}
export function Detail({
  title,
  row,
  onClose,
  actions,
}: {
  title: string;
  row: Row;
  onClose: () => void;
  actions?: ReactNode;
}) {
  const values = Object.fromEntries(
    Object.entries(row).filter(
      ([k, v]) =>
        !k.endsWith("_id") &&
        !["id", "version"].includes(k) &&
        typeof v !== "object",
    ),
  );
  return (
    <Modal title={title} onClose={onClose}>
      <Summary values={values} />
      {actions && <div className="actions">{actions}</div>}
    </Modal>
  );
}
export function today() {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Tashkent",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date());
}
export function reportParams(values: Values) {
  return queryString(clean(values));
}
