part of 'nas_store.dart';

class _CorrectionPreview implements Exception {
  _CorrectionPreview(this.entry);
  final Json entry;
}

extension NasWorkspace on NasStore {
  Future<void> _checkCorrectionStock(String kind, Json payload) async {
    if (!{'STOCK_ADJUSTMENT', 'STOCK_VALUATION'}.contains(kind)) return;
    final stocks = await db.records('stocks');
    for (final item in payload['items'] as List) {
      final stock = stocks
          .where(
            (s) =>
                s['warehouse_id'] == payload['warehouse_id'] &&
                s['product_id'] == item['product_id'],
          )
          .firstOrNull;
      if ((stock?['version'] ?? 0) != item['expected_version']) {
        nasFail('NAS_STOCK_ORDER');
      }
    }
  }

  Future<Json> _rebasedStockPayload(String kind, Json payload) async {
    final result = jsonDecode(jsonEncode(payload)) as Json;
    if ({'STOCK_ADJUSTMENT', 'STOCK_VALUATION'}.contains(kind)) {
      final stocks = await db.records('stocks');
      for (final item in result['items'] as List) {
        final stock = stocks
            .where(
              (s) =>
                  s['warehouse_id'] == result['warehouse_id'] &&
                  s['product_id'] == item['product_id'],
            )
            .firstOrNull;
        item['expected_version'] = stock?['version'] ?? 0;
      }
    }
    return result;
  }

  Future<Json> saveOperationType(
    Json value, {
    String? id,
    int? expectedVersion,
  }) => db.transaction(() async {
    final all = await db.records('operation_types');
    final old = id == null ? null : all.where((r) => r['id'] == id).firstOrNull;
    if (id != null && (old == null || old['version'] != expectedVersion)) {
      nasFail('NAS_EDIT_CHANGED');
    }
    final name = (value['name'] as String? ?? '').trim(),
        description = (value['description'] as String? ?? '').trim();
    if (name.isEmpty ||
        name.length > 120 ||
        description.length > 2000 ||
        !nasOperationBaseKinds.contains(value['base_kind'])) {
      nasFail('NAS_TYPE');
    }
    if (all.any(
      (r) =>
          r['id'] != id &&
          (r['name'] as String).trim().toLowerCase() == name.toLowerCase(),
    )) {
      nasFail('NAS_TYPE_DUPLICATE');
    }
    if (old != null &&
        old['base_kind'] != value['base_kind'] &&
        (await entries()).any((e) => e['operation_type_id'] == id)) {
      nasFail('NAS_EDIT_USED');
    }
    final record = <String, dynamic>{
      'id': id ?? const Uuid().v4(),
      'name': name,
      'description': description,
      'base_kind': value['base_kind'],
      'version': (old?['version'] as int? ?? 0) + 1,
      'is_active': value['is_active'] != false,
    };
    await db.saveLocalRecord('operation_types', record);
    await activity.record(
      old == null ? 'CREATE' : 'EDIT',
      'operation_types',
      record['id'] as String,
      name,
      before: old,
      after: record,
    );
    return record;
  });

