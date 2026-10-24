import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'command.dart';
import 'nas.dart';
import 'nas_operations.dart';
import 'store.dart';
import 'nas_activity.dart';
import 'nas_operation_type.dart';

part 'nas_workspace.dart';

class NasStore {
  NasStore(this.db, this.catalog);
  final OfflineStore db;
  final NasCatalog catalog;
  NasActivity get activity => NasActivity(db);

  Future<void> initialize() => db.transaction(() async {
    await activity.initialize();
    await db.customStatement(
      '''CREATE TABLE IF NOT EXISTS nas_entries(
      seq INTEGER PRIMARY KEY AUTOINCREMENT,id TEXT UNIQUE NOT NULL,
      request_hash TEXT NOT NULL,payload TEXT NOT NULL,previous_hash TEXT NOT NULL,entry_hash TEXT NOT NULL)''',
    );
    await db.customStatement('''CREATE TABLE IF NOT EXISTS nas_policies(
      effective_from TEXT PRIMARY KEY,payload TEXT NOT NULL)''');
    await db.customStatement(
      '''CREATE TABLE IF NOT EXISTS nas_offbalance(
      seq INTEGER PRIMARY KEY AUTOINCREMENT,id TEXT UNIQUE NOT NULL,payload TEXT NOT NULL)''',
    );
    await db.customStatement(
      '''CREATE TABLE IF NOT EXISTS nas_periods(
      closed_through TEXT PRIMARY KEY,document TEXT NOT NULL,reason TEXT NOT NULL,entry_id TEXT,created_at TEXT NOT NULL)''',
    );
    for (final table in [
      'nas_entries',
      'nas_policies',
      'nas_offbalance',
      'nas_periods',
    ]) {
      for (final action in ['UPDATE', 'DELETE']) {
        await db.customStatement(
          "CREATE TRIGGER IF NOT EXISTS ${table}_${action.toLowerCase()} BEFORE $action ON $table BEGIN SELECT RAISE(ABORT,'NAS_IMMUTABLE'); END",
        );
      }
    }
  });

  Future<List<Json>> entries() async =>
      (await db
              .customSelect('SELECT payload FROM nas_entries ORDER BY seq')
              .get())
          .map((r) => jsonDecode(r.read<String>('payload')) as Json)
          .toList();
  Future<List<Json>> policies() async =>
      (await db
              .customSelect(
                'SELECT payload FROM nas_policies ORDER BY effective_from',
              )
              .get())
          .map((r) => jsonDecode(r.read<String>('payload')) as Json)
          .toList();
  Future<List<Json>> offbalance() async =>
      (await db
              .customSelect('SELECT payload FROM nas_offbalance ORDER BY seq')
              .get())
          .map((r) => jsonDecode(r.read<String>('payload')) as Json)
          .toList();
  Future<String?> get lockedThrough async =>
      (await db
              .customSelect(
                'SELECT MAX(closed_through) AS closed FROM nas_periods',
              )
              .getSingle())
          .readNullable<String>('closed');
  Future<Map<String, List<Json>>> operationalCache() async => {
    for (final key in [
      'branches',
      'warehouses',
      'products',
      'accounts',
      'customers',
      'suppliers',
      'expense_categories',
      'operation_types',
      'stocks',
      'debts',
    ])
      key: await db.records(key),
  };

  Future<void> savePolicy(Json value) => db.transaction(() async {
    final policy = validatePolicy(value, catalog),
        date = policy['effective_from'] as String;
    final old = await policies(), journal = await entries();
    if (old.isNotEmpty &&
        (date.compareTo(old.last['effective_from'] as String) <= 0 ||
            policy['books_start'] != old.first['books_start'])) {
      nasFail('NAS_POLICY_RETROACTIVE');
    }
    if (journal.any((e) => (e['date'] as String).compareTo(date) >= 0)) {
      nasFail('NAS_POLICY_RETROACTIVE');
    }
    policy['approved_at'] = DateTime.now().toUtc().toIso8601String();
    await db.customStatement(
      'INSERT INTO nas_policies(effective_from,payload) VALUES(?,?)',
      [date, canonicalJson(policy)],
    );
    await activity.record(
      'POLICY',
      'policies',
      date,
      policy['organization'] as String,
      after: policy,
    );
  });

  Future<Json> proposal(String kind, Json payload, {String? id}) async =>
      NasOperationPlanner(
        catalog,
        await policies(),
        await entries(),
        await operationalCache(),
      ).plan(kind, payload, id ?? const Uuid().v4());

