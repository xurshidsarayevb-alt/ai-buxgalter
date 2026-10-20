import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/controller.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/nas_export.dart';
import 'package:ai_buxgalter/core/nas_files.dart';
import 'package:ai_buxgalter/core/nas_recovery.dart';
import 'package:ai_buxgalter/main.dart';
import 'package:ai_buxgalter/ui/nas_exports.dart';

import 'nas_documents_backup_test.dart' as helpers;
import 'nas_test.dart' as data;

class TrackingRecoveryController extends AppController {
  TrackingRecoveryController(NasWorkspaceRepository repository)
    : super(
        helpers.NoAccount(),
        localOnly: true,
        workspaceRepository: repository,
      );
  final requested = Completer<void>(), activated = Completer<void>();
  Future<NasRestoreCandidate>? preparing;
  @override
  Future<NasRestoreCandidate> prepareNasRestore(Json snapshot) {
    preparing = super.prepareNasRestore(snapshot);
    requested.complete();
    return preparing!;
  }

  @override
  Future<void> activateNasRestore(NasRestoreCandidate candidate) async {
    try {
      await super.activateNasRestore(candidate);
    } finally {
      activated.complete();
    }
  }
}

// Isolate and SQLite callbacks need both real I/O time and Flutter fake-clock frames.
Future<void> settleIO(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(
    ready(),
    isTrue,
    reason: tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .join(' | '),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'download menu sends real Word Excel PDF bytes and respects save cancellation',
    (tester) async {
      final controller = AppController(helpers.NoAccount());
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(NasFiles.channel, (call) async {
            expect(call.method, 'saveBytes');
            calls.add(call);
            return calls.length > 1;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(NasFiles.channel, null);
        controller.dispose();
      });
      final document = NasExportDocument(
        title: 'Sinov hisobot',
        organization: 'O‘zbek Кирилл',
        period: '2026-10-21',
        unit: 'UZS',
        sections: [
          NasExportSection(
            'Natija',
            ['Kod', 'Summa'],
            [
              [const NasExportCell('010'), NasExportCell.minor('12345')],
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NasExportMenu(
              c: controller,
              filePrefix: 'Hisobot',
              document: () async => document,
            ),
          ),
        ),
      );
      final formats = ['Word (.docx)', 'Excel (.xlsx)', 'PDF (.pdf)'];
      for (var index = 0; index < formats.length; index++) {
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(formats[index]));
        await tester.pump();
        await settleIO(tester, () => calls.length == index + 1);
        expect(tester.takeException(), isNull);
        if (index == 0) {
          expect(find.text('Saqlash bekor qilindi.'), findsOneWidget);
        }
      }
      final first = calls[0].arguments as Map,
          excel = calls[1].arguments as Map,
          pdf = calls[2].arguments as Map;
      expect(first['name'], endsWith('.docx'));
      expect(first['mime'], contains('wordprocessingml'));
      expect(
        helpers.xmlParts(first['bytes'] as List<int>)['word/document.xml'],
        contains('O‘zbek Кирилл'),
      );
      expect(excel['mime'], contains('spreadsheetml'));
      expect(
        helpers.xmlParts(excel['bytes'] as List<int>),
        contains('xl/workbook.xml'),
      );
      expect(pdf['mime'], 'application/pdf');
      expect(
        ascii.decode((pdf['bytes'] as List<int>).take(5).toList()),
        '%PDF-',
      );
    },
  );
  testWidgets(
    'damaged account-free startup can restore a file through a verified preview',
    (tester) async {
      late Directory dir;
      late NasWorkspaceRepository repo;
      late TrackingRecoveryController c;
      late data.Fixture fixture;
      late Uint8List bytes;
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('nas-restore-ui-');
        repo = NasWorkspaceRepository(dir, helpers.MemorySecrets());
        await repo
            .file('primary')
            .writeAsString('existing damaged data must remain');
        c = TrackingRecoveryController(repo);
        fixture = await data.fixture();
        await data.opening(fixture);
        await data.purchase(fixture);
        bytes = Uint8List.fromList(
          utf8.encode(jsonEncode(await fixture.nas.exportSnapshot())),
        );
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(NasFiles.channel, (call) async {
            expect(call.method, 'openBytes');
            return bytes;
          });
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(NasFiles.channel, null);
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async {
          await helpers.closeController(c);
          await fixture.db.close();
          await dir.delete(recursive: true);
        });
      });
      await tester.pumpWidget(BuxgalterApp(c));
      await tester.runAsync(c.restore);
      await tester.pumpAndSettle();
      expect(c.store, isNull);
      expect(find.text('Kirish'), findsNothing);
      await tester.tap(find.text('Zaxira faylidan tiklash'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Zaxira faylidan tiklash'));
        await c.requested.future.timeout(const Duration(seconds: 15));
        await c.preparing!.timeout(const Duration(seconds: 15));
      });
      await tester.pumpAndSettle();
      expect(find.text('Tekshirilgan zaxirani tiklash'), findsOneWidget);
      expect(c.store, isNull);
      expect((await tester.runAsync(repo.pointer))?['current'], 'primary');
      await tester.runAsync(() async {
        await tester.tap(find.text('Yangi ish joyiga tiklash'));
        await c.activated.future.timeout(const Duration(seconds: 15));
      });
      await tester.pumpAndSettle();
      expect(c.signedIn, isTrue);
      expect(c.nasJournal.length, 2);
      expect(c.rows('products').single['name'], 'Tovar');
      expect(
        await tester.runAsync(repo.file('primary').readAsString),
        'existing damaged data must remain',
      );
      expect(find.text('Kirish'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
