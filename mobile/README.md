# AI Buxgalter mobile

Flutter 3.47.5 / Dart 3.13.4. Android and iOS platform projects are included.
Uzbek and Russian screens support sales, stock documents, cash openings and
transfers, debt payments, expenses, catalog creation, and device revocation.
Full reports, AI proposals and OCR remain available in the web client.

```bash
python3 scripts/install_flutter.py /tmp/ai-buxgalter-flutter
export PATH="/tmp/ai-buxgalter-flutter/flutter/bin:$PATH"
export CI=true FLUTTER_SUPPRESS_ANALYTICS=true
flutter pub get --enforce-lockfile --directory "$PWD/mobile"
cd mobile
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Install the debug APK only for testing. Release signing is deliberately not
configured with a debug key. Configure a private Android signing key or an
Apple development team/provisioning profile for distribution. iOS requires
macOS/Xcode; Linux verification does not certify a signed iOS build.
The app accepts an HTTPS API origin at login. To bake in an origin use
`--dart-define=API_ORIGIN=https://api.example.com`. It must be the API origin,
not the web BFF URL or an `/api/v1` path. Production rejects cleartext traffic.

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
CI uploads the Android test APK, coverage and readable UZ/RU screenshots.
