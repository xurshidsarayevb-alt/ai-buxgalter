# AI Buxgalter Web

Next.js web client with an encrypted server session store. Business posting,
tenant isolation and money calculations are authoritative in FastAPI.

From the repository root, `python scripts/setup_env.py` creates independent
development secrets. Start the full stack with:

```sh
docker compose --env-file .env -f infra/compose.yaml up --build -d
```

Open `http://localhost:3000/uz/dashboard` or `/ru/dashboard`. Register, create a
company, then add a branch, warehouse, product, inventory opening and financial
account. There are no seeded customer accounts or default passwords.

For host development, configure `.env.local` from `.env.example`. Backend and
Redis must already be running at the configured private addresses. Then:

```sh
npm ci
npm run dev
```

Use Node 24. `APP_ORIGIN` must exactly match the browser origin including port.
Generate `BFF_SESSION_KEY` independently as 32 random bytes encoded in hex.
Never expose these settings through `NEXT_PUBLIC_*` variables.

```sh
npm run typecheck
npm test
npm run build
npm run api:types
```

`api:types` reads `../docs/openapi.json`; regenerate the backend schema first
when API contracts change. The generated proxy allowlist includes enum report
paths and UUID resource paths, and intentionally excludes auth token endpoints.

GitHub `Web verification` provisions an isolated PostgreSQL `_test` database,
Redis, FastAPI and production Next.js, then runs Chromium browser workflows.
`scripts/verify_web.py` is intentionally restricted to that CI environment.
The test suite uses synthetic accounts and a generated receipt only.

Production requires TLS and the complete backend security configuration. The
default development Compose is not a public production deployment. See
`../docs/phase-9-handoff.md` for session, replay, permissions and operational
details, and the release documentation for the remaining release gates.