  Future<void> execute(Json command) => db.transaction(() async {
    final id = command['client_operation_id'] as String;
    final old = (await db.outbox()).where((r) => r['id'] == id).firstOrNull;
    if (old != null) {
      if (old['command']['payload_hash'] != command['payload_hash']) {
        nasFail('NAS_DUPLICATE');
      }
      if (old['status'] == 'APPLIED') return;
      // Previous guest drafts require a new preview, document and explicit confirmation.
      nasFail('NAS_LEGACY_DRAFT');
    }
    final entry = await proposal(
      command['kind'] as String,
      command['payload'] as Json,
      id: id,
    );
    final draftId =
        command['payload']['accounting']?['legacy_draft_id'] as String?;
    if (draftId != null) {
      final draft = (await db.outbox())
          .where((r) => r['id'] == draftId && r['status'] == 'PENDING')
          .firstOrNull;
      if (draft == null || draft['command']['kind'] != command['kind']) {
        nasFail('NAS_LEGACY_DRAFT');
      }
    }
    await _post(entry, generated: true);
    await db.enqueue(command);
    await db.markSending([command]);
    await db.applyResults(
      [command],
      [
        {
          'client_operation_id': id,
          'status': 'APPLIED',
          'receipt': {
            'journal_id': id,
            'local': true,
            'standard': 'BHMS-21/3593',
            'document': entry['document'],
          },
        },
      ],
    );
    if (draftId != null) {
      await db.customStatement(
        "UPDATE outbox SET status='RESOLVED',resolution=?,replacement_id=? WHERE id=? AND status='PENDING'",
        [
          'Yangi hujjat bilan ko‘rib chiqildi va BHMS jurnaliga o‘tkazildi',
          id,
          draftId,
        ],
      );
      await activity.record(
        'EDIT',
        'drafts',
        draftId,
        'Qoralama tasdiqlangan hujjat bilan almashtirildi',
        before: {'status': 'PENDING'},
        after: {
          'status': 'RESOLVED',
          'replacement_id': id,
          'document': entry['document'],
        },
      );
    }
  });

  Future<Set<String>> _managedInventoryCodes() async => {
    '2910',
    for (final stock in await db.records('stocks'))
      stock['inventory_account'] as String? ?? '2910',
  };

  Future<void> postManual(Json source) => db.transaction(() async {
    final entry = jsonDecode(jsonEncode(source)) as Json;
    entry.remove('stock_movements');
    entry.remove('reversal_of');
    entry.remove('tax');
    entry['origin_kind'] = 'MANUAL';
    final type = operationTypeMetadata(
      entry,
      'MANUAL',
      await db.records('operation_types'),
    );
    for (final key in [
      'operation_type_id',
      'operation_type_name',
      'operation_type_version',
    ]) {
      entry.remove(key);
    }
    entry.addAll(type);
    final policiesList = await policies();
    final policy = policyAt(policiesList, entry['date'] as String);
    entry['policy_from'] = policy['effective_from'];
    final managed = await _managedInventoryCodes();
    for (final l in entryLines(entry)) {
      if (managed.contains(l['account'])) {
        nasFail('NAS_STOCK_MANUAL');
      }
      if ({'4010', '6010'}.contains(l['account'])) {
        l['settlement_id'] ??= entry['id'];
        l['settlement_flow'] ??= l['account'] == '4010' ? '010' : '020';
      }
    }
    catalog.validateEntry(entry);
    await _post(entry, generated: false);
  });

