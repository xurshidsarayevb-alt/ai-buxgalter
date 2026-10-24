import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/nas.dart';
import 'package:ai_buxgalter/core/nas_analysis.dart';
import 'package:ai_buxgalter/core/nas_analysis_export.dart';
import 'package:ai_buxgalter/core/nas_export.dart';
import 'package:ai_buxgalter/core/nas_store.dart';
import 'package:ai_buxgalter/core/store.dart';

import 'nas_test.dart' as data;
import 'nas_documents_backup_test.dart' as documents;

Future<data.Fixture> emptyFixture() async {
  final db = OfflineStore(
    NativeDatabase.memory(),
    const Identity('local://device', 'guest', 'local-workspace'),
  );
  await db.initialize();
  final nas = NasStore(db, data.catalog());
  await nas.initialize();
  return data.Fixture(db, nas);
}

Future<void> extraProducts(data.Fixture f) async {
  for (final e in {'m': '1010', 'fg': '2810'}.entries) {
    await f.db.saveLocalRecord('products', {
      'id': e.key,
      'name': e.key,
      'unit': 'kg',
      'inventory_account': e.value,
      'sale_price': '11.2',
      'version': 1,
    });
  }
}

Future<void> mixedReceipt(
  data.Fixture f, {
  String amount = '11.2',
  String date = '2025-02-10',
}) => f.command('STOCK_RECEIPT', {
  'warehouse_id': 'w',
  'supplier_id': 's',
  'paid_amount': '0',
  'reason': 'Aralash xarid',
  'items': [
    for (final p in ['m', 'fg', 'p'])
      {'product_id': p, 'quantity': '1', 'unit_cost': amount},
  ],
  'accounting': data.metadata('MIX-$date', date: date, deductible: true),
});