  Future<void> updateCatalog(
    String resource,
    String id,
    Json values,
    int expectedVersion,
  ) => db.transaction(() async {
    const fields = {
      'branches': {'name', 'is_active'},
      'warehouses': {'name', 'branch_id', 'is_active'},
      'products': {
        'name',
        'sku',
        'unit',
        'inventory_account',
        'sale_price',
        'purchase_price',
        'is_active',
      },
      'accounts': {
        'name',
        'branch_id',
        'gl_account',
        'currency',
        'type',
        'is_active',
      },
      'customers': {'name', 'phone', 'is_active'},
      'suppliers': {'name', 'phone', 'is_active'},
      'expense_categories': {'name', 'is_active'},
    };
    final allowed = fields[resource];
    if (allowed == null || values.keys.any((k) => !allowed.contains(k))) {
      nasFail('NAS_CATALOG');
    }
    final old = (await db.records(resource))
        .where((r) => r['id'] == id)
        .firstOrNull;
    if (old == null || (old['version'] ?? 1) != expectedVersion) {
      nasFail('NAS_EDIT_CHANGED');
    }
    final next = <String, dynamic>{
      ...old,
      ...values,
      'version': expectedVersion + 1,
    };
    final name = (next['name'] as String? ?? '').trim();
    if (name.isEmpty || name.length > 200) nasFail('NAS_CATALOG');
    next['name'] = name;
    if (next['is_active'] is! bool && next['is_active'] != null) {
      nasFail('NAS_CATALOG');
    }
    if ({'warehouses', 'accounts'}.contains(resource) &&
        next['branch_id'] != null &&
        !(await db.records('branches'))
            .any((r) => r['id'] == next['branch_id'])) {
      nasFail('NAS_CATALOG');
    }
    if (resource == 'products') {
      final code = inventoryAccount(next),
          unit = (next['unit'] as String? ?? 'dona').trim();
      if (unit.isEmpty || unit.length > 20) nasFail('NAS_CATALOG');
      minor(next['sale_price'] ?? '0');
      minor(next['purchase_price'] ?? '0');
      next['unit'] = unit;
      next['inventory_account'] = code;
      final used =
          (await db.records('stocks')).any((s) => s['product_id'] == id) ||
          (await entries()).any(
            (e) => entryLines(e).any((l) => l['product_id'] == id),
          );
      if (used &&
          (code != inventoryAccount(old) || unit != (old['unit'] ?? 'dona'))) {
        nasFail('NAS_EDIT_USED');
      }
    }
    if (resource == 'accounts') {
      final code =
          next['gl_account'] as String? ??
          (next['type'] == 'BANK' ? '5110' : '5010');
      final currency = (next['currency'] as String? ?? 'UZS')
          .trim()
          .toUpperCase();
      if (!isCash(code) ||
          catalog.accounts(
                catalog.data['supported_until'] as String,
              )[code]?['postable'] !=
              true) {
        nasFail('NAS_ACCOUNT');
      }
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
          (isForeignCash(code) ? currency == 'UZS' : currency != 'UZS')) {
        nasFail('NAS_FX_ANALYTIC');
      }
      next['currency'] = currency;
      next['gl_account'] = code;
      next['type'] = {'5010', '5020'}.contains(code) ? 'CASH' : 'BANK';
      final used = (await entries()).any(
        (e) => entryLines(e).any((l) => l['cash_account_id'] == id),
      );
      if (used &&
          (code !=
                  (old['gl_account'] ??
                      (old['type'] == 'BANK' ? '5110' : '5010')) ||
              currency != (old['currency'] ?? 'UZS') ||
              next['type'] != old['type'])) {
        nasFail('NAS_EDIT_USED');
      }
    }
    await db.saveLocalRecord(resource, next);
    await activity.record('EDIT', resource, id, name, before: old, after: next);
  });

  Future<Json> _correctionSource(
    String id,
    String expectedHash,
    String kind,
  ) async {
    final source = (await entries()).where((e) => e['id'] == id).firstOrNull;
    if (source == null || payloadHash(source) != expectedHash) {
      nasFail('NAS_EDIT_CHANGED');
    }
    if (source['kind'] != 'NORMAL' ||
        source['origin_kind'] != kind ||
        !nasOperationBaseKinds.contains(kind)) {
      nasFail('NAS_EDIT_DOCUMENT');
    }
    return source;
  }

  Future<Json> correctionProposal(
    String id,
    String kind,
    Json payload,
    String expectedHash,
  ) async {
    try {
      await db.transaction(() async {
        await _correctionSource(id, expectedHash, kind);
        await _checkCorrectionStock(kind, payload);
        final a = payload['accounting'] as Json;
        await reverse(
          id,
          a['date'] as String,
          'Ko‘rib chiqish',
          'Tahrirni oldindan tekshirish',
        );
        throw _CorrectionPreview(
          await proposal(kind, await _rebasedStockPayload(kind, payload)),
        );
      });
    } on _CorrectionPreview catch (result) {
      return result.entry;
    }
  }

  Future<void> correctOperation(
    String id,
    Json command,
    String expectedHash,
    String reason,
  ) => db.transaction(() async {
    final kind = command['kind'] as String;
    final old = await _correctionSource(id, expectedHash, kind);
    if (reason.trim().isEmpty) nasFail('NAS_DOCUMENT');
    final a = command['payload']['accounting'] as Json;
    await _checkCorrectionStock(kind, command['payload'] as Json);
    await reverse(
      id,
      a['date'] as String,
      '${a['document']} / tuzatish',
      reason.trim(),
    );
    final copy = jsonDecode(jsonEncode(command)) as Json;
    copy['payload'] = await _rebasedStockPayload(kind, copy['payload'] as Json);
    copy['payload']['accounting']['correction_of'] = id;
    copy['payload']['accounting']['correction_reason'] = reason.trim();
    copy['payload_hash'] = payloadHash(copy['payload'] as Json);
    await execute(copy);
    final next = (await entries()).last;
    await activity.record(
      'EDIT',
      'journal',
      next['id'] as String,
      '${next['document']} · $reason',
      before: old,
      after: next,
    );
  });

  Future<void> correctManual(
    String id,
    Json value,
    String expectedHash,
    String reason,
  ) => db.transaction(() async {
    final old = await _correctionSource(id, expectedHash, 'MANUAL');
    if (reason.trim().isEmpty || value['kind'] != 'NORMAL') {
      nasFail('NAS_EDIT_DOCUMENT');
    }
    await reverse(
      id,
      value['date'] as String,
      '${value['document']} / tuzatish',
      reason.trim(),
    );
    await postManual({
      ...value,
      'correction_of': id,
      'correction_reason': reason.trim(),
    });
    final next = (await entries()).last;
    await activity.record(
      'EDIT',
      'journal',
      next['id'] as String,
      '${next['document']} · $reason',
      before: old,
      after: next,
    );
  });

  Future<List<Json>> history() async {
    final result = await activity.events();
    final journal = await entries();
    final journalIds = journal.map((e) => e['id']).toSet();
    final covered = result
        .where((e) => e['resource'] == 'journal')
        .map((e) => e['object_id'])
        .toSet();
    for (final entry in journal) {
      if (covered.contains(entry['id'])) continue;
      result.add({
        'id': 'legacy:${entry['id']}',
        'at': entry['posted_at'] ?? '${entry['date']}T00:00:00Z',
        'action': 'POST',
        'resource': 'journal',
        'object_id': entry['id'],
        'title': '${entry['document']} · ${entry['memo']}',
        'after': entry,
        'legacy': true,
      });
    }
    final known = result
        .where((e) => e['resource'] == 'drafts')
        .map((e) => e['object_id'])
        .toSet();
    for (final row in await db.outbox()) {
      if (covered.contains(row['id']) ||
          known.contains(row['id']) ||
          journalIds.contains(row['id'])) {
        continue;
      }
      final command = row['command'] as Json;
      result.add({
        'id': 'draft:${row['id']}',
        'at': command['client_created_at'],
        'action': 'CREATE',
        'resource': 'drafts',
        'object_id': row['id'],
        'title':
            'Qoralama · ${command['payload']['reason'] ?? command['payload']['description'] ?? command['kind']}',
        'after': {
          'status': row['status'],
          'replacement_id': row['replacement_id'],
        },
        'legacy': true,
      });
    }
    result.sort((a, b) => (b['at'] as String).compareTo(a['at'] as String));
    return result;
  }
}