  Future<void> _post(
    Json value, {
    required bool generated,
    bool restoring = false,
  }) async {
    final entry = jsonDecode(jsonEncode(value)) as Json;
    final requestContent = Map<String, dynamic>.from(entry)
      ..remove('posted_at');
    final requestHash = payloadHash(requestContent);
    final existing = await db
        .customSelect(
          'SELECT request_hash FROM nas_entries WHERE id=?',
          variables: [Variable(entry['id'] as String)],
        )
        .getSingleOrNull();
    if (existing != null) {
      if (existing.read<String>('request_hash') != requestHash) {
        nasFail('NAS_DUPLICATE');
      }
      return;
    }
    catalog.validateEntry(entry, generated: generated);
    final date = entry['date'] as String, lock = await lockedThrough;
    if (lock != null && date.compareTo(lock) <= 0) nasFail('NAS_LOCKED');
    final policy = policyAt(await policies(), date), previous = await entries();
    if (entry['correction_of'] != null &&
        (!previous.any((e) => e['id'] == entry['correction_of']) ||
            !previous.any((e) => e['reversal_of'] == entry['correction_of']))) {
      nasFail('NAS_EDIT_DOCUMENT');
    }
    if (entry['origin_kind'] == 'TAX_ASSESSMENT') {
      final tax = entry['tax'] as Json;
      final reversed = previous.map((e) => e['reversal_of']).toSet();
      if (previous.any(
        (e) =>
            e['origin_kind'] == 'TAX_ASSESSMENT' &&
            !reversed.contains(e['id']) &&
            e['tax']?['type'] == tax['type'] &&
            e['tax']?['period_from'] == tax['period_from'] &&
            e['tax']?['period_to'] == tax['period_to'],
      )) {
        nasFail('NAS_TAX_DUPLICATE');
      }
    }
    if (entry['kind'] == 'OPENING') {
      if (date != policy['books_start'] ||
          previous.any((e) => e['kind'] != 'OPENING')) {
        nasFail('NAS_OPENING_DATE');
      }
    }
    final managed = !generated
        ? await _managedInventoryCodes()
        : const <String>{};
    if (!generated &&
        entryLines(entry).any((l) => managed.contains(l['account']))) {
      nasFail('NAS_STOCK_MANUAL');
    }
    for (final l in entryLines(entry)) {
      final code = l['account'] as String;
      if (isCash(code)) {
        final cash = (await db.records('accounts'))
            .where((r) => r['id'] == l['cash_account_id'])
            .firstOrNull;
        final expected =
            cash?['gl_account'] ?? (cash?['type'] == 'BANK' ? '5110' : '5010');
        if (cash == null ||
            (!restoring && cash['is_active'] == false) ||
            code != expected) {
          nasFail('NAS_CASH_ANALYTIC');
        }
        if (isForeignCash(code) && cash['currency'] != l['currency']) {
          nasFail('NAS_FX_ANALYTIC');
        }
      }
      if ({'4010', '6010'}.contains(code)) {
        final parties = await db.records(
          code == '4010' ? 'customers' : 'suppliers',
        );
        if (!parties.any((p) => p['id'] == l['party_id'])) {
          nasFail('NAS_PARTY_ANALYTIC');
        }
      }
    }
    final moves = (entry['stock_movements'] as List? ?? []).cast<Json>();
    if (!restoring && moves.isNotEmpty) {
      final ledger = balances(previous, (_) => true);
      final projected = <String, BigInt>{};
      for (final e in previous) {
        for (final m in e['stock_movements'] as List? ?? []) {
          final code = m['inventory_account'] as String? ?? '2910';
          projected[code] =
              (projected[code] ?? BigInt.zero) +
              BigInt.parse(m['value_delta_minor'] as String);
        }
      }
      for (final code
          in moves
              .map((m) => m['inventory_account'] as String? ?? '2910')
              .toSet()) {
        if (!projected.containsKey(code) &&
            (ledger[code] ?? BigInt.zero) != BigInt.zero) {
          nasFail('NAS_INVENTORY_OPENING');
        }
      }
    }
    if (moves.isNotEmpty) {
      final products = await db.records('products');
      final expected = <String, BigInt>{}, actual = <String, BigInt>{};
      for (final move in moves) {
        final product = products
            .where((p) => p['id'] == move['product_id'])
            .firstOrNull;
        if (product == null) nasFail('NAS_CATALOG');
        final code = inventoryAccount(product),
            key = '$code:${move['stock_id']}';
        if (move['inventory_account'] != null &&
            move['inventory_account'] != code) {
          nasFail('NAS_INVENTORY_CHANGED');
        }
        expected[key] =
            (expected[key] ?? BigInt.zero) +
            BigInt.parse(move['value_delta_minor'] as String);
      }
      for (final line in entryLines(
        entry,
      ).where((l) => inventoryAccounts.containsKey(l['account']))) {
        if (line['stock_id'] == null) nasFail('NAS_INVENTORY_CHANGED');
        final key = '${line['account']}:${line['stock_id']}';
        actual[key] = (actual[key] ?? BigInt.zero) + signedLine(line);
      }
      if ({...expected.keys, ...actual.keys}.any(
        (k) => (expected[k] ?? BigInt.zero) != (actual[k] ?? BigInt.zero),
      )) {
        nasFail('NAS_INVENTORY_CHANGED');
      }
    }
    for (final move in moves) {
      final subsequent = previous.where(
        (e) =>
            (e['date'] as String).compareTo(date) > 0 &&
            (e['stock_movements'] as List? ?? []).any(
              (m) => m['stock_id'] == move['stock_id'],
            ),
      );
      if (subsequent.isNotEmpty) nasFail('NAS_STOCK_DATE');
      await _stockMove(move);
    }
    final next = [...previous, entry];
    _checkCashHistory(next);
    if (!restoring) validateLedgerHistoryChange(previous, next, entry);
    final debts = NasReports(
      catalog,
      next,
      await policies(),
    ).debtBalances('2026-12-31');
    if (debts.any((d) => BigInt.parse(d['minor'] as String).isNegative)) {
      nasFail('NAS_OVERPAYMENT');
    }
    entry['posted_at'] = restoring
        ? entry['posted_at']
        : DateTime.now().toUtc().toIso8601String();
    final last = await db
        .customSelect(
          'SELECT entry_hash FROM nas_entries ORDER BY seq DESC LIMIT 1',
        )
        .getSingleOrNull();
    final prevHash = last?.read<String>('entry_hash') ?? '';
    final hash = payloadHash({'previous_hash': prevHash, 'entry': entry});
    await db.customStatement(
      'INSERT INTO nas_entries(id,request_hash,payload,previous_hash,entry_hash) VALUES(?,?,?,?,?)',
      [entry['id'], requestHash, canonicalJson(entry), prevHash, hash],
    );
    await _refreshBalances([...previous, entry]);
    if (!restoring) {
      await activity.record(
        entry['origin_kind'] == 'REVERSAL' ? 'REVERSE' : 'POST',
        'journal',
        entry['id'] as String,
        '${entry['document']} · ${entry['memo']}',
        after: entry,
      );
    }
  }

