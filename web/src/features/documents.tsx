"use client";
import { useEffect, useRef, useState } from "react";
import {
  useOptions,
  useResource,
  useWorkspace,
} from "@/components/workspace-context";
import { ApiError, request, type Row } from "@/lib/api";
import {
  Button,
  DataTable,
  ErrorNotice,
  FormFields,
  Modal,
  Panel,
  Spinner,
  type Values,
} from "@/components/ui";
import { columns, ResourceTable, selectField } from "./common";
import { ExpenseForm } from "./finance";
import { ActionCard } from "./assistant";
export function Documents() {
  const { t, locale, company, csrf, can, reload } = useWorkspace(),
    branches = useOptions("/branches"),
    [values, setValues] = useState<Values>({ branch_id: "" }),
    [file, setFile] = useState<File | null>(null),
    [busy, setBusy] = useState(false),
    [error, setError] = useState<unknown>(),
    [selected, setSelected] = useState<string | null>(null),
    uploadId = useRef<string>(""),
    lock = useRef(false);
  async function upload() {
    if (!file || !values.branch_id || lock.current) return;
    lock.current = true;
    setBusy(true);
    setError(undefined);
    uploadId.current ||= crypto.randomUUID();
    try {
      if (
        file.size > 10 * 1024 * 1024 ||
        !["image/png", "image/jpeg", "image/webp"].includes(file.type)
      )
        throw new ApiError("VALIDATION_ERROR", 422, t("documentHint"));
      const result = await request<Row>(
        "/api/backend/documents?branch_id=" +
          values.branch_id +
          "&client_upload_id=" +
          uploadId.current,
        {
          method: "POST",
          headers: {
            "Content-Type": file.type,
            "X-Company-ID": company.id,
            "X-CSRF-Token": csrf,
          },
          body: file,
        },
      );
      setSelected(result.data.id);
      setFile(null);
      uploadId.current = "";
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
      {can("documents.write") && (
        <Panel title={t("upload")}>
          <form
            className="panel-body"
            onSubmit={(e) => {
              e.preventDefault();
              void upload();
            }}
          >
            <p className="muted">{t("documentHint")}</p>
            <FormFields
              fields={[selectField("branch_id", branches.data)]}
              values={values}
              setValues={setValues}
              disabled={busy}
            />
            <label className="field">
              <span>{t("documents")}</span>
              <input
                type="file"
                accept="image/png,image/jpeg,image/webp"
                disabled={busy}
                onChange={(e) => {
                  setFile(e.target.files?.[0] ?? null);
                  uploadId.current = "";
                }}
              />
            </label>
            <div className="actions">
              <Button
                type="submit"
                disabled={!file || !values.branch_id || busy}
              >
                {busy ? t("loading") : t("upload")}
              </Button>
            </div>
            {!!error && <ErrorNotice error={error} locale={locale} />}
          </form>
        </Panel>
      )}
      <ResourceTable
        path="/documents"
        columns={columns(["created_at", "status", "file_size"])}
        onSelect={(r) => setSelected(r.id)}
      />
      {selected && (
        <DocumentDetail id={selected} onClose={() => setSelected(null)} />
      )}
    </>
  );
}
type Extraction = {
  fields: Record<string, { value: string | null; confidence: string }>;
  items: Row[];
  lines: { text: string; confidence: string }[];
  notices: string[];
};
function DocumentDetail({ id, onClose }: { id: string; onClose: () => void }) {
  const { company, t, locale, can } = useWorkspace(),
    query = useResource("/documents/" + id),
    [image, setImage] = useState(""),
    [imageError, setImageError] = useState<unknown>(),
    [review, setReview] = useState(false),
    [action, setAction] = useState(""),
    [reviewId, setReviewId] = useState(() => crypto.randomUUID());
  const doc = query.data as Row | undefined,
    extraction = doc?.extraction as Extraction | undefined;
  useEffect(() => {
    const controller = new AbortController();
    let url = "";
    void (async () => {
      try {
        const response = await fetch("/api/backend/documents/" + id + "/file", {
          headers: { "X-Company-ID": company.id },
          cache: "no-store",
          signal: controller.signal,
        });
        if (!response.ok)
          throw new ApiError("API_UNAVAILABLE", response.status, "");
        url = URL.createObjectURL(await response.blob());
        if (controller.signal.aborted) {
          URL.revokeObjectURL(url);
          return;
        }
        setImage(url);
      } catch (e) {
        if (!controller.signal.aborted) setImageError(e);
      }
    })();
    return () => {
      controller.abort();
      if (url) URL.revokeObjectURL(url);
    };
  }, [id, company.id]);
  if (review && doc)
    return (
      <ExpenseForm
        path={"/documents/" + id + "/review"}
        initial={{
          branch_id: String(doc.branch_id),
          ...(extraction?.fields.total_amount?.value
            ? { amount: extraction.fields.total_amount.value }
            : {}),
          description: extraction?.fields.seller?.value ?? "",
        }}
        transform={(expense) => ({
          version: doc.version,
          client_action_id: reviewId,
          expense,
        })}
        onSuccess={(data) => {
          setAction(String((data as { action: Row }).action.id));
          void query.refetch();
        }}
        onClose={() => setReview(false)}
      />
    );
  return (
    <Modal title={t("documents")} onClose={onClose}>
      {query.isPending ? (
        <Spinner />
      ) : query.error ? (
        <ErrorNotice error={query.error} locale={locale} />
      ) : (
        <>
          {image && (
            <img className="document-image" src={image} alt={t("documents")} />
          )}{" "}
          {!!imageError && <ErrorNotice error={imageError} locale={locale} />}
          <p className="notice warning">{t("ocrHint")}</p>
          {extraction && (
            <>
              <DataTable
                rows={Object.entries(extraction.fields).map(
                  ([name, field]) => ({
                    id: name,
                    name: t(name),
                    value: field.value,
                    confidence: Number(field.confidence).toFixed(3),
                  }),
                )}
                columns={columns(["name", "value", "confidence"])}
              />
              {extraction.notices.map((n) => (
                <p className="notice" key={n}>
                  {t(n)}
                </p>
              ))}
              <details>
                <summary>{t("review")}</summary>
                {extraction.lines.map((l, i) => (
                  <p className="chat-text" key={i}>
                    {l.text}
                  </p>
                ))}
              </details>
            </>
          )}
          {action || doc?.action_id ? (
            <ActionCard id={action || String(doc?.action_id)} />
          ) : null}
          {can("documents.write") && doc?.status !== "EXECUTED" && (
            <div className="actions">
              <Button
                onClick={() => {
                  setReviewId(crypto.randomUUID());
                  setReview(true);
                }}
              >
                {t("reviewExpense")}
              </Button>
            </div>
          )}
        </>
      )}
    </Modal>
  );
}
