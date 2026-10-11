"use client";
import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { X, LoaderCircle, PackageOpen, Plus } from "lucide-react";
import { useWorkspace } from "./workspace-context";
import { displayMoney, displayNumber } from "@/lib/money";
import type { Row } from "@/lib/api";
import { errorText, type Locale, translate } from "@/lib/i18n";

export function Spinner() {
  return (
    <span className="loading" role="status">
      <LoaderCircle className="spin" size={18} />
      <span>…</span>
    </span>
  );
}
export function ErrorNotice({
  error,
  locale,
  retry,
}: {
  error: unknown;
  locale: Locale;
  retry?: () => void;
}) {
  return (
    <div role="alert" className="notice error">
      {errorText(locale, error)}
      {retry && <button onClick={retry}>{translate(locale, "retry")}</button>}
    </div>
  );
}
export function Panel({
  title,
  action,
  children,
  className = "",
}: {
  title?: string;
  action?: ReactNode;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section className={"panel " + className}>
      {(title || action) && (
        <div className="panel-heading">
          <h2>{title}</h2>
          {action}
        </div>
      )}
      {children}
    </section>
  );
}
export function Button({
  children,
  onClick,
  disabled = false,
  secondary = false,
  type = "button",
}: {
  children: ReactNode;
  onClick?: () => void;
  disabled?: boolean;
  secondary?: boolean;
  type?: "button" | "submit";
}) {
  return (
    <button
      type={type}
      className={secondary ? "button secondary" : "button"}
      disabled={disabled}
      onClick={onClick}
    >
      {children}
    </button>
  );
}
export function AddButton({
  label,
  onClick,
}: {
  label: string;
  onClick: () => void;
}) {
  return (
    <Button onClick={onClick}>
      <Plus size={16} />
      {label}
    </Button>
  );
}
export function Modal({
  title,
  children,
  onClose,
}: {
  title: string;
  children: ReactNode;
  onClose: () => void;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const titleId = useId();
  const closeRef = useRef(onClose);
  closeRef.current = onClose;
  useEffect(() => {
    const dialog = ref.current,
      previous = document.activeElement as HTMLElement | null;
    dialog?.showModal();
    const handler = (event: Event) => {
      event.preventDefault();
      closeRef.current();
    };
    dialog?.addEventListener("cancel", handler);
    return () => {
      dialog?.removeEventListener("cancel", handler);
      dialog?.close();
      previous?.focus();
    };
  }, []);
  return (
    <dialog ref={ref} className="modal" aria-labelledby={titleId}>
      <div className="modal-header">
        <h2 id={titleId}>{title}</h2>
        <button
          className="icon-button"
          onClick={onClose}
          aria-label={translate(useWorkspace().locale, "close")}
        >
          <X size={20} />
        </button>
      </div>
      {children}
    </dialog>
  );
}
export type Option = { value: string; label: string };
export type Field = {
  key: string;
  label?: string;
  type?:
    | "text"
    | "number"
    | "date"
    | "email"
    | "tel"
    | "textarea"
    | "select"
    | "checkbox"
    | "multiselect";
  options?: Option[];
  required?: boolean;
  value?: string | boolean | string[];
  hint?: string;
  min?: string;
  max?: string;
  step?: string;
  readOnly?: boolean;
};
export type Values = Record<string, string | boolean | string[]>;
export function FormFields({
  fields,
  values,
  setValues,
  disabled = false,
}: {
  fields: Field[];
  values: Values;
  setValues: (v: Values) => void;
  disabled?: boolean;
}) {
  const { t } = useWorkspace(),
    prefix = useId();
  return (
    <div className="fields">
      {fields.map((field) => {
        const id = prefix + field.key,
          label = field.label ?? t(field.key),
          value = values[field.key] ?? "";
        const change = (v: string | boolean | string[]) =>
          setValues({ ...values, [field.key]: v });
        return (
          <label
            className={
              field.type === "textarea" || field.type === "multiselect"
                ? "field wide"
                : "field"
            }
            htmlFor={id}
            key={field.key}
          >
            <span>
              {label}
              {field.required && <span aria-hidden="true"> *</span>}
            </span>
            {field.type === "select" ? (
              <select
                id={id}
                name={field.key}
                value={String(value)}
                required={field.required}
                disabled={disabled || field.readOnly}
                onChange={(e) => change(e.target.value)}
              >
                <option value="">{t("none")}</option>
                {field.options?.map((o) => (
                  <option value={o.value} key={o.value}>
                    {o.label}
                  </option>
                ))}
              </select>
            ) : field.type === "multiselect" ? (
              <select
                id={id}
                multiple
                name={field.key}
                value={Array.isArray(value) ? value : []}
                disabled={disabled}
                onChange={(e) =>
                  change(Array.from(e.target.selectedOptions, (o) => o.value))
                }
              >
                {field.options?.map((o) => (
                  <option value={o.value} key={o.value}>
                    {o.label}
                  </option>
                ))}
              </select>
            ) : field.type === "textarea" ? (
              <textarea
                id={id}
                name={field.key}
                value={String(value)}
                maxLength={2000}
                required={field.required}
                disabled={disabled}
                onChange={(e) => change(e.target.value)}
              />
            ) : field.type === "checkbox" ? (
              <input
                id={id}
                name={field.key}
                type="checkbox"
                checked={value === true}
                disabled={disabled}
                onChange={(e) => change(e.target.checked)}
              />
            ) : (
              <input
                id={id}
                name={field.key}
                type={field.type ?? "text"}
                value={String(value)}
                required={field.required}
                disabled={disabled}
                readOnly={field.readOnly}
                min={field.min ?? (field.type === "number" ? "0" : undefined)}
                max={field.max}
                step={
                  field.step ?? (field.type === "number" ? "0.01" : undefined)
                }
                maxLength={500}
                onChange={(e) => change(e.target.value)}
              />
            )}{" "}
            {field.hint && <small>{field.hint}</small>}
          </label>
        );
      })}
    </div>
  );
}
export function initialValues(fields: Field[]): Values {
  return Object.fromEntries(
    fields.map((f) => [
      f.key,
      f.value ??
        (f.type === "checkbox" ? false : f.type === "multiselect" ? [] : ""),
    ]),
  );
}
export function Summary({ values }: { values: Record<string, unknown> }) {
  const { t, locale } = useWorkspace();
  return (
    <dl className="summary">
      {Object.entries(values)
        .filter(([, v]) => v !== null && v !== undefined && v !== "")
        .map(([key, value]) => (
          <div key={key}>
            <dt>{t(key)}</dt>
            <dd>
              {typeof value === "string" && /^-?\d+\.\d+$/.test(value)
                ? displayNumber(value, locale)
                : Array.isArray(value)
                  ? value.join(", ")
                  : typeof value === "object"
                    ? "—"
                    : t(String(value))}
            </dd>
          </div>
        ))}
    </dl>
  );
}
export type Column = {
  key: string;
  label?: string;
  render?: (row: Row) => ReactNode;
};
export function DataTable({
  rows,
  columns,
  onSelect,
}: {
  rows: Row[];
  columns: Column[];
  onSelect?: (row: Row) => void;
}) {
  const { t, locale } = useWorkspace();
  if (!rows.length)
    return (
      <div className="empty">
        <PackageOpen size={28} />
        <p>{t("empty")}</p>
      </div>
    );
  return (
    <div className="table-wrap">
      <table>
        <thead>
          <tr>
            {columns.map((c) => (
              <th key={c.key} scope="col">
                {c.label ?? t(c.key)}
              </th>
            ))}
            {onSelect && <th scope="col">{t("review")}</th>}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, i) => (
            <tr key={row.id ?? i}>
              {columns.map((c) => (
                <td key={c.key}>
                  {c.render ? c.render(row) : cell(row[c.key], t, locale)}
                </td>
              ))}
              {onSelect && (
                <td>
                  <button className="text-button" onClick={() => onSelect(row)}>
                    {t("review")}
                  </button>
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
function cell(
  value: unknown,
  t: (k: string) => string,
  locale: Locale,
): ReactNode {
  if (value === null || value === undefined) return "—";
  if (typeof value === "boolean") return t(value ? "active" : "inactive");
  if (typeof value === "object") return "—";
  const s = String(value);
  if (/^\d{4}-\d\d-\d\dT/.test(s))
    return new Date(s).toLocaleString(locale === "uz" ? "uz-UZ" : "ru-RU", {
      timeZone: "Asia/Tashkent",
    });
  if (/^-?\d+\.\d+$/.test(s)) return displayNumber(s, locale);
  return t(s);
}
export function Tabs({
  tabs,
  value,
  onChange,
}: {
  tabs: { key: string; label: string }[];
  value: string;
  onChange: (v: string) => void;
}) {
  return (
    <div className="tabs" role="tablist">
      {tabs.map((tab) => (
        <button
          role="tab"
          aria-selected={value === tab.key}
          className={value === tab.key ? "selected" : ""}
          onClick={() => onChange(tab.key)}
          key={tab.key}
        >
          {tab.label}
        </button>
      ))}
    </div>
  );
}
export function Money({ value }: { value: unknown }) {
  const { locale } = useWorkspace();
  return (
    <span className="money">
      {displayMoney(value, locale)} <small>UZS</small>
    </span>
  );
}
