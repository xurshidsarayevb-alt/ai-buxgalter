import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/nas.dart';
import 'package:ai_buxgalter/core/nas_operations.dart';
import 'package:ai_buxgalter/core/nas_store.dart';
import 'package:ai_buxgalter/core/store.dart';

import '../tool/verify_nas.dart' as independent;

NasCatalog catalog() => NasCatalog(
  jsonDecode(File('assets/nas/uz-2025.json').readAsStringSync()) as Json,
);
Json policy({
  String year = '2025',
  bool vat = true,
  String regime = 'PROFIT',
}) => {
  'effective_from': '$year-01-01',
  'books_start': '$year-01-01',
  'organization': 'Sinov MChJ',
  'regime': regime,
  'vat_registered': vat,
  'vat_rate': '12',
  'profit_rate': '15',
  'turnover_rate': '4',
  'inventory_method': 'AVECO',
  'reporting_class': 'GENERAL',
  'tax_basis': 'Tekshirilgan siyosat',
  'approved_by': 'Rahbar',
  'stir': '123456789',
  'address': 'Toshkent',
  'director': 'Rahbar',
  'accountant': 'Hisobchi',
  'notes': 'AVECO; UZS; hisoblash usuli.',
};
Json metadata(
  String doc, {
  String date = '2025-02-10',
  String? counter,
  bool deductible = false,
}) => {
  'date': date,
  'document': doc,
  'tax_mode': 'STANDARD',
  'vat_deductible': deductible,
  'tax_basis': 'EHF va QQS huquqi tekshirildi',
  'counter_account': ?counter,
};
Matcher nasError(String code) =>
    isA<FormatException>().having((e) => e.message, 'code', code);

class Fixture {
  Fixture(this.db, this.nas);
  final OfflineStore db;
  final NasStore nas;
  Future<void> command(String kind, Json payload, {String? id}) async {
    final c = newCommand(db.identity, 'device', kind, payload);
    if (id != null) c['client_operation_id'] = id;
    await nas.execute(c);
  }
}

Future<Fixture> fixture({bool configure = true}) async {
  final db = OfflineStore(
    NativeDatabase.memory(),
    const Identity('local://device', 'guest', 'local-workspace'),
  );
  await db.initialize();
  final nas = NasStore(db, catalog());
  await nas.initialize();
  if (configure) await nas.savePolicy(policy());
  for (final entry in {
    'branches': [
      {'id': 'b', 'name': 'Filial'},
    ],
    'warehouses': [
      {'id': 'w', 'name': 'Ombor', 'branch_id': 'b'},
      {'id': 'w2', 'name': 'Ombor 2', 'branch_id': 'b'},
    ],
    'products': [
      {
        'id': 'p',
        'name': 'Tovar',
        'sku': 'P',
        'unit': 'dona',
        'sale_price': '112',
        'version': 1,
      },
    ],
    'accounts': [
      {
        'id': 'bank',
        'name': 'Bank',
        'type': 'BANK',
        'gl_account': '5110',
        'currency': 'UZS',
        'current_balance': '0',
      },
      {
        'id': 'cash',
        'name': 'Kassa',
        'type': 'CASH',
        'gl_account': '5010',
        'currency': 'UZS',
        'current_balance': '0',
      },
    ],
    'customers': [
      {'id': 'c', 'name': 'Mijoz'},
    ],
    'suppliers': [
      {'id': 's', 'name': 'Yetkazuvchi'},
    ],
    'expense_categories': [
      {'id': 'x', 'name': 'Ofis'},
    ],
  }.entries) {
    for (final row in entry.value) {
      await db.saveLocalRecord(entry.key, row);
    }
  }
  return Fixture(db, nas);
}

Future<void> opening(Fixture f) => f.command('CASH_OPENING', {
  'account_id': 'bank',
  'amount': '1000',
  'reason': 'Ochilish',
  'accounting': metadata('OCH-1', date: '2025-01-01', counter: '8330'),
});
Future<void> purchase(Fixture f, {String date = '2025-02-10'}) =>
    f.command('STOCK_RECEIPT', {
      'warehouse_id': 'w',
      'supplier_id': 's',
      'paid_amount': '40',
      'payment_account_id': 'bank',
      'due_date': '2025-02-28',
      'reason': 'Xarid',
      'items': [
        {'product_id': 'p', 'quantity': '10', 'unit_cost': '11.2'},
      ],
      'accounting': metadata('XAR-1', date: date, deductible: true),
    });