  void _checkCashHistory(List<Json> journal) {
    final ordered =
        [
          for (var i = 0; i < journal.length; i++)
            {'index': i, 'entry': journal[i]},
        ]..sort((a, b) {
          final cmp = (a['entry'] as Json)['date'].toString().compareTo(
            (b['entry'] as Json)['date'].toString(),
          );
          return cmp != 0
              ? cmp
              : (a['index'] as int).compareTo(b['index'] as int);
        });
    final amounts = <String, BigInt>{};
    for (final record in ordered) {
      // Check at document boundary: a split payment and receipt can share one document.
      for (final l in entryLines(
        record['entry'] as Json,
      ).where((l) => isCash(l['account'] as String))) {
        final id = l['cash_account_id'] as String;
        amounts[id] = (amounts[id] ?? BigInt.zero) + signedLine(l);
      }
      if (amounts.values.any((v) => v.isNegative)) {
        nasFail('NAS_INSUFFICIENT_CASH');
      }
    }
  }

  Future<void> _stockMove(Json move) async {
    final product = (await db.records('products'))
        .where((p) => p['id'] == move['product_id'])
        .firstOrNull;
    if (product == null) nasFail('NAS_CATALOG');
    final code = inventoryAccount(product);
    if (move['inventory_account'] != null &&
        move['inventory_account'] != code) {
      nasFail('NAS_INVENTORY_CHANGED');
    }
    final previous = (await db.records('stocks'))
        .where((s) => s['id'] == move['stock_id'])
        .firstOrNull;
    final version = previous?['version'] ?? 0;
    if (previous?['inventory_account'] != null &&
        previous!['inventory_account'] != code) {
      nasFail('NAS_INVENTORY_CHANGED');
    }
    if (move['expected_version'] != null &&
        move['expected_version'] != version) {
      nasFail('NAS_STOCK_ORDER');
    }
    final q =
        scaled(previous?['quantity'] as String? ?? '0', 6) +
        scaled(move['quantity_delta'] as String, 6, signed: true);
    final value =
        minor(previous?['value'] ?? '0') +
        BigInt.parse(move['value_delta_minor'] as String);
    final cost =
        minor(previous?['cost_value'] ?? previous?['value'] ?? '0') +
        BigInt.parse(
          (move['cost_delta_minor'] ?? move['value_delta_minor']) as String,
        );
    if (q.isNegative ||
        value.isNegative ||
        cost.isNegative ||
        value > cost ||
        (q == BigInt.zero && (value != BigInt.zero || cost != BigInt.zero))) {
      nasFail('NAS_INSUFFICIENT_STOCK');
    }
    final avg = q == BigInt.zero
        ? BigInt.zero
        : roundRatio(value * BigInt.from(10).pow(12), q);
    await db.saveLocalRecord('stocks', {
      'id': move['stock_id'],
      'warehouse_id': move['warehouse_id'],
      'product_id': move['product_id'],
      'inventory_account': code,
      'quantity': decimalText(q, 6),
      'value': decimalText(value),
      'cost_value': decimalText(cost),
      'stock_value': decimalText(value),
      'average_cost': decimalText(avg, 8),
      'version': (version as int) + 1,
    });
  }

  Future<void> _refreshBalances(List<Json> journal) async {
    final cash = <String, BigInt>{};
    for (final e in journal) {
      for (final l in entryLines(
        e,
      ).where((l) => isCash(l['account'] as String))) {
        final id = l['cash_account_id'] as String;
        cash[id] = (cash[id] ?? BigInt.zero) + signedLine(l);
      }
    }
    for (final account in await db.records('accounts')) {
      await db.saveLocalRecord('accounts', {
        ...account,
        'current_balance': decimalText(cash[account['id']] ?? BigInt.zero),
      });
    }
    await db.customStatement("DELETE FROM cache WHERE resource='debts'");
    for (final debt in NasReports(
      catalog,
      journal,
      await policies(),
    ).debtBalances('2026-12-31')) {
      await db.saveLocalRecord('debts', debt);
    }
  }

