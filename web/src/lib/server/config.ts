export function serverConfig() {
  const env = process.env.APP_ENV;
  if (!["development", "test", "staging", "production"].includes(env ?? ""))
    throw new Error("APP_ENV must be explicit");
  const secure = env === "production" || env === "staging";
  const origin = new URL(process.env.APP_ORIGIN ?? "");
  const backend = new URL(process.env.BACKEND_URL ?? "");
  const redis = new URL(process.env.WEB_REDIS_URL ?? "");
  for (const url of [origin, backend]) {
    if (
      !["http:", "https:"].includes(url.protocol) ||
      url.username ||
      url.password ||
      url.search ||
      url.hash ||
      url.pathname !== "/"
    )
      throw new Error("Invalid service origin");
  }
  if (!["redis:", "rediss:"].includes(redis.protocol))
    throw new Error("Invalid Redis configuration");
  if (
    secure &&
    (origin.protocol !== "https:" ||
      redis.protocol !== "rediss:" ||
      !redis.password ||
      redis.search ||
      redis.hash)
  )
    throw new Error("Production requires HTTPS and private Redis TLS");
  if (
    secure &&
    backend.protocol !== "https:" &&
    !["backend", "localhost", "127.0.0.1"].includes(backend.hostname)
  )
    throw new Error("Remote API requires HTTPS");
  const hex = process.env.BFF_SESSION_KEY ?? "";
  if (!/^[a-fA-F0-9]{64}$/.test(hex) || new Set(hex).size < 12)
    throw new Error("BFF_SESSION_KEY must be independently generated");
  return {
    origin: origin.origin,
    backend: backend.origin,
    redis: redis.toString(),
    key: Buffer.from(hex, "hex"),
    secure,
    cookie: secure ? "__Host-bux_session" : "bux_session",
  };
}
