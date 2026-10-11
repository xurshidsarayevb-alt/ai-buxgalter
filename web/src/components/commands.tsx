"use client";
import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { ApiError } from "@/lib/api";
import { useWorkspace } from "./workspace-context";
import {
  Button,
  ErrorNotice,
  FormFields,
  initialValues,
  Modal,
  Summary,
  type Field,
  type Values,
} from "./ui";

export type Command = {
  path: string;
  body: unknown;
  method?: string;
  title: string;
  preview: Record<string, unknown>;
  key?: string;
};
type Pending = Command & { key: string; uncertain: boolean };
type Commands = {
  execute: (command: Command) => Promise<unknown>;
  busy: boolean;
  pending: Pending | null;
};
const Context = createContext<Commands | null>(null);
export function useCommands() {
  const c = useContext(Context);
  if (!c) throw new Error("Commands required");
  return c;
}
export function CommandsProvider({ children }: { children: ReactNode }) {
  const { api, company, user, t, locale, reload } = useWorkspace(),
    storageKey = "bux-pending:" + user.id + ":" + company.id;
  const [pending, setPending] = useState<Pending | null>(null),
    [busy, setBusy] = useState(false),
    [show, setShow] = useState(false),
    [error, setError] = useState<unknown>(),
    lock = useRef(false);
  useEffect(() => {
    try {
      const raw = sessionStorage.getItem(storageKey);
      if (raw) setPending({ ...JSON.parse(raw), uncertain: true });
    } catch {
      /* No persisted command is sent without explicit confirmation. */
    }
  }, [storageKey]);
  useEffect(() => {
    if (!pending) return;
    const warn = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, [pending]);
  const persist = (value: Pending | null) => {
    if (value) sessionStorage.setItem(storageKey, JSON.stringify(value));
    else sessionStorage.removeItem(storageKey);
    setPending(value);
  };
  const execute = useCallback(
    async (command: Command) => {
      if (lock.current || pending)
        throw new ApiError("PENDING_COMMAND", 409, t("pendingHint"));
      const frozen: Pending = {
        ...command,
        key: command.key ?? crypto.randomUUID(),
        uncertain: false,
      };
      // Persist before the network request. If storage fails, the command is never sent.
      persist(frozen);
      lock.current = true;
      setBusy(true);
      try {
        const result = await api(frozen.path, {
          method: frozen.method ?? "POST",
          body: frozen.body,
          key: frozen.key,
        });
        persist(null);
        reload();
        return result.data;
      } catch (e) {
        const definitive =
          e instanceof ApiError && [400, 403, 404, 409, 422].includes(e.status);
        persist(definitive ? null : { ...frozen, uncertain: true });
        throw e;
      } finally {
        lock.current = false;
        setBusy(false);
      }
    },
    [api, pending, storageKey, reload, t],
  );
  async function retry() {
    if (!pending || lock.current) return;
    lock.current = true;
    setBusy(true);
    setError(undefined);
    try {
      await api(pending.path, {
        method: pending.method ?? "POST",
        body: pending.body,
        key: pending.key,
      });
      persist(null);
      setShow(false);
      reload();
    } catch (e) {
      setError(e);
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  return (
    <Context.Provider value={{ execute, busy, pending }}>
      {pending && !busy && (
        <div className="notice warning">
          <span>{t("pendingHint")}</span>
          <button onClick={() => setShow(true)}>{t("recover")}</button>
        </div>
      )}
      {children}
      {show && pending && (
        <Modal title={pending.title} onClose={() => setShow(false)}>
          <Summary values={pending.preview} />
          <p className="muted">{t("pendingHint")}</p>
          <p className="reference">{pending.key}</p>
          {!!error && <ErrorNotice error={error} locale={locale} />}
          <Button disabled={busy} onClick={retry}>
            {t("retry")}
          </Button>
        </Modal>
      )}
    </Context.Provider>
  );
}
export function CommandForm({
  title,
  fields,
  path,
  method = "POST",
  financial = false,
  build,
  onClose,
  onSuccess,
  children,
}: {
  title: string;
  fields: Field[];
  path: string;
  method?: string;
  financial?: boolean;
  build?: (values: Values) => unknown;
  onClose: () => void;
  onSuccess?: (data: unknown) => void;
  children?: (values: Values, setValues: (v: Values) => void) => ReactNode;
}) {
  const { api, t, locale, reload } = useWorkspace(),
    commands = useCommands();
  const [values, setValues] = useState(() => initialValues(fields)),
    [preview, setPreview] = useState<Command | null>(null),
    [checked, setChecked] = useState(false),
    [busy, setBusy] = useState(false),
    [error, setError] = useState<unknown>();
  const lock = useRef(false);
  useEffect(() => {
    const warn = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, []);
  function prepare() {
    setError(undefined);
    try {
      const body = build
        ? build(values)
        : Object.fromEntries(
            Object.entries(values).filter(([, v]) => v !== ""),
          );
      const human = Object.fromEntries(
        fields
          .filter((f) => values[f.key] !== "")
          .map((f) => [
            f.label ?? t(f.key),
            f.options?.find((o) => o.value === values[f.key])?.label ??
              values[f.key],
          ]),
      );
      const cmd = { path, method, title, body, preview: human };
      if (financial) {
        setPreview(cmd);
        setChecked(false);
      } else void send(cmd);
    } catch (e) {
      setError(e);
    }
  }
  async function send(command: Command) {
    if (lock.current) return;
    lock.current = true;
    setBusy(true);
    setError(undefined);
    try {
      const result = financial
        ? await commands.execute(command)
        : (
            await api(command.path, {
              method: command.method,
              body: command.body,
            })
          ).data;
      reload();
      onSuccess?.(result);
      onClose();
    } catch (e) {
      setError(e);
      if (!commands.pending) setPreview(null);
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  return (
    <Modal
      title={title}
      onClose={() => {
        if (!busy) onClose();
      }}
    >
      {preview ? (
        <>
          <Summary values={preview.preview} />
          <p className="muted">{t("immutableHint")}</p>
          <label className="check">
            <input
              type="checkbox"
              checked={checked}
              onChange={(e) => setChecked(e.target.checked)}
            />
            {t("confirmHint")}
          </label>
          <div className="actions">
            <Button secondary disabled={busy} onClick={() => setPreview(null)}>
              {t("edit")}
            </Button>
            <Button
              disabled={!checked || busy || !!commands.pending}
              onClick={() => send(preview)}
            >
              {busy ? t("loading") : t("confirm")}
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
            fields={fields}
            values={values}
            setValues={setValues}
            disabled={busy}
          />
          {children?.(values, setValues)}
          <div className="actions">
            <Button secondary disabled={busy} onClick={onClose}>
              {t("cancel")}
            </Button>
            <Button
              type="submit"
              disabled={busy || (financial && !!commands.pending)}
            >
              {busy ? t("loading") : t(financial ? "review" : "save")}
            </Button>
          </div>
        </form>
      )}
      {!!error && <ErrorNotice error={error} locale={locale} />}
    </Modal>
  );
}
