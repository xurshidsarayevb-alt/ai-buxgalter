import { createClient } from "redis";
import type { NextRequest } from "next/server";
import { NextResponse } from "next/server";
import { headers as requestHeaders } from "next/headers";
import { isIP } from "node:net";
import { serverConfig } from "./config";
import { digest, equal, randomToken, seal, unseal } from "./crypto";

export class WebError extends Error {
  constructor(
    public code: string,
    public status = 400,
  ) {
    super(code);
  }
}
type Pair = { access_token: string; refresh_token: string; expires_in: number };
export type Session = {
  access: string;
  refresh: string;
  accessExpiresAt: number;
  csrf: string;
  expiresAt: number;
};
let connecting: ReturnType<typeof connect> | undefined;
async function connect() {
  const client = createClient({
    url: serverConfig().redis,
    socket: { connectTimeout: 4000, reconnectStrategy: false },
    disableOfflineQueue: true,
  });
  client.on("error", () => {
    /* Dependency details can include credentials. Do not log them. */
  });
  await client.connect();
  return client;
}
export async function redisClient() {
  try {
    const client = await (connecting ??= connect());
    if (!client.isReady) {
      connecting = undefined;
      throw new Error("Redis unavailable");
    }
    return client;
  } catch {
    connecting = undefined;
    throw new WebError("WEB_UNAVAILABLE", 503);
  }
}
const sessionKey = (id: string) => "bux-web:session:" + digest(id);
export function cookieId(request: NextRequest) {
  const id = request.cookies.get(serverConfig().cookie)?.value;
  return id && /^[a-f0-9]{64}$/.test(id) ? id : undefined;
}
export function originGuard(request: NextRequest) {
  if (request.headers.get("origin") !== serverConfig().origin)
    throw new WebError("CSRF_REJECTED", 403);
  const site = request.headers.get("sec-fetch-site");
  if (site && !["same-origin", "none"].includes(site))
    throw new WebError("CSRF_REJECTED", 403);
}
export function csrfGuard(request: NextRequest, session: Session) {
  originGuard(request);
  if (!equal(request.headers.get("x-csrf-token") ?? "", session.csrf))
    throw new WebError("CSRF_REJECTED", 403);
}
export async function boundedBody(request: NextRequest, maximum = 131072) {
  if (!request.body) return new Uint8Array();
  if (Number(request.headers.get("content-length") ?? 0) > maximum)
    throw new WebError("BODY_TOO_LARGE", 413);
  const reader = request.body.getReader(),
    chunks: Uint8Array[] = [];
  let length = 0;
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    void reader.cancel().catch(() => {});
  }, 20000);
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (timedOut) throw new WebError("BODY_TIMEOUT", 408);
      if (done) break;
      length += value.length;
      if (length > maximum) throw new WebError("BODY_TOO_LARGE", 413);
      chunks.push(value);
    }
  } finally {
    clearTimeout(timer);
    await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
  const result = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    result.set(chunk, offset);
    offset += chunk.length;
  }
  return result;
}
export async function jsonBody(request: NextRequest) {
  if (request.headers.get("content-type")?.split(";")[0] !== "application/json")
    throw new WebError("CONTENT_TYPE", 415);
  try {
    return JSON.parse(new TextDecoder().decode(await boundedBody(request)));
  } catch (error) {
    if (error instanceof WebError) throw error;
    throw new WebError("INVALID_JSON", 422);
  }
}
export async function backend(path: string, init: RequestInit = {}) {
  try {
    const forwarded = new Headers(init.headers);
    forwarded.delete("X-Forwarded-For");
    if (serverConfig().secure) {
      // Web has no public port in production; Caddy overwrites this header.
      const client = (await requestHeaders()).get("x-forwarded-for");
      if (client && isIP(client)) forwarded.set("X-Forwarded-For", client);
    }
    return await fetch(serverConfig().backend + "/api/v1" + path, {
      ...init,
      headers: forwarded,
      cache: "no-store",
      redirect: "manual",
      signal: init.signal ?? AbortSignal.timeout(35000),
    });
  } catch {
    throw new WebError("API_UNAVAILABLE", 503);
  }
}
function paired(pair: Pair, previous?: Session): Session {
  if (
    typeof pair.access_token !== "string" ||
    typeof pair.refresh_token !== "string" ||
    !Number.isFinite(pair.expires_in)
  )
    throw new WebError("API_UNAVAILABLE", 502);
  return {
    access: pair.access_token,
    refresh: pair.refresh_token,
    accessExpiresAt: Date.now() + pair.expires_in * 1000,
    csrf: previous?.csrf ?? randomToken(),
    expiresAt: previous?.expiresAt ?? Date.now() + 30 * 86400000,
  };
}
async function storeSession(id: string, session: Session, existing = false) {
  const ttl = Math.floor((session.expiresAt - Date.now()) / 1000);
  if (ttl <= 0) throw new WebError("UNAUTHORIZED", 401);
  const result = await (
    await redisClient()
  ).set(sessionKey(id), seal(session, serverConfig().key, sessionKey(id)), {
    EX: ttl,
    ...(existing ? { XX: true } : { NX: true }),
  });
  if (!result) throw new WebError("UNAUTHORIZED", 401);
}
export async function createSession(pair: Pair) {
  const id = randomToken(),
    session = paired(pair);
  await storeSession(id, session);
  return { id, session };
}
export async function removeSession(id: string) {
  await (await redisClient()).del(sessionKey(id));
}
async function load(id: string): Promise<Session> {
  const raw = await (await redisClient()).get(sessionKey(id));
  if (!raw) throw new WebError("UNAUTHORIZED", 401);
  try {
    const session = unseal<Session>(raw, serverConfig().key, sessionKey(id));
    if (
      session.expiresAt <= Date.now() ||
      !session.access ||
      !session.refresh ||
      !session.csrf
    )
      throw new Error();
    return session;
  } catch {
    await removeSession(id);
    throw new WebError("UNAUTHORIZED", 401);
  }
}
export async function refreshSession(
  id: string,
  expected?: string,
): Promise<Session> {
  const redis = await redisClient(),
    lock = "bux-web:refresh:" + digest(id),
    owner = randomToken();
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    if (await redis.set(lock, owner, { NX: true, PX: 12000 })) {
      try {
        const current = await load(id);
        if (
          expected
            ? current.access !== expected
            : current.accessExpiresAt > Date.now() + 30000
        )
          return current;
        // A refresh timeout may mean the API already rotated: require re-login, never reuse it.
        try {
          const response = await backend("/auth/refresh", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ refresh_token: current.refresh }),
            signal: AbortSignal.timeout(7000),
          });
          if (!response.ok) throw new WebError("UNAUTHORIZED", 401);
          const fresh = paired((await response.json()).data, current);
          await storeSession(id, fresh, true);
          return fresh;
        } catch {
          await removeSession(id);
          throw new WebError("UNAUTHORIZED", 401);
        }
      } finally {
        await redis.eval(
          "if redis.call('GET',KEYS[1])==ARGV[1] then return redis.call('DEL',KEYS[1]) else return 0 end",
          { keys: [lock], arguments: [owner] },
        );
      }
    }
    await new Promise((resolve) => setTimeout(resolve, 50));
  }
  throw new WebError("WEB_BUSY", 503);
}
export async function getSession(request: NextRequest) {
  const id = cookieId(request);
  if (!id) throw new WebError("UNAUTHORIZED", 401);
  let session = await load(id);
  if (session.accessExpiresAt <= Date.now() + 30000)
    session = await refreshSession(id);
  return { id, session };
}
export function setSessionCookie(response: NextResponse, id: string) {
  const config = serverConfig();
  response.cookies.set(config.cookie, id, {
    httpOnly: true,
    secure: config.secure,
    sameSite: "lax",
    path: "/",
    maxAge: 30 * 86400,
  });
}
export function clearSessionCookie(response: NextResponse) {
  const config = serverConfig();
  response.cookies.set(config.cookie, "", {
    httpOnly: true,
    secure: config.secure,
    sameSite: "lax",
    path: "/",
    maxAge: 0,
  });
}
export function errorResponse(error: unknown) {
  const e =
    error instanceof WebError ? error : new WebError("WEB_UNAVAILABLE", 503);
  const response = NextResponse.json(
    { success: false, error: { code: e.code, message: e.code } },
    { status: e.status, headers: { "Cache-Control": "no-store" } },
  );
  if (e.status === 401) clearSessionCookie(response);
  return response;
}
