import 'api.dart';
import 'command.dart';
import 'store.dart';

class SyncEngine {
  SyncEngine(this.store, this.api, this.deviceId);
  final OfflineStore store;
  final Api api;
  final String deviceId;
  Future<void>? _running;
  Future<void> run() => _running ??= _run().whenComplete(() => _running = null);
  Future<void> _run() async {
    try {
      await pull();
      for (var n = 0; n < 50; n++) {
        final commands = await store.pending();
        if (commands.isEmpty) break;
        await store.markSending(commands);
        try {
          final response = await api.request(
            'POST',
            '/api/v1/sync/push',
            company: store.identity.companyId,
            body: {'device_id': deviceId, 'commands': commands},
          );
          final results = response['data']['results'] as List;
          await store.applyResults(commands, results);
          if (results.isEmpty ||
              results.every(
                (r) => r['status'] == 'BLOCKED' || r['status'] == 'RETRY',
              )) {
            break;
          }
        } catch (_) {
          await store.resetSending();
          rethrow;
        }
      }
      await pull();
    } on ApiError catch (e) {
      if ({401, 403, 404}.contains(e.status) ||
          e.code == 'SYNC_SCOPE_CHANGED') {
        await store.purgeCache();
      }
      rethrow;
    }
  }

  Future<void> pull() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      var cursor = await store.meta('checkpoint');
      if (cursor == '') cursor = null;
      try {
        for (var page = 0; page < 10000; page++) {
          final path = Uri(
            path: '/api/v1/sync/pull',
            queryParameters: {
              'device_id': deviceId,
              'limit': '100',
              'cursor': ?cursor,
            },
          ).toString();
          final response = await api.request(
            'GET',
            path,
            company: store.identity.companyId,
          );
          final data = response['data'] as Json;
          await store.stagePage(data);
          if (data['complete'] == true) return;
          cursor = data['next_cursor'] as String;
        }
        throw const ApiError('SNAPSHOT_TOO_LARGE', 409);
      } on ApiError catch (e) {
        await store.discardStage();
        if (e.code == 'RESYNC_REQUIRED') {
          await store.setMeta('checkpoint', '');
          continue;
        }
        if (e.code == 'SYNC_SCOPE_CHANGED') await store.purgeCache();
        rethrow;
      }
    }
    throw const ApiError('SNAPSHOT_BUSY', 409);
  }
}
