import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ai_buxgalter/core/api.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/store.dart';
import 'package:ai_buxgalter/core/sync_engine.dart';

class MemoryVault implements TokenVault {
  Json? saved;
  @override
  Future<Json?> readSession() async => saved;
  @override
  Future<void> writeSession(Json? value) async {
    saved = value == null ? null : jsonDecode(jsonEncode(value)) as Json;
  }
}

const identity = Identity('https://api.example.test', 'user', 'company');
Json tokens() => {'access_token': 'access', 'refresh_token': 'refresh'};
Json command([String amount = '10.00']) => newCommand(
  identity,
  'origin',
  'CASH_OPENING',
  {'account_id': 'account', 'amount': amount, 'reason': 'opening'},
);
Json page({
  String sequence = '1',
  String scope = 'scope',
  bool reset = true,
  bool complete = true,
  String resource = 'company',
  List<Json>? records,
}) => {
  'mode': 'SNAPSHOT',
  'resource': resource,
  'records':
      records ??
      [
        {'id': 'company', 'name': 'Demo'},
      ],
  'sequence': sequence,
  'scope_hash': scope,
  'reset': reset,
  'complete': complete,
  'next_cursor': complete ? null : 'next',
  'checkpoint': complete ? 'checkpoint-$sequence' : null,
  'server_time': '2026-10-13T12:00:00Z',
};
http.Response ok(Object data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);
http.Response error(String code, int status) => http.Response(
  jsonEncode({
    'error': {'code': code},
  }),
  status,
);
Future<OfflineStore> memory() async {
  final db = OfflineStore(NativeDatabase.memory(), identity);
  await db.initialize();
  addTearDown(db.close);
  return db;
}