Future<void> sale(Fixture f, {String qty = '5', String doc = 'SOT-1'}) =>
    f.command('SALE', {
      'warehouse_id': 'w',
      'customer_id': 'c',
      'due_date': '2025-02-28',
      'items': [
        {
          'product_id': 'p',
          'quantity': qty,
          'discount_amount': '0',
          'expected_product_version': 1,
        },
      ],
      'discount_amount': '0',
      'payments': [
        {'account_id': 'bank', 'amount': '200'},
      ],
      'accounting': metadata(doc),
    });
String reportRow(Json report, String form, String code) =>
    (report[form] as List).cast<Json>().firstWhere(
          (r) => r['code'] == code,
        )['current_minor']
        as String;

void main() {
  test('tax reversals retain gross asset/liability classification and protect later accruals', () async {
    final f = await fixture();
    addTearDown(f.db.close);
    await opening(f);
    Future<void> assess(String end, String base, String doc) =>
        f.command('TAX_ASSESSMENT', {
          'tax_type': 'PROFIT',
          'base': base,
          'period_from': '2025-01-01',
          'period_to': end,
          'reason': 'Soliq bazasi tekshirildi',
          'accounting': metadata(doc, date: end),
        });
    await assess('2025-01-31', '100', 'P1');
    await f.command('TAX_PAYMENT', {
      'tax_type': 'PROFIT',
      'amount': '15',
      'account_id': 'bank',
      'reason': 'To‘lov',
      'accounting': metadata('PAY', date: '2025-01-31'),
    });
    final source = (await f.nas.entries())[1];
    await f.nas.reverse(
      source['id'] as String,
      '2025-02-01',
      'RP1',
      'Hisob-kitob xatosi',
    );
    var amounts = balances(await f.nas.entries(), (_) => true);
    expect(amounts['4410'], BigInt.from(1500));
    expect(amounts['6410'], BigInt.zero);
    expect(
      (await f.nas.reports('2025-01-01', '2025-12-31'))['checks'].values,
      everyElement('0'),
    );
    await assess('2025-02-28', '200', 'P2');
    final second = (await f.nas.entries()).last;
    await assess('2025-03-31', '300', 'P3');
    await expectLater(
      f.nas.reverse(second['id'] as String, '2025-04-01', 'RP2', 'Xato'),
      throwsA(nasError('NAS_TAX_PERIOD')),
    );

    final v = await fixture();
    addTearDown(v.db.close);
    await opening(v);
    await purchase(v);
    final buy = (await v.nas.entries())[1];
    await v.nas.postManual({
      'id': 'SERVICE',
      'date': '2025-02-10',
      'document': 'SERVICE',
      'memo': 'QQSli xizmat',
      'kind': 'NORMAL',
      'lines': [
        {'account': '4010', 'debit': '560', 'credit': '0', 'party_id': 'c'},
        {'account': '9030', 'debit': '0', 'credit': '500'},
        {'account': '6410', 'debit': '0', 'credit': '60', 'tax_type': 'VAT'},
      ],
    });
    await v.command('VAT_OFFSET', {
      'amount': '12',
      'reason': 'QQSni hisobga olish',
      'accounting': metadata('VAT-CREDIT'),
    });
    await v.nas.reverse(
      buy['id'] as String,
      '2025-02-11',
      'RETURN',
      'EHF bekor qilindi',
    );
    amounts = balances(await v.nas.entries(), (_) => true);
    expect(amounts['4410'], BigInt.zero);
    expect(amounts['6410'], BigInt.from(-6000));
    expect(
      (await v.nas.reports('2025-01-01', '2025-12-31'))['checks'].values,
      everyElement('0'),
    );
  });
  test('cumulative tax posts only the delta and classifies an overpayment as an asset', () async {
    final f = await fixture();
    addTearDown(f.db.close);
    await opening(f);
    Future<void> assess(String end, String base) =>
        f.command('TAX_ASSESSMENT', {
          'tax_type': 'PROFIT',
          'base': base,
          'period_from': '2025-01-01',
          'period_to': end,
          'reason': 'O‘sib boruvchi tekshirilgan baza',
          'accounting': metadata('SOL-$end', date: end),
        });
    await assess('2025-01-31', '100');
    await f.command('TAX_PAYMENT', {
      'tax_type': 'PROFIT',
      'amount': '15',
      'account_id': 'bank',
      'reason': 'To‘lov',
      'accounting': metadata('PAY-JAN', date: '2025-01-31'),
    });
    await assess('2025-02-28', '300');
    var amounts = balances(await f.nas.entries(), (_) => true);
    expect(amounts['9810'], BigInt.from(4500));
    expect(amounts['6410'], BigInt.from(-3000));
    await expectLater(
      assess('2025-02-28', '300'),
      throwsA(nasError('NAS_TAX_DUPLICATE')),
    );
    await assess('2025-03-31', '0');
    amounts = balances(await f.nas.entries(), (_) => true);
    expect(amounts['9810'], BigInt.zero);
    expect(amounts['6410'], BigInt.zero);
    expect(amounts['4410'], BigInt.from(1500));
    await assess('2025-04-30', '200');
    await f.command('TAX_OFFSET', {
      'tax_type': 'PROFIT',
      'amount': '15',
      'reason': 'Bo‘nakni hisobga olish',
      'accounting': metadata('OFFSET', date: '2025-04-30'),
    });
    amounts = balances(await f.nas.entries(), (_) => true);
    expect(amounts['9810'], BigInt.from(3000));
    expect(amounts['6410'], BigInt.from(-1500));
    expect(amounts['4410'], BigInt.zero);
    expect(
      (await f.nas.reports('2025-01-01', '2025-12-31'))['checks'].values,
      everyElement('0'),
    );
  });
  test(
    'NRV write-down, cost-limited reversal and zero-value stock movements',
    () async {
      final f = await fixture();
      addTearDown(f.db.close);
      await opening(f);
      await purchase(f);
      Future<void> value(String target, String doc) async {
        final s = (await f.db.records('stocks'))
            .firstWhere((s) => s['warehouse_id'] == 'w');
        await f.command('STOCK_VALUATION', {
          'warehouse_id': 'w',
          'reason': 'Sof realizatsiya qiymati dalolatnomasi',
          'accounting': metadata(doc),
          'items': [
            {
              'product_id': 'p',
              'target_value': target,
              'expected_version': s['version'],
            },
          ],
        });
      }

      await value('60', 'NRV-1');
      await sale(f);
      await value('50', 'NRV-2');
      var stock = (await f.db.records('stocks')).single;
      expect(stock['value'], '50.00');
      expect(stock['cost_value'], '50.00');
      expect(
        reportRow(
          await f.nas.reports('2025-01-01', '2025-12-31'),
          'profit',
          '270',
        ),
        '45000',
      );
      await expectLater(
        value('51', 'BAD-NRV'),
        throwsA(nasError('NAS_NRV_LIMIT')),
      );
      await value('0', 'NRV-ZERO');
      await f.command('STOCK_TRANSFER', {
        'warehouse_id': 'w',
        'destination_warehouse_id': 'w2',
        'reason': 'Qiymati nol tovarni ko‘chirish',
        'items': [
          {'product_id': 'p', 'quantity': '5'},
        ],
        'accounting': metadata('ZERO-TR'),
      });
      await f.command('STOCK_WRITE_OFF', {
        'warehouse_id': 'w2',
        'reason': 'Yaroqsiz tovar dalolatnomasi',
        'items': [
          {'product_id': 'p', 'quantity': '5'},
        ],
        'accounting': metadata('ZERO-OUT', counter: '9430'),
      });
      expect(
        (await f.nas.entries()).where((e) => e['kind'] == 'QUANTITY'),
        hasLength(2),
      );
      for (stock in await f.db.records('stocks')) {
        expect(stock['quantity'], '0.000000');
        expect(stock['value'], '0.00');
        expect(stock['cost_value'], '0.00');
      }
      final report = await f.nas.reports('2025-01-01', '2025-12-31');
      expect(report['checks'].values, everyElement('0'));
    },
  );
  test('foreign currency valuation is separate from real cash flow', () async {
    final f = await fixture();
    addTearDown(f.db.close);
    await f.db.saveLocalRecord('accounts', {
      'id': 'usd',
      'name': 'USD bank',
      'gl_account': '5210',
      'currency': 'USD',
      'type': 'BANK',
    });
    await f.nas.postManual({
      'id': 'FX-OPEN',
      'date': '2025-01-01',
      'document': 'FX-OPEN',
      'memo': 'CBR kursi bilan boshlang‘ich qoldiq',
      'kind': 'OPENING',
      'lines': [
        {
          'account': '5210',
          'debit': '1000000',
          'credit': '0',
          'cash_account_id': 'usd',
          'currency': 'USD',
          'foreign_amount': '100',
          'exchange_rate': '10000',
        },
        {'account': '8330', 'debit': '0', 'credit': '1000000'},
      ],
    });
    await f.nas.postManual({
      'id': 'FX-REVALUE',
      'date': '2025-02-10',
      'document': 'FX-CBR',
      'memo': 'CBR 10100 kurs bo‘yicha qayta baholash',
      'kind': 'NORMAL',
      'lines': [
        {
          'account': '5210',
          'debit': '10000',
          'credit': '0',
          'cash_account_id': 'usd',
          'cash_flow': 'FX',
          'currency': 'USD',
          'foreign_amount': '0',
          'exchange_rate': '10100',
        },
        {'account': '9540', 'debit': '0', 'credit': '10000'},
      ],
    });
    final report = await f.nas.reports('2025-01-01', '2025-12-31');
    expect(reportRow(report, 'cash_flow', '220'), '0');
    expect(reportRow(report, 'cash_flow', '221'), '1000000');
    expect(reportRow(report, 'fx_cash', '280'), '1000000');
    expect(report['checks'].values, everyElement('0'));
  });
  test(
    'independent journal/report/year-close golden scenario',
    independent.main,
  );
  test('official versions, postable accounts and removed report row', () {
    final c = catalog();
    expect(c.accounts('2025-01-01').containsKey('0870'), isFalse);
    expect(c.accounts('2025-09-24').containsKey('0870'), isTrue);
    expect(c.accounts('2026-10-20')['9040']!['normal'], 'D');
    expect(c.accounts('2026-10-20')['2980']!['kind'], 'KA');
    expect(c.accounts('2026-10-20')['8600']!['kind'], 'KP');
    expect(c.accounts('2026-10-20')['016']!['kind'], 'BT');
    expect(c.form('profit').any((r) => r['code'] == '080'), isFalse);
    expect(
      () => c.accounts('2027-01-01'),
      throwsA(nasError('NAS_STANDARD_DATE')),
    );
  });
  test(
    'money has exact large values, half-up, strict scale and real dates',
    () {
      expect(
        decimalText(scaled('9999999999999999.99', 2)),
        '9999999999999999.99',
      );
      expect(roundRatio(BigInt.from(-1), BigInt.two), BigInt.from(-1));
      for (final value in ['1e3', 'NaN', '-1', '0.001', '1,20']) {
        expect(() => minor(value), throwsA(nasError('NAS_NUMBER')));
      }
      expect(() => nasDate('2026-02-29'), throwsA(nasError('NAS_DATE')));
    },
  );
  test(
    'VAT inclusive, non-deductible purchase, zero rate and regime guard',
    () {
      final p = policy();
      expect(splitVat(BigInt.from(11200), 'STANDARD', p)['vat_minor'], '1200');
      expect(
        splitVat(
          BigInt.from(11200),
          'STANDARD',
          p,
          purchase: true,
        )['deductible_minor'],
        '0',
      );
      expect(
        splitVat(
          BigInt.from(11200),
          'STANDARD',
          p,
          purchase: true,
          deductible: true,
        )['deductible_minor'],
        '1200',
      );
      expect(splitVat(BigInt.from(11200), 'ZERO', p)['base_minor'], '11200');
      expect(
        () => splitVat(BigInt.from(100), 'STANDARD', policy(vat: false)),
        throwsA(nasError('NAS_VAT_MODE')),
      );
    },
  );
  test(
    'complete retail, VAT, profit tax, all four reports, closing and lock',
    () async {
      final f = await fixture();
      addTearDown(f.db.close);
      await opening(f);
      await purchase(f);
      await sale(f);
      await f.command('EXPENSE', {
        'branch_id': 'b',
        'category_id': 'x',
        'amount': '112',
        'paid_amount': '112',
        'payment_account_id': 'bank',
        'description': 'Ofis xarajati',
        'accounting': {
          ...metadata('XARJ-1', deductible: true),
          'expense_account': '9420',
        },
      });
      await f.command('TAX_ASSESSMENT', {
        'tax_type': 'PROFIT',
        'base': '350',
        'period_from': '2025-01-01',
        'period_to': '2025-12-31',
        'reason': 'Soliq bazasi tekshirildi',
        'accounting': metadata('SOL-1', date: '2025-12-31'),
      });
      await f.command('VAT_OFFSET', {
        'amount': '24',
        'reason': 'QQSni hisobga olish',
        'accounting': metadata('QQS-1', date: '2025-12-31'),
      });
      for (final spec in [('VAT', '36'), ('PROFIT', '52.5')]) {
        await f.command('TAX_PAYMENT', {
          'tax_type': spec.$1,
          'amount': spec.$2,
          'account_id': 'bank',
          'advance': false,
          'reason': 'Budjetga to‘lov',
          'accounting': metadata('TOL-${spec.$1}', date: '2025-12-31'),
        });
      }
      final before = await f.nas.reports('2025-01-01', '2025-12-31');
      expect(reportRow(before, 'balance', '400'), '136950');
      expect(reportRow(before, 'balance', '780'), '136950');
      expect(reportRow(before, 'profit', '270'), '29750');
      expect(reportRow(before, 'cash_flow', '240'), '95950');
      expect((before['checks'] as Json).values, everyElement('0'));
      expect((await f.db.records('stocks')).single['value'], '50.00');
      expect(
        (await f.db.records('debts')).map((d) => d['remaining_amount']),
        containsAll(['72.00', '360.00']),
      );
      await f.nas.closeYear(2025, 'YOP-1', 'Yil yakuni');
      await expectLater(
        f.nas.reverse(
          (await f.nas.entries()).first['id'] as String,
          '2026-01-01',
          'OLD-REV',
          'Oldingi yil xatosi',
        ),
        throwsA(nasError('NAS_CLOSED_SOURCE')),
      );
      expect(await f.nas.lockedThrough, '2025-12-31');
      final after = await f.nas.reports('2025-01-01', '2025-12-31');
      expect(reportRow(after, 'profit', '270'), '29750');
      expect((after['checks'] as Json).values, everyElement('0'));
      expect(() => sale(f, doc: 'LATE'), throwsA(nasError('NAS_LOCKED')));
    },
  );
  test(
    'insufficient stock, cash and overpayments roll back the entire command',
    () async {
      final f = await fixture();
      addTearDown(f.db.close);
      await opening(f);
      await purchase(f);
      final count = (await f.nas.entries()).length,
          queue = (await f.db.outbox()).length;
      await expectLater(
        sale(f, qty: '11'),
        throwsA(nasError('NAS_INSUFFICIENT_STOCK')),
      );
      await expectLater(
        f.command('CASH_TRANSFER', {
          'from_account_id': 'bank',
          'to_account_id': 'cash',
          'amount': '2000',
          'reason': 'Xato',
          'accounting': metadata('BAD'),
        }),
        throwsA(nasError('NAS_INSUFFICIENT_CASH')),
      );
      expect((await f.nas.entries()).length, count);
      expect((await f.db.outbox()).length, queue);
      expect((await f.db.records('stocks')).single['quantity'], '10.000000');
      expect(
        (await f.db.records('accounts'))
            .firstWhere((a) => a['id'] == 'bank')['current_balance'],
        '960.00',
      );
    },
  );
  test('idempotency posts once and original journal rows cannot be updated or deleted', () async {
    final f = await fixture();
    addTearDown(f.db.close);
    await opening(f);
    final cmd = newCommand(f.db.identity, 'd', 'CASH_TRANSFER', {
      'from_account_id': 'bank',
      'to_account_id': 'cash',
      'amount': '10',
      'reason': 'O‘tkazish',
      'accounting': metadata('OTK-1'),
    });
    await f.nas.execute(cmd);
    await f.nas.execute(cmd);
    expect(await f.nas.entries(), hasLength(2));
    expect(
      () => f.db.customStatement("UPDATE nas_entries SET payload='{}'"),
      throwsA(anything),
    );
    expect(
      () => f.db.customStatement('DELETE FROM nas_entries'),
      throwsA(anything),
    );
    final report = await f.nas.reports('2025-01-01', '2025-12-31');
    expect(reportRow(report, 'cash_flow', '220'), '0');
  });
  test(
    'stock receipt reversal is blocked after a sale; reverse sale first',
    () async {
      final f = await fixture();
      addTearDown(f.db.close);
      await opening(f);
      await purchase(f);
      await sale(f);
      final journal = await f.nas.entries(),
          buy = journal[1],
          sell = journal[2];
      await expectLater(
        f.nas.reverse(buy['id'] as String, '2025-02-11', 'REV-BUY', 'Xato'),
        throwsA(nasError('NAS_STOCK_ORDER')),
      );
      await f.nas.reverse(
        sell['id'] as String,
        '2025-02-11',
        'REV-SALE',
        'Xato savdo',
      );
      expect((await f.db.records('stocks')).single['quantity'], '10.000000');
      await f.nas.reverse(
        buy['id'] as String,
        '2025-02-12',
        'REV-BUY-2',
        'Savdo ham qaytarildi',
      );
      expect((await f.db.records('stocks')).single['quantity'], '0.000000');
      expect(
        (await f.db.records('accounts'))
            .firstWhere((a) => a['id'] == 'bank')['current_balance'],
        '1000.00',
      );
      expect(
        (await f.nas.reports('2025-01-01', '2025-12-31'))['checks'].values,
        everyElement('0'),
      );
      await expectLater(
        f.nas.reverse(sell['id'] as String, '2025-02-12', 'REV-AGAIN', 'Xato'),
        throwsA(nasError('NAS_REVERSED')),
      );
    },
  );
  test(
    'old guest drafts stay pending until an explicit reviewed replacement',
    () async {
      final f = await fixture();
      addTearDown(f.db.close);
      final old = newCommand(f.db.identity, 'd', 'CASH_OPENING', {
        'account_id': 'bank',
        'amount': '5',
        'reason': 'Oldingi qoralama',
      });
      await f.db.enqueue(old);
      expect(await f.nas.entries(), isEmpty);
      await f.nas.initialize();
      expect((await f.db.outbox()).single['status'], 'PENDING');
      await f.command('CASH_OPENING', {
        'account_id': 'bank',
        'amount': '5',
        'reason': 'Ko‘rib chiqildi',
        'accounting': {
          ...metadata('REVIEW-1', date: '2025-01-01', counter: '8330'),
          'legacy_draft_id': old['client_operation_id'],
        },
      });
      final queue = await f.db.outbox();
      expect(
        queue.map((r) => r['status']),
        containsAll(['RESOLVED', 'APPLIED']),
      );
      expect(await f.nas.entries(), hasLength(1));
    },
  );
  test('policy cannot change posted history; new effective date is a new immutable version', () async {
    final f = await fixture();
    addTearDown(f.db.close);
    await opening(f);
    await purchase(f);
    await expectLater(
      f.nas.savePolicy({
        ...policy(),
        'effective_from': '2025-02-01',
        'vat_rate': '15',
      }),
      throwsA(nasError('NAS_POLICY_RETROACTIVE')),
    );
    await f.nas.savePolicy({
      ...policy(),
      'effective_from': '2025-03-01',
      'vat_rate': '10',
    });
    expect(policyAt(await f.nas.policies(), '2025-02-10')['vat_rate'], '12');
    expect(policyAt(await f.nas.policies(), '2025-03-01')['vat_rate'], '10');
  });
  test('snapshot export restores an empty database and rejects corruption without partial writes', () async {
    final f = await fixture();
    addTearDown(f.db.close);
    await opening(f);
    await purchase(f);
    await sale(f);
    await f.nas.postOffbalance({
      'id': 'BT-1',
      'date': '2025-02-10',
      'document': 'IJ-1',
      'memo': 'Ijara',
      'account': '001',
      'amount': '20',
    });
    final snapshot = await f.nas.exportSnapshot();
    final empty = OfflineStore(NativeDatabase.memory(), f.db.identity);
    await empty.initialize();
    addTearDown(empty.close);
    final restored = NasStore(empty, catalog());
    await restored.initialize();
    final bad = jsonDecode(jsonEncode(snapshot)) as Json;
    bad['journal'][0]['entry']['memo'] = 'Buzilgan';
    await expectLater(
      restored.importSnapshot(bad),
      throwsA(nasError('NAS_EXPORT')),
    );
    expect(await restored.entries(), isEmpty);
    expect(await empty.records('accounts'), isEmpty);
    await restored.importSnapshot(snapshot);
    final again = await restored.exportSnapshot();
    expect(again['journal'], snapshot['journal']);
    expect(
      (await restored.reports('2025-01-01', '2025-12-31'))['checks'].values,
      everyElement('0'),
    );
    expect(await restored.offbalance(), hasLength(1));
    await expectLater(
      restored.importSnapshot(snapshot),
      throwsA(nasError('NAS_IMPORT_EMPTY')),
    );
  });
  test(
    'BT movements stay outside double entry and cannot become negative',
    () async {
      final f = await fixture();
      addTearDown(f.db.close);
      await opening(f);
      await f.nas.postOffbalance({
        'id': 'BT1',
        'date': '2025-02-10',
        'document': 'IJ',
        'memo': 'Ijara',
        'account': '001',
        'amount': '50',
      });
      await expectLater(
        f.nas.postOffbalance({
          'id': 'BT2',
          'date': '2025-02-11',
          'document': 'IJ2',
          'memo': 'Qaytarish',
          'account': '001',
          'amount': '-51',
        }),
        throwsA(nasError('NAS_NUMBER')),
      );
      expect(await f.nas.entries(), hasLength(1));
      expect(await f.nas.offbalance(), hasLength(1));
    },
  );
  test('contra accounts, lease interest analytic, leap comparison and unknown prior data', () {
    final c = catalog(),
        entries = <Json>[
          {
            'id': 'x',
            'date': '2025-01-01',
            'kind': 'OPENING',
            'document': 'OCH',
            'memo': 'Ochilish',
            'lines': [
              {'account': '0130', 'debit': '1000', 'credit': '0'},
              {'account': '0230', 'debit': '0', 'credit': '200'},
              {'account': '8330', 'debit': '0', 'credit': '800'},
            ],
          },
          {
            'id': 'l',
            'date': '2025-02-10',
            'kind': 'NORMAL',
            'document': 'LIZ',
            'memo': 'Lizing foizi',
            'lines': [
              {
                'account': '9690',
                'debit': '30',
                'credit': '0',
                'profit_row': '190',
              },
              {'account': '6920', 'debit': '0', 'credit': '30'},
            ],
          },
        ];
    for (final e in entries) {
      c.validateEntry(e);
    }
    final r = NasReports(c, entries, [
      policy(),
    ]).make('2025-01-01', '2025-12-31');
    expect(reportRow(r, 'balance', '012'), '80000');
    expect(reportRow(r, 'profit', '190'), '3000');
    expect(reportRow(r, 'profit', '210'), '0');
    expect(r['prior_available'], isFalse);
    expect((r['profit'] as List).first['previous_minor'], isNull);
    expect(r['checks'].values, everyElement('0'));
  });
  test(
    'planner validates invoice parties and refuses a manual stock shortcut',
    () async {
      final f = await fixture();
      addTearDown(f.db.close);
      await opening(f);
      final p = NasOperationPlanner(
        catalog(),
        await f.nas.policies(),
        await f.nas.entries(),
        await f.nas.operationalCache(),
      );
      expect(
        () => p.plan('STOCK_RECEIPT', {
          'warehouse_id': 'w',
          'supplier_id': 'wrong',
          'items': [
            {'product_id': 'p', 'quantity': '1', 'unit_cost': '112'},
          ],
          'accounting': metadata('BAD'),
        }, 'bad'),
        throwsA(nasError('NAS_CATALOG')),
      );
      await expectLater(
        f.nas.postManual({
          'id': 'bad',
          'date': '2025-02-10',
          'document': 'BAD',
          'memo': 'Shortcut',
          'kind': 'NORMAL',
          'lines': [
            {'account': '2910', 'debit': '10', 'credit': '0'},
            {'account': '9390', 'debit': '0', 'credit': '10'},
          ],
        }),
        throwsA(nasError('NAS_STOCK_MANUAL')),
      );
    },
  );
}
