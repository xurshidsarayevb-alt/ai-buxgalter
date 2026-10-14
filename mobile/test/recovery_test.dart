import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ai_buxgalter/core/api.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/controller.dart';
import 'package:ai_buxgalter/ui/recovery.dart';

import 'offline_test.dart' show MemoryVault;

class RecoveryController extends AppController {
  RecoveryController(this.handler) : super(MemoryVault());
  final Future<http.Response> Function(http.Request) handler;
  Completer<void> completed = Completer<void>();
  @override
  Api makeApi(String server, {Json? session}) {
    completed = Completer<void>();
    return TestRecoveryApi(server, vault, handler, completed);
  }
}

class TestRecoveryApi extends Api {
  TestRecoveryApi(
    super.server,
    super.vault,
    Future<http.Response> Function(http.Request) handler,
    this.completed,
  ) : super(client: MockClient(handler));
  final Completer<void> completed;
  @override
  Future<void> close() async {
    await super.close();
    completed.complete();
  }
}

void main() {
  for (final purpose in ['VERIFY', 'RESET']) {
    testWidgets('$purpose: request, invalid code, success without login', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final calls = <http.Request>[];
      final c = RecoveryController((request) async {
        calls.add(request);
        expect(request.headers.containsKey('authorization'), isFalse);
        final body = jsonDecode(request.body) as Json;
        expect(body['identifier'], 'synthetic@example.test');
        if (request.url.path.endsWith('/challenges')) {
          expect(body['purpose'], purpose);
          return http.Response('{"data":{"accepted":true}}', 202);
        }
        expect(
          request.url.path,
          purpose == 'VERIFY'
              ? '/api/v1/auth/verify'
              : '/api/v1/auth/reset-password',
        );
        if (body['code'] != '12345678') {
          return http.Response('{"error":{"code":"INVALID_CODE"}}', 400);
        }
        if (purpose == 'RESET') {
          expect(body['password'], 'New-password-123');
          expect(body['password_confirmation'], body['password']);
        }
        return http.Response('{"data":{"completed":true}}', 200);
      });
      addTearDown(c.dispose);
      Future<void> submit(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.runAsync(() async {
          await tester.tap(find.text(label));
          await c.completed.future;
        });
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        MaterialApp(home: RecoveryPage(c, 'https://api.example.test', purpose)),
      );
      await tester.enterText(
        find.byType(TextField).first,
        'synthetic@example.test',
      );
      await submit('Kod yuborish');
      expect(calls, hasLength(1));
      expect(find.textContaining('10 daqiqa'), findsOneWidget);
      if (purpose == 'RESET') {
        await tester.enterText(
          find.byType(TextField).at(1),
          'New-password-123',
        );
        await tester.enterText(
          find.byType(TextField).at(2),
          'New-password-123',
        );
      }
      await tester.enterText(find.byType(TextField).first, '00000000');
      await submit('Tasdiqlash');
      expect(calls, hasLength(2));
      expect(find.text('Bajarildi. Endi hisobingizga kiring.'), findsNothing);
      await tester.enterText(find.byType(TextField).first, '12345678');
      await submit('Tasdiqlash');
      expect(calls, hasLength(3));
      expect(find.text('Bajarildi. Endi hisobingizga kiring.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(c.signedIn, isFalse);
      expect(await c.vault.readSession(), isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
