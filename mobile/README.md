# AI Buxgalter mobile

## Account-free BHMS Android build — 0.16.0+16

This version audits the existing national accounting workflows and preserves
the navigation, account-free mode, historical journal and v1/v2/v3 backups.
It adds same-invoice purchase discounts and direct acquisition costs, exact
cost/price explanations, historical debt and foreign-unit checks, consistent
year-close controls, clearer salary templates and preservation of original
receipt payments during editing.

Android 7+. Debug package `uz.aibuxgalter.ai_buxgalter.nas16`, label
**AI Buxgalter BHMS 0.16**. Keep 0.14/0.15 installed, export a portable .aib
or JSON backup, and restore it through **Milliy hisob va hisobotlar → Zaxira
va tiklash**. Device-key-bound internal copies do not migrate between packages.
The historical journal is never silently rewritten.

Verification: 97 tests, strict formatting, static analysis and the independent
accounting scenario. Physical Android installation remains a separate check.
See the [accounting audit](../docs/accounting-audit-016.md) and
[verification record](../docs/accounting-audit-016-verification.json).
Complete employee payroll, production costing, external bank/tax filing and
production signing are not claimed by these changes.

## Previous account-free BHMS Android build — 0.15.0+15

The app opens its local workspace without an account, password or server
address. Start at **Milliy hisob va hisobotlar → Hisob siyosati**. Android 7+;
package `uz.aibuxgalter.ai_buxgalter.nas15`, debug label **AI Buxgalter BHMS 0.15** (App info: version **0.15.0**).
It installs alongside earlier versions. Do not uninstall the old app: export a portable .aib or JSON backup and
restore it in 0.15. Existing data is not migrated automatically.

This version adds user-defined named operation types, version-checked catalog editing,
atomic reverse-and-replace corrections, searchable activity history with object links,
and v3 backups including types/history (v1/v2 remain readable).
It retains multi-line stock receipts (up to 100 distinct products),
material 1010 / finished-goods 2810 / merchandise 2910 classification,
exact invoice VAT allocation, account cards and expanded analytic turnover,
and reviewed monthly closing to 9910 with period locks. Annual reformation
to 8710 remains in year close. All account-card results export as real
PDF/DOCX/XLSX. Existing compound-entry explanations, 14 rotating encrypted
backups, optional daily external-folder copies while the app runs, and
verified restore into a separate encrypted workspace remain available.
The previous workspace remains available. Recovery is accessible even if the
current database cannot open. Portable `.aib` backups use AES-256-GCM with
PBKDF2-HMAC-SHA256 (600,000 iterations); JSON is explicitly unencrypted.
Internal backups do not survive app-data deletion. Save an external file and
its password before erasing storage. File limit is 64 MiB (snapshot 48 MiB).

Read the [manual analysis](../docs/manual-history-editing-analysis.md),
[0.15 workflow guide](../docs/manual-history-editing-handoff.md),
[export/backup usage](../docs/exports-backup-handoff.md), and
[verification evidence](../docs/manual-history-editing-verification.json).
The versioned BHMS chart, AVECO/NRV, taxes, journal and four draft financial
statements remain local. This journal does not synchronize with the backend.
Reporting is a review draft, not a tax filing. Payroll and production templates
are not complete automatic subsystems. AI and OCR remain in the web client.

Flutter 3.47.5 / Dart 3.13.4. Local verification: formatting, static analysis,
79 tests and an independent fixed-number accounting scenario. CI builds the
Android debug APK; see the evidence file for its immutable source and digest.

```bash
python3 scripts/install_flutter.py /tmp/ai-buxgalter-flutter
export PATH="/tmp/ai-buxgalter-flutter/flutter/bin:$PATH"
export CI=true FLUTTER_SUPPRESS_ANALYTICS=true
flutter pub get --enforce-lockfile --directory "$PWD/mobile"
cd mobile
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub --coverage
dart tool/verify_nas.dart
flutter build apk --debug --no-pub
```

This is a debug/test APK. Production distribution needs a private Android
signing key. Android CI does not certify a physical-device installation.
iOS requires macOS/Xcode and provisioning; it is not built by this workflow.

The notes below describe the preserved **authenticated server mode**.
That mode accepts an HTTPS API origin at login, optionally supplied through
`--dart-define=API_ORIGIN=https://api.example.com`. It must be the API origin,
not the web BFF URL or an `/api/v1` path. The default account-free mode does
not need this setting.

## Offline protocol

Every confirmed operation is written durably before any network request.
The outbox envelope, UUID, payload hash, originating device and actor are
immutable. Money uses decimal strings, never floating point. A lost response
retries the same UUID; a conflicting payload cannot reuse that UUID. A
conflict can be closed with a reason or replaced after a new preview and
explicit confirmation; both records remain available.

Drift uses SQLite3MultipleCiphers (the `sqlite3mc` build hook). Opening a
database fails if encryption is unavailable. A random per-account/company
database key and rotating session tokens live in OS secure storage. Android
backup is disabled; the iOS key is available only on the original unlocked
device. Sign-out preserves the encrypted queue for the same account.
Do not uninstall or erase device storage before queued work is synchronized.

Server-confirmed balances and provisional operations are displayed separately.
The server rechecks current stock, product versions, balances, tenant, branch
and permissions when posting. The server posting date is authoritative.
Offline access requires a successful online verification within seven days.
Revocation becomes effective when the device reconnects; an offline device
cannot learn about a remote revocation immediately.

Pull uses a signed, scope-bound, version-fenced full snapshot. Pages stage in
SQLite, then replace the cache atomically only when complete. A concurrent
server write restarts the snapshot (at most three attempts per sync). This
is an explicit MVP choice instead of row-level change-data capture: large,
continuously written companies may need delta sync later. Permission changes
purge the old cache and close open forms while retaining the outbox. The
original actor is required to recover their pending commands on a new device.

Tests cover real encryption/wrong keys, crash recovery, committed-response
loss, partial batches, immutable history, tenant ownership, scope purges,
refresh races, redirects, and sale preview/conflict replacement in the UI.
CI uploads the Android test APK, coverage and widget captures. Default test-font captures verify geometry, not production typography.
