"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import {
  QueryClient,
  QueryClientProvider,
  useQuery,
  useQueryClient,
} from "@tanstack/react-query";
import {
  ArrowUpRight,
  BarChart3,
  Boxes,
  Building2,
  ChevronDown,
  FileImage,
  LayoutDashboard,
  LogOut,
  Menu,
  MessageSquare,
  Package,
  Settings,
  ShoppingBag,
  Users,
  Wallet,
  X,
  HandCoins,
  Eye,
  EyeOff,
} from "lucide-react";
import { apiClient, arrayData, request, type Row } from "@/lib/api";
import { displayDate, errorText, translate, type Locale } from "@/lib/i18n";
import { WorkspaceContext, type Workspace } from "./workspace-context";
import { CommandsProvider, CommandForm } from "./commands";
import { Button, ErrorNotice, Spinner } from "./ui";
import { PageContent } from "@/features/pages";
import { Recovery } from "./recovery";
const navigation = [
  ["dashboard", LayoutDashboard, "reports.read"],
  ["sales", ShoppingBag, "sales.read"],
  ["products", Package, "products.read"],
  ["inventory", Boxes, "inventory.read"],
  ["finance", Wallet, "cash.read"],
  ["debts", HandCoins, "debts.read"],
  ["customers", Users, "customers.read"],
  ["reports", BarChart3, "reports.read"],
  ["ai", MessageSquare, "ai.read"],
  ["documents", FileImage, "documents.read"],
  ["settings", Settings, "company.read"],
] as const;
const defaults = {
  queries: {
    retry: (count: number, error: unknown) =>
      !(error as { status?: number })?.status && count < 1,
    refetchOnWindowFocus: true,
  },
};
export function App({ locale, section }: { locale: Locale; section: string }) {
  const [client] = useState(
    () => new QueryClient({ defaultOptions: defaults }),
  );
  return (
    <QueryClientProvider client={client}>
      <Gate locale={locale} section={section} />
    </QueryClientProvider>
  );
}
function Gate({ locale, section }: { locale: Locale; section: string }) {
  const queryClient = useQueryClient();
  const session = useQuery({
    queryKey: ["session"],
    queryFn: async () =>
      (await request<{ user: Row; csrf: string }>("/api/auth/session")).data,
    retry: false,
    refetchOnWindowFocus: false,
  });
  useEffect(() => {
    document.documentElement.lang = locale;
  }, [locale]);
  useEffect(() => {
    const expired = () => {
      void queryClient.invalidateQueries({ queryKey: ["session"] });
    };
    window.addEventListener("bux-unauthorized", expired);
    return () => window.removeEventListener("bux-unauthorized", expired);
  }, [queryClient]);
  if (session.isPending)
    return (
      <div className="full-loading">
        <Spinner />
      </div>
    );
  if (session.error) {
    if ((session.error as { status?: number }).status === 401)
      return (
        <Auth
          locale={locale}
          onLogin={() =>
            queryClient.invalidateQueries({ queryKey: ["session"] })
          }
        />
      );
    return (
      <main className="auth-card">
        <ErrorNotice
          error={session.error}
          locale={locale}
          retry={() => session.refetch()}
        />
      </main>
    );
  }
  return (
    <CompanyGate
      locale={locale}
      section={section}
      user={session.data.user}
      csrf={session.data.csrf}
    />
  );
}
function Auth({ locale, onLogin }: { locale: Locale; onLogin: () => void }) {
  const [recovery, setRecovery] = useState<"VERIFY" | "RESET" | null>(null);
  const t = (key: string) => translate(locale, key),
    [register, setRegister] = useState(false),
    [show, setShow] = useState(false),
    [busy, setBusy] = useState(false),
    [error, setError] = useState<unknown>(),
    [saved, setSaved] = useState(false);
  async function submit(form: FormData) {
    if (busy) return;
    setBusy(true);
    setError(undefined);
    const identifier = String(form.get("identifier")).trim();
    try {
      await request("/api/auth/" + (register ? "register" : "login"), {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(
          register
            ? {
                name: form.get("name"),
                ...(identifier.includes("@")
                  ? { email: identifier }
                  : { phone: identifier }),
                password: form.get("password"),
              }
            : { identifier, password: form.get("password") },
        ),
      });
      if (register) {
        setRegister(false);
        setSaved(true);
      } else onLogin();
    } catch (e) {
      setError(e);
    } finally {
      setBusy(false);
    }
  }
  return (
    <main className="auth">
      <div className="auth-story">
        <a className="brand" href="/uz/dashboard">
          <span className="brand-mark">b</span>
          <span>AI Buxgalter</span>
        </a>
        <div>
          <span className="eyebrow">MINI ERP · UZBEKISTAN</span>
          <h1>{t("welcome")}</h1>
          <p>{t("welcomeBody")}</p>
          <div className="story-grid">
            <span>
              <ShoppingBag />
              {t("sales")}
            </span>
            <span>
              <Boxes />
              {t("inventory")}
            </span>
            <span>
              <Wallet />
              {t("finance")}
            </span>
          </div>
        </div>
        <small>UZS · Asia/Tashkent</small>
      </div>
      <section className="auth-side">
        <a
          className="language"
          href={"/" + (locale === "uz" ? "ru" : "uz") + "/dashboard"}
        >
          {locale === "uz" ? "Русский" : "O‘zbekcha"}
        </a>
        <div className="auth-card">
          {recovery ? (
            <Recovery
              locale={locale}
              purpose={recovery}
              back={() => {
                setRecovery(null);
                setRegister(false);
                setError(undefined);
              }}
            />
          ) : (
            <>
              <span className="eyebrow">AI BUXGALTER</span>
              <h2>{t(register ? "register" : "login")}</h2>
              {saved && (
                <div className="notice success">
                  {t("done")}. {t("login")}
                </div>
              )}
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  void submit(new FormData(e.currentTarget));
                }}
              >
                {register && (
                  <label className="field">
                    <span>{t("personName")}</span>
                    <input
                      name="name"
                      required
                      autoComplete="name"
                      maxLength={160}
                    />
                  </label>
                )}
                <label className="field">
                  <span>{t("identifier")}</span>
                  <input
                    name="identifier"
                    required
                    autoComplete="username"
                    maxLength={254}
                  />
                </label>
                <label className="field">
                  <span>{t("password")}</span>
                  <span className="password">
                    <input
                      name="password"
                      aria-label={t("password")}
                      type={show ? "text" : "password"}
                      required
                      minLength={register ? 12 : 1}
                      maxLength={128}
                      autoComplete={
                        register ? "new-password" : "current-password"
                      }
                    />
                    <button
                      type="button"
                      onClick={() => setShow(!show)}
                      aria-label={t(show ? "hidePassword" : "showPassword")}
                    >
                      {show ? <EyeOff size={18} /> : <Eye size={18} />}
                    </button>
                  </span>
                  {register && <small>{t("passwordHint")}</small>}
                </label>
                {!!error && <ErrorNotice error={error} locale={locale} />}
                <Button type="submit" disabled={busy}>
                  {busy ? t("loading") : t(register ? "register" : "login")}
                  <ArrowUpRight size={18} />
                </Button>
              </form>
              <button
                className="text-button auth-switch"
                onClick={() => {
                  setRegister(!register);
                  setError(undefined);
                  setSaved(false);
                }}
              >
                {t(register ? "login" : "register")}
              </button>
              <button
                className="text-button auth-switch"
                onClick={() => setRecovery("VERIFY")}
              >
                {locale === "uz" ? "Hisobni tasdiqlash" : "Подтвердить аккаунт"}
              </button>
              <button
                className="text-button auth-switch"
                onClick={() => setRecovery("RESET")}
              >
                {locale === "uz" ? "Parolni unutdingizmi?" : "Забыли пароль?"}
              </button>
            </>
          )}
        </div>
      </section>
    </main>
  );
}
function CompanyGate({
  locale,
  section,
  user,
  csrf,
}: {
  locale: Locale;
  section: string;
  user: Row;
  csrf: string;
}) {
  const queryClient = useQueryClient(),
    api = useMemo(() => apiClient("", csrf), [csrf]);
  const [selected, setSelected] = useState(""),
    [creating, setCreating] = useState(false),
    [logoutError, setLogoutError] = useState<unknown>();
  const t = useCallback((k: string) => translate(locale, k), [locale]);
  const companies = useQuery({
    queryKey: ["companies"],
    queryFn: async ({ signal }) => {
      const rows: Row[] = [];
      let cursor: string | undefined;
      do {
        const page = await api(
          "/companies?limit=100" + (cursor ? "&after=" + cursor : ""),
          { signal },
        );
        rows.push(...arrayData(page.data));
        cursor = page.meta?.next_cursor ?? undefined;
      } while (cursor);
      return rows;
    },
  });
  useEffect(() => {
    if (!companies.data) return;
    const saved = sessionStorage.getItem("bux-company:" + user.id);
    if (!selected || !companies.data.some((c) => c.id === selected))
      setSelected(
        companies.data.find((c) => c.id === saved)?.id ??
          companies.data[0]?.id ??
          "",
      );
  }, [companies.data, selected, user.id]);
  const company = useQuery({
    queryKey: ["company", selected],
    queryFn: async ({ signal }) =>
      (await api("/companies/" + selected, { signal })).data as Row,
    enabled: !!selected,
    staleTime: 15000,
  });
  function select(id: string) {
    sessionStorage.setItem("bux-company:" + user.id, id);
    setSelected(id);
  }
  async function logout() {
    if (
      selected &&
      sessionStorage.getItem("bux-pending:" + user.id + ":" + selected)
    ) {
      setLogoutError(new Error(t("pendingHint")));
      return;
    }
    try {
      await request("/api/auth/logout", {
        method: "POST",
        headers: { "X-CSRF-Token": csrf },
      });
      queryClient.clear();
      location.assign("/" + locale + "/dashboard");
    } catch (e) {
      setLogoutError(e);
    }
  }
  const creationContext: Workspace = {
    locale,
    t,
    api,
    company: { id: "" },
    user,
    csrf,
    can: () => false,
    reload: () => {
      void queryClient.invalidateQueries({ queryKey: ["companies"] });
    },
  };
  if (companies.isPending)
    return (
      <div className="full-loading">
        <Spinner />
      </div>
    );
  if (companies.error)
    return (
      <ErrorNotice
        error={companies.error}
        locale={locale}
        retry={() => companies.refetch()}
      />
    );
  const picker = (
    <div className="company-picker">
      <Building2 size={18} />
      <select
        aria-label={t("company")}
        value={selected}
        onChange={(e) => select(e.target.value)}
      >
        {companies.data.map((c) => (
          <option key={c.id} value={c.id}>
            {String(c.name)}
          </option>
        ))}
      </select>
      <ChevronDown size={14} />
    </div>
  );
  return (
    <>
      {!companies.data.length ? (
        <main className="onboarding">
          <span className="brand-mark">b</span>
          <h1>{t("welcome")}</h1>
          <p>{t("setupHint")}</p>
          <Button onClick={() => setCreating(true)}>{t("newCompany")}</Button>
          <button className="text-button" onClick={logout}>
            {t("logout")}
          </button>
        </main>
      ) : company.isPending ? (
        <div className="full-loading">
          <Spinner />
        </div>
      ) : company.error ? (
        <div className="auth-card">
          {picker}
          <ErrorNotice
            error={company.error}
            locale={locale}
            retry={() => company.refetch()}
          />
        </div>
      ) : (
        <WorkspaceShell
          key={
            user.id +
            selected +
            JSON.stringify([
              company.data.role,
              company.data.permissions,
              company.data.branch_ids,
              company.data.scope_mode,
            ])
          }
          {...{ locale, section, user, csrf }}
          company={company.data}
          picker={picker}
          createCompany={() => setCreating(true)}
          logout={logout}
          reloadCompany={() => {
            void company.refetch();
            void companies.refetch();
          }}
        />
      )}
      {!!logoutError && (
        <div className="floating-error">
          <ErrorNotice error={logoutError} locale={locale} />
        </div>
      )}
      {creating && (
        <WorkspaceContext.Provider value={creationContext}>
          <CommandsProvider>
            <CommandForm
              title={t("newCompany")}
              path="/companies"
              fields={[{ key: "name", required: true }]}
              onClose={() => setCreating(false)}
              onSuccess={(data) => select((data as Row).id)}
            />
          </CommandsProvider>
        </WorkspaceContext.Provider>
      )}
    </>
  );
}
function WorkspaceShell({
  locale,
  section,
  user,
  csrf,
  company,
  picker,
  createCompany,
  logout,
  reloadCompany,
}: {
  locale: Locale;
  section: string;
  user: Row;
  csrf: string;
  company: Row;
  picker: React.ReactNode;
  createCompany: () => void;
  logout: () => void;
  reloadCompany: () => void;
}) {
  const [client] = useState(
      () => new QueryClient({ defaultOptions: defaults }),
    ),
    [menu, setMenu] = useState(false);
  const api = useMemo(() => apiClient(company.id, csrf), [company.id, csrf]),
    t = useCallback((key: string) => translate(locale, key), [locale]);
  const can = useCallback(
    (permission: string) =>
      (company.permissions as string[]).includes(permission),
    [company.permissions],
  );
  const reload = useCallback(() => {
    void client.invalidateQueries();
    reloadCompany();
  }, [client, reloadCompany]);
  const context = { locale, t, api, company, user, csrf, can, reload };
  const available = navigation.filter(([, , permission]) => can(permission)),
    current = available.some(([id]) => id === section)
      ? section
      : section === "dashboard"
        ? can("sales.read")
          ? "sales"
          : "inventory"
        : section;
  useEffect(() => () => client.clear(), [client]);
  return (
    <QueryClientProvider client={client}>
      <WorkspaceContext.Provider value={context}>
        <div className="app-shell">
          <a className="skip" href="#main">
            {t("dashboard")}
          </a>
          <aside className={"sidebar " + (menu ? "open" : "")}>
            <a href={"/" + locale + "/dashboard"} className="brand">
              <span className="brand-mark">b</span>
              <span>
                AI Buxgalter<small>{t("businessManagement")}</small>
              </span>
            </a>
            <button
              className="mobile-close icon-button"
              aria-label={t("close")}
              onClick={() => setMenu(false)}
            >
              <X />
            </button>
            {picker}
            <button className="text-button new-company" onClick={createCompany}>
              + {t("newCompany")}
            </button>
            <nav aria-label={t("menu")}>
              {available.map(([id, Icon]) => (
                <a
                  aria-current={current === id ? "page" : undefined}
                  href={"/" + locale + "/" + id}
                  key={id}
                >
                  <Icon size={19} />
                  {t(id)}
                  {id === "ai" && <span className="beta">AI</span>}
                </a>
              ))}
            </nav>
            <div className="sidebar-bottom">
              <span className="avatar">
                {String(user.name ?? "?").slice(0, 1)}
              </span>
              <div>
                <strong>{String(user.name)}</strong>
                <small>{t(String(company.role))}</small>
              </div>
              <button
                className="icon-button"
                onClick={logout}
                aria-label={t("logout")}
              >
                <LogOut size={17} />
              </button>
            </div>
          </aside>
          <div className="workspace">
            <header className="topbar">
              <button
                className="icon-button mobile-menu"
                aria-label={t("menu")}
                onClick={() => setMenu(true)}
              >
                <Menu />
              </button>
              <div className="breadcrumb">
                {String(company.name)} <span>/</span>{" "}
                <strong>{t(current)}</strong>
              </div>
              <a
                className="language"
                href={"/" + (locale === "uz" ? "ru" : "uz") + "/" + current}
              >
                {locale === "uz" ? "RU" : "UZ"}
              </a>
              <span className="currency">UZS</span>
            </header>
            <main id="main" className="main">
              <div className="page-title">
                <div>
                  <span className="eyebrow">{String(company.name)}</span>
                  <h1>{t(current)}</h1>
                </div>
                <span className="date-label">{displayDate(locale)}</span>
              </div>
              <CommandsProvider>
                {available.some(([id]) => id === current) ? (
                  <PageContent section={current} />
                ) : (
                  <div className="notice">{t("noAccess")}</div>
                )}
              </CommandsProvider>
            </main>
          </div>
          <nav className="bottom-nav" aria-label={t("menu")}>
            {available
              .filter(([id]) =>
                ["dashboard", "sales", "inventory", "finance"].includes(id),
              )
              .slice(0, 4)
              .map(([id, Icon]) => (
                <a
                  aria-current={current === id ? "page" : undefined}
                  href={"/" + locale + "/" + id}
                  key={id}
                >
                  <Icon size={20} />
                  <span>{t(id)}</span>
                </a>
              ))}
            <button onClick={() => setMenu(true)}>
              <Menu size={20} />
              <span>{t("menu")}</span>
            </button>
          </nav>
        </div>
      </WorkspaceContext.Provider>
    </QueryClientProvider>
  );
}
