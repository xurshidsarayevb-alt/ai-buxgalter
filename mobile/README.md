# AI Buxgalter mobile

## Account-free BHMS Android build — 0.12.0+12

The app opens its local workspace without an account, password or server
address. Start at **Milliy hisob va hisobotlar → Hisob siyosati**. The debug
package is `uz.aibuxgalter.ai_buxgalter.nas`, labeled **AI Buxgalter BHMS**,
for Android 7+. It installs alongside previous packages and does not migrate
or overwrite their data.

Confirmed local operations now post atomically to an encrypted double-entry
journal and update stock, cash and debt balances. The local mode includes a
versioned Uzbekistan BHMS chart, AVECO/NRV inventory, VAT/profit/turnover tax
calculations, trial balance/general ledger, four draft financial statements,
reversals, year close and JSON backup. Legacy pending drafts require review;
they are not silently posted. This local journal does not synchronize with the
original backend. Existing authenticated mode and its protocol are preserved.

Read the [source analysis](../docs/national-accounting-analysis.md),
[usage, scope and limitations](../docs/national-accounting-handoff.md), and
[verification evidence](../docs/national-accounting-verification.json).
Reporting is a review draft, not a tax filing. Payroll, fixed assets and
production have manual journal templates rather than complete automatic
subsystems. AI and OCR remain in the web client.

Flutter 3.47.5 / Dart 3.13.4. Android and iOS platform projects are included.
The verified Android workflow passed formatting, static analysis, 36 tests,
an independent fixed-number accounting scenario, and APK compilation.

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

Install this debug APK for testing. Configure a private Android signing key
for production distribution. iOS requires macOS/Xcode and provisioning;
the Android CI does not certify a signed iOS build or a physical-device install.
Export the local JSON backup before erasing device storage. Import requires
an empty workspace; the Android file exchange limit is 8 MiB.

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
