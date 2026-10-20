import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'command.dart';
import 'nas.dart';
import 'nas_backup.dart';
import 'nas_store.dart';
import 'store.dart';

abstract class NasSecrets {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class NasSecureSecrets implements NasSecrets {
  NasSecureSecrets(this.storage);
  final FlutterSecureStorage storage;
  @override
  Future<String?> read(String key) => storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => storage.delete(key: key);
}

class NasWorkspaceRepository {
  NasWorkspaceRepository(this.directory, this.secrets);
  final Directory directory;
  final NasSecrets secrets;
  static const identity = Identity(
    'local://device',
    'guest',
    'local-workspace',
  );
  static const pointerKey = 'nas-active-workspace-v1';

  bool _validSlot(String slot) =>
      slot == 'primary' || RegExp(r'^[a-f0-9-]{36}$').hasMatch(slot);
  Future<Json> pointer() async {
    final raw = await secrets.read(pointerKey);
    if (raw == null) return {'current': 'primary', 'previous': null};
    final result = jsonDecode(raw) as Json;
    if (!_validSlot(result['current'] as String) ||
        (result['previous'] != null &&
            !_validSlot(result['previous'] as String))) {
      nasFail('NAS_RECOVERY_POINTER');
    }
    return result;
  }

  File file(String slot) {
    if (!_validSlot(slot)) nasFail('NAS_RECOVERY_POINTER');
    return File(
      '${directory.path}/${identity.storageId}${slot == 'primary' ? '' : '-restore-$slot'}.sqlite',
    );
  }

  String _key(String slot) =>
      'database-key:${identity.storageId}${slot == 'primary' ? '' : ':$slot'}';
  Future<OfflineStore> open(String slot) async {
    await directory.create(recursive: true);
    var key = await secrets.read(_key(slot));
    if (key == null) {
      // Never replace a missing key for an existing database with a new key.
      if (await file(slot).exists()) nasFail('NAS_RECOVERY_KEY');
      key = NasBackupCodec.randomBytes(32)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      await secrets.write(_key(slot), key);
    }
    return OfflineStore.encrypted(file(slot), key, identity);
  }

  Future<String> newSlot() async {
    final slot = const Uuid().v4();
    if (await file(slot).exists()) nasFail('NAS_RECOVERY_POINTER');
    return slot;
  }

  Future<void> activate(String slot, {required String expected}) async {
    if (!_validSlot(slot)) nasFail('NAS_RECOVERY_POINTER');
    final old = await pointer();
    if (old['current'] != expected || !await file(slot).exists()) {
      nasFail('NAS_RECOVERY_CHANGED');
    }
    await secrets.write(
      pointerKey,
      canonicalJson({'current': slot, 'previous': expected}),
    );
  }

  Future<void> discard(String slot) async {
    final active = await pointer();
    if (slot == active['current'] || slot == active['previous']) return;
    for (final suffix in ['', '-wal', '-shm']) {
      final candidate = File('${file(slot).path}$suffix');
      if (await candidate.exists()) await candidate.delete();
    }
    await secrets.delete(_key(slot));
  }
}

class NasRestoreCandidate {
  NasRestoreCandidate({
    required this.slot,
    required this.previousSlot,
    required this.store,
    required this.nas,
    required this.summary,
  });
  final String slot, previousSlot;
  final OfflineStore store;
  final NasStore nas;
  final Json summary;
  bool activated = false;
}
