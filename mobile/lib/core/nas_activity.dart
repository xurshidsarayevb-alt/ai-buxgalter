import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'command.dart';
import 'nas.dart';
import 'store.dart';

class NasActivity {
  NasActivity(this.db);
  final OfflineStore db;
  Json _snapshot(Json source) {
    const privateKeys = {
      'password',
      'access_token',
      'refresh_token',
      'device_key',
      'database_key',
      'key_material',
      'secret',
    };
    Object? clean(Object? value) {
      if (value is Map) {
        return <String, dynamic>{
          for (final e in value.entries)
            if (!privateKeys.contains(e.key.toString().toLowerCase()))
              e.key.toString(): clean(e.value),
        };
      }
      if (value is List) return value.map(clean).toList();
      return value;
    }

    return clean(source) as Json;
  }

  static const actions = {
    'CREATE',
    'EDIT',
    'POST',
    'REVERSE',
    'CLOSE',
    'POLICY',
    'OFFBALANCE',
    'RESTORE',
    'EXPORT',
    'BACKUP',
  };
  static const resources = {
    'drafts',
    'journal',
    'operation_types',
    'branches',
    'warehouses',
    'products',
    'accounts',
    'customers',
    'suppliers',
    'expense_categories',
    'policies',
    'periods',
    'offbalance',
    'backup',
    'export',
  };

  Future<void> initialize() async {
    await db.customStatement(
      '''CREATE TABLE IF NOT EXISTS nas_activity(
      seq INTEGER PRIMARY KEY AUTOINCREMENT,id TEXT UNIQUE NOT NULL,
      payload TEXT NOT NULL,previous_hash TEXT NOT NULL,event_hash TEXT NOT NULL)''',
    );
    for (final action in ['UPDATE', 'DELETE']) {
      await db.customStatement(
        "CREATE TRIGGER IF NOT EXISTS nas_activity_${action.toLowerCase()} BEFORE $action ON nas_activity BEGIN SELECT RAISE(ABORT,'NAS_IMMUTABLE'); END",
      );
    }
  }

  void _validate(Json event) {
    if (!actions.contains(event['action']) ||
        !resources.contains(event['resource']) ||
        event['id'] is! String ||
        (event['id'] as String).isEmpty ||
        event['object_id'] is! String ||
        (event['object_id'] as String).isEmpty ||
        event['title'] is! String ||
        (event['title'] as String).length > 2000 ||
        DateTime.tryParse(event['at'] as String? ?? '') == null) {
      nasFail('NAS_ACTIVITY');
    }
    if (utf8.encode(canonicalJson(event)).length > 262144) {
      nasFail('NAS_EXPORT_SIZE');
    }
  }

  Future<void> record(
    String action,
    String resource,
    String id,
    String title, {
    Json? before,
    Json? after,
  }) => db.transaction(() async {
    final event = <String, dynamic>{
      'id': const Uuid().v4(),
      'at': DateTime.now().toUtc().toIso8601String(),
      'action': action,
      'resource': resource,
      'object_id': id,
      'title': title.length > 500 ? title.substring(0, 500) : title,
      if (before != null) 'before': _snapshot(before),
      if (after != null) 'after': _snapshot(after),
    };
    _validate(event);
    final last = await db
        .customSelect(
          'SELECT event_hash FROM nas_activity ORDER BY seq DESC LIMIT 1',
        )
        .getSingleOrNull();
    final previous = last?.read<String>('event_hash') ?? '';
    await _insert(
      event,
      previous,
      payloadHash({'previous_hash': previous, 'event': event}),
    );
  });

  Future<void> _insert(Json event, String previous, String hash) =>
      db.customStatement(
        'INSERT INTO nas_activity(id,payload,previous_hash,event_hash) VALUES(?,?,?,?)',
        [event['id'], canonicalJson(event), previous, hash],
      );

  Future<List<Json>> exportRecords() async {
    final result = <Json>[];
    var previous = '';
    for (final row
        in await db
            .customSelect('SELECT * FROM nas_activity ORDER BY seq')
            .get()) {
      final event = jsonDecode(row.read<String>('payload')) as Json;
      _validate(event);
      final hash = payloadHash({'previous_hash': previous, 'event': event});
      if (row.read<String>('previous_hash') != previous ||
          row.read<String>('event_hash') != hash) {
        nasFail('NAS_ACTIVITY');
      }
      result.add({
        'event': event,
        'previous_hash': previous,
        'event_hash': hash,
      });
      previous = hash;
    }
    return result;
  }

  Future<List<Json>> events() async => [
    for (final r in await exportRecords()) r['event'] as Json,
  ];

  Future<void> restore(List<Json> rows) async {
    if ((await exportRecords()).isNotEmpty) nasFail('NAS_IMPORT_EMPTY');
    var previous = '';
    for (final row in rows) {
      final event = row['event'] as Json;
      _validate(event);
      final hash = payloadHash({'previous_hash': previous, 'event': event});
      if (row['previous_hash'] != previous || row['event_hash'] != hash) {
        nasFail('NAS_ACTIVITY');
      }
      await _insert(event, previous, hash);
      previous = hash;
    }
  }
}