void main() {
  test('mixed invoice posts materials finished goods and merchandise with exact VAT and debt', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await extraProducts(f);
    await mixedReceipt(f);
    final journal = await f.nas.entries();
    final amounts = balances(journal, (_) => true);
    for (final code in ['1010', '2810', '2910']) {
      expect(amounts[code], BigInt.from(1000));
    }
    expect(amounts['4410'], BigInt.from(360));
    expect(amounts['6010'], BigInt.from(-3360));
    expect(
      (await f.db.records('stocks')).map((s) => s['inventory_account']).toSet(),
      {'1010', '2810', '2910'},
    );
    final report = NasReports(
      f.nas.catalog,
      journal,
      await f.nas.policies(),
    ).make('2025-01-01', '2025-12-31');
    expect((report['checks'] as Json).values.every((v) => v == '0'), isTrue);
    expect(data.reportRow(report, 'balance', '150'), '1000');
    expect(data.reportRow(report, 'balance', '170'), '1000');
    expect(data.reportRow(report, 'balance', '180'), '1000');
    final restored = await emptyFixture();
    addTearDown(restored.db.close);
    await restored.nas.importSnapshot(await f.nas.exportSnapshot());
    expect(
      (await restored.db.records('stocks'))
          .map((s) => s['inventory_account'])
          .toSet(),
      {'1010', '2810', '2910'},
    );
    expect(canonicalJson(await restored.nas.entries()), canonicalJson(journal));
    final e = journal.last;
    await f.nas.reverse(
      e['id'] as String,
      '2025-02-11',
      'RM',
      'Xaridni bekor qilish',
    );
    expect(
      (await f.db.records('stocks'))
          .every((s) => s['quantity'] == '0.000000' && s['value'] == '0.00'),
      isTrue,
    );
    expect(await f.db.records('debts'), isEmpty);
  });

  test('balanced but misclassified stock journal is rejected atomically on restore', () async {
    final source = await data.fixture(), target = await emptyFixture();
    addTearDown(source.db.close);
    addTearDown(target.db.close);
    await extraProducts(source);
    await mixedReceipt(source);
    final snapshot = await source.nas.exportSnapshot();
    final record = (snapshot['journal'] as List).single as Json;
    final entry = record['entry'] as Json;
    // The document remains balanced, but its material cost is moved to merchandise.
    entryLines(entry).firstWhere((l) => l['account'] == '1010')['account'] =
        '2910';
    record['entry_hash'] = payloadHash({'previous_hash': '', 'entry': entry});
    snapshot.remove('checksum');
    snapshot['checksum'] = payloadHash(snapshot);
    await expectLater(
      target.nas.importSnapshot(snapshot),
      throwsA(data.nasError('NAS_INVENTORY_CHANGED')),
    );
    expect(await target.nas.entries(), isEmpty);
    expect(await target.db.records('products'), isEmpty);
    expect(await target.db.records('stocks'), isEmpty);
  });

  test(
    'one tiyin VAT remainder is deterministic and no invoice amount disappears',
    () async {
      final f = await data.fixture();
      addTearDown(f.db.close);
      await extraProducts(f);
      await mixedReceipt(f, amount: '0.03');
      final stocks = await f.db.records('stocks');
      expect(stocks.firstWhere((s) => s['product_id'] == 'm')['value'], '0.02');
      expect(
        stocks.firstWhere((s) => s['product_id'] == 'fg')['value'],
        '0.03',
      );
      expect(stocks.firstWhere((s) => s['product_id'] == 'p')['value'], '0.03');
      final a = balances(await f.nas.entries(), (_) => true);
      expect(a['4410'], BigInt.one);
      expect(a['6010'], BigInt.from(-9));
    },
  );

  test('late stock failure rolls back every line cash debt and journal of the invoice', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await extraProducts(f);
    await f.command('STOCK_RECEIPT', {
      'warehouse_id': 'w',
      'supplier_id': 's',
      'reason': 'Kechroq xarid',
      'items': [
        {'product_id': 'fg', 'quantity': '1', 'unit_cost': '11.2'},
      ],
      'accounting': data.metadata('LATE', date: '2025-02-15', deductible: true),
    });
    final beforeStocks = canonicalJson(await f.db.records('stocks'));
    final beforeJournal = canonicalJson(await f.nas.entries());
    final beforeDebts = canonicalJson(await f.db.records('debts'));
    await expectLater(
      mixedReceipt(f, date: '2025-02-14'),
      throwsA(data.nasError('NAS_STOCK_DATE')),
    );
    expect(canonicalJson(await f.db.records('stocks')), beforeStocks);
    expect(canonicalJson(await f.nas.entries()), beforeJournal);
    expect(canonicalJson(await f.db.records('debts')), beforeDebts);
  });

  test('finished goods sales use 9010 and 9110 while old cards stay on 2910 and 9020', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await extraProducts(f);
    await mixedReceipt(f);
    Json sale(String p) => {
      'warehouse_id': 'w',
      'items': [
        {'product_id': p, 'quantity': '1'},
      ],
      'payments': [
        {'account_id': 'bank', 'amount': p == 'p' ? '112' : '11.2'},
      ],
      'accounting': data.metadata('SALE-$p'),
    };
    await f.command('SALE', sale('fg'));
    await f.command('SALE', sale('p'));
    final a = balances(await f.nas.entries(), (_) => true);
    expect(a['9010'], BigInt.from(-1000));
    expect(a['9020'], BigInt.from(-10000));
    expect(a['9110'], BigInt.from(1000));
    expect(a['9120'], BigInt.from(1000));
    await expectLater(
      f.command('SALE', sale('m')),
      throwsA(data.nasError('NAS_INVENTORY_SALE')),
    );
    expect(inventoryAccount({'name': 'Eski kartochka'}), '2910');
  });

  test('legacy manual material opening restores without inventing quantities or rewriting its journal', () async {
    final source = await data.fixture(), target = await emptyFixture();
    addTearDown(source.db.close);
    addTearDown(target.db.close);
    final snapshot = await source.nas.exportSnapshot();
    final entry = <String, dynamic>{
      'id': 'legacy-material',
      'date': '2025-01-01',
      'document': 'OLD',
      'memo': 'Eski qo‘lda kiritilgan material qoldig‘i',
      'kind': 'OPENING',
      'origin_kind': 'MANUAL',
      'policy_from': '2025-01-01',
      'posted_at': '2025-01-01T00:00:00Z',
      'lines': [
        {'account': '1010', 'debit': '25', 'credit': '0'},
        {'account': '8330', 'debit': '0', 'credit': '25'},
      ],
    };
    snapshot['journal'] = [
      {
        'entry': entry,
        'previous_hash': '',
        'entry_hash': payloadHash({'previous_hash': '', 'entry': entry}),
      },
    ];
    snapshot.remove('checksum');
    snapshot['checksum'] = payloadHash(snapshot);
    await target.nas.importSnapshot(snapshot);
    expect(
      canonicalJson((await target.nas.exportSnapshot())['journal']),
      canonicalJson(snapshot['journal']),
    );
    expect(await target.db.records('stocks'), isEmpty);
    final report = NasReports(
      target.nas.catalog,
      await target.nas.entries(),
      await target.nas.policies(),
    ).make('2025-01-01', '2025-12-31');
    expect((report['checks'] as Json)['inventory_difference_minor'], '0');
    // General-ledger-only material accounting remains available for old workspaces.
    await target.nas.postManual({
      ...entry,
      'id': 'legacy-style',
      'date': '2025-02-01',
      'kind': 'NORMAL',
    });
    expect(await target.db.records('stocks'), isEmpty);
    await extraProducts(target);
    // A new quantitative register must not knowingly create a 50 UZS difference.
    await expectLater(
      mixedReceipt(target),
      throwsA(data.nasError('NAS_INVENTORY_OPENING')),
    );
    expect(await target.db.records('stocks'), isEmpty);
    await extraProducts(source);
    await mixedReceipt(source);
    await expectLater(
      source.nas.postManual({
        ...entry,
        'id': 'new-material',
        'date': '2025-02-01',
        'kind': 'NORMAL',
      }),
      throwsA(data.nasError('NAS_STOCK_MANUAL')),
    );
  });

  test('account card sorts documents by date and applies analytic filter to opening and movements', () {
    Json e(
      String id,
      String date,
      String dr,
      String cr,
      String party, {
      String kind = 'NORMAL',
    }) => {
      'id': id,
      'date': date,
      'document': id,
      'memo': id,
      'kind': kind,
      'lines': [
        {'account': '4010', 'debit': dr, 'credit': cr, 'party_id': party},
      ],
    };
    final a = NasAccountAnalysis(data.catalog(), [
      e('OPEN', '2025-01-01', '100', '0', 'a', kind: 'OPENING'),
      e('PAY', '2025-02-02', '0', '40', 'a'),
      e('BILL', '2025-02-01', '50', '0', 'b'),
    ]);
    final card = a.card('4010', '2025-02-01', '2025-02-28');
    expect(card['opening_minor'], '10000');
    expect(card['closing_minor'], '11000');
    expect((card['movements'] as List).map((m) => m['entry_id']), [
      'BILL',
      'PAY',
    ]);
    expect((card['movements'] as List).map((m) => m['balance_minor']), [
      '15000',
      '11000',
    ]);
    final filtered = a.card(
      '4010',
      '2025-02-01',
      '2025-02-28',
      dimension: 'party_id',
      value: 'a',
    );
    expect(filtered['opening_minor'], '10000');
    expect(filtered['closing_minor'], '6000');
    expect((filtered['movements'] as List).length, 1);
    expect(
      a.card('4010', '2025-01-01', '2025-01-31')['opening_minor'],
      '10000',
    );
  });

  test('analytic turnover keeps debit and credit balances separate including missing analytics', () {
    final a = NasAccountAnalysis(data.catalog(), [
      {
        'id': 'x',
        'date': '2025-02-01',
        'document': 'x',
        'memo': 'Soliqlar',
        'kind': 'NORMAL',
        'lines': [
          {'account': '6410', 'debit': '0', 'credit': '100', 'tax_type': 'VAT'},
          {
            'account': '6410',
            'debit': '30',
            'credit': '0',
            'tax_type': 'PROFIT',
          },
          {'account': '6410', 'debit': '5', 'credit': '0'},
        ],
      },
    ]);
    final rows = a.turnover('6410', '2025-01-01', '2025-12-31', 'tax_type');
    expect(
      rows.fold(
        BigInt.zero,
        (n, r) => n + BigInt.parse(r['closing_debit_minor'] as String),
      ),
      BigInt.from(3500),
    );
    expect(
      rows.fold(
        BigInt.zero,
        (n, r) => n + BigInt.parse(r['closing_credit_minor'] as String),
      ),
      BigInt.from(10000),
    );
    expect(rows.any((r) => r['value'] == ''), isTrue);
    expect(
      () => a.card('6410', '2025-03-01', '2025-01-01'),
      throwsA(data.nasError('NAS_DATE')),
    );
    expect(
      () => a.card('6410', '2025-01-01', '2025-12-31', dimension: 'arbitrary'),
      throwsA(data.nasError('NAS_ANALYTIC')),
    );
  });

  test('monthly result closes to 9910 and annual reformation reaches 8710 exactly once with restorable periods', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    await data.sale(f);
    final originalProfit = NasReports(
      f.nas.catalog,
      await f.nas.entries(),
      await f.nas.policies(),
    ).profitValues('2025-01-01', '2025-12-31')['270'];
    var preview = await f.nas.periodClosePreview('2025-02');
    await expectLater(
      f.nas.closeMonth(
        '2025-02',
        'MC',
        'Tekshirildi',
        expectedSeal: preview['seal'] as String,
        reviewed: false,
      ),
      throwsA(data.nasError('NAS_PERIOD_REVIEW')),
    );
    await f.nas.closeMonth(
      '2025-02',
      'MC',
      'Tekshirildi',
      expectedSeal: preview['seal'] as String,
      reviewed: true,
    );
    var a = balances(await f.nas.entries(), (_) => true);
    expect(a['9020'], BigInt.zero);
    expect(a['9120'], BigInt.zero);
    expect(a['9910'], -originalProfit!);
    expect(a['8710'] ?? BigInt.zero, BigInt.zero);
    expect(await f.nas.lockedThrough, '2025-02-28');
    await expectLater(
      f.nas.periodClosePreview('2025-02'),
      throwsA(data.nasError('NAS_LOCKED')),
    );
    await f.command('EXPENSE', {
      'branch_id': 'b',
      'category_id': 'x',
      'amount': '10',
      'paid_amount': '10',
      'payment_account_id': 'bank',
      'description': 'Ofis xarajati',
      'accounting': {
        ...data.metadata('EXP', date: '2025-03-10'),
        'expense_account': '9420',
      },
    });
    preview = await f.nas.periodClosePreview('2025-03');
    await f.nas.closeMonth(
      '2025-03',
      'MC2',
      'Tekshirildi',
      expectedSeal: preview['seal'] as String,
      reviewed: true,
    );
    var report = NasReports(
      f.nas.catalog,
      await f.nas.entries(),
      await f.nas.policies(),
    ).make('2025-01-01', '2025-12-31');
    expect(
      data.reportRow(report, 'profit', '270'),
      (originalProfit - BigInt.from(1000)).toString(),
    );
    expect((report['checks'] as Json).values.every((v) => v == '0'), isTrue);
    await f.nas.closeYear(2025, 'YEAR', 'Yil tekshirildi');
    a = balances(await f.nas.entries(), (_) => true);
    expect(a['9910'], BigInt.zero);
    expect(a['8710'], -originalProfit + BigInt.from(1000));
    final snapshot = await f.nas.exportSnapshot(),
        restored = await emptyFixture();
    addTearDown(restored.db.close);
    await restored.nas.importSnapshot(snapshot);
    expect(await restored.nas.lockedThrough, '2025-12-31');
    expect(
      canonicalJson((await restored.nas.exportSnapshot())['journal']),
      canonicalJson(snapshot['journal']),
    );
    report = NasReports(
      restored.nas.catalog,
      await restored.nas.entries(),
      await restored.nas.policies(),
    ).make('2025-01-01', '2025-12-31');
    expect((report['checks'] as Json).values.every((v) => v == '0'), isTrue);
    expect(
      jsonEncode((await restored.nas.exportSnapshot())['periods']),
      jsonEncode(snapshot['periods']),
    );
  });

  test('stale approval pending drafts unallocated overhead and invalid months cannot close a period', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    var preview = await f.nas.periodClosePreview('2025-01');
    await f.nas.postManual({
      'id': 'manual-expense',
      'date': '2025-01-15',
      'document': 'E',
      'memo': 'Ofis',
      'kind': 'NORMAL',
      'lines': [
        {'account': '9420', 'debit': '5', 'credit': '0'},
        {
          'account': '5110',
          'debit': '0',
          'credit': '5',
          'cash_account_id': 'bank',
          'cash_flow': '040',
        },
      ],
    });
    await expectLater(
      f.nas.closeMonth(
        '2025-01',
        'MC',
        'Tekshirildi',
        expectedSeal: preview['seal'] as String,
        reviewed: true,
      ),
      throwsA(data.nasError('NAS_PERIOD_CHANGED')),
    );
    await f.db.enqueue(
      newCommand(f.db.identity, 'device', 'SALE', {
        'accounting': {'date': '2025-01-20'},
      }),
    );
    preview = await f.nas.periodClosePreview('2025-01');
    expect(preview['blockers'], contains('NAS_PERIOD_PENDING'));
    await f.nas.postManual({
      'id': 'overhead',
      'date': '2025-01-16',
      'document': 'OH',
      'memo': 'Taqsimlanmagan xarajat',
      'kind': 'NORMAL',
      'lines': [
        {'account': '2510', 'debit': '3', 'credit': '0'},
        {
          'account': '5110',
          'debit': '0',
          'credit': '3',
          'cash_account_id': 'bank',
          'cash_flow': '040',
        },
      ],
    });
    preview = await f.nas.periodClosePreview('2025-01');
    expect(preview['blockers'], contains('NAS_UNALLOCATED'));
    await expectLater(
      f.nas.closeMonth(
        '2025-01',
        'MC',
        'Tekshirildi',
        expectedSeal: preview['seal'] as String,
        reviewed: true,
      ),
      throwsA(data.nasError('NAS_PERIOD_PENDING')),
    );
    await expectLater(
      f.nas.periodClosePreview('2025-12'),
      throwsA(data.nasError('NAS_PERIOD_YEAR')),
    );
    await expectLater(
      f.nas.periodClosePreview('2025-13'),
      throwsA(data.nasError('NAS_PERIOD_FUTURE')),
    );
    await expectLater(
      f.nas.periodClosePreview('2099-01'),
      throwsA(data.nasError('NAS_PERIOD_FUTURE')),
    );
    expect(await f.nas.lockedThrough, isNull);
  });
  test('account card and analytic turnover export actual journal figures in all three native formats', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    await data.sale(f);
    final a = NasAccountAnalysis(f.nas.catalog, await f.nas.entries());
    final card = a.card(
      '4010',
      '2025-02-01',
      '2025-02-28',
      dimension: 'party_id',
    );
    final cache = await f.nas.operationalCache();
    final regular = ByteData.sublistView(
      await File('assets/fonts/DejaVuSans.ttf').readAsBytes(),
    );
    final bold = ByteData.sublistView(
      await File('assets/fonts/DejaVuSans-Bold.ttf').readAsBytes(),
    );
    final dir = Directory('test-evidence/one-c-exports');
    await dir.create(recursive: true);
    for (final grouped in [false, true]) {
      final doc = nasAnalysisDocument(
        card,
        cache,
        'Sinov MChJ',
        grouped: grouped
            ? a.turnover('4010', '2025-02-01', '2025-02-28', 'party_id')
            : null,
      );
      for (final format in ['pdf', 'docx', 'xlsx']) {
        final bytes = await buildNasDocument(
          NasExportJob(doc, format, regular: regular, bold: bold),
        );
        await File(
          '${dir.path}/${grouped ? 'analytic-turnover' : 'account-card'}.$format',
        ).writeAsBytes(bytes);
        if (format == 'pdf') {
          expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
        } else {
          final parts = documents.xmlParts(bytes);
          expect(
            parts.keys,
            contains(
              format == 'docx' ? 'word/document.xml' : 'xl/workbook.xml',
            ),
          );
          final xml = parts.values.join();
          expect(xml, contains('360.00'));
          expect(xml, contains('Mijoz'));
        }
      }
    }
    await File('${dir.path}/source-card.json').writeAsString(jsonEncode(card));
  });
}