  Future<void> reverse(
    String entryId,
    String date,
    String document,
    String reason,
  ) => db.transaction(() async {
    final journal = await entries(),
        source = journal.where((e) => e['id'] == entryId).firstOrNull;
    if (source == null ||
        source['kind'] == 'CLOSING' ||
        source['kind'] == 'REVERSAL' ||
        source['reversal_of'] != null ||
        journal.any((e) => e['reversal_of'] == entryId)) {
      nasFail('NAS_REVERSED');
    }
    if (date.compareTo(source['date'] as String) < 0) nasFail('NAS_DATE');
    final closed = await lockedThrough;
    if (closed != null && (source['date'] as String).compareTo(closed) <= 0) {
      nasFail('NAS_CLOSED_SOURCE');
    }
    final ids = (source['stock_movements'] as List? ?? [])
        .map((m) => m['stock_id'])
        .toSet();
    final index = journal.indexOf(source);
    if (source['origin_kind'] == 'TAX_ASSESSMENT') {
      final reversedIds = journal.map((e) => e['reversal_of']).toSet();
      if (journal
          .skip(index + 1)
          .any(
            (e) =>
                e['origin_kind'] == 'TAX_ASSESSMENT' &&
                e['tax']?['type'] == source['tax']['type'] &&
                !reversedIds.contains(e['id']),
          )) {
        nasFail('NAS_TAX_PERIOD');
      }
    }
    final laterQuantity = <String, BigInt>{}, laterValue = <String, BigInt>{};
    for (final e in journal.skip(index + 1)) {
      for (final raw in e['stock_movements'] as List? ?? []) {
        final key = raw['stock_id'] as String;
        if (!ids.contains(key)) continue;
        laterQuantity[key] =
            (laterQuantity[key] ?? BigInt.zero) +
            scaled(raw['quantity_delta'] as String, 6, signed: true);
        laterValue[key] =
            (laterValue[key] ?? BigInt.zero) +
            BigInt.parse(raw['value_delta_minor'] as String);
      }
    }
    if (laterQuantity.values.any((v) => v != BigInt.zero) ||
        laterValue.values.any((v) => v != BigInt.zero)) {
      nasFail('NAS_STOCK_ORDER');
    }
    final reversed = <String, dynamic>{
      ...source,
      'id': const Uuid().v4(),
      'date': date,
      'document': document,
      'memo': reason,
      'kind': source['kind'] == 'QUANTITY' ? 'QUANTITY' : 'REVERSAL',
      'origin_kind': 'REVERSAL',
      'reversal_of': entryId,
      'lines': [
        for (final l in entryLines(source))
          {...l, 'debit': l['credit'], 'credit': l['debit']},
      ],
      if (source['stock_movements'] != null)
        'stock_movements': [
          for (final raw in source['stock_movements'] as List)
            {
              ...raw as Json,
              'expected_version': null,
              'quantity_delta': decimalText(
                -scaled(raw['quantity_delta'] as String, 6, signed: true),
                6,
              ),
              'value_delta_minor': (-BigInt.parse(
                raw['value_delta_minor'] as String,
              )).toString(),
              'cost_delta_minor': (-BigInt.parse(
                (raw['cost_delta_minor'] ?? raw['value_delta_minor']) as String,
              )).toString(),
            },
        ],
    };
    reversed.remove('posted_at');
    if (source['tax'] != null) {
      reversed['tax'] = {...source['tax'] as Json, 'reversal': true};
      final type = source['tax']['type'];
      if ({'VAT', 'PROFIT', 'TURNOVER'}.contains(type)) {
        var liability = BigInt.zero, advance = BigInt.zero;
        for (final e in [
          ...journal.where((e) => (e['date'] as String).compareTo(date) <= 0),
          reversed,
        ]) {
          for (final l in entryLines(e).where((l) => l['tax_type'] == type)) {
            if (l['account'] == '6410') liability += signedLine(l);
            if (l['account'] == '4410') advance += signedLine(l);
          }
        }
        void reclassify(BigInt amount) {
          entryLines(reversed).add({
            'account': '4410',
            'debit': decimalText(amount),
            'credit': '0',
            'tax_type': type,
            'tax_origin': 'REVERSAL_RECLASS',
          });
          entryLines(reversed).add({
            'account': '6410',
            'debit': '0',
            'credit': decimalText(amount),
            'tax_type': type,
            'tax_origin': 'REVERSAL_RECLASS',
          });
        }

        if (liability > BigInt.zero) {
          reclassify(liability);
          advance += liability;
        }
        if (advance < BigInt.zero) {
          final amount = -advance;
          entryLines(reversed).add({
            'account': '4410',
            'debit': decimalText(amount),
            'credit': '0',
            'tax_type': type,
            'tax_origin': 'REVERSAL_RECLASS',
          });
          entryLines(reversed).add({
            'account': '6410',
            'debit': '0',
            'credit': decimalText(amount),
            'tax_type': type,
            'tax_origin': 'REVERSAL_RECLASS',
          });
        }
      }
    }
    await _post(reversed, generated: true);
  });

