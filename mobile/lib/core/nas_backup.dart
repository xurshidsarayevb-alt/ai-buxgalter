import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as crypt;

import 'command.dart';
import 'nas.dart';

/// Portable envelopes authenticate both the snapshot and the public header.
/// Device keys never appear in a file; password keys are only stored in the OS vault.
class NasBackupCodec {
  static Future<Uint8List> encodeIsolated(
    Json snapshot, {
    String? password,
    Json? material,
    Uint8List? deviceKey,
  }) => Isolate.run(
    () => encode(
      snapshot,
      password: password,
      material: material,
      deviceKey: deviceKey,
    ),
  );
  static Future<Json> decodeIsolated(
    List<int> bytes, {
    String? password,
    Uint8List? deviceKey,
  }) => Isolate.run(
    () => decode(bytes, password: password, deviceKey: deviceKey),
  );
  static const maximumBytes = 64 * 1024 * 1024;
  static const maximumPlainBytes = 48 * 1024 * 1024;
  static const iterations = 600000;
  static const format = 'AI-BUXGALTER-BACKUP';

  static Uint8List randomBytes(int length) {
    final random = Random.secure();
    return Uint8List.fromList(
      List.generate(length, (_) => random.nextInt(256)),
    );
  }

  static void _password(String password) {
    if (password.runes.length < 8 || utf8.encode(password).length > 512) {
      nasFail('NAS_BACKUP_PASSWORD_LENGTH');
    }
  }

  static Future<Json> passwordMaterial(String password) async {
    _password(password);
    final salt = randomBytes(16);
    final key = await _derive(password, salt);
    return {
      'salt': base64Encode(salt),
      'secret': base64Encode(await key.extractBytes()),
    };
  }

  static Future<crypt.SecretKey> _derive(String password, List<int> salt) =>
      crypt.Pbkdf2(
        macAlgorithm: crypt.Hmac.sha256(),
        iterations: iterations,
        bits: 256,
      ).deriveKey(
        secretKey: crypt.SecretKey(utf8.encode(password)),
        nonce: salt,
      );

  static Json _json(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maximumBytes) {
      nasFail('NAS_EXPORT_SIZE');
    }
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, dynamic>) nasFail('NAS_BACKUP_INVALID');
    return value;
  }

  static bool needsPassword(List<int> bytes) {
    try {
      final data = _json(bytes);
      return data['format'] == format &&
          data['kdf'] is Map &&
          data['kdf']['name'] == 'PBKDF2-HMAC-SHA256';
    } on FormatException catch (error) {
      if (error.message.toString().startsWith('NAS_')) rethrow;
      nasFail('NAS_BACKUP_INVALID');
    }
  }

  static void validateSnapshot(Json snapshot) {
    final body = Map<String, dynamic>.from(snapshot)..remove('checksum');
    if (snapshot['format'] != 'AI-BUXGALTER-NAS' ||
        !{1, 2, 3, 4}.contains(snapshot['version']) ||
        snapshot['checksum'] != payloadHash(body)) {
      nasFail('NAS_BACKUP_INVALID');
    }
  }

  static Future<Uint8List> encode(
    Json snapshot, {
    String? password,
    Json? material,
    Uint8List? deviceKey,
  }) async {
    validateSnapshot(snapshot);
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(snapshot)));
    if (plaintext.length > maximumPlainBytes) nasFail('NAS_EXPORT_SIZE');
    if (password != null) {
      if (material != null || deviceKey != null) nasFail('NAS_BACKUP_INVALID');
      material = await passwordMaterial(password);
    }
    if (material == null && deviceKey == null) {
      return plaintext; // Explicit unencrypted legacy-compatible export.
    }
    if (material != null && deviceKey != null) nasFail('NAS_BACKUP_INVALID');
    final List<int> key;
    final Json kdf;
    if (material != null) {
      final salt = base64Decode(material['salt'] as String);
      key = base64Decode(material['secret'] as String);
      if (salt.length != 16) nasFail('NAS_BACKUP_INVALID');
      kdf = {
        'name': 'PBKDF2-HMAC-SHA256',
        'iterations': iterations,
        'salt': base64Encode(salt),
      };
    } else {
      key = deviceKey!;
      kdf = {'name': 'DEVICE-KEY'};
    }
    if (key.length != 32) nasFail('NAS_BACKUP_INVALID');
    final header = <String, dynamic>{
      'format': format,
      'version': 1,
      'cipher': 'AES-256-GCM',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'kdf': kdf,
      'nonce': base64Encode(randomBytes(12)),
    };
    final box = await crypt.AesGcm.with256bits().encrypt(
      plaintext,
      secretKey: crypt.SecretKey(key),
      nonce: base64Decode(header['nonce'] as String),
      aad: utf8.encode(canonicalJson(header)),
    );
    final encoded = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          ...header,
          'data': base64Encode(box.cipherText),
          'tag': base64Encode(box.mac.bytes),
        }),
      ),
    );
    if (encoded.length > maximumBytes) nasFail('NAS_EXPORT_SIZE');
    return encoded;
  }

  static Future<Json> decode(
    List<int> bytes, {
    String? password,
    Uint8List? deviceKey,
  }) async {
    try {
      final value = _json(bytes);
      if (value['format'] == 'AI-BUXGALTER-NAS') {
        validateSnapshot(value);
        return value;
      }
      if (value['format'] != format ||
          value['version'] != 1 ||
          value['cipher'] != 'AES-256-GCM') {
        nasFail('NAS_BACKUP_VERSION');
      }
      final header = Map<String, dynamic>.from(value)
        ..remove('data')
        ..remove('tag');
      final kdf = value['kdf'] as Json;
      final nonce = base64Decode(value['nonce'] as String),
          tag = base64Decode(value['tag'] as String);
      final data = base64Decode(value['data'] as String);
      if (nonce.length != 12 ||
          tag.length != 16 ||
          data.length > maximumPlainBytes) {
        nasFail('NAS_BACKUP_INVALID');
      }
      final crypt.SecretKey key;
      if (kdf['name'] == 'PBKDF2-HMAC-SHA256') {
        if (kdf['iterations'] != iterations) nasFail('NAS_BACKUP_VERSION');
        if (password == null) nasFail('NAS_BACKUP_PASSWORD');
        _password(password);
        final salt = base64Decode(kdf['salt'] as String);
        if (salt.length != 16) nasFail('NAS_BACKUP_INVALID');
        key = await _derive(password, salt);
      } else if (kdf['name'] == 'DEVICE-KEY') {
        if (deviceKey == null || deviceKey.length != 32) {
          nasFail('NAS_BACKUP_DEVICE_KEY');
        }
        key = crypt.SecretKey(deviceKey);
      } else {
        nasFail('NAS_BACKUP_VERSION');
      }
      final plain = await crypt.AesGcm.with256bits().decrypt(
        crypt.SecretBox(data, nonce: nonce, mac: crypt.Mac(tag)),
        secretKey: key,
        aad: utf8.encode(canonicalJson(header)),
      );
      if (plain.length > maximumPlainBytes) nasFail('NAS_EXPORT_SIZE');
      final snapshot = _json(plain);
      validateSnapshot(snapshot);
      return snapshot;
    } on crypt.SecretBoxAuthenticationError {
      nasFail(password == null ? 'NAS_BACKUP_INVALID' : 'NAS_BACKUP_PASSWORD');
    } on FormatException catch (error) {
      if (error.message.toString().startsWith('NAS_')) rethrow;
      nasFail('NAS_BACKUP_INVALID');
    } catch (_) {
      nasFail('NAS_BACKUP_INVALID');
    }
  }
}
