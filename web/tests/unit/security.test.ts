import { test } from "node:test";
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { NextRequest } from "next/server";
import {
  digest,
  equal,
  randomToken,
  seal,
  unseal,
} from "../../src/lib/server/crypto";
import { serverConfig } from "../../src/lib/server/config";
import {
  boundedBody,
  csrfGuard,
  originGuard,
  type Session,
} from "../../src/lib/server/session";
import routes from "../../src/lib/server/proxy-routes.json";
function configure() {
  Object.assign(process.env, {
    APP_ENV: "test",
    APP_ORIGIN: "http://localhost:3000",
    BACKEND_URL: "http://localhost:8000",
    WEB_REDIS_URL: "redis://localhost:6379/1",
    BFF_SESSION_KEY: randomBytes(32).toString("hex"),
  });
}
test("encrypted session is authenticated and bound to its own Redis key", () => {
  const key = randomBytes(32),
    data = {
      access: "private-access",
      refresh: "private-refresh",
      csrf: "token",
    };
  const a = seal(data, key, "session-A"),
    b = seal(data, key, "session-A");
  assert.notEqual(a, b);
  assert(!a.includes(data.access));
  assert.deepEqual(unseal(a, key, "session-A"), data);
  assert.throws(() => unseal(a, key, "session-B"));
  assert.throws(() => unseal(a, randomBytes(32), "session-A"));
  const corrupted = Buffer.from(a, "base64url");
  corrupted[35] ^= 1;
  assert.throws(() =>
    unseal(corrupted.toString("base64url"), key, "session-A"),
  );
});
test("session identifiers are opaque and comparisons reject unequal lengths", () => {
  assert.match(randomToken(), /^[a-f0-9]{64}$/);
  assert.equal(digest("a").length, 64);
  assert(equal("abc", "abc"));
  assert(!equal("abc", "ab"));
  assert(!equal("abc", "abd"));
});
test("production config rejects insecure deployment and remote API downgrade", () => {
  configure();
  process.env.APP_ENV = "production";
  assert.throws(serverConfig);
  process.env.APP_ORIGIN = "https://bux.example";
  process.env.WEB_REDIS_URL =
    "rediss://:private-test-password@redis.example:6380/1";
  process.env.BACKEND_URL = "http://remote.example";
  assert.throws(serverConfig);
  process.env.BACKEND_URL = "https://api.example";
  assert.equal(serverConfig().cookie, "__Host-bux_session");
  process.env.BACKEND_URL = "https://api.example/hidden";
  assert.throws(serverConfig);
  configure();
});
test("mutations require exact Origin and session-bound CSRF value", () => {
  configure();
  const session = { csrf: "a-session-token" } as Session;
  for (const headers of [
    {},
    { origin: "https://evil.example" },
    { origin: "http://localhost:3000", "sec-fetch-site": "cross-site" },
  ])
    assert.throws(() =>
      originGuard(
        new NextRequest("http://localhost:3000/api", {
          method: "POST",
          headers: headers as Record<string, string>,
        }),
      ),
    );
  const headers = {
    origin: "http://localhost:3000",
    "x-csrf-token": "a-session-token",
  };
  csrfGuard(
    new NextRequest("http://localhost:3000/api", { method: "POST", headers }),
    session,
  );
  assert.throws(() =>
    csrfGuard(
      new NextRequest("http://localhost:3000/api", {
        method: "POST",
        headers: { ...headers, "x-csrf-token": "other" },
      }),
      session,
    ),
  );
});
test("request size is enforced for declared and streamed bodies", async () => {
  const req = (body: string, headers = {}) =>
    new NextRequest("http://localhost/api", { method: "POST", body, headers });
  assert.equal(
    new TextDecoder().decode(await boundedBody(req("abc"), 3)),
    "abc",
  );
  await assert.rejects(() => boundedBody(req("abcd"), 3));
  await assert.rejects(() =>
    boundedBody(req("a", { "content-length": "999" }), 3),
  );
});
test("proxy exposes only documented operations and preserves enum path parameters", () => {
  const allowed = (path: string, method = "GET") =>
    routes.some(
      (r) => new RegExp(r.pattern).test(path) && r.methods.includes(method),
    );
  assert(allowed("/reports/sales/export/xlsx"));
  assert(allowed("/reports/profit-loss/export/pdf"));
  assert(!allowed("/reports/sales/export/exe"));
  assert(!allowed("/auth/refresh", "POST"));
  assert(!allowed("/auth/login", "POST"));
  assert(!allowed("/health/ready"));
  assert(!allowed("/products/http:evil"));
  assert(allowed("/sales", "POST"));
});