  String _monthEnd(String month) {
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(month)) nasFail('NAS_PERIOD_FUTURE');
    final y = int.parse(month.substring(0, 4)),
        m = int.parse(month.substring(5));
    if (m < 1 || m > 12) nasFail('NAS_PERIOD_FUTURE');
    if (m == 12) nasFail('NAS_PERIOD_YEAR');
    final end = DateTime(y, m + 1, 0).toIso8601String().substring(0, 10);
    if (end.compareTo(DateTime.now().toIso8601String().substring(0, 10)) >= 0) {
      nasFail('NAS_PERIOD_FUTURE');
    }
    catalog.requireDate(end);
    return end;
  }

  Future<Json> periodClosePreview(String month) => db.transaction(() async {
    final to = _monthEnd(month), lock = await lockedThrough;
    if (lock != null && to.compareTo(lock) <= 0) nasFail('NAS_LOCKED');
    final journal = await entries(), policyList = await policies();
    final booksStart =
        policyList.firstOrNull?['books_start'] as String? ?? '$month-01';
    final from = booksStart.compareTo('$month-01') > 0
        ? booksStart
        : '$month-01';
    if (from.compareTo(to) > 0) nasFail('NAS_DATE');
    policyAt(policyList, from);
    policyAt(policyList, to);
    final queue = await db.outbox();
    final pending = queue.where((r) {
      if (!{
        'PENDING',
        'SENDING',
        'CONFLICT',
        'REJECTED',
      }.contains(r['status'])) {
        return false;
      }
      final date = r['command']?['payload']?['accounting']?['date'] as String?;
      return date == null || date.compareTo(to) <= 0;
    }).length;
    final reports = NasReports(catalog, journal, policyList);
    final report = reports.make(from, to);
    final entry = reports.closingEntry(
      int.parse(month.substring(0, 4)),
      'period-preview',
      'Oldindan nazorat',
      'Oy natijasini yopish',
      through: to,
      reformEquity: false,
    );
    final checks = report['checks'] as Json;
    final blockers = _closeBlockers(journal, report, queue, to);
    final seal = payloadHash({
      'journal': journal,
      'policies': policyList,
      'offbalance': await offbalance(),
      'queue': queue,
      'lock': lock,
      'month': month,
    });
    return {
      'month': month,
      'from': from,
      'to': to,
      'entry': entry,
      'checks': checks,
      'warnings': report['warnings'],
      'pending': pending,
      'blockers': blockers,
      'seal': seal,
    };
  });

  List<String> _closeBlockers(
    List<Json> journal,
    Json report,
    List<Json> queue,
    String to,
  ) => [
    if (queue.any((r) {
      if (!{
        'PENDING',
        'SENDING',
        'CONFLICT',
        'REJECTED',
      }.contains(r['status'])) {
        return false;
      }
      final date = r['command']?['payload']?['accounting']?['date'] as String?;
      return date == null || date.compareTo(to) <= 0;
    }))
      'NAS_PERIOD_PENDING',
    if ((report['checks'] as Json).values.any((v) => v != '0'))
      'NAS_UNBALANCED',
    if ((report['ledger_issues'] as List? ?? []).isNotEmpty)
      'NAS_LEDGER_HISTORY',
    if (balances(
      journal,
      (e) => (e['date'] as String).compareTo(to) <= 0,
    ).entries.any(
      (e) =>
          {'2510', '2610', '9210', '9220'}.contains(e.key) &&
          e.value != BigInt.zero,
    ))
      'NAS_UNALLOCATED',
  ];

  Future<void> closeMonth(
    String month,
    String document,
    String reason, {
    required String expectedSeal,
    required bool reviewed,
  }) => db.transaction(() async {
    if (!reviewed) nasFail('NAS_PERIOD_REVIEW');
    if (document.trim().isEmpty || reason.trim().isEmpty) {
      nasFail('NAS_DOCUMENT');
    }
    final preview = await periodClosePreview(month);
    if (preview['seal'] != expectedSeal) nasFail('NAS_PERIOD_CHANGED');
    if ((preview['blockers'] as List).isNotEmpty) {
      nasFail(preview['blockers'][0] as String);
    }
    final entry = {
      ...preview['entry'] as Json,
      'id': const Uuid().v4(),
      'document': document,
      'memo': reason,
      'reviewed_manual_modules': true,
    };
    if (entryLines(entry).isNotEmpty) await _post(entry, generated: true);
    await db.customStatement(
      'INSERT INTO nas_periods(closed_through,document,reason,entry_id,created_at) VALUES(?,?,?,?,?)',
      [
        preview['to'],
        document,
        '$reason\nAmortizatsiya, ish haqi, soliq va xarajat taqsimoti hisobchi tomonidan tekshirildi.',
        entryLines(entry).isEmpty ? null : entry['id'],
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    await activity.record(
      'CLOSE',
      'periods',
      preview['to'] as String,
      document,
      after: {
        'closed_through': preview['to'],
        'document': document,
        'reason': reason,
        'entry_id': entryLines(entry).isEmpty ? null : entry['id'],
      },
    );
  });

  Future<void> closeYear(int year, String document, String reason) =>
      db.transaction(() async {
        if (year >= DateTime.now().year) nasFail('NAS_CLOSE_FUTURE');
        final date = '$year-12-31';
        catalog.requireDate(date);
        final lock = await lockedThrough;
        if (lock != null && date.compareTo(lock) <= 0) nasFail('NAS_LOCKED');
        if (document.trim().isEmpty || reason.trim().isEmpty) {
          nasFail('NAS_DOCUMENT');
        }
        final journal = await entries(), policyList = await policies();
        policyAt(policyList, date);
        final report = NasReports(
          catalog,
          journal,
          policyList,
        ).make('$year-01-01', date);
        final blockers = _closeBlockers(
          journal,
          report,
          await db.outbox(),
          date,
        );
        if (blockers.isNotEmpty) nasFail(blockers.first);
        final closing = NasReports(
          catalog,
          journal,
          policyList,
        ).closingEntry(year, const Uuid().v4(), document, reason);
        if (entryLines(closing).isNotEmpty) {
          await _post(closing, generated: true);
        }
        await db.customStatement(
          'INSERT INTO nas_periods(closed_through,document,reason,entry_id,created_at) VALUES(?,?,?,?,?)',
          [
            date,
            document,
            reason,
            entryLines(closing).isEmpty ? null : closing['id'],
            DateTime.now().toUtc().toIso8601String(),
          ],
        );
        await activity.record(
          'CLOSE',
          'periods',
          date,
          document,
          after: {
            'closed_through': date,
            'document': document,
            'reason': reason,
            'entry_id': entryLines(closing).isEmpty ? null : closing['id'],
          },
        );
      });

  Future<void> postOffbalance(Json value, {bool restoring = false}) =>
      db.transaction(() async {
        final item = jsonDecode(jsonEncode(value)) as Json;
        final date = item['date'] as String, code = item['account'] as String;
        if (catalog.accounts(date)[code]?['kind'] != 'BT' ||
            (item['document'] as String? ?? '').trim().isEmpty ||
            (item['memo'] as String? ?? '').trim().isEmpty) {
          nasFail('NAS_DOCUMENT');
        }
        policyAt(await policies(), date);
        final lock = await lockedThrough;
        if (lock != null && date.compareTo(lock) <= 0) nasFail('NAS_LOCKED');
        final delta = scaled(item['amount'] as String, 2, signed: true);
        if (delta == BigInt.zero) nasFail('NAS_NUMBER');
        final old = await offbalance();
        var balance = BigInt.zero;
        final ordered = [
          ...old,
          item,
        ]..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
        for (final row in ordered.where((r) => r['account'] == code)) {
          balance += scaled(row['amount'] as String, 2, signed: true);
          if (balance.isNegative) nasFail('NAS_NUMBER');
        }
        item['posted_at'] ??= DateTime.now().toUtc().toIso8601String();
        await db.customStatement(
          'INSERT INTO nas_offbalance(id,payload) VALUES(?,?)',
          [item['id'], canonicalJson(item)],
        );
        if (!restoring) {
          await activity.record(
            'OFFBALANCE',
            'offbalance',
            item['id'] as String,
            '${item['document']} · ${item['memo']}',
            after: item,
          );
        }
      });

  Future<Json> reports(String from, String to) async => db.transaction(
    () async =>
        NasReports(catalog, await entries(), await policies()).make(from, to),
  );

  Future<Json> exportSnapshot() => db.transaction(() async {
    final chain = await db
        .customSelect(
          'SELECT seq,payload,previous_hash,entry_hash FROM nas_entries ORDER BY seq',
        )
        .get();
    var previous = '';
    final rows = <Json>[];
    for (final row in chain) {
      final entry = jsonDecode(row.read<String>('payload')) as Json;
      final hash = payloadHash({'previous_hash': previous, 'entry': entry});
      if (previous != row.read<String>('previous_hash') ||
          hash != row.read<String>('entry_hash')) {
        nasFail('NAS_EXPORT');
      }
      rows.add({'entry': entry, 'previous_hash': previous, 'entry_hash': hash});
      previous = hash;
    }
    final result = <String, dynamic>{
      'format': 'AI-BUXGALTER-NAS',
      'version': 3,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'catalog_hash': payloadHash(catalog.data),
      'policies': await policies(),
      'journal': rows,
      'offbalance': await offbalance(),
      'periods':
          (await db
                  .customSelect(
                    'SELECT * FROM nas_periods ORDER BY closed_through',
                  )
                  .get())
              .map((r) => r.data)
              .toList(),
      'catalogs': {
        for (final key in [
          'branches',
          'warehouses',
          'products',
          'accounts',
          'customers',
          'suppliers',
          'expense_categories',
        ])
          key: await db.records(key),
      },
      'operation_types': await db.records('operation_types'),
      'activity': await activity.exportRecords(),
      'legacy_drafts': (await db.outbox())
          .where((r) => r['status'] == 'PENDING')
          .map((r) => r['command'])
          .toList(),
      'operation_history': [
        for (final row in (await db.outbox()).reversed)
          {
            'command': row['command'],
            'status': row['status'],
            'receipt': row['receipt'],
            'error_code': row['error_code'],
            'resolution': row['resolution'],
            'replacement_id': row['replacement_id'],
          },
      ],
    };
    return {...result, 'checksum': payloadHash(result)};
  });

  Future<void> importSnapshot(Json snapshot) => db.transaction(() async {
    final content = Map<String, dynamic>.from(snapshot)..remove('checksum');
    if (snapshot['format'] != 'AI-BUXGALTER-NAS' ||
        !{1, 2, 3}.contains(snapshot['version']) ||
        snapshot['checksum'] != payloadHash(content) ||
        snapshot['catalog_hash'] != payloadHash(catalog.data)) {
      nasFail('NAS_EXPORT');
    }
    if ((await entries()).isNotEmpty ||
        (await policies()).isNotEmpty ||
        (await offbalance()).isNotEmpty ||
        (await db.outbox()).isNotEmpty ||
        (await db.records('operation_types')).isNotEmpty ||
        (await activity.events()).isNotEmpty) {
      nasFail('NAS_IMPORT_EMPTY');
    }
    for (final key in [
      'branches',
      'warehouses',
      'products',
      'accounts',
      'customers',
      'suppliers',
      'expense_categories',
    ]) {
      if ((await db.records(key)).isNotEmpty) nasFail('NAS_IMPORT_EMPTY');
      for (final item in (snapshot['catalogs'][key] as List).cast<Json>()) {
        await db.saveLocalRecord(key, item);
      }
    }
    if (snapshot['version'] == 3) {
      final names = <String>{}, ids = <String>{};
      for (final type in (snapshot['operation_types'] as List).cast<Json>()) {
        final name = (type['name'] as String? ?? '').trim();
        if (name.isEmpty ||
            name.length > 120 ||
            !names.add(name.toLowerCase()) ||
            type['id'] is! String ||
            !ids.add(type['id'] as String) ||
            !nasOperationBaseKinds.contains(type['base_kind']) ||
            type['version'] is! int ||
            (type['version'] as int) < 1 ||
            type['is_active'] is! bool ||
            (type['description'] as String? ?? '').length > 2000) {
          nasFail('NAS_TYPE');
        }
        await db.saveLocalRecord('operation_types', type);
      }
    }
    for (final policy in (snapshot['policies'] as List).cast<Json>()) {
      validatePolicy(policy, catalog);
      await db.customStatement(
        'INSERT INTO nas_policies(effective_from,payload) VALUES(?,?)',
        [policy['effective_from'], canonicalJson(policy)],
      );
    }
    var previous = '';
    for (final raw in snapshot['journal'] as List) {
      final e = raw['entry'] as Json;
      final hash = payloadHash({'previous_hash': previous, 'entry': e});
      if (raw['previous_hash'] != previous || raw['entry_hash'] != hash) {
        nasFail('NAS_EXPORT');
      }
      final original = jsonDecode(jsonEncode(e)) as Json;
      if (original['reversal_of'] != null &&
          !(await entries()).any((x) => x['id'] == original['reversal_of'])) {
        nasFail('NAS_EXPORT');
      }
      await _post(original, generated: true, restoring: true);
      previous = hash;
    }
    for (final row in (snapshot['offbalance'] as List).cast<Json>()) {
      await postOffbalance(row, restoring: true);
    }
    for (final row in (snapshot['periods'] as List).cast<Json>()) {
      catalog.requireDate(row['closed_through'] as String);
      await db.customStatement(
        'INSERT INTO nas_periods(closed_through,document,reason,entry_id,created_at) VALUES(?,?,?,?,?)',
        [
          row['closed_through'],
          row['document'],
          row['reason'],
          row['entry_id'],
          row['created_at'],
        ],
      );
    }
    final history = (snapshot['version'] as int) >= 2
        ? (snapshot['operation_history'] as List).cast<Json>()
        : [
            for (final draft
                in (snapshot['legacy_drafts'] as List? ?? []).cast<Json>())
              <String, dynamic>{'command': draft, 'status': 'PENDING'},
          ];
    for (final row in history) {
      final draft = row['command'] as Json;
      if (draft['payload_hash'] != payloadHash(draft['payload'] as Json) ||
          !{
            'PENDING',
            'SENDING',
            'APPLIED',
            'CONFLICT',
            'REJECTED',
            'BLOCKED',
            'RESOLVED',
          }.contains(row['status']) ||
          (draft['client_operation_id'] as String? ?? '').isEmpty) {
        nasFail('NAS_EXPORT');
      }
      // Rebind to the local identity; a draft never changes balances during restore.
      final command = newCommand(
        db.identity,
        'imported-draft',
        draft['kind'] as String,
        draft['payload'] as Json,
        dependsOn: (draft['depends_on'] as List? ?? []).cast<String>(),
      )..['client_operation_id'] = draft['client_operation_id'];
      command['client_created_at'] =
          draft['client_created_at'] ?? command['client_created_at'];
      await db.enqueue(command);
      await db.customStatement(
        'UPDATE outbox SET status=?,receipt=?,error_code=?,resolution=?,replacement_id=? WHERE id=?',
        [
          row['status'] == 'SENDING' ? 'PENDING' : row['status'],
          row['receipt'] == null ? null : canonicalJson(row['receipt']),
          row['error_code'],
          row['resolution'],
          row['replacement_id'],
          command['client_operation_id'],
        ],
      );
    }
    if (snapshot['version'] == 3) {
      await activity.restore((snapshot['activity'] as List).cast<Json>());
    }
  });
}
