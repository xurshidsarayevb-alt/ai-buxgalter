import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/api.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/controller.dart';
import 'package:ai_buxgalter/core/nas_backup.dart';
import 'package:ai_buxgalter/core/nas_backup_service.dart';
import 'package:ai_buxgalter/core/nas_export.dart';
import 'package:ai_buxgalter/core/nas_files.dart';
import 'package:ai_buxgalter/core/nas_journal.dart';
import 'package:ai_buxgalter/core/nas_recovery.dart';
import 'package:ai_buxgalter/core/nas_store.dart';
import 'package:ai_buxgalter/core/store.dart';

import 'nas_test.dart' as data;

class MemorySecrets implements NasSecrets {
  final values = <String, String>{};
  bool failPointer = false;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    if (key == NasWorkspaceRepository.pointerKey && failPointer) {
      throw const FileSystemException('Simulated atomic pointer failure');
    }
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class NoAccount implements TokenVault {
  @override
  Future<Json?> readSession() async => null;
  @override
  Future<void> writeSession(Json? value) async {}
}

class BackupFiles extends NasFiles {
  final writes = <Uint8List>[];
  bool fail = false;
  @override
  Future<void> writeFolder(String uri, String name, Uint8List bytes) async {
    if (fail) throw const FileSystemException('Provider unavailable');
    writes.add(Uint8List.fromList(bytes));
  }
}

Future<void> closeController(AppController controller) async {
  await controller.backups?.close();
  final db = controller.store;
  controller.store = null;
  await db?.close();
  controller.dispose();
}

Json line(String code, String debit, String credit, {String? flow}) => {
  'account': code,
  'debit': debit,
  'credit': credit,
  'cash_flow': ?flow,
  if (flow != null) 'cash_account_id': 'bank',
};
Map<String, String> xmlParts(List<int> bytes) => {
  for (final file in ZipDecoder().decodeBytes(bytes))
    if (file.name.endsWith('.xml') || file.name.endsWith('.rels'))
      file.name: utf8.decode(file.content as List<int>),
};
Future<NasStore> emptyStore() async {
  final db = OfflineStore(
    NativeDatabase.memory(),
    NasWorkspaceRepository.identity,
  );
  await db.initialize();
  final nas = NasStore(db, data.catalog());
  await nas.initialize();
  return nas;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'compound journal examples retain line meaning without invented pairings',
    () {
      final first = NasJournalReading(data.catalog(), {
        'date': '2025-01-10',
        'lines': [
          line('1010', '1800000', '0'),
          line('6010', '0', '1000000'),
          line('2810', '0', '500000'),
          line('4610', '0', '300000'),
        ],
      });
      expect(first.balanced, isTrue);
      expect(first.debit, BigInt.from(180000000));
      expect(first.classification, 'Murakkab provodka');
      expect(first.explanations.first, contains('aktiv ortadi'));
      expect(first.explanations[1], contains('majburiyat ortadi'));
      final distributed = NasJournalReading(data.catalog(), {
        'date': '2025-01-10',
        'lines': [
          line('2010', '600000', '0'),
          line('2310', '200000', '0'),
          line('2510', '300000', '0'),
          line('1010', '0', '1100000'),
        ],
      });
      expect(distributed.balanced, isTrue);
      expect(distributed.credit, BigInt.from(110000000));
      final multi = NasJournalReading(data.catalog(), {
        'date': '2025-01-10',
        'lines': [
          line('6810', '100', '0'),
          line('5110', '0', '100'),
          line('6920', '20', '0'),
          line('5110', '0', '20'),
        ],
      });
      expect(multi.classification, 'Ko‘p debet va ko‘p kreditli yozuv');
      expect(multi.notes.join(), contains('taxmin qilinmaydi'));
      for (final template in nasJournalTemplates) {
        for (final l in template.lines) {
          expect(
            data.catalog().accounts('2026-10-21')[l.account]?['postable'],
            isTrue,
          );
        }
      }
      expect(
        () => NasJournalReading(data.catalog(), {
          'date': '2025-01-10',
          'lines': [line('29801', '1', '0')],
        }),
        throwsA(data.nasError('NAS_ACCOUNT')),
      );
    },
  );

