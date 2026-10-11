import type { components } from "./api-schema";
export type Input<K extends keyof components["schemas"]> =
  components["schemas"][K];
export type Row = { id: string; [key: string]: unknown };
export type Envelope<T> = {
  success: boolean;
  data: T;
  meta?: {
    next_cursor?: string | null;
    replayed?: boolean;
    request_id?: string;
  };
};
export class ApiError extends Error {
  constructor(
    public code: string,
    public status: number,
    message: string,
    public requestId?: string,
  ) {
    super(message);
  }
}
export async function request<T>(
  path: string,
  options: RequestInit = {},
): Promise<Envelope<T>> {
  let response: Response;
  try {
    response = await fetch(path, {
      ...options,
      credentials: "same-origin",
      cache: "no-store",
    });
  } catch {
    throw new ApiError("API_UNAVAILABLE", 0, "");
  }
  let body;
  try {
    body = await response.json();
  } catch {
    throw new ApiError("API_UNAVAILABLE", response.status, "");
  }
  if (response.status === 401 && path.startsWith("/api/backend"))
    window.dispatchEvent(new Event("bux-unauthorized"));
  if (!response.ok || !body.success)
    throw new ApiError(
      body.error?.code ?? "API_UNAVAILABLE",
      response.status,
      body.error?.message ?? "",
      body.meta?.request_id,
    );
  return body;
}
export type Api = (
  path: string,
  options?: {
    method?: string;
    body?: unknown;
    key?: string;
    signal?: AbortSignal;
  },
) => Promise<Envelope<unknown>>;
export function apiClient(company: string, csrf: string): Api {
  return (path, options = {}) =>
    request("/api/backend" + path, {
      method: options.method ?? "GET",
      signal: options.signal,
      headers: {
        "X-Company-ID": company,
        ...(options.body !== undefined
          ? { "Content-Type": "application/json" }
          : {}),
        ...(options.method && options.method !== "GET"
          ? { "X-CSRF-Token": csrf }
          : {}),
        ...(options.key ? { "Idempotency-Key": options.key } : {}),
      },
      body:
        options.body === undefined ? undefined : JSON.stringify(options.body),
    });
}
export function queryString(values: Record<string, unknown>) {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(values))
    if (v !== "" && v !== null && v !== undefined) q.set(k, String(v));
  return q.toString() ? "?" + q : "";
}
export function arrayData(data: unknown): Row[] {
  return Array.isArray(data) ? (data as Row[]) : [];
}