void main() {
  test('wire hash preserves exact decimals and sorted Unicode JSON; floats rejected', () {
    expect(
      canonicalJson({
        'z': '10.00',
        'a': {
          'я': 'O‘zbek',
          'b': [null, true, 4],
        },
      }),
      '{"a":{"b":[null,true,4],"я":"O‘zbek"},"z":"10.00"}',
    );
    expect(() => canonicalJson({'amount': 0.1}), throwsFormatException);
    expect(() => canonicalJson(9007199254740992), throwsFormatException);
    final a = command();
    expect(a['payload_hash'], payloadHash(a['payload'] as Json));
    expect(a['client_operation_id'], isNot(command()['client_operation_id']));
  });
  test(
    'real encrypted database survives crash recovery; wrong key cannot read',
    () async {
      final dir = await Directory.systemTemp.createTemp('aib-offline-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/encrypted.sqlite');
      final key = List.filled(64, 'a').join();
      final sent = command();
      final db = OfflineStore.encrypted(file, key, identity);
      await db.initialize();
      await db.enqueue(sent);
      await db.markSending([sent]);
      await db.close();
      final bytes = await file.readAsBytes();
      expect(
        utf8.decode(bytes.take(16).toList(), allowMalformed: true),
        isNot(startsWith('SQLite format')),
      );
      expect(latin1.decode(bytes), isNot(contains('CASH_OPENING')));
      final wrong = OfflineStore.encrypted(
        file,
        List.filled(64, 'b').join(),
        identity,
      );
      await expectLater(wrong.initialize(), throwsA(anything));
      await wrong.close();
      final restored = OfflineStore.encrypted(file, key, identity);
      await restored.initialize();
      expect((await restored.outbox()).single['status'], 'PENDING');
      expect((await restored.pending()).single, sent);
      await restored.close();
    },
  );
  test('immutable tenant-bound queue retains conflict and records replacement reason', () async {
    final db = await memory();
    final original = command();
    await db.enqueue(original);
    await expectLater(
      db.customStatement('UPDATE outbox SET envelope=?', ['{}']),
      throwsA(anything),
    );
    await expectLater(
      db.enqueue({...command(), 'company_id': 'another-company'}),
      throwsStateError,
    );
    await db.markSending([original]);
    await db.applyResults(
      [original],
      [
        {
          'client_operation_id': original['client_operation_id'],
          'status': 'CONFLICT',
          'error_code': 'VERSION_CONFLICT',
        },
      ],
    );
    final replacement = command('12.00');
    await db.resolve(
      original['client_operation_id'] as String,
      'Reviewed current amount',
      replacement: replacement,
    );
    final all = await db.outbox();
    expect(all.length, 2);
    final old = all.firstWhere(
      (r) => r['id'] == original['client_operation_id'],
    );
    expect(old['status'], 'RESOLVED');
    expect(old['command'], original);
    expect(old['replacement_id'], replacement['client_operation_id']);
    expect((await db.pending()).single, replacement);
  });
  test('cache swaps atomically only after complete consistent snapshot and survives purge separately from outbox', () async {
    final db = await memory();
    await db.enqueue(command());
    await db.stagePage(page());
    await db.stagePage(
      page(
        sequence: '2',
        complete: false,
        records: [
          {'id': 'company', 'name': 'New'},
        ],
      ),
    );
    expect((await db.records('company')).single['name'], 'Demo');
    expect(await db.meta('checkpoint'), 'checkpoint-1');
    await expectLater(
      db.stagePage(
        page(sequence: '3', reset: false, resource: 'products', records: []),
      ),
      throwsFormatException,
    );
    await db.stagePage(
      page(sequence: '2', reset: false, resource: 'products', records: []),
    );
    expect((await db.records('company')).single['name'], 'New');
    await db.purgeCache();
    expect(await db.records('company'), isEmpty);
    expect(await db.meta('checkpoint'), isNull);
    expect(await db.pending(), hasLength(1));
  });
  test('server commits then connection times out; retry uses same envelope and one ledger effect', () async {
    final db = await memory();
    final sent = command();
    await db.enqueue(sent);
    final committed = <String, Json>{};
    var pushes = 0;
    final api = Api(
      identity.server,
      MemoryVault(),
      session: tokens(),
      client: MockClient((r) async {
        if (r.method == 'GET') return ok(page());
        final body = jsonDecode(r.body) as Json;
        final incoming = (body['commands'] as List).single as Json;
        expect((await db.outbox()).single['status'], 'SENDING');
        expect(incoming, sent);
        pushes++;
        committed.putIfAbsent(
          incoming['client_operation_id'] as String,
          () => incoming,
        );
        if (pushes == 1) throw TimeoutException('Response lost after commit');
        return ok({
          'results': [
            {
              'client_operation_id': incoming['client_operation_id'],
              'status': 'APPLIED',
              'receipt': {
                'id': 'doc',
                'operation_id': 'ledger',
                'kind': 'CASH_OPENING',
              },
              'replayed': true,
            },
          ],
        });
      }),
    );
    addTearDown(api.close);
    final engine = SyncEngine(db, api, 'transport');
    await expectLater(engine.run(), throwsA(isA<TimeoutException>()));
    expect((await db.pending()).single, sent);
    await engine.run();
    expect(committed.length, 1);
    expect(pushes, 2);
    expect((await db.outbox()).single['status'], 'APPLIED');
  });
  test('stale cursor restarts snapshot, changed scope purges sensitive cache while preserving queue', () async {
    final db = await memory();
    await db.stagePage(page());
    await db.enqueue(command());
    var n = 0;
    final api = Api(
      identity.server,
      MemoryVault(),
      session: tokens(),
      client: MockClient((r) async {
        n++;
        if (n == 1) {
          expect(r.url.queryParameters['cursor'], 'checkpoint-1');
          return error('RESYNC_REQUIRED', 409);
        }
        expect(r.url.queryParameters['cursor'], isNull);
        return ok(page(sequence: '2'));
      }),
    );
    await SyncEngine(db, api, 'transport').pull();
    expect(n, 2);
    await api.close();
    final forbidden = Api(
      identity.server,
      MemoryVault(),
      session: tokens(),
      client: MockClient((r) async => error('SYNC_SCOPE_CHANGED', 409)),
    );
    addTearDown(forbidden.close);
    await expectLater(
      SyncEngine(db, forbidden, 'transport').run(),
      throwsA(isA<ApiError>()),
    );
    expect(await db.records('company'), isEmpty);
    expect(await db.pending(), hasLength(1));
  });
  test('partial results preserve missing commands and refuse forged receipts atomically', () async {
    final db = await memory();
    final a = command(), b = command('20');
    await db.enqueue(a);
    await db.enqueue(b);
    await db.markSending([a, b]);
    await expectLater(
      db.applyResults(
        [a, b],
        [
          {
            'client_operation_id': 'unknown',
            'status': 'APPLIED',
            'receipt': {},
          },
        ],
      ),
      throwsFormatException,
    );
    await db.applyResults(
      [a, b],
      [
        {
          'client_operation_id': a['client_operation_id'],
          'status': 'BLOCKED',
          'error_code': 'DEPENDENCY_PENDING',
        },
      ],
    );
    final all = await db.outbox();
    expect(all.first['status'], 'PENDING');
    expect(all.last['status'], 'BLOCKED');
    expect((await db.pending()).map((c) => c['client_operation_id']).toSet(), {
      a['client_operation_id'],
      b['client_operation_id'],
    });
  });
  test(
    'parallel 401s rotate once; uncertain rotation burns refresh token',
    () async {
      final vault = MemoryVault();
      var rotations = 0;
      final gate = Completer<void>();
      final api = Api(
        identity.server,
        vault,
        session: tokens(),
        client: MockClient((r) async {
          if (r.url.path.endsWith('/refresh')) {
            rotations++;
            expect(vault.saved?['refresh_token'], isNull);
            await gate.future;
            return ok({'access_token': 'new', 'refresh_token': 'new-refresh'});
          }
          if (r.headers['Authorization'] == 'Bearer access') {
            return error('TOKEN_EXPIRED', 401);
          }
          return ok({'id': 'user'});
        }),
      );
      addTearDown(api.close);
      final futures = List.generate(
        8,
        (_) => api.request('GET', '/api/v1/auth/me'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      gate.complete();
      await Future.wait(futures);
      expect(rotations, 1);
      expect(vault.saved?['refresh_token'], 'new-refresh');
      final broken = Api(
        identity.server,
        vault,
        session: tokens(),
        client: MockClient(
          (r) async => throw TimeoutException('uncertain refresh'),
        ),
      );
      addTearDown(broken.close);
      await expectLater(broken.refresh(), throwsA(isA<TimeoutException>()));
      expect(vault.saved, isNull);
      expect(broken.session, isNull);
      await expectLater(broken.refresh(), throwsA(isA<ApiError>()));
    },
  );
  test('closing during refresh cannot restore tokens after signout', () async {
    final vault = MemoryVault(), gate = Completer<http.Response>();
    final api = Api(
      identity.server,
      vault,
      session: tokens(),
      client: MockClient((_) => gate.future),
    );
    final refresh = api.refresh();
    final failure = expectLater(refresh, throwsA(isA<ApiError>()));
    await Future<void>.delayed(Duration.zero);
    final closing = api.close();
    gate.complete(ok({'access_token': 'late', 'refresh_token': 'late'}));
    await closing;
    await failure;
    expect(api.session, isNull);
    expect(vault.saved, isNull);
  });
  test(
    'HTTPS origin restriction and redirects prevent credential forwarding',
    () async {
      for (final origin in [
        'http://example.test',
        'https://u:p@example.test',
        'https://example.test/path',
        'https://example.test?q=x',
      ]) {
        expect(() => Api(origin, MemoryVault()), throwsFormatException);
      }
      final client = Api(
        identity.server,
        MemoryVault(),
        session: tokens(),
        client: MockClient((r) async {
          expect(r.followRedirects, isFalse);
          return http.Response(
            '',
            307,
            headers: {'location': 'https://evil.test'},
          );
        }),
      );
      addTearDown(client.close);
      await expectLater(
        client.request('GET', '/api/v1/auth/me'),
        throwsA(
          isA<ApiError>().having((e) => e.code, 'code', 'REDIRECT_REFUSED'),
        ),
      );
    },
  );
}
