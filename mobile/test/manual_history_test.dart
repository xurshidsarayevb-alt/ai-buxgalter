import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ai_buxgalter/core/command.dart';
import 'package:ai_buxgalter/core/nas.dart';
import 'package:ai_buxgalter/core/nas_store.dart';

import 'nas_test.dart' as data;
import 'one_c_workflows_test.dart' as helpers;

Json expense(String document, {String amount = '100', Json? type}) => {
  'branch_id': 'b',
  'category_id': 'x',
  'amount': amount,
  'paid_amount': amount,
  'payment_account_id': 'bank',
  'description': 'Xarajat',
  'accounting': {
    ...data.metadata(document),
    'expense_account': '9420',
    if (type != null) 'operation_type_id': type['id'],
    if (type != null) 'operation_type_version': type['version'],
  },
};
Json manual(String id, String amount) => {
  'id': id,
  'date': '2025-02-10',
  'document': id,
  'memo': 'Boshqaruv xarajati',
  'kind': 'NORMAL',
  'lines': [
    {'account': '9420', 'debit': amount, 'credit': '0'},
    {'account': '6990', 'debit': '0', 'credit': amount},
  ],
};
Json receipt(String document, {String quantity = '10'}) => {
  'warehouse_id': 'w',
  'supplier_id': 's',
  'paid_amount': '0',
  'reason': 'Xarid',
  'items': [
    {'product_id': 'p', 'quantity': quantity, 'unit_cost': '11.2'},
  ],
  'accounting': data.metadata(document, deductible: true),
};
void reseal(Json snapshot) {
  snapshot.remove('checksum');
  snapshot['checksum'] = payloadHash(snapshot);
}

