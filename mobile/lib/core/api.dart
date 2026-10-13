import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'command.dart';

abstract interface class TokenVault {
  Future<Json?> readSession();
  Future<void> writeSession(Json? value);
}

class ApiError implements Exception {
  const ApiError(this.code, this.status);
  final String code;
  final int status;
  @override
  String toString() => code;
}

class Api {
  Api(
    String server,
    this.vault, {
    http.Client? client,
    this.session,
    bool allowLocalHttp = false,
  }) : origin = validateOrigin(server, allowLocalHttp),
       _client = client ?? http.Client();
  final Uri origin;
  final TokenVault vault;
  final http.Client _client;
  Json? session;
  Future<void>? _refreshing;
  bool _closed = false;

  static Uri validateOrigin(String value, bool allowLocalHttp) {
    final u = Uri.parse(value.trim());
    final local =
        allowLocalHttp &&
        u.scheme == 'http' &&
        {'localhost', '127.0.0.1', '10.0.2.2'}.contains(u.host);
    if (!(u.scheme == 'https' || local) ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        (u.path.isNotEmpty && u.path != '/')) {
      throw const FormatException('HTTPS_REQUIRED');
    }
    return u.replace(path: '');
  }

  Future<Json> raw(
    String method,
    String path, {
    Json? body,
    String? company,
    String? token,
  }) async {
    if (_closed) throw StateError('API_CLOSED');
    if (!path.startsWith('/api/v1/') ||
        Uri.parse(path).pathSegments.contains('..')) {
      throw ArgumentError('Invalid API path');
    }
    final req = http.Request(method, origin.resolve(path))
      ..followRedirects = false;
    req.headers.addAll({
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'X-Company-ID': ?company,
      if (token != null) 'Authorization': 'Bearer $token',
    });
    if (body != null) req.body = jsonEncode(body);
    final streamed = await _client
        .send(req)
        .timeout(const Duration(seconds: 20));
    if (streamed.statusCode >= 300 && streamed.statusCode < 400) {
      throw const ApiError('REDIRECT_REFUSED', 502);
    }
    final bytes = <int>[];
    await for (final chunk in streamed.stream.timeout(
      const Duration(seconds: 20),
    )) {
      bytes.addAll(chunk);
      if (bytes.length > 5 * 1024 * 1024) {
        throw const FormatException('RESPONSE_TOO_LARGE');
      }
    }
    final decoded = jsonDecode(utf8.decode(bytes)) as Json;
    if (streamed.statusCode >= 400) {
      throw ApiError(
        (decoded['error'] as Map?)?['code'] as String? ?? 'HTTP_ERROR',
        streamed.statusCode,
      );
    }
    return decoded;
  }

  Future<Json> request(
    String method,
    String path, {
    Json? body,
    String? company,
  }) async {
    if (_refreshing != null) await _refreshing;
    final attempted = session?['access_token'] as String?;
    if (attempted == null) throw const ApiError('LOGIN_REQUIRED', 401);
    try {
      return await raw(
        method,
        path,
        body: body,
        company: company,
        token: attempted,
      );
    } on ApiError catch (e) {
      if (e.status != 401) rethrow;
      if (_refreshing != null) {
        await _refreshing;
      } else if (session?['access_token'] == attempted) {
        await refresh();
      }
      final current = session?['access_token'] as String?;
      if (current == null || _closed) {
        throw const ApiError('LOGIN_REQUIRED', 401);
      }
      return raw(method, path, body: body, company: company, token: current);
    }
  }

  Future<void> refresh() =>
      _refreshing ??= _rotate().whenComplete(() => _refreshing = null);
  Future<void> _rotate() async {
    final previous = session;
    final refreshToken = previous?['refresh_token'];
    if (_closed || refreshToken == null) {
      throw const ApiError('LOGIN_REQUIRED', 401);
    }
    // A consumed refresh token must never be restored after a crash or timeout.
    session = {...previous!, 'access_token': null, 'refresh_token': null};
    await vault.writeSession(session);
    try {
      final r = await raw(
        'POST',
        '/api/v1/auth/refresh',
        body: {'refresh_token': refreshToken},
      );
      if (_closed) throw const ApiError('LOGIN_REQUIRED', 401);
      session = {...previous, ...r['data'] as Json};
      await vault.writeSession(session);
    } catch (_) {
      session = null;
      await vault.writeSession(null);
      rethrow;
    }
  }

  // Wait for an already-running rotation before clearing the vault on logout.
  Future<void> close() async {
    _closed = true;
    _client.close();
    try {
      await _refreshing;
    } catch (_) {
      /* Session is cleared below. */
    }
    session = null;
  }
}
