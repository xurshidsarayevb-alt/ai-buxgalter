import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;

String canonicalJson(Object? value) {
  Object? normalize(Object? v, int depth) {
    if (depth > 12) throw const FormatException('JSON_DEPTH');
    if (v == null || v is String || v is bool) return v;
    if (v is int && v.abs() <= 9007199254740991) return v;
    if (v is List) return v.map((e) => normalize(e, depth + 1)).toList();
    if (v is Map && v.keys.every((k) => k is String)) {
      final keys = v.keys.cast<String>().toList()..sort();
      return {for (final k in keys) k: normalize(v[k], depth + 1)};
    }
    throw const FormatException('DECIMAL_STRINGS_REQUIRED');
  }

  return jsonEncode(normalize(value, 0));
}

String payloadHash(Json payload) =>
    sha256.convert(utf8.encode(canonicalJson(payload))).toString();

class Identity {
  const Identity(this.server, this.userId, this.companyId);
  final String server, userId, companyId;
  String get storageId =>
      sha256.convert(utf8.encode('$server|$userId|$companyId')).toString();
  bool owns(Json command) =>
      command['company_id'] == companyId && command['actor_id'] == userId;
}

Json newCommand(
  Identity identity,
  String deviceId,
  String kind,
  Json payload, {
  List<String> dependsOn = const [],
}) {
  final encoded = canonicalJson(payload);
  if (utf8.encode(encoded).length > 32768) {
    throw const FormatException('PAYLOAD_TOO_LARGE');
  }
  final frozen = jsonDecode(encoded) as Json;
  return {
    'client_operation_id': const Uuid().v4(),
    'company_id': identity.companyId,
    'actor_id': identity.userId,
    'device_id': deviceId,
    'schema_version': 1,
    'kind': kind,
    'payload': frozen,
    'payload_hash': payloadHash(frozen),
    'depends_on': dependsOn,
    'client_created_at': DateTime.now().toUtc().toIso8601String(),
  };
}
