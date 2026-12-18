import 'nas.dart';

/// Reports actual journal lines; no correspondence is inferred for compound entries.
class NasAccountAnalysis {
  NasAccountAnalysis(this.catalog, this.entries);
  final NasCatalog catalog;
  final List<NasJson> entries;
  static const dimensions = {
    'party_id': 'Kontragent',
    'settlement_id': 'Hisob-kitob hujjati',
    'product_id': 'Mahsulot',
    'warehouse_id': 'Ombor',
    'cash_account_id': 'Pul hisobi',
    'branch_id': 'Bo‘lim / filial',
    'cost_center': 'Xarajat markazi',
    'employee_id': 'Xodim',
    'contract_id': 'Shartnoma',
    'tax_type': 'Soliq turi',
    'currency': 'Valyuta',
    // 1C (ВидыСубконтоХозрасчетные) asosida kengaytirilgan analitik o‘lchovlar
    'asset_id': 'Asosiy vosita / NMA',
    'cash_flow_item': 'Pul oqimi (DDS) moddasi',
    'cost_item': 'Xarajat moddasi',
    'deferred_expense_id': 'Kelgusi davr xarajati (RBP)',
    'expense_detail_id': 'Xarajat tafsiloti',
    'batch_id': 'Seriya / partiya',
    'activity_type': 'Faoliyat turi',
    'target_code': 'Maqsadli kod (KTsN)',
  };

  List<NasJson> accounts(String to) {
    catalog.requireDate(to);
    final result = {...catalog.accounts(to)};
    for (final e in entries.where(
      (e) => (e['date'] as String).compareTo(to) <= 0,
    )) {
      final historical = catalog.accounts(e['date'] as String);
      for (final l in entryLines(e)) {
        final code = l['account'] as String;
        if (!result.containsKey(code) && historical[code] != null) {
          result[code] = historical[code]!;
        }
      }
    }
    return result.values
        .where((a) => a['postable'] == true && a['kind'] != 'BT')
        .toList()
      ..sort((a, b) => (a['code'] as String).compareTo(b['code'] as String));
  }

  String _value(NasJson line, String dimension) =>
      line[dimension]?.toString() ?? '';
  List<String> values(String code, String to, String dimension) {
    if (!dimensions.containsKey(dimension)) nasFail('NAS_ANALYTIC');
    catalog.requireDate(to);
    final values = <String>{};
    for (final e in entries.where(
      (e) => (e['date'] as String).compareTo(to) <= 0,
    )) {
      for (final l in entryLines(e).where((l) => l['account'] == code)) {
        values.add(_value(l, dimension));
      }
    }
    return values.toList()..sort();
  }

  NasJson card(
    String code,
    String from,
    String to, {
    String? dimension,
    String? value,
  }) {
    catalog.requireDate(from);
    catalog.requireDate(to);
    if (from.compareTo(to) > 0) nasFail('NAS_DATE');
    final account = accounts(to).where((a) => a['code'] == code).firstOrNull;
    if (account == null) nasFail('NAS_ACCOUNT');
    if ((dimension != null && !dimensions.containsKey(dimension)) ||
        (value != null && dimension == null)) {
      nasFail('NAS_ANALYTIC');
    }
    final ordered =
        [
          for (var i = 0; i < entries.length; i++)
            {'entry': entries[i], 'order': i},
        ]..sort((a, b) {
          final cmp = ((a['entry'] as NasJson)['date'] as String).compareTo(
            (b['entry'] as NasJson)['date'] as String,
          );
          return cmp != 0
              ? cmp
              : (a['order'] as int).compareTo(b['order'] as int);
        });
    var opening = BigInt.zero, debit = BigInt.zero, credit = BigInt.zero;
    final movements = <NasJson>[];
    for (final record in ordered) {
      final e = record['entry'] as NasJson;
      if ((e['date'] as String).compareTo(to) > 0) continue;
      final ls = entryLines(e);
      for (var i = 0; i < ls.length; i++) {
        final l = ls[i];
        if (l['account'] != code ||
            (value != null && _value(l, dimension!) != value)) {
          continue;
        }
        if (openingAt(e, from)) {
          opening += signedLine(l);
          continue;
        }
        debit += minor(l['debit']);
        credit += minor(l['credit']);
        movements.add({
          'entry_id': e['id'],
          'line_index': i,
          'date': e['date'],
          'document': e['document'],
          'memo': e['memo'],
          'kind': e['kind'],
          'debit_minor': minor(l['debit']).toString(),
          'credit_minor': minor(l['credit']).toString(),
          'change_minor': signedLine(l).toString(),
          'analytics': {
            for (final d in dimensions.keys)
              if (l[d] != null) d: l[d],
          },
          if (e['reversal_of'] != null) 'reversal_of': e['reversal_of'],
        });
      }
    }
    var balance = opening;
    for (final m in movements) {
      balance += BigInt.parse(m['change_minor'] as String);
      m['balance_minor'] = balance.toString();
      m['balance_debit_minor'] = (balance.isNegative ? BigInt.zero : balance)
          .toString();
      m['balance_credit_minor'] = (balance.isNegative ? -balance : BigInt.zero)
          .toString();
    }
    return {
      'account': code,
      'name': account['name'],
      'from': from,
      'to': to,
      'dimension': dimension,
      'value': value,
      'movements': movements,
      'opening_minor': opening.toString(),
      'debit_minor': debit.toString(),
      'credit_minor': credit.toString(),
      'closing_minor': balance.toString(),
      'opening_debit_minor': (opening.isNegative ? BigInt.zero : opening)
          .toString(),
      'opening_credit_minor': (opening.isNegative ? -opening : BigInt.zero)
          .toString(),
      'closing_debit_minor': (balance.isNegative ? BigInt.zero : balance)
          .toString(),
      'closing_credit_minor': (balance.isNegative ? -balance : BigInt.zero)
          .toString(),
    };
  }

  List<NasJson> turnover(
    String code,
    String from,
    String to,
    String dimension,
  ) => [
    for (final value in values(code, to, dimension))
      {
        ...card(code, from, to, dimension: dimension, value: value)
          ..remove('movements'),
        'value': value,
      },
  ];
}
