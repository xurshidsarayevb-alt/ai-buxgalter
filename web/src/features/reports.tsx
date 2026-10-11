"use client";
import { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { ArrowRight, TrendingUp, Wallet, HandCoins, Coins } from "lucide-react";
import {
  useOptions,
  useResource,
  useWorkspace,
} from "@/components/workspace-context";
import { ApiError, queryString, type Row } from "@/lib/api";
import { displayMoney } from "@/lib/money";
import {
  Button,
  DataTable,
  ErrorNotice,
  FormFields,
  Money,
  Panel,
  Spinner,
  Summary,
  type Values,
} from "@/components/ui";
import { columns, enumField, selectField, today } from "./common";
function useFilters() {
  const { t } = useWorkspace();
  const branches = useOptions("/branches"),
    [values, setValues] = useState<Values>({
      date_from: today().slice(0, 8) + "01",
      date_to: today(),
      branch_id: "",
      group_by: "day",
    });
  return {
    values,
    setValues,
    fields: [
      { key: "date_from", type: "date" as const, required: true },
      { key: "date_to", type: "date" as const, required: true },
      selectField("branch_id", branches.data, false),
      enumField("group_by", ["day", "month"], t, "day"),
    ],
    params: queryString(values),
  };
}
function Filters({ filter }: { filter: ReturnType<typeof useFilters> }) {
  return (
    <div className="filter-grid">
      <FormFields
        fields={filter.fields}
        values={filter.values}
        setValues={filter.setValues}
      />
    </div>
  );
}
export function Dashboard() {
  const { t, locale, can } = useWorkspace(),
    filter = useFilters();
  const query = useResource("/dashboard" + filter.params);
  const data = query.data as
    Record<string, Record<string, unknown>> | undefined;
  const branches = useOptions("/branches");
  if (query.isPending)
    return (
      <>
        <Filters filter={filter} />
        <Spinner />
      </>
    );
  if (query.error)
    return (
      <>
        <Filters filter={filter} />
        <ErrorNotice
          error={query.error}
          locale={locale}
          retry={() => query.refetch()}
        />
      </>
    );
  const stats = [
    { key: "revenue", value: data?.sales.revenue, Icon: TrendingUp },
    { key: "expenses", value: data?.expenses.expenses, Icon: Wallet },
    { key: "receivable", value: data?.debts.receivable, Icon: HandCoins },
    {
      key: can("reports.profit") ? "operating_result" : "payable",
      value: can("reports.profit")
        ? data?.profit_loss?.operating_result
        : data?.debts.payable,
      Icon: Coins,
    },
  ];
  const series = (data?.sales_series ?? []) as unknown as Row[];
  const maximum = Math.max(1, ...series.map((row) => Number(row.revenue)));
  return (
    <>
      <Filters filter={filter} />
      {!branches.data?.length && <div className="notice">{t("setupHint")}</div>}
      <div className="cards">
        {stats.map((s, i) => (
          <article className={"stat " + (i === 0 ? "accent" : "")} key={s.key}>
            <div className="stat-label">
              {t(s.key)}
              <s.Icon size={16} />
            </div>
            <strong>
              <Money value={s.value} />
            </strong>
            <small>
              {String(filter.values.date_from)} —{" "}
              {String(filter.values.date_to)}
            </small>
          </article>
        ))}
      </div>
      <div className="two-columns">
        <Panel title={t("revenue")} action={<span className="badge">UZS</span>}>
          <div className="chart" role="img" aria-label={t("revenue")}>
            {series.map((row) => (
              <div
                key={String(row.period)}
                className="chart-column"
                title={
                  String(row.period) +
                  ": " +
                  displayMoney(row.revenue, locale) +
                  " UZS"
                }
              >
                <div
                  className="chart-bar"
                  style={{
                    height: (Number(row.revenue) / maximum) * 160 + "px",
                  }}
                />
                <span className="chart-label">
                  {String(row.period).slice(5)}
                </span>
              </div>
            ))}
          </div>
          <p className="chart-caption">
            Asia/Tashkent · {t("source")}: {t("sales")}
          </p>
          <details className="panel-body">
            <summary>{t("review")}</summary>
            <DataTable
              rows={series}
              columns={columns(["period", "sale_count", "revenue"])}
            />
          </details>
        </Panel>
        <Panel title={t("setup")}>
          <div className="setup-list">
            {["settings", "products", "inventory", "finance", "sales"]
              .filter((id) => id !== "finance" || can("cash.read"))
              .map((id) => (
                <a key={id} href={"/" + locale + "/" + id}>
                  {t(id)}
                  <ArrowRight size={15} />
                </a>
              ))}
          </div>
          <div className="panel-body">
            <Summary
              values={{
                low_stock_count: data?.inventory.low_stock_count,
                overdue_receivable: data?.debts.overdue_receivable,
              }}
            />
          </div>
        </Panel>
      </div>
    </>
  );
}
type Report = {
  rows: Row[];
  summary: Record<string, unknown>;
  next_cursor: string | null;
  notes?: string[];
  date_from: string;
  date_to: string;
  timezone: string;
};
export function Reports() {
  const { api, company, csrf, t, locale, can } = useWorkspace(),
    filter = useFilters(),
    [name, setName] = useState("sales"),
    [cursor, setCursor] = useState(""),
    [error, setError] = useState<unknown>(),
    [downloading, setDownloading] = useState(false);
  const names = [
    "sales",
    "expenses",
    ...(can("reports.profit") ? ["profit-loss"] : []),
    "cashflow",
    "debts",
    "inventory",
    "product-sales",
    ...(can("reports.profit") ? ["product-profitability"] : []),
  ];
  const query = useQuery({
    queryKey: [company.id, "report", name, filter.params, cursor],
    queryFn: async ({ signal }) =>
      (
        await api(
          "/reports/" +
            name +
            filter.params +
            (cursor ? "&after=" + cursor : ""),
          { signal },
        )
      ).data as Report,
  });
  const data = query.data;
  async function download(format: string) {
    if (downloading) return;
    setDownloading(true);
    setError(undefined);
    try {
      const response = await fetch(
        "/api/backend/reports/" + name + "/export/" + format + filter.params,
        { headers: { "X-Company-ID": company.id }, cache: "no-store" },
      );
      if (!response.ok) {
        const body = await response.json();
        throw new ApiError(
          body.error?.code,
          response.status,
          body.error?.message,
        );
      }
      const blob = await response.blob(),
        url = URL.createObjectURL(blob),
        a = document.createElement("a");
      a.href = url;
      a.download = name + "-" + String(filter.values.date_to) + "." + format;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (e) {
      setError(e);
    } finally {
      setDownloading(false);
    }
  }
  return (
    <>
      <div className="toolbar">
        <select
          aria-label={t("reports")}
          style={{ maxWidth: 260 }}
          value={name}
          onChange={(e) => {
            setName(e.target.value);
            setCursor("");
          }}
        >
          {names.map((n) => (
            <option value={n} key={n}>
              {t(n)}
            </option>
          ))}
        </select>
        <div className="toolbar-group">
          <Button
            secondary
            disabled={downloading}
            onClick={() => download("xlsx")}
          >
            Excel
          </Button>
          <Button
            secondary
            disabled={downloading}
            onClick={() => download("pdf")}
          >
            PDF
          </Button>
        </div>
      </div>
      <Filters
        filter={{
          ...filter,
          setValues: (v) => {
            setCursor("");
            filter.setValues(v);
          },
        }}
      />
      {!!error && <ErrorNotice error={error} locale={locale} />}{" "}
      {query.isPending ? (
        <Spinner />
      ) : query.error ? (
        <ErrorNotice
          error={query.error}
          locale={locale}
          retry={() => query.refetch()}
        />
      ) : (
        data && (
          <>
            <div className="cards">
              {Object.entries(data.summary)
                .slice(0, 4)
                .map(([key, value]) => (
                  <div className="stat" key={key}>
                    <span className="stat-label">{t(key)}</span>
                    <strong>
                      {typeof value === "number" ? (
                        value
                      ) : (
                        <Money value={value} />
                      )}
                    </strong>
                  </div>
                ))}
            </div>
            <Panel title={t(name)}>
              <DataTable
                rows={data.rows}
                columns={columns(
                  Object.keys(data.rows[0] ?? {}).filter(
                    (k) => k !== "id" && !k.endsWith("_id"),
                  ),
                )}
              />
              {(cursor || data.next_cursor) && (
                <div className="pagination">
                  {cursor && (
                    <Button secondary onClick={() => setCursor("")}>
                      {t("refresh")}
                    </Button>
                  )}
                  {data.next_cursor && (
                    <Button onClick={() => setCursor(data.next_cursor!)}>
                      {t("more")}
                    </Button>
                  )}
                </div>
              )}
              <details className="panel-body">
                <summary>{t("review")}</summary>
                <Summary values={data.summary} />
              </details>
            </Panel>
            {data.notes?.map((n, i) => (
              <p className="muted" key={i}>
                {n}
              </p>
            ))}
            <p className="muted">
              {data.date_from} — {data.date_to} · {data.timezone}
            </p>
          </>
        )
      )}
    </>
  );
}