void main() {
  test('explicit sale prices survive catalog price editing and document replacement', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    Json sale(String document, int version) => {
      'warehouse_id': 'w',
      'customer_id': 'c',
      'payments': <Json>[],
      'items': [
        {
          'product_id': 'p',
          'quantity': '1',
          'unit_price': '100',
          'discount_amount': '0',
          'expected_product_version': version,
        },
      ],
      'discount_amount': '0',
      'accounting': data.metadata(document),
    };
    await f.command('SALE', sale('S1', 1));
    final old = (await f.nas.entries()).last;
    await f.nas.updateCatalog('products', 'p', {'sale_price': '200'}, 1);
    await f.nas.correctOperation(
      old['id'] as String,
      newCommand(f.db.identity, 'd', 'SALE', sale('S2', 2)),
      payloadHash(old),
      'Mazmun tekshirildi',
    );
    expect(
      (await f.db.records('debts'))
          .firstWhere((r) => r['type'] == 'RECEIVABLE')['remaining_amount'],
      '100.00',
    );
    expect((await f.db.records('stocks')).single['quantity'], '9.000000');
    expect(
      (await f.nas.reports(
        '2025-01-01',
        '2025-12-31',
      ))['checks'].values.every((v) => v == '0'),
      isTrue,
    );
  });
  test('valuation correction rebases stock version only after validating the original live version', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    Json value(String doc, String target, int version) => {
      'warehouse_id': 'w',
      'reason': 'NRV',
      'accounting': data.metadata(doc),
      'items': [
        {
          'product_id': 'p',
          'target_value': target,
          'expected_version': version,
        },
      ],
    };
    await f.command('STOCK_VALUATION', value('V1', '60', 1));
    final old = (await f.nas.entries()).last;
    final p = value('V2', '70', 2);
    final preview = await f.nas.correctionProposal(
      old['id'] as String,
      'STOCK_VALUATION',
      p,
      payloadHash(old),
    );
    expect(preview['origin_kind'], 'STOCK_VALUATION');
    await f.nas.correctOperation(
      old['id'] as String,
      newCommand(f.db.identity, 'd', 'STOCK_VALUATION', p),
      payloadHash(old),
      'NRV tekshirildi',
    );
    expect((await f.db.records('stocks')).single['value'], '70.00');
    expect((await f.db.records('stocks')).single['cost_value'], '100.00');
    expect(
      (await f.nas.reports(
        '2025-01-01',
        '2025-12-31',
      ))['checks'].values.every((v) => v == '0'),
      isTrue,
    );
  });
  test('audit is immutable and credentials are excluded from generic activity snapshots', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await f.nas.activity.record(
      'BACKUP',
      'backup',
      'export',
      'Sinov',
      after: {
        'format': 'aib',
        'password': 'never-save',
        'nested': {'device_key': 'never-key'},
      },
    );
    final text = jsonEncode(await f.nas.activity.exportRecords());
    expect(text, isNot(contains('never-save')));
    expect(text, isNot(contains('never-key')));
    await expectLater(
      f.db.customStatement("DELETE FROM nas_activity"),
      throwsA(predicate((e) => e.toString().contains('NAS_IMMUTABLE'))),
    );
    await expectLater(
      f.db.customStatement("UPDATE nas_activity SET payload='{}'"),
      throwsA(predicate((e) => e.toString().contains('NAS_IMMUTABLE'))),
    );
    expect(await f.nas.activity.events(), hasLength(2));
  });
  test('custom operation type posts its own name and retains historical names through type editing', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    var type = await f.nas.saveOperationType({
      'name': 'Ijara xarajati',
      'description': 'Shartnoma asosida',
      'base_kind': 'EXPENSE',
    });
    await f.command('EXPENSE', expense('E1', type: type));
    final old = (await f.nas.entries()).last;
    expect(old['operation_type_name'], 'Ijara xarajati');
    final originalType = {...type};
    type = await f.nas.saveOperationType(
      {...type, 'name': 'Ofis ijarasi'},
      id: type['id'] as String,
      expectedVersion: 1,
    );
    expect(
      (await f.nas.entries()).last['operation_type_name'],
      'Ijara xarajati',
    );
    final count = (await f.nas.activity.events()).length;
    await expectLater(
      f.command('EXPENSE', expense('E2', type: originalType)),
      throwsA(data.nasError('NAS_TYPE_CHANGED')),
    );
    expect((await f.nas.activity.events()).length, count);
    await f.command('EXPENSE', expense('E3', type: type));
    expect((await f.nas.entries()).last['operation_type_name'], 'Ofis ijarasi');
    await expectLater(
      f.nas.saveOperationType({
        'name': ' OFIS IJARASI ',
        'base_kind': 'MANUAL',
      }),
      throwsA(data.nasError('NAS_TYPE_DUPLICATE')),
    );
    await expectLater(
      f.nas.saveOperationType(
        {...type, 'base_kind': 'MANUAL'},
        id: type['id'] as String,
        expectedVersion: 2,
      ),
      throwsA(data.nasError('NAS_EDIT_USED')),
    );
    final changes = (await f.nas.activity.events())
        .where((e) => e['resource'] == 'operation_types')
        .toList();
    expect(changes, hasLength(2));
    expect(changes.last['before']['name'], 'Ijara xarajati');
  });
  test('catalog editing uses optimistic versions and protects used inventory units and financial identity', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    await f.nas.updateCatalog('products', 'p', {
      'name': 'Yangi nom',
      'sale_price': '125',
    }, 1);
    final p = (await f.db.records('products')).single;
    expect(p['version'], 2);
    expect(p['sale_price'], '125');
    await expectLater(
      f.nas.updateCatalog('products', 'p', {'name': 'Eskirgan oyna'}, 1),
      throwsA(data.nasError('NAS_EDIT_CHANGED')),
    );
    await expectLater(
      f.nas.updateCatalog('products', 'p', {'unit': 'kg'}, 2),
      throwsA(data.nasError('NAS_EDIT_USED')),
    );
    await expectLater(
      f.nas.updateCatalog('accounts', 'bank', {
        'gl_account': '5210',
        'currency': 'USD',
      }, 1),
      throwsA(data.nasError('NAS_EDIT_USED')),
    );
    await expectLater(
      f.nas.updateCatalog('accounts', 'bank', {'current_balance': '99999'}, 1),
      throwsA(data.nasError('NAS_CATALOG')),
    );
    expect((await f.db.records('stocks')).single['quantity'], '10.000000');
    expect(
      (await f.db.records('accounts'))
          .firstWhere((a) => a['id'] == 'bank')['current_balance'],
      '960.00',
    );
    final event = (await f.nas.activity.events())
        .where((e) => e['resource'] == 'products')
        .single;
    expect(event['before']['name'], 'Tovar');
    expect(event['after']['name'], 'Yangi nom');
  });
  test('manual correction preserves source journal and applies only replacement amount', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await f.nas.postManual(manual('M1', '50'));
    final old = (await f.nas.entries()).single;
    await f.nas.correctManual(
      'M1',
      manual('M2', '90'),
      payloadHash(old),
      'Summa to‘g‘rilandi',
    );
    final entries = await f.nas.entries();
    expect(entries, hasLength(3));
    expect(entries.first, old);
    expect(entries[1]['reversal_of'], 'M1');
    expect(entries.last['correction_of'], 'M1');
    expect(balances(entries, (_) => true)['9420'], BigInt.from(9000));
    expect(
      (await f.nas.history())
          .where((e) => e['action'] == 'EDIT')
          .single['before']['id'],
      'M1',
    );
    await expectLater(
      f.nas.correctManual('M1', manual('M3', '10'), payloadHash(old), 'Yana'),
      throwsA(data.nasError('NAS_REVERSED')),
    );
  });
  test('receipt correction preview rolls back and final replacement reconciles stock debt and all reports', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await f.command('STOCK_RECEIPT', receipt('P1'));
    final old = (await f.nas.entries()).last,
        payload = receipt('P2', quantity: '20');
    final before = canonicalJson({
      'journal': await f.nas.entries(),
      'stocks': await f.db.records('stocks'),
      'activity': await f.nas.activity.exportRecords(),
    });
    final preview = await f.nas.correctionProposal(
      old['id'] as String,
      'STOCK_RECEIPT',
      payload,
      payloadHash(old),
    );
    expect(preview['origin_kind'], 'STOCK_RECEIPT');
    expect(
      canonicalJson({
        'journal': await f.nas.entries(),
        'stocks': await f.db.records('stocks'),
        'activity': await f.nas.activity.exportRecords(),
      }),
      before,
    );
    await f.nas.correctOperation(
      old['id'] as String,
      newCommand(f.db.identity, 'd', 'STOCK_RECEIPT', payload),
      payloadHash(old),
      'Miqdor 20 bo‘ldi',
    );
    expect((await f.db.records('stocks')).single['quantity'], '20.000000');
    expect((await f.db.records('stocks')).single['value'], '200.00');
    expect((await f.db.records('debts')).single['remaining_amount'], '224.00');
    expect(
      (await f.nas.reports(
        '2025-01-01',
        '2025-12-31',
      ))['checks'].values.every((v) => v == '0'),
      isTrue,
    );
    expect((await f.nas.entries()).last['correction_of'], old['id']);
  });
  test('invalid replacement and dependent inventory cannot leave half a correction or audit event', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await data.opening(f);
    await data.purchase(f);
    final old = (await f.nas.entries()).last;
    Future<String> snapshot() async => canonicalJson({
      'journal': await f.nas.entries(),
      'stocks': await f.db.records('stocks'),
      'debts': await f.db.records('debts'),
      'accounts': await f.db.records('accounts'),
      'queue': await f.db.outbox(),
      'audit': await f.nas.activity.exportRecords(),
    });
    final before = await snapshot();
    await expectLater(
      f.nas.correctOperation(
        old['id'] as String,
        newCommand(
          f.db.identity,
          'd',
          'STOCK_RECEIPT',
          receipt('BAD', quantity: '-1'),
        ),
        payloadHash(old),
        'Xato',
      ),
      throwsA(data.nasError('NAS_NUMBER')),
    );
    expect(await snapshot(), before);
    await data.sale(f);
    final after = await snapshot();
    await expectLater(
      f.nas.correctOperation(
        old['id'] as String,
        newCommand(f.db.identity, 'd', 'STOCK_RECEIPT', receipt('LATE')),
        payloadHash(old),
        'Kech',
      ),
      throwsA(data.nasError('NAS_STOCK_ORDER')),
    );
    expect(await snapshot(), after);
  });
  test('snapshot v3 restores audit chain custom types corrections and balances exactly', () async {
    final f = await data.fixture(), target = await helpers.emptyFixture();
    addTearDown(f.db.close);
    addTearDown(target.db.close);
    final type = await f.nas.saveOperationType({
      'name': 'Boshqa xarajat',
      'base_kind': 'MANUAL',
    });
    await f.nas.postManual({
      ...manual('S1', '50'),
      'operation_type_id': type['id'],
      'operation_type_version': type['version'],
    });
    final old = (await f.nas.entries()).single;
    await f.nas.correctManual(
      'S1',
      {
        ...manual('S2', '75'),
        'operation_type_id': type['id'],
        'operation_type_version': type['version'],
      },
      payloadHash(old),
      'Tekshirildi',
    );
    final snap = await f.nas.exportSnapshot();
    expect(snap['version'], 3);
    await target.nas.importSnapshot(snap);
    expect(
      await target.nas.activity.exportRecords(),
      await f.nas.activity.exportRecords(),
    );
    expect(
      await target.db.records('operation_types'),
      await f.db.records('operation_types'),
    );
    expect(await target.nas.entries(), await f.nas.entries());
  });
  test('forged audit chain is rejected atomically even after envelope checksum is recomputed', () async {
    final f = await data.fixture(), target = await helpers.emptyFixture();
    addTearDown(f.db.close);
    addTearDown(target.db.close);
    await f.nas.postManual(manual('A', '5'));
    final snap = await f.nas.exportSnapshot();
    snap['activity'][0]['event']['title'] = 'O‘zgartirildi';
    reseal(snap);
    await expectLater(
      target.nas.importSnapshot(snap),
      throwsA(data.nasError('NAS_ACTIVITY')),
    );
    expect(await target.nas.entries(), isEmpty);
    expect(await target.nas.policies(), isEmpty);
    expect(await target.nas.activity.events(), isEmpty);
  });
  test('old v1 and v2 backups keep their journal and expose source history without inventing edit events', () async {
    final f = await data.fixture();
    addTearDown(f.db.close);
    await f.nas.postManual(manual('OLD', '12'));
    for (final version in [1, 2]) {
      final target = await helpers.emptyFixture();
      addTearDown(target.db.close);
      final snap = jsonDecode(jsonEncode(await f.nas.exportSnapshot())) as Json;
      snap['version'] = version;
      snap.remove('activity');
      snap.remove('operation_types');
      if (version == 1) snap.remove('operation_history');
      reseal(snap);
      await target.nas.importSnapshot(snap);
      expect(await target.nas.entries(), await f.nas.entries());
      final history = await target.nas.history();
      expect(history.single['legacy'], isTrue);
      expect(history.single['object_id'], 'OLD');
    }
  });
  test(
    'closed periods and stale document snapshots prevent corrections',
    () async {
      final f = await data.fixture();
      addTearDown(f.db.close);
      await f.nas.postManual(manual('LOCK', '12'));
      final old = (await f.nas.entries()).single;
      await expectLater(
        f.nas.correctManual('LOCK', manual('BAD', '15'), 'stale', 'Xato'),
        throwsA(data.nasError('NAS_EDIT_CHANGED')),
      );
      final p = await f.nas.periodClosePreview('2025-02');
      await f.nas.closeMonth(
        '2025-02',
        'MC',
        'Tekshirildi',
        expectedSeal: p['seal'] as String,
        reviewed: true,
      );
      await expectLater(
        f.nas.correctManual(
          'LOCK',
          manual('NEW', '15'),
          payloadHash(old),
          'Xato',
        ),
        throwsA(data.nasError('NAS_CLOSED_SOURCE')),
      );
      expect(
        (await f.nas.activity.events()).where((e) => e['action'] == 'CLOSE'),
        hasLength(1),
      );
    },
  );
}
