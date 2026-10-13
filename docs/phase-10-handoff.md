# Phase 10 — Flutter + offline synchronization

Status: completed. Android CI run `38375174678` passed on source
`3f1af284c1593cdac5be3e46f6c70e6e99b5719e` (2026-10-13).
Static analysis, formatting, all 12 tests and the installable debug APK build passed.

- Backend migration: `0008_mobile_sync` adds devices, durable command receipts,
  and a commit-ordered company snapshot counter. FORCE RLS applies to all three
  tables. Audit events advance the counter inside the business transaction.
- Endpoints: POST/GET `/api/v1/devices`, POST `/devices/{id}/revoke`,
  POST `/sync/push`, GET `/sync/pull`. All require an active user/company session.
- Mobile files: `mobile/lib/core/{command,store,api,sync_engine,controller}.dart`,
  `mobile/lib/ui/{app,forms}.dart`, `mobile/lib/main.dart`, Android/iOS platform
  configuration, `mobile/test/`, pinned `pubspec.yaml` and `pubspec.lock`.
- Financial writes: sale, opening/receipt/write-off/transfer/adjustment of stock,
  cash opening/transfer, debt payment and expense. Decimal amounts, durable
  immutable queue, explicit preview and confirmation, recoverable conflicts.
- SQLite is encrypted with a separate random key per user/company/server.
  Tokens and keys use OS secure storage; no tokens appear in logs or URLs.
- This mobile milestone covers the required offline operational workflows.
  Reports, AI and OCR are provided by the web client, not native mobile screens.

Backend source `3fb589d4c1ba309657843b39a9fd1ba29387e487` passed GitHub Actions
run `38230135349`: 308 tests, 53 live HTTP checks, 95.50% line coverage,
86.83% branch coverage. Web run `38230135128` also passed against that source.
Local Flutter tests currently pass: 12 tests including real encrypted SQLite
and the sale → confirmation → durable queue → conflict replacement UI flow.
No signed iOS distribution or production installation has been claimed.

Run instructions, sync consistency limits and signing requirements are in
`mobile/README.md`. Next milestone: account verification/recovery, security
and load verification, followed by deployment and backup/restore validation.
