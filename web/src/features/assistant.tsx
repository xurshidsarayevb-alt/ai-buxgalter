"use client";
import { useRef, useState } from "react";
import {
  useOptions,
  useResource,
  useWorkspace,
} from "@/components/workspace-context";
import { useCommands } from "@/components/commands";
import {
  Button,
  DataTable,
  ErrorNotice,
  FormFields,
  Panel,
  Spinner,
  Summary,
  type Values,
} from "@/components/ui";
import type { Row } from "@/lib/api";
import { columns, selectField } from "./common";

export function ActionCard({ id }: { id: string }) {
  const { api, t, locale, reload } = useWorkspace(),
    commands = useCommands(),
    query = useResource("/ai/actions/" + id),
    [checked, setChecked] = useState(false),
    [error, setError] = useState<unknown>(),
    [cancelling, setCancelling] = useState(false);
  const action = query.data as Row | undefined;
  async function confirm() {
    if (!action || !checked) return;
    setError(undefined);
    try {
      await commands.execute({
        path: "/ai/actions/" + id + "/confirm",
        body: { confirmed: true, payload_hash: action.payload_hash },
        title: t("confirm"),
        preview: action.preview as Record<string, unknown>,
      });
      setChecked(false);
      void query.refetch();
    } catch (e) {
      setError(e);
      void query.refetch();
    }
  }
  async function cancel() {
    if (cancelling) return;
    setCancelling(true);
    setError(undefined);
    try {
      await api("/ai/actions/" + id + "/cancel", { method: "POST" });
      reload();
    } catch (e) {
      setError(e);
    } finally {
      setCancelling(false);
    }
  }
  return (
    <Panel title={t("review")}>
      {query.isPending ? (
        <Spinner />
      ) : query.error ? (
        <ErrorNotice error={query.error} locale={locale} />
      ) : (
        action && (
          <div className="panel-body">
            <span className="badge">{t(String(action.status))}</span>
            <Summary values={action.preview as Record<string, unknown>} />
            {action.status === "PENDING" && (
              <>
                <p className="muted">
                  {t("due_date")}:{" "}
                  {new Date(String(action.expires_at)).toLocaleTimeString(
                    locale === "uz" ? "uz-UZ" : "ru-RU",
                    { timeZone: "Asia/Tashkent" },
                  )}
                </p>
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
                    disabled={commands.busy || cancelling}
                    onClick={cancel}
                  >
                    {t("cancel")}
                  </Button>
                  <Button
                    disabled={
                      !checked ||
                      commands.busy ||
                      cancelling ||
                      !!commands.pending
                    }
                    onClick={confirm}
                  >
                    {t("confirm")}
                  </Button>
                </div>
              </>
            )}
            {action.status === "EXECUTED" && (
              <p className="notice success">{t("confirmed")}</p>
            )}
          </div>
        )
      )}
      {!!error && <ErrorNotice error={error} locale={locale} />}
    </Panel>
  );
}
export function Facts({
  data,
  depth = 0,
}: {
  data: Record<string, unknown>;
  depth?: number;
}) {
  const { t } = useWorkspace();
  if (depth > 3) return null;
  const primitive = Object.fromEntries(
    Object.entries(data).filter(
      ([key, value]) =>
        value !== null &&
        typeof value !== "object" &&
        !key.endsWith("_id") &&
        !["id", "next_cursor", "ranking", "method"].includes(key),
    ),
  );
  return (
    <>
      <Summary values={primitive} />
      {Object.entries(data).map(([key, value]) => {
        if (!value || typeof value !== "object") return null;
        if (Array.isArray(value)) {
          if (!value.length) return null;
          if (typeof value[0] === "object")
            return (
              <div key={key}>
                <h3>{t(key)}</h3>
                <DataTable
                  rows={value as Row[]}
                  columns={columns(
                    Object.keys(value[0]).filter(
                      (k) => k !== "id" && !k.endsWith("_id"),
                    ),
                  )}
                />
              </div>
            );
          return (
            <p className="muted" key={key}>
              {value.map((v) => t(String(v))).join(" · ")}
            </p>
          );
        }
        return (
          <div className="panel-body" key={key}>
            <h3>{t(key)}</h3>
            <Facts data={value as Record<string, unknown>} depth={depth + 1} />
          </div>
        );
      })}
    </>
  );
}
export function Assistant() {
  const { api, t, locale, can, reload } = useWorkspace(),
    [conversation, setConversation] = useState(""),
    [text, setText] = useState(""),
    [branch, setBranch] = useState<Values>({ branch_id: "" }),
    [busy, setBusy] = useState(false),
    [error, setError] = useState<unknown>();
  const pending = useRef<Record<string, unknown> | null>(null),
    lock = useRef(false);
  const branches = useOptions("/branches"),
    conversations = useOptions("/ai/conversations"),
    messages = useOptions("/ai/conversations/" + conversation, !!conversation);
  const sorted = [...(messages.data ?? [])].sort((a, b) =>
    String(a.created_at).localeCompare(String(b.created_at)),
  );
  const prompts =
    locale === "uz"
      ? [
          "Bugungi savdo qancha?",
          "Qarzlar qancha?",
          "Eng ko‘p sotilgan mahsulotlar",
          "Omborda nimalar kam qolgan?",
        ]
      : [
          "Сколько продаж сегодня?",
          "Какие есть долги?",
          "Самые продаваемые товары",
          "Какие товары заканчиваются?",
        ];
  async function send() {
    if (lock.current || (!pending.current && !text.trim())) return;
    lock.current = true;
    setBusy(true);
    setError(undefined);
    const payload = pending.current ?? {
      message: text.trim(),
      client_message_id: crypto.randomUUID(),
      conversation_id: conversation || null,
      branch_id: branch.branch_id || null,
      locale,
    };
    pending.current = payload;
    try {
      const data = (await api("/ai/chat", { method: "POST", body: payload }))
        .data as Row;
      pending.current = null;
      setText("");
      setConversation(String(data.conversation_id));
      reload();
    } catch (e) {
      setError(e);
    } finally {
      lock.current = false;
      setBusy(false);
    }
  }
  return (
    <>
      <p className="notice">{t("aiNotice")}</p>
      <div className="toolbar">
        <select
          aria-label={t("history")}
          value={conversation}
          disabled={!!pending.current}
          onChange={(e) => setConversation(e.target.value)}
          style={{ maxWidth: 300 }}
        >
          <option value="">{t("newChat")}</option>
          {[...(conversations.data ?? [])]
            .sort((a, b) =>
              String(b.created_at).localeCompare(String(a.created_at)),
            )
            .map((c) => (
              <option value={c.id} key={c.id}>
                {String(c.title)}
              </option>
            ))}
        </select>
        <FormFields
          fields={[selectField("branch_id", branches.data, false)]}
          values={branch}
          setValues={setBranch}
          disabled={!!pending.current}
        />
      </div>
      <div className="quick-prompts">
        {prompts.map((p) => (
          <button
            key={p}
            disabled={!!pending.current}
            onClick={() => setText(p)}
          >
            {p}
          </button>
        ))}
      </div>
      {messages.isPending && conversation && <Spinner />}
      {messages.error && (
        <ErrorNotice error={messages.error} locale={locale} />
      )}{" "}
      {sorted.map((message) => {
        const answer = message.answer as Record<string, unknown>;
        return (
          <article className="chat-message" key={message.id}>
            <div className="chat-question">
              {String(message.question ?? t("noAccess"))}
            </div>
            <span className="badge">
              {message.provider === "rules" ? t("rules") : "AI"}
            </span>
            <span className="badge">{t(String(answer.type))}</span>
            <p className="chat-text">{String(answer.text ?? "")}</p>
            {answer.data && typeof answer.data === "object" ? (
              <Facts data={answer.data as Record<string, unknown>} />
            ) : null}
            {answer.action && can("ai.propose") ? (
              <ActionCard id={String((answer.action as Row).id)} />
            ) : null}
            {Array.isArray(answer.sources) && (
              <small>
                {t("source")}:{" "}
                {(answer.sources as string[])
                  .map((s) => t(s.split("/").at(-1)!))
                  .join(", ")}
              </small>
            )}
          </article>
        );
      })}
      <form
        className="chat-form"
        onSubmit={(e) => {
          e.preventDefault();
          void send();
        }}
      >
        <textarea
          aria-label={t("ask")}
          placeholder={t("ask")}
          value={text}
          disabled={busy || !!pending.current}
          maxLength={3000}
          onChange={(e) => setText(e.target.value)}
        />
        <Button
          type="submit"
          disabled={busy || (!text.trim() && !pending.current)}
        >
          {busy ? t("loading") : t(pending.current ? "retry" : "send")}
        </Button>
      </form>
      {!!error && <ErrorNotice error={error} locale={locale} />}
    </>
  );
}
