import { NextRequest, NextResponse } from "next/server";
import routes from "@/lib/server/proxy-routes.json";
import {
  backend,
  boundedBody,
  csrfGuard,
  errorResponse,
  getSession,
  originGuard,
  refreshSession,
  WebError,
} from "@/lib/server/session";
export const runtime = "nodejs";
type Context = { params: Promise<{ path: string[] }> };
async function proxy(request: NextRequest, context: Context) {
  try {
    const parts = (await context.params).path;
    if (!parts.every((s) => /^[A-Za-z0-9_-]+$/.test(s)))
      throw new WebError("NOT_FOUND", 404);
    const path = "/" + parts.join("/");
    if (
      !routes.some(
        (r) =>
          r.methods.includes(request.method) &&
          new RegExp(r.pattern).test(path),
      )
    )
      throw new WebError("NOT_FOUND", 404);
    const mutation = request.method !== "GET";
    if (mutation) originGuard(request);
    const { id, session } = await getSession(request);
    if (mutation) csrfGuard(request, session);
    const headers = new Headers();
    headers.set("Authorization", "Bearer " + session.access);
    for (const name of ["Content-Type", "X-Company-ID", "Idempotency-Key"]) {
      const value = request.headers.get(name);
      if (value) headers.set(name, value);
    }
    if (
      headers.has("X-Company-ID") &&
      !/^[a-fA-F0-9-]{36}$/.test(headers.get("X-Company-ID")!)
    )
      throw new WebError("INVALID_COMPANY", 422);
    const bytes = mutation
      ? await boundedBody(
          request,
          path === "/documents" ? 10 * 1024 * 1024 : 131072,
        )
      : undefined;
    const url = path + request.nextUrl.search;
    const init: RequestInit = {
      method: request.method,
      headers,
      body: bytes ? new Uint8Array(bytes).buffer : undefined,
    };
    let response = await backend(url, init);
    if (response.status === 401) {
      const fresh = await refreshSession(id, session.access);
      headers.set("Authorization", "Bearer " + fresh.access);
      response = await backend(url, { ...init, headers });
    }
    if (response.status >= 300 && response.status < 400)
      throw new WebError("API_UNAVAILABLE", 502);
    const outgoing = new Headers({
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    });
    for (const name of [
      "Content-Type",
      "Content-Disposition",
      "X-Request-ID",
    ]) {
      const value = response.headers.get(name);
      if (value) outgoing.set(name, value);
    }
    return new NextResponse(response.body, {
      status: response.status,
      headers: outgoing,
    });
  } catch (error) {
    return errorResponse(error);
  }
}
export const GET = proxy;
export const POST = proxy;
export const PATCH = proxy;
export const DELETE = proxy;
