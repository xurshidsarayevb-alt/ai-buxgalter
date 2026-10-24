import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/nas.dart';

import 'nas_test.dart' as f;
import 'one_c_workflows_test.dart' as legacy;

Future<String> fingerprint(f.Fixture data) async => canonicalJson({
  'journal': await data.nas.entries(),
  'stocks': await data.db.records('stocks'),
  'debts': await data.db.records('debts'),
  'accounts': await data.db.records('accounts'),
  'queue': await data.db.outbox(),
  'activity': await data.nas.activity.events(),
});

Future<void> foreignOpening(f.Fixture data) async {
  await data.db.saveLocalRecord('accounts', {
    'id': 'usd',
    'name': 'USD bank',
    'type': 'BANK',
    'gl_account': '5210',
    'currency': 'USD',
    'current_balance': '0',
  });
  await data.nas.postManual({
    'id': 'FX-OPEN',
    'kind': 'OPENING',
    'date': '2025-01-01',
    'document': 'FX-OPEN',
    'memo': '100 USD at 13000',
    'lines': [
      {
        'account': '5210',
        'debit': '1300000',
        'credit': '0',
        'cash_account_id': 'usd',
        'currency': 'USD',
        'foreign_amount': '100',
        'exchange_rate': '13000',
      },
      {'account': '8330', 'debit': '0', 'credit': '1300000'},
    ],
  });
}

Json foreignPayment(String units, String amount) => {
  'id': 'FX-PAY',
  'kind': 'NORMAL',
  'date': '2025-02-10',
  'document': 'FX-PAY',
  'memo': 'Foreign payment at 10000',
  'lines': <Json>[
    {'account': '9430', 'debit': amount, 'credit': '0'},
    {
      'account': '5210',
      'debit': '0',
      'credit': amount,
      'cash_account_id': 'usd',
      'cash_flow': '040',
      'currency': 'USD',
      'foreign_amount': units,
      'exchange_rate': '10000',
      'fx_row': '273',
    },
  ],
};

