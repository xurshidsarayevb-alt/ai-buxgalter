import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'command.dart';

class OfflineStore extends GeneratedDatabase {
  OfflineStore(super.executor, this.identity);
  final Identity identity;

  factory OfflineStore.encrypted(File file, String key, Identity identity) {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(key)) {
      throw ArgumentError('Invalid database key');
    }
    return OfflineStore(
      NativeDatabase.createInBackground(
        file,
        setup: (db) {
          if (db.select('PRAGMA cipher').isEmpty) {
            throw StateError('Encrypted SQLite required');
          }
          db.execute("PRAGMA key = '$key'");
          db.execute('PRAGMA journal_mode = WAL');
          db.execute('PRAGMA synchronous = FULL');
          db.execute('PRAGMA foreign_keys = ON');
        },
      ),
      identity,
    );
  }

  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  Iterable<DatabaseSchemaEntity> get allSchemaEntities => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement('''CREATE TABLE outbox(
      ordinal INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT UNIQUE NOT NULL,
      envelope TEXT NOT NULL, status TEXT NOT NULL CHECK(status IN
      ('PENDING','SENDING','APPLIED','CONFLICT','REJECTED','BLOCKED','RESOLVED')),
      receipt TEXT, error_code TEXT, resolution TEXT, replacement_id TEXT)''');
      await customStatement(
        "CREATE TRIGGER immutable_command BEFORE UPDATE OF id,envelope ON outbox BEGIN SELECT RAISE(ABORT,'IMMUTABLE_COMMAND'); END",
      );
      await customStatement(
        'CREATE TABLE metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );
      for (final table in ['cache', 'staging']) {
        await customStatement(
          'CREATE TABLE $table(resource TEXT NOT NULL,id TEXT NOT NULL,body TEXT NOT NULL,PRIMARY KEY(resource,id))',
        );
      }
    },
  );

  Future<String?> meta(String key) async => (await customSelect(
    'SELECT value FROM metadata WHERE key=?',
    variables: [Variable(key)],
  ).getSingleOrNull())?.read<String>('value');
  Future<void> setMeta(String key, String value) => customStatement(
    'INSERT INTO metadata(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
    [key, value],
  );

  Future<void> initialize() => transaction(() async {
    final stored = await meta('identity');
    if (stored != null && stored != identity.storageId) {
      throw StateError('IDENTITY_MISMATCH');
    }
    await setMeta('identity', identity.storageId);
    await resetSending();
    await discardStage();
  });

  Future<void> enqueue(Json command) async {
    if (!identity.owns(command) ||
        command['payload_hash'] != payloadHash(command['payload'] as Json)) {
      throw StateError('COMMAND_MISMATCH');
    }
    await customStatement(
      "INSERT INTO outbox(id,envelope,status) VALUES(?,?,'PENDING')",
      [command['client_operation_id'], jsonEncode(command)],
    );
  }

  Future<List<Json>> outbox() async =>
      (await customSelect('SELECT * FROM outbox ORDER BY ordinal DESC').get())
          .map(
            (r) => <String, dynamic>{
              ...r.data,
              'command': jsonDecode(r.read<String>('envelope')),
              'receipt': r.data['receipt'] == null
                  ? null
                  : jsonDecode(r.read<String>('receipt')),
            },
          )
          .toList();
  Future<List<Json>> pending() async => (await customSelect(
    "SELECT envelope FROM outbox WHERE status IN ('PENDING','BLOCKED') ORDER BY ordinal LIMIT 20",
  ).get()).map((r) => jsonDecode(r.read<String>('envelope')) as Json).toList();
  Future<void> markSending(List<Json> commands) => transaction(() async {
    for (final c in commands) {
      await customStatement(
        "UPDATE outbox SET status='SENDING' WHERE id=? AND status IN ('PENDING','BLOCKED')",
        [c['client_operation_id']],
      );
    }
  });
  Future<void> resetSending() => customStatement(
    "UPDATE outbox SET status='PENDING' WHERE status='SENDING'",
  );

  Future<void> applyResults(List<Json> sent, List<dynamic> results) =>
      transaction(() async {
        final allowed = sent.map((c) => c['client_operation_id']).toSet();
        final seen = <String>{};
        for (final raw in results) {
          final r = raw as Json;
          final id = r['client_operation_id'] as String;
          final status = r['status'];
          if (!allowed.contains(id) ||
              !seen.add(id) ||
              !{
                'APPLIED',
                'CONFLICT',
                'REJECTED',
                'BLOCKED',
                'RETRY',
              }.contains(status)) {
            throw const FormatException('INVALID_RECEIPT');
          }
          if (status == 'APPLIED' && r['receipt'] is! Map) {
            throw const FormatException('MISSING_RECEIPT');
          }
          await customStatement(
            "UPDATE outbox SET status=?,receipt=?,error_code=? WHERE id=? AND status='SENDING'",
            [
              status == 'RETRY' ? 'PENDING' : status,
              r['receipt'] == null ? null : jsonEncode(r['receipt']),
              r['error_code'],
              id,
            ],
          );
        }
        await resetSending();
      });

  Future<void> resolve(String id, String reason, {Json? replacement}) =>
      transaction(() async {
        if (reason.trim().isEmpty) {
          throw const FormatException('REASON_REQUIRED');
        }
        final row = await customSelect(
          'SELECT status FROM outbox WHERE id=?',
          variables: [Variable(id)],
        ).getSingle();
        if (!{'CONFLICT', 'REJECTED'}.contains(row.read<String>('status'))) {
          throw StateError('NOT_A_CONFLICT');
        }
        if (replacement != null) {
          if (replacement['client_operation_id'] == id) {
            throw StateError('NEW_ID_REQUIRED');
          }
          await enqueue(replacement);
        }
        await customStatement(
          "UPDATE outbox SET status='RESOLVED',resolution=?,replacement_id=? WHERE id=?",
          [reason.trim(), replacement?['client_operation_id'], id],
        );
      });

  Future<List<Json>> records(String resource) async => (await customSelect(
    'SELECT body FROM cache WHERE resource=? ORDER BY id',
    variables: [Variable(resource)],
  ).get()).map((r) => jsonDecode(r.read<String>('body')) as Json).toList();

  Future<void> saveLocalRecord(String resource, Json record) => customStatement(
    'INSERT INTO cache(resource,id,body) VALUES(?,?,?) '
    'ON CONFLICT(resource,id) DO UPDATE SET body=excluded.body',
    [resource, record['id'], jsonEncode(record)],
  );

  Future<void> discardStage() async {
    await customStatement('DELETE FROM staging');
    await customStatement(
      "DELETE FROM metadata WHERE key IN ('stage_sequence','stage_scope')",
    );
  }

  Future<void> purgeCache() => transaction(() async {
    await customStatement('DELETE FROM cache');
    await customStatement(
      "DELETE FROM metadata WHERE key IN ('checkpoint','last_sync','scope')",
    );
    await discardStage();
  });

  Future<void> stagePage(Json page) => transaction(() async {
    if (page['mode'] == 'UNCHANGED') {
      if ((await meta('checkpoint'))?.isNotEmpty != true) {
        throw StateError('NO_CHECKPOINT');
      }
      await setMeta('checkpoint', page['checkpoint'] as String);
      await setMeta('last_sync', page['server_time'] as String);
      return;
    }
    if (page['reset'] == true) {
      await discardStage();
      await setMeta('stage_sequence', page['sequence'] as String);
      await setMeta('stage_scope', page['scope_hash'] as String);
    }
    if (await meta('stage_sequence') != page['sequence'] ||
        await meta('stage_scope') != page['scope_hash']) {
      throw const FormatException('MIXED_SNAPSHOT');
    }
    for (final r in page['records'] as List) {
      await customStatement(
        'INSERT INTO staging(resource,id,body) VALUES(?,?,?)',
        [page['resource'], r['id'], jsonEncode(r)],
      );
    }
    if (page['complete'] == true) {
      final checkpoint = page['checkpoint'] as String;
      if (checkpoint.isEmpty) throw const FormatException('NO_CHECKPOINT');
      await customStatement('DELETE FROM cache');
      await customStatement('INSERT INTO cache SELECT * FROM staging');
      await setMeta('checkpoint', checkpoint);
      await setMeta('scope', page['scope_hash'] as String);
      await setMeta('last_sync', page['server_time'] as String);
      await discardStage();
    }
  });
}
