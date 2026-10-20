import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import 'command.dart';
import 'nas.dart';
import 'nas_backup.dart';
import 'nas_files.dart';
import 'nas_recovery.dart';
import 'nas_store.dart';

class NasBackupService {
  NasBackupService(
    this.directory,
    this.secrets, {
    this.files = const NasFiles(),
    this.onChanged,
  });
  final Directory directory;
  final NasSecrets secrets;
  final NasFiles files;
  final void Function()? onChanged;
  static const _configKey = 'nas-backup-config-v1';
  static const _deviceKey = 'nas-backup-device-key-v1';
  static const retainedCopies = 14;
  NasStore? source;
  Json config = {};
  Uint8List? _key;
  String? lastError, externalError;
  Timer? _timer;
  Future<void>? _saving;
  bool _disposed = false, _again = false;

  Future<void> initialize() async {
    await directory.create(recursive: true);
    final raw = await secrets.read(_configKey);
    if (raw != null) config = jsonDecode(raw) as Json;
    final saved = await secrets.read(_deviceKey);
    if (saved == null) {
      // If old copies exist, a missing device key is a recovery error, not a new empty vault.
      if ((await list()).isNotEmpty) nasFail('NAS_BACKUP_DEVICE_KEY');
      _key = NasBackupCodec.randomBytes(32);
      await secrets.write(_deviceKey, base64Encode(_key!));
    } else {
      _key = base64Decode(saved);
      if (_key!.length != 32) nasFail('NAS_BACKUP_DEVICE_KEY');
    }
  }

  void attach(NasStore value) {
    source = value;
  }

  bool get externalEnabled =>
      config['folder'] is String && config['material'] is Map;
  String? get lastLocal => config['last_local'] as String?;
  String? get lastExternal => config['last_external'] as String?;
  String? get lastExport => config['last_export'] as String?;
  bool get saving => _saving != null;
  Future<void> _persist() => secrets.write(_configKey, jsonEncode(config));

  void schedule() {
    if (_disposed || source == null) return;
    if (_saving != null) {
      _again = true;
      return;
    }
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 1), () => unawaited(capture()));
  }

  Future<void> capture({bool force = false}) async {
    if (_disposed || source == null) return;
    if (_saving != null) {
      if (!force) {
        _again = true;
        return _saving;
      }
      await _saving;
    }
    _timer?.cancel();
    _saving = _capture(force).whenComplete(() {
      _saving = null;
      if (_again) {
        _again = false;
        schedule();
      }
      if (!_disposed) onChanged?.call();
    });
    onChanged?.call();
    return _saving;
  }

  Future<void> _capture(bool force) async {
    try {
      final snapshot = await source!.exportSnapshot();
      final body = Map<String, dynamic>.from(snapshot)
        ..remove('checksum')
        ..remove('created_at');
      final fingerprint = payloadHash(body);
      final now = DateTime.now(), stamp = now.toUtc().toIso8601String();
      if (force || config['fingerprint'] != fingerprint) {
        final key = Uint8List.fromList(_key!);
        final bytes = await Isolate.run(
          () => NasBackupCodec.encode(snapshot, deviceKey: key),
        );
        final name =
            'nas-auto-${stamp.replaceAll(RegExp(r'[^0-9]'), '')}-${const Uuid().v4()}.aib';
        final temporary = File('${directory.path}/$name.writing'),
            output = File('${directory.path}/$name');
        try {
          await temporary.writeAsBytes(bytes, flush: true);
          await Isolate.run(() => NasBackupCodec.decode(bytes, deviceKey: key));
          await temporary.rename(output.path);
          final readBack = await output.readAsBytes();
          await Isolate.run(
            () => NasBackupCodec.decode(readBack, deviceKey: key),
          );
          config = {...config, 'last_local': stamp, 'fingerprint': fingerprint};
          await _persist();
          final copies = await list();
          for (final old in copies.skip(retainedCopies)) {
            await File('${directory.path}/${old['name']}').delete();
          }
        } catch (_) {
          if (await temporary.exists()) await temporary.delete();
          rethrow;
        }
      }
      lastError = null;
      final day = now.toIso8601String().substring(0, 10);
      if (externalEnabled && (force || config['external_day'] != day)) {
        try {
          final material = Map<String, dynamic>.from(config['material'] as Map);
          final bytes = await Isolate.run(
            () => NasBackupCodec.encode(snapshot, material: material),
          );
          final name =
              'AI-Buxgalter-${stamp.replaceAll(':', '-')}-${const Uuid().v4()}.aib';
          await files.writeFolder(config['folder'] as String, name, bytes);
          config = {...config, 'last_external': stamp, 'external_day': day};
          await _persist();
          externalError = null;
        } catch (_) {
          externalError = 'NAS_BACKUP_EXTERNAL';
        }
      }
    } catch (_) {
      lastError = 'NAS_BACKUP_IO';
    }
  }

  Future<List<Json>> list() async {
    if (!await directory.exists()) return [];
    final records = <Json>[];
    await for (final entry in directory.list(followLinks: false)) {
      final name = entry.uri.pathSegments.last;
      if (entry is File && _validName(name)) {
        final stat = await entry.stat();
        records.add({
          'name': name,
          'bytes': stat.size,
          'created_at': stat.modified.toUtc().toIso8601String(),
        });
      }
    }
    records.sort(
      (a, b) => (b['name'] as String).compareTo(a['name'] as String),
    );
    return records;
  }

  bool _validName(String name) =>
      RegExp(r'^nas-auto-[0-9]+-[a-f0-9-]{36}\.aib$').hasMatch(name);
  Future<Json> read(String name) async {
    if (!_validName(name)) nasFail('NAS_BACKUP_INVALID');
    final file = File('${directory.path}/$name');
    if (await file.length() > NasBackupCodec.maximumBytes) {
      nasFail('NAS_EXPORT_SIZE');
    }
    final bytes = await file.readAsBytes(), key = Uint8List.fromList(_key!);
    return Isolate.run(() => NasBackupCodec.decode(bytes, deviceKey: key));
  }

  Future<void> configureExternal(String folder, String password) async {
    final material = await Isolate.run(
      () => NasBackupCodec.passwordMaterial(password),
    );
    // The passphrase is not retained. Only the derived key lives in secure storage.
    config = {
      ...config,
      'folder': folder,
      'material': material,
      'external_day': null,
    };
    await _persist();
    await capture(force: true);
  }

  Future<void> disableExternal() async {
    config = {...config}
      ..remove('folder')
      ..remove('material')
      ..remove('external_day');
    await _persist();
    externalError = null;
    onChanged?.call();
  }

  Future<void> exported() async {
    config = {
      ...config,
      'last_export': DateTime.now().toUtc().toIso8601String(),
    };
    await _persist();
    onChanged?.call();
  }

  Future<void> close() async {
    _disposed = true;
    _timer?.cancel();
    await _saving;
  }
}