void main() {
  test(
    'year closing refuses an unresolved document belonging to that year',
    () async {
      final data = await f.fixture();
      addTearDown(data.db.close);
      await f.opening(data);
      await data.db.enqueue(
        newCommand(data.db.identity, 'device', 'SALE', {
          'accounting': f.metadata('PENDING', date: '2025-12-30'),
        }),
      );
      await expectLater(
        data.nas.closeYear(2025, 'CLOSE', 'Year reviewed'),
        throwsA(f.nasError('NAS_PERIOD_PENDING')),
      );
      expect(await data.nas.lockedThrough, isNull);
    },
  );

  test('year closing refuses individually unallocated accounts even when they net to zero', () async {
    final data = await f.fixture();
    addTearDown(data.db.close);
    await data.nas.postManual({
      'id': 'UNALLOCATED',
      'date': '2025-12-20',
      'document': 'UNALLOCATED',
      'memo': 'Review two temporary balances',
      'lines': [
        {'account': '2510', 'debit': '10', 'credit': '0'},
        {'account': '2610', 'debit': '0', 'credit': '10'},
      ],
    });
    await expectLater(
      data.nas.closeYear(2025, 'CLOSE', 'Year reviewed'),
      throwsA(f.nasError('NAS_UNALLOCATED')),
    );
  });

  test('next year draft does not block the completed year', () async {
    final data = await f.fixture();
    addTearDown(data.db.close);
    await f.opening(data);
    await data.db.enqueue(
      newCommand(data.db.identity, 'device', 'SALE', {
        'accounting': f.metadata('NEXT', date: '2026-01-02'),
      }),
    );
    await data.nas.closeYear(2025, 'CLOSE', 'Year reviewed');
    expect(await data.nas.lockedThrough, '2025-12-31');
    expect(
      (await data.db.outbox()).singleWhere(
        (r) => r['command']['payload']['accounting']['document'] == 'NEXT',
      )['status'],
      'PENDING',
    );
  });

  test('foreign payment and its exchange loss can clear currency and UZS in one document', () async {
    final data = await f.fixture();
    addTearDown(data.db.close);
    await foreignOpening(data);
    final payment = foreignPayment('100', '1000000');
    (payment['lines'] as List).addAll(<Json>[
      {'account': '9620', 'debit': '300000', 'credit': '0'},
      {
        'account': '5210',
        'debit': '0',
        'credit': '300000',
        'cash_account_id': 'usd',
        'cash_flow': 'FX',
        'currency': 'USD',
        'foreign_amount': '0',
        'exchange_rate': '10000',
      },
    ]);
    await data.nas.postManual(payment);
    expect(
      (await data.db.records('accounts'))
          .firstWhere((a) => a['id'] == 'usd')['current_balance'],
      '0.00',
    );
    final report = await data.nas.reports('2025-01-01', '2025-12-31');
    expect(report['ledger_issues'], isEmpty);
    expect((report['checks'] as Json).values, everyElement('0'));
    expect(f.reportRow(report, 'cash_flow', '221'), '-30000000');
  });

  test('legacy historical debt error restores intact, is visible, and can be repaired without rewriting it', () async {
    final source = await f.fixture(), target = await legacy.emptyFixture();
    addTearDown(source.db.close);
    addTearDown(target.db.close);
    await f.opening(source);
    await f.purchase(source);
    final debt = (await source.db.records('debts')).single;
    await source.command('DEBT_PAYMENT', {
      'debt_id': debt['id'],
      'account_id': 'bank',
      'amount': '10',
      'accounting': f.metadata('LEGACY-PAY', date: '2025-02-15'),
    });
    final snapshot = await source.nas.exportSnapshot();
    snapshot['version'] = 1;
    for (final key in ['activity', 'operation_types', 'operation_history']) {
      snapshot.remove(key);
    }
    final journal = snapshot['journal'] as List;
    journal.last['entry']['date'] = '2025-02-05';
    var previousHash = '';
    for (final record in journal) {
      record['previous_hash'] = previousHash;
      record['entry_hash'] = payloadHash({
        'previous_hash': previousHash,
        'entry': record['entry'],
      });
      previousHash = record['entry_hash'] as String;
    }
    snapshot.remove('checksum');
    snapshot['checksum'] = payloadHash(snapshot);
    await target.nas.importSnapshot(snapshot);
    final unchanged = canonicalJson(await target.nas.entries());
    var report = await target.nas.reports('2025-01-01', '2025-12-31');
    expect((report['ledger_issues'] as List).single['kind'], 'DEBT');
    await expectLater(
      target.nas.closeYear(2025, 'BAD-CLOSE', 'Review'),
      throwsA(f.nasError('NAS_LEDGER_HISTORY')),
    );
    Future<void> reclassify(String date, bool apply) => target.nas.postManual({
      'id': apply ? 'ADVANCE-APPLY' : 'ADVANCE-RECLASS',
      'date': date,
      'document': apply ? 'ADVANCE-APPLY' : 'ADVANCE-RECLASS',
      'memo': 'Correct the advance classification',
      'lines': [
        {
          'account': '4310',
          'debit': apply ? '0' : '10',
          'credit': apply ? '10' : '0',
        },
        {
          'account': '6010',
          'debit': apply ? '10' : '0',
          'credit': apply ? '0' : '10',
          'party_id': 's',
          'settlement_id': debt['settlement_id'],
        },
      ],
    });
    await reclassify('2025-02-05', false);
    await reclassify('2025-02-10', true);
    expect(
      canonicalJson((await target.nas.entries()).take(3).toList()),
      unchanged,
    );
    report = await target.nas.reports('2025-01-01', '2025-12-31');
    expect(report['ledger_issues'], isEmpty);
    expect((report['checks'] as Json).values, everyElement('0'));
    expect(
      (await target.db.records('debts')).single['remaining_amount'],
      '62.00',
    );
  });

  test(
    'fractional moving average uses pool value and exhausts every tiyin',
    () async {
      final data = await f.fixture(), restored = await legacy.emptyFixture();
      addTearDown(data.db.close);
      addTearDown(restored.db.close);
      await f.opening(data);
      Future<void> buy(String q, String price, String date) =>
          data.command('STOCK_RECEIPT', {
            'warehouse_id': 'w',
            'supplier_id': 's',
            'reason': 'Independent weighted average scenario',
            'items': [
              {'product_id': 'p', 'quantity': q, 'unit_cost': price},
            ],
            'accounting': f.metadata('BUY-$date', date: date, deductible: true),
          });
      Future<void> sell(String q, String price, String date) =>
          data.command('SALE', {
            'warehouse_id': 'w',
            'customer_id': 'c',
            'payments': <Json>[],
            'items': [
              {'product_id': 'p', 'quantity': q, 'unit_price': price},
            ],
            'accounting': f.metadata('SELL-$date', date: date),
          });
      await buy('3', '11.20', '2025-02-10');
      await buy('2', '22.40', '2025-02-11');
      await sell('1.5', '22.40', '2025-02-12');
      expect((await data.db.records('stocks')).single['value'], '49.00');
      await buy('0.5', '33.60', '2025-02-13');
      expect(
        (await data.db.records('stocks')).single['average_cost'],
        '16.00000000',
      );
      await sell('3.999999', '22.40', '2025-02-14');
      await sell('0.000001', '123456', '2025-02-15');
      await data.command('VAT_OFFSET', {
        'amount': '10.20',
        'accounting': f.metadata('VAT', date: '2025-02-16'),
      });
      final stock = (await data.db.records('stocks')).single;
      expect(stock['quantity'], '0.000000');
      expect(stock['value'], '0.00');
      expect(stock['cost_value'], '0.00');
      final amounts = balances(await data.nas.entries(), (_) => true);
      expect(amounts['4010'], BigInt.from(12332));
      expect(amounts['6010'], BigInt.from(-9520));
      expect(amounts['6410'], BigInt.from(-301));
      expect(amounts['9120'], BigInt.from(8500));
      final report = await data.nas.reports('2025-01-01', '2025-12-31');
      expect(f.reportRow(report, 'profit', '010'), '11011');
      expect(f.reportRow(report, 'profit', '020'), '8500');
      expect(f.reportRow(report, 'profit', '270'), '2511');
      expect((report['checks'] as Json).values, everyElement('0'));
      await restored.nas.importSnapshot(await data.nas.exportSnapshot());
      expect(
        canonicalJson(await restored.nas.entries()),
        canonicalJson(await data.nas.entries()),
      );
      expect(
        canonicalJson(await restored.db.records('stocks')),
        canonicalJson(await data.db.records('stocks')),
      );
    },
  );

  test('acquisition allocation conserves an invoice even if transport exceeds goods price', () {
    final purchase = NasPurchaseAmounts(
      [BigInt.from(3), BigInt.from(3)],
      discount: BigInt.zero,
      acquisition: BigInt.from(20),
    );
    expect(purchase.invoiceLines, [BigInt.from(13), BigInt.from(13)]);
    expect(purchase.gross, BigInt.from(26));
    expect(
      () => allocateMinor(BigInt.from(20), [BigInt.from(3), BigInt.from(3)]),
      throwsA(f.nasError('NAS_NUMBER')),
    );
    expect(
      () => NasPurchaseAmounts(
        [BigInt.from(5)],
        discount: BigInt.from(5),
        acquisition: BigInt.zero,
      ),
      throwsA(f.nasError('NAS_PURCHASE_COST')),
    );
  });

  test('sale below acquisition cost is shown as gross loss instead of changing the agreed price', () async {
    final data = await f.fixture();
    addTearDown(data.db.close);
    await f.opening(data);
    await f.purchase(data);
    await data.command('SALE', {
      'warehouse_id': 'w',
      'customer_id': 'c',
      'payments': <Json>[],
      'items': [
        {'product_id': 'p', 'quantity': '1', 'unit_price': '5.60'},
      ],
      'accounting': f.metadata('LOSS'),
    });
    final summary = costFormationSummary((await data.nas.entries()).last)!;
    expect(summary['gross_minor'], '560');
    expect(summary['revenue_minor'], '500');
    expect(summary['cost_minor'], '1000');
    expect(summary['gross_profit_minor'], '-500');
  });

  test('a payable cannot be paid before its invoice even if final debt is positive', () async {
    final data = await f.fixture();
    addTearDown(data.db.close);
    await f.opening(data);
    await f.purchase(data);
    final debt = (await data.db.records('debts')).single;
    final before = await fingerprint(data);
    await expectLater(
      data.command('DEBT_PAYMENT', {
        'debt_id': debt['id'],
        'account_id': 'bank',
        'amount': '10',
        'accounting': f.metadata('EARLY', date: '2025-02-05'),
      }),
      throwsA(f.nasError('NAS_DEBT_DATE')),
    );
    expect(await fingerprint(data), before);
  });

  test(
    'manual debt settlement cannot hide a historical supplier advance in 6010',
    () async {
      final data = await f.fixture();
      addTearDown(data.db.close);
      await f.opening(data);
      await f.purchase(data);
      final debt = (await data.db.records('debts')).single;
      await expectLater(
        data.nas.postManual({
          'id': 'EARLY-MANUAL',
          'date': '2025-02-05',
          'document': 'EARLY-MANUAL',
          'memo': 'Payment needs advance accounting',
          'lines': [
            {
              'account': '6010',
              'debit': '10',
              'credit': '0',
              'party_id': 's',
              'settlement_id': debt['settlement_id'],
            },
            {
              'account': '5110',
              'debit': '0',
              'credit': '10',
              'cash_account_id': 'bank',
              'cash_flow': '020',
            },
          ],
        }),
        throwsA(f.nasError('NAS_DEBT_DATE')),
      );
    },
  );

  test(
    'foreign units cannot be overspent while the UZS balance remains positive',
    () async {
      final data = await f.fixture();
      addTearDown(data.db.close);
      await foreignOpening(data);
      final before = await fingerprint(data);
      await expectLater(
        data.nas.postManual(foreignPayment('110', '1100000')),
        throwsA(f.nasError('NAS_INSUFFICIENT_FX')),
      );
      expect(await fingerprint(data), before);
    },
  );

  test(
    'closing all foreign units requires clearing their UZS carrying value',
    () async {
      final data = await f.fixture();
      addTearDown(data.db.close);
      await foreignOpening(data);
      await expectLater(
        data.nas.postManual(foreignPayment('100', '1000000')),
        throwsA(f.nasError('NAS_FX_RESIDUAL')),
      );
    },
  );

  test('an existing general ledger material balance cannot be mixed into a new quantitative register', () async {
    final data = await f.fixture();
    addTearDown(data.db.close);
    await data.db.saveLocalRecord('products', {
      'id': 'm',
      'name': 'Material',
      'unit': 'kg',
      'inventory_account': '1010',
      'sale_price': '112',
      'version': 1,
    });
    await data.nas.postManual({
      'id': 'GL-MATERIAL',
      'date': '2025-02-01',
      'document': 'GL-MATERIAL',
      'memo': 'Ledger only material',
      'lines': [
        {'account': '1010', 'debit': '25', 'credit': '0'},
        {'account': '6990', 'debit': '0', 'credit': '25'},
      ],
    });
    final before = await fingerprint(data);
    await expectLater(
      data.command('STOCK_RECEIPT', {
        'warehouse_id': 'w',
        'supplier_id': 's',
        'reason': 'First material receipt',
        'items': [
          {'product_id': 'm', 'quantity': '1', 'unit_cost': '11.2'},
        ],
        'accounting': f.metadata('BAD-START', deductible: true),
      }),
      throwsA(f.nasError('NAS_INVENTORY_OPENING')),
    );
    expect(await fingerprint(data), before);
  });

  test('invoice discount and same supplier acquisition cost form exact inventory cost and input VAT', () async {
    final data = await f.fixture();
    addTearDown(data.db.close);
    await f.opening(data);
    await data.db.saveLocalRecord('products', {
      'id': 'p2',
      'name': 'Second item',
      'unit': 'dona',
      'sale_price': '224',
      'version': 1,
    });
    await data.command('STOCK_RECEIPT', {
      'warehouse_id': 'w',
      'supplier_id': 's',
      'paid_amount': '69.60',
      'payment_account_id': 'bank',
      'reason': 'Invoice with acquisition cost and accepted discount',
      'purchase_discount_amount': '33.60',
      'acquisition_cost_amount': '67.20',
      'items': [
        {'product_id': 'p', 'quantity': '1', 'unit_cost': '112'},
        {'product_id': 'p2', 'quantity': '1', 'unit_cost': '224'},
      ],
      'accounting': f.metadata('COST', deductible: true),
    });
    final stocks = await data.db.records('stocks');
    expect(stocks.firstWhere((s) => s['product_id'] == 'p')['value'], '110.00');
    expect(
      stocks.firstWhere((s) => s['product_id'] == 'p2')['value'],
      '220.00',
    );
    final amounts = balances(await data.nas.entries(), (_) => true);
    expect(amounts['2910'], BigInt.from(33000));
    expect(amounts['4410'], BigInt.from(3960));
    expect(amounts['6010'], BigInt.from(-30000));
    expect(amounts['5110'], BigInt.from(93040));
  });

  test(
    'turnover tax is reported under 9820 and does not reduce operating profit',
    () async {
      final data = await f.fixture(configure: false);
      addTearDown(data.db.close);
      await data.nas.savePolicy(f.policy(vat: false, regime: 'TURNOVER'));
      await data.command('TAX_ASSESSMENT', {
        'tax_type': 'TURNOVER',
        'base': '1000',
        'period_from': '2025-01-01',
        'period_to': '2025-01-31',
        'reason': 'Verified turnover base',
        'accounting': f.metadata('TURNOVER'),
      });
      final amounts = balances(await data.nas.entries(), (_) => true);
      expect(amounts['9820'], BigInt.from(4000));
      expect(amounts['9430'] ?? BigInt.zero, BigInt.zero);
      final report = NasReports(
        data.nas.catalog,
        await data.nas.entries(),
        await data.nas.policies(),
      ).make('2025-01-01', '2025-12-31');
      expect(f.reportRow(report, 'profit', '070'), '0');
      expect(f.reportRow(report, 'profit', '260'), '4000');
      expect(f.reportRow(report, 'profit', '270'), '-4000');
    },
  );
}