  test('cash flow preserves both gross columns and reversals cancel the original side', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await f.nas.postManual({
      'id': 'received',
      'date': '2025-02-10',
      'document': 'FOIZ-1',
      'memo': 'Hisoblangan foiz tushdi',
      'lines': [
        line('5110', '100', '0', flow: '110'),
        line('9530', '0', '100'),
      ],
    });
    await f.nas.postManual({
      'id': 'paid',
      'date': '2025-02-11',
      'document': 'FOIZ-2',
      'memo': 'Foiz to‘landi',
      'lines': [line('9610', '40', '0'), line('5110', '0', '40', flow: '110')],
    });
    Future<Json> row() async =>
        ((await f.nas.reports('2025-01-01', '2025-12-31'))['cash_flow'] as List)
            .cast<Json>()
            .firstWhere((r) => r['code'] == '110');
    expect(nasReportValues('cash_flow', await row()), ['10000', '4000']);
    expect((await row())['current_minor'], '6000');
    await f.nas.reverse(
      'paid',
      '2025-02-12',
      'FOIZ-R',
      'Xato hujjat bekor qilindi',
    );
    expect(nasReportValues('cash_flow', await row()), ['10000', '0']);
    await f.nas.reverse(
      'received',
      '2025-02-13',
      'FOIZ-R2',
      'Xato hujjat bekor qilindi',
    );
    expect(nasReportValues('cash_flow', await row()), ['0', '0']);
    expect(
      (await f.nas.reports('2025-01-01', '2025-12-31'))['checks'].values,
      everyElement('0'),
    );
  });

  test('version 2 restores full history, closed periods and identical financial state; v1 stays readable', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    await data.sale(f);
    await f.nas.closeYear(2025, 'YIL-1', 'Yil yakuni');
    final pending = newCommand(f.db.identity, 'old-device', 'EXPENSE', {
      'legacy': 'review',
    });
    await f.db.enqueue(pending);
    final snapshot = await f.nas.exportSnapshot();
    expect(snapshot['version'], 3);
    expect((snapshot['operation_history'] as List).length, 4);
    final restored = await emptyStore();
    addTearDown(restored.db.close);
    await restored.importSnapshot(snapshot);
    expect(
      canonicalJson((await restored.exportSnapshot())['journal']),
      canonicalJson(snapshot['journal']),
    );
    expect(await restored.lockedThrough, '2025-12-31');
    expect(
      await restored.reports('2025-01-01', '2025-12-31'),
      await f.nas.reports('2025-01-01', '2025-12-31'),
    );
    expect(await restored.db.records('stocks'), await f.db.records('stocks'));
    expect(
      (await restored.db.outbox()).map((r) => r['id']),
      (await f.db.outbox()).map((r) => r['id']),
    );
    final old = jsonDecode(jsonEncode(snapshot)) as Json;
    old.remove('operation_history');
    old['version'] = 1;
    old.remove('checksum');
    old['checksum'] = payloadHash(old);
    final legacy = await emptyStore();
    addTearDown(legacy.db.close);
    await legacy.importSnapshot(old);
    expect(await legacy.entries(), await restored.entries());
    expect((await legacy.db.outbox()).single['status'], 'PENDING');
  });

  test('portable encryption rejects wrong passwords and authenticated-header corruption', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    final snapshot = await f.nas.exportSnapshot();
    final material = await NasBackupCodec.passwordMaterial('Sinov-parol-2026');
    final encrypted = await NasBackupCodec.encode(snapshot, material: material);
    expect(NasBackupCodec.needsPassword(encrypted), isTrue);
    expect(utf8.decode(encrypted), isNot(contains('Sinov MChJ')));
    expect(
      await NasBackupCodec.decode(encrypted, password: 'Sinov-parol-2026'),
      snapshot,
    );
    await expectLater(
      NasBackupCodec.decode(encrypted, password: 'Boshqa-parol-2026'),
      throwsA(data.nasError('NAS_BACKUP_PASSWORD')),
    );
    final key = NasBackupCodec.randomBytes(32),
        first = await NasBackupCodec.encode(
          snapshot,
          deviceKey: NasBackupCodec.randomBytes(32),
        );
    await expectLater(
      NasBackupCodec.decode(first, deviceKey: key),
      throwsA(data.nasError('NAS_BACKUP_INVALID')),
    );
    final local = await NasBackupCodec.encode(snapshot, deviceKey: key);
    final tampered = jsonDecode(utf8.decode(local)) as Json;
    tampered['created_at'] = '2020-01-01T00:00:00Z';
    await expectLater(
      NasBackupCodec.decode(utf8.encode(jsonEncode(tampered)), deviceKey: key),
      throwsA(data.nasError('NAS_BACKUP_INVALID')),
    );
    final second = await NasBackupCodec.encode(snapshot, deviceKey: key);
    expect(second, isNot(orderedEquals(local)));
    expect(
      await NasBackupCodec.decode(await NasBackupCodec.encode(snapshot)),
      snapshot,
    );
    final unsupported = jsonDecode(utf8.decode(encrypted)) as Json;
    unsupported['version'] = 999;
    await expectLater(
      NasBackupCodec.decode(
        utf8.encode(jsonEncode(unsupported)),
        password: 'Sinov-parol-2026',
      ),
      throwsA(data.nasError('NAS_BACKUP_VERSION')),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('restore stages a separate encrypted database, cancels safely and retains the previous workspace', () async {
    final dir = await Directory.systemTemp.createTemp('nas-recovery-');
    addTearDown(() => dir.delete(recursive: true));
    final secrets = MemorySecrets(),
        repository = NasWorkspaceRepository(dir, MemorySecrets());
    // A dedicated vault is shared across restarts, but contains no account session.
    final repo = NasWorkspaceRepository(repository.directory, secrets);
    final c = AppController(
      NoAccount(),
      localOnly: true,
      workspaceRepository: repo,
    );
    addTearDown(() => closeController(c));
    await c.restore();
    await c.createCatalog('products', {
      'name': 'Joriy mahsulot',
      'sku': 'OLD',
      'unit': 'dona',
      'sale_price': '1',
    });
    final originalFile = repo.file('primary');
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    await data.sale(f);
    final snapshot = await f.nas.exportSnapshot();
    var candidate = await c.prepareNasRestore(snapshot);
    expect(c.rows('products').single['name'], 'Joriy mahsulot');
    expect((await repo.pointer())['current'], 'primary');
    expect(candidate.summary['journal'], 3);
    await c.cancelNasRestore(candidate);
    expect(await repo.file(candidate.slot).exists(), isFalse);
    candidate = await c.prepareNasRestore(snapshot);
    secrets.failPointer = true;
    await expectLater(
      c.activateNasRestore(candidate),
      throwsA(isA<FileSystemException>()),
    );
    expect(c.rows('products').single['name'], 'Joriy mahsulot');
    expect((await repo.pointer())['current'], 'primary');
    secrets.failPointer = false;
    await c.cancelNasRestore(candidate);
    final broken = jsonDecode(jsonEncode(snapshot)) as Json;
    broken['journal'][0]['entry']['memo'] = 'Buzilgan jurnal';
    broken.remove('checksum');
    broken['checksum'] = payloadHash(broken);
    await expectLater(
      c.prepareNasRestore(broken),
      throwsA(isA<FormatException>()),
    );
    expect((await repo.pointer())['current'], 'primary');
    expect(c.rows('products').single['name'], 'Joriy mahsulot');
    candidate = await c.prepareNasRestore(snapshot);
    await c.activateNasRestore(candidate);
    expect(c.rows('products').single['name'], 'Tovar');
    expect(c.nasJournal, await f.nas.entries());
    expect(await originalFile.exists(), isTrue);
    expect(await repo.file(candidate.slot).exists(), isTrue);
    final saved = await originalFile.readAsBytes();
    expect(
      utf8.decode(saved, allowMalformed: true),
      isNot(contains('Joriy mahsulot')),
    );
    await c.previousNasWorkspace();
    expect(c.rows('products').single['name'], 'Joriy mahsulot');
    await c.previousNasWorkspace();
    expect(c.rows('products').single['name'], 'Tovar');
  });

  test(
    'recovery remains usable when the active database cannot be opened',
    () async {
      final dir = await Directory.systemTemp.createTemp('nas-damaged-');
      addTearDown(() => dir.delete(recursive: true));
      final repo = NasWorkspaceRepository(dir, MemorySecrets());
      final original = AppController(
        NoAccount(),
        localOnly: true,
        workspaceRepository: repo,
      );
      await original.restore();
      await original.saveNasPolicy(data.policy());
      await original.createCatalog('products', {
        'name': 'Saqlangan mahsulot',
        'sku': 'SAFE',
        'unit': 'dona',
        'sale_price': '5',
      });
      await original.backups!.capture(force: true);
      final file = (await original.backups!.list()).first['name'] as String;
      await closeController(original);
      await repo.file('primary').writeAsString('damaged encrypted database');
      final recovered = AppController(
        NoAccount(),
        localOnly: true,
        workspaceRepository: repo,
      );
      addTearDown(() => closeController(recovered));
      await recovered.restore();
      expect(recovered.store, isNull);
      expect(recovered.status, 'LOCAL_STORAGE_UNAVAILABLE');
      final snapshot = await recovered.backups!.read(file);
      final candidate = await recovered.prepareNasRestore(snapshot);
      await recovered.activateNasRestore(candidate);
      expect(recovered.signedIn, isTrue);
      expect(recovered.status, isEmpty);
      expect(recovered.rows('products').single['name'], 'Saqlangan mahsulot');
      expect(
        await repo.file('primary').readAsString(),
        'damaged encrypted database',
      );
    },
  );

  test('automatic copies rotate after verification and external failures preserve usable backups', () async {
    final dir = await Directory.systemTemp.createTemp('nas-backups-');
    addTearDown(() => dir.delete(recursive: true));
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    final files = BackupFiles(),
        service = NasBackupService(dir, MemorySecrets(), files: files);
    addTearDown(service.close);
    await service.initialize();
    service.attach(f.nas);
    await service.capture();
    await service.capture();
    expect((await service.list()).length, 1);
    for (var i = 0; i < 15; i++) {
      await service.capture(force: true);
    }
    expect((await service.list()).length, NasBackupService.retainedCopies);
    final latest = (await service.list()).first;
    expect(
      (await service.read(latest['name'] as String))['journal'],
      (await f.nas.exportSnapshot())['journal'],
    );
    await service.configureExternal(
      'content://chosen-folder',
      'Mening-zaxiram-2026',
    );
    expect(files.writes.length, 1);
    expect(service.externalError, isNull);
    await service.capture();
    expect(files.writes.length, 1);
    expect(
      (await NasBackupCodec.decode(
        files.writes.single,
        password: 'Mening-zaxiram-2026',
      ))['journal'],
      (await f.nas.exportSnapshot())['journal'],
    );
    final successful = service.lastExternal;
    files.fail = true;
    await service.capture(force: true);
    expect(service.externalError, 'NAS_BACKUP_EXTERNAL');
    expect(service.lastExternal, successful);
    expect(service.lastError, isNull);
    expect((await service.list()).length, NasBackupService.retainedCopies);
    await service.disableExternal();
    expect(service.externalEnabled, isFalse);
    expect(files.writes.length, 1);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('native OOXML formats preserve codes, decimals, restricted cells and hostile text as text', () async {
    const exporter = NasDocumentExporter();
    final document = NasExportDocument(
      title: 'Hisobot <&>',
      organization: 'O‘zbek МЧЖ',
      period: '2026-10',
      unit: 'UZS',
      sections: [
        NasExportSection(
          'Hisoblar',
          ['Kod', 'Matn', 'Summa'],
          [
            [
              const NasExportCell('001'),
              const NasExportCell('=HYPERLINK("evil")'),
              NasExportCell.minor('12345'),
            ],
            [
              const NasExportCell('010'),
              const NasExportCell('O‘zbek & Кирилл <x>'),
              NasExportCell.minor('123456789012345678901234567'),
            ],
            [
              const NasExportCell('080'),
              NasExportCell.minor('X'),
              NasExportCell.minor(null),
            ],
          ],
        ),
      ],
    );
    final workbook = xmlParts(exporter.xlsx(document));
    expect(workbook['xl/worksheets/sheet1.xml'], contains('t="inlineStr"'));
    expect(
      workbook['xl/worksheets/sheet1.xml'],
      contains('1234567890123456789012345.67'),
    );
    expect(workbook['xl/worksheets/sheet1.xml'], isNot(contains('<f>')));
    expect(workbook['xl/worksheets/sheet1.xml'], contains('001'));
    expect(workbook['xl/styles.xml'], contains('0.00000'));
    final word = xmlParts(exporter.docx(document));
    expect(word['word/document.xml'], contains('w:tblHeader'));
    expect(
      word['word/document.xml'],
      contains('O‘zbek &amp; Кирилл &lt;x&gt;'),
    );
    expect(word['word/document.xml'], contains('w:pgSz'));
    expect(word['word/styles.xml'], contains('w:styleId="Title"'));
  });

  test('real accounting exports generate inspectable PDF Word and Excel files with complete journal data', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    await data.sale(f);
    const exporter = NasDocumentExporter();
    final report = await f.nas.reports('2025-01-01', '2025-12-31');
    final reports = NasExportDocument.reports(report, thousands: false);
    expect(reports.sections.length, 6);
    expect(reports.sections.first.rows.length, 86);
    final journal = NasExportDocument.journal(
      data.catalog(),
      await f.nas.entries(),
      organization: 'O‘zbek Кирилл Sinov MChJ',
    );
    final directory = Directory('test-evidence/nas-exports');
    await directory.create(recursive: true);
    final regular = ByteData.sublistView(
      await File('assets/fonts/DejaVuSans.ttf').readAsBytes(),
    );
    final bold = ByteData.sublistView(
      await File('assets/fonts/DejaVuSans-Bold.ttf').readAsBytes(),
    );
    for (final entry in {
      'financial-report': reports,
      'journal': journal,
    }.entries) {
      await File('${directory.path}/${entry.key}.xlsx')
          .writeAsBytes(exporter.xlsx(entry.value));
      await File('${directory.path}/${entry.key}.docx')
          .writeAsBytes(exporter.docx(entry.value));
      final pdf = await exporter.pdf(entry.value, regular: regular, bold: bold);
      expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
      await File('${directory.path}/${entry.key}.pdf').writeAsBytes(pdf);
    }
    await File('${directory.path}/source-report.json')
        .writeAsString(jsonEncode(report));
    await File('${directory.path}/source-journal.json')
        .writeAsString(jsonEncode(await f.nas.entries()));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
