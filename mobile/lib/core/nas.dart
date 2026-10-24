// National accounting rules. Pure Dart: no network, Flutter, database or doubles.
part 'nas_health.dart';

typedef NasJson = Map<String, dynamic>;

Never nasFail(String code) => throw FormatException(code);

BigInt scaled(String text, int places, {bool signed = false}) {
  final expression = signed
      ? '^-?[0-9]{1,24}(?:\\.[0-9]{1,$places})?\$'
      : '^[0-9]{1,24}(?:\\.[0-9]{1,$places})?\$';
  if (!RegExp(expression).hasMatch(text)) nasFail('NAS_NUMBER');
  final negative = text.startsWith('-');
  final parts = (negative ? text.substring(1) : text).split('.');
  final result =
      BigInt.parse(parts[0]) * BigInt.from(10).pow(places) +
      BigInt.parse((parts.length == 2 ? parts[1] : '').padRight(places, '0'));
  return negative ? -result : result;
}

BigInt minor(Object? value) {
  if (value is! String) nasFail('NAS_NUMBER');
  return scaled(value, 2);
}

String decimalText(BigInt value, [int places = 2]) {
  final digits = value.abs().toString().padLeft(places + 1, '0');
  if (places == 0) return '${value.isNegative ? '-' : ''}$digits';
  return '${value.isNegative ? '-' : ''}${digits.substring(0, digits.length - places)}.${digits.substring(digits.length - places)}';
}

BigInt roundRatio(BigInt numerator, BigInt denominator) {
  if (denominator <= BigInt.zero) nasFail('NAS_NUMBER');
  final absolute = numerator.abs();
  final result = (absolute + denominator ~/ BigInt.two) ~/ denominator;
  return numerator.isNegative ? -result : result;
}

String nasDate(String value) {
  final parsed = DateTime.tryParse(value);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) ||
      parsed == null ||
      parsed.toIso8601String().substring(0, 10) != value) {
    nasFail('NAS_DATE');
  }
  return value;
}

String dayBefore(String date) =>
    DateTime.parse(nasDate(date))
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);

bool isCash(String code) =>
    {'50', '51', '52', '55', '56', '57'}.contains(code.substring(0, 2));
bool isForeignCash(String code) => {'5020', '5210', '5220'}.contains(code);
const inventoryAccounts = {
  '1010': 'Xomashyo va materiallar',
  '2810': 'Ombordagi tayyor mahsulot',
  '2910': 'Ombordagi tovarlar',
};

String inventoryAccount(NasJson product) {
  final code = product['inventory_account'] as String? ?? '2910';
  if (!inventoryAccounts.containsKey(code)) nasFail('NAS_INVENTORY_ACCOUNT');
  return code;
}

// Largest remainders preserve the invoice total exactly, including one tiyin.
List<BigInt> allocateMinor(BigInt total, List<BigInt> weights) {
  if (total > weights.fold(BigInt.zero, (a, b) => a + b)) {
    nasFail('NAS_NUMBER');
  }
  return apportionMinor(total, weights);
}

// Acquisition costs can exceed the goods price; allocation still preserves cents.
List<BigInt> apportionMinor(BigInt total, List<BigInt> weights) {
  final sum = weights.fold(BigInt.zero, (a, b) => a + b);
  if (weights.isEmpty ||
      weights.any((v) => v.isNegative) ||
      sum <= BigInt.zero ||
      total.isNegative) {
    nasFail('NAS_NUMBER');
  }
  final result = [for (final w in weights) total * w ~/ sum];
  final order = List.generate(weights.length, (i) => i)
    ..sort((a, b) {
      final cmp = (total * weights[b] % sum).compareTo(
        total * weights[a] % sum,
      );
      return cmp != 0 ? cmp : a.compareTo(b);
    });
  final left = (total - result.fold(BigInt.zero, (a, b) => a + b)).toInt();
  for (var i = 0; i < left; i++) {
    result[order[i]] += BigInt.one;
  }
  return result;
}

class NasPurchaseAmounts {
  NasPurchaseAmounts(
    this.goods, {
    required this.discount,
    required this.acquisition,
  }) {
    final total = goods.fold(BigInt.zero, (a, b) => a + b);
    if (goods.isEmpty ||
        goods.any((v) => v <= BigInt.zero) ||
        discount.isNegative ||
        acquisition.isNegative ||
        discount >= total) {
      nasFail('NAS_PURCHASE_COST');
    }
    final reductions = allocateMinor(discount, goods);
    final discounted = [
      for (var i = 0; i < goods.length; i++) goods[i] - reductions[i],
    ];
    final additions = apportionMinor(acquisition, discounted);
    invoiceLines = [
      for (var i = 0; i < goods.length; i++) discounted[i] + additions[i],
    ];
  }
  factory NasPurchaseAmounts.payload(NasJson payload) => NasPurchaseAmounts(
    [
      for (final item in (payload['items'] as List).cast<NasJson>())
        roundRatio(
          scaled(item['quantity'] as String, 6) *
              scaled(item['unit_cost'] as String, 8),
          BigInt.from(10).pow(12),
        ),
    ],
    discount: minor(payload['purchase_discount_amount'] ?? '0'),
    acquisition: minor(payload['acquisition_cost_amount'] ?? '0'),
  );
  final List<BigInt> goods;
  final BigInt discount, acquisition;
  late final List<BigInt> invoiceLines;
  BigInt get goodsGross => goods.fold(BigInt.zero, (a, b) => a + b);
  BigInt get gross => goodsGross - discount + acquisition;
}

bool selects(String selector, String code) => selector.endsWith('00')
    ? code.length == 4 && code.startsWith(selector.substring(0, 2))
    : selector == code;

const cashFlowRows = {
  '010',
  '020',
  '030',
  '040',
  '060',
  '070',
  '080',
  '090',
  '110',
  '120',
  '130',
  '140',
  '150',
  '160',
  '170',
  '190',
  '200',
};
const fxReceiptRows = {'261', '262', '263', '264'};
const fxPaymentRows = {'271', '272', '273'};
const equityRows = {
  '020',
  '030',
  '040',
  '050',
  '060',
  '070',
  '080',
  '090',
  '100',
};

class NasCatalog {
  NasCatalog(this.data);
  final NasJson data;
  void requireDate(String date) {
    nasDate(date);
    if (date.compareTo('2025-01-01') < 0 ||
        date.compareTo(data['supported_until'] as String) > 0) {
      nasFail('NAS_STANDARD_DATE');
    }
  }

  Map<String, NasJson> accounts(String date) {
    requireDate(date);
    final version = (data['chart_versions'] as List).cast<NasJson>().firstWhere(
      (v) =>
          date.compareTo(v['effective_from'] as String) >= 0 &&
          date.compareTo(v['effective_to'] as String) <= 0,
    );
    return {
      for (final a in (version['accounts'] as List).cast<NasJson>())
        a['code'] as String: a,
    };
  }

  List<NasJson> form(String type) =>
      (data['reports'][type] as List).cast<NasJson>();

  void validateEntry(NasJson entry, {bool generated = false}) {
    final date = entry['date'] as String? ?? '';
    final chart = accounts(date);
    if ((entry['id'] as String? ?? '').isEmpty ||
        (entry['document'] as String? ?? '').trim().isEmpty ||
        (entry['memo'] as String? ?? '').trim().isEmpty ||
        (entry['document'] as String).length > 120 ||
        (entry['memo'] as String).length > 2000) {
      nasFail('NAS_DOCUMENT');
    }
    final kind = entry['kind'] ?? 'NORMAL';
    if (!{
          'NORMAL',
          'OPENING',
          'CLOSING',
          'REVERSAL',
          'QUANTITY',
        }.contains(kind) ||
        (!generated && {'CLOSING', 'REVERSAL', 'QUANTITY'}.contains(kind))) {
      nasFail('NAS_RESERVED_KIND');
    }
    final lines = (entry['lines'] as List? ?? []).cast<NasJson>();
    if (kind == 'QUANTITY') {
      final moves = (entry['stock_movements'] as List? ?? []).cast<NasJson>();
      if (!generated ||
          lines.isNotEmpty ||
          moves.isEmpty ||
          moves.any(
            (m) =>
                BigInt.parse(m['value_delta_minor'] as String) != BigInt.zero,
          )) {
        nasFail('NAS_LINES');
      }
      return;
    }
    if (lines.length < 2 || lines.length > 500) nasFail('NAS_LINES');
    var debit = BigInt.zero, credit = BigInt.zero, internal = 0;
    for (final line in lines) {
      final code = line['account'] as String? ?? '';
      final account = chart[code];
      if (account == null ||
          account['postable'] != true ||
          account['kind'] == 'BT') {
        nasFail('NAS_ACCOUNT');
      }
      final dr = minor(line['debit']), cr = minor(line['credit']);
      if ((dr == BigInt.zero) == (cr == BigInt.zero)) nasFail('NAS_LINE_SIDE');
      if (!generated && code == '9910') nasFail('NAS_RESERVED_KIND');
      if (kind == 'OPENING' && account['kind'] == 'T') {
        nasFail('NAS_OPENING_TRANSIT');
      }
      if (line['profit_row'] != null &&
          !(code == '9690' && line['profit_row'] == '190')) {
        nasFail('NAS_ANALYTIC');
      }
      debit += dr;
      credit += cr;
      if (isCash(code)) {
        if (isForeignCash(code)) {
          final currency = line['currency'] as String? ?? '';
          if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency) || currency == 'UZS') {
            nasFail('NAS_FX_ANALYTIC');
          }
          final original = scaled(line['foreign_amount'] as String? ?? '', 6);
          if (line['cash_flow'] == 'FX') {
            if (original != BigInt.zero) nasFail('NAS_FX_ANALYTIC');
          } else {
            final rate = scaled(line['exchange_rate'] as String? ?? '', 8);
            if (original == BigInt.zero ||
                rate == BigInt.zero ||
                roundRatio(original * rate, BigInt.from(10).pow(12)) !=
                    (dr - cr).abs()) {
              nasFail('NAS_FX_ANALYTIC');
            }
          }
        }
        if ((line['cash_account_id'] as String? ?? '').isEmpty) {
          nasFail('NAS_CASH_ANALYTIC');
        }
        if (kind != 'OPENING') {
          final flow = line['cash_flow'];
          if (!cashFlowRows.contains(flow) &&
              !{'INTERNAL', 'FX'}.contains(flow)) {
            nasFail('NAS_CASH_FLOW');
          }
          if (flow == 'INTERNAL') internal++;
          if (flow == 'FX' && !isForeignCash(code)) nasFail('NAS_CASH_FLOW');
        }
        if (isForeignCash(code) &&
            kind != 'OPENING' &&
            line['cash_flow'] != 'FX') {
          final expected = dr > BigInt.zero ? fxReceiptRows : fxPaymentRows;
          final fxRow = line['fx_row'];
          // A reversal retains the original classification but changes its sign.
          if (!(kind == 'REVERSAL'
                  ? {...fxReceiptRows, ...fxPaymentRows}
                  : expected)
              .contains(fxRow)) {
            nasFail('NAS_FX_ANALYTIC');
          }
        }
      } else if (line['cash_flow'] != null) {
        nasFail('NAS_CASH_FLOW');
      }
      if ({'4010', '6010'}.contains(code) &&
          ((line['party_id'] as String? ?? '').isEmpty ||
              (line['settlement_id'] as String? ?? '').isEmpty)) {
        nasFail('NAS_PARTY_ANALYTIC');
      }
      if (line['due_date'] != null) nasDate(line['due_date'] as String);
    }
    if (debit == BigInt.zero || debit != credit) nasFail('NAS_UNBALANCED');
    if (internal > 0 &&
        (internal != lines.length ||
            lines.fold<BigInt>(
                  BigInt.zero,
                  (n, l) => n + minor(l['debit']) - minor(l['credit']),
                ) !=
                BigInt.zero)) {
      nasFail('NAS_INTERNAL_TRANSFER');
    }
    if (entry['equity_row'] != null &&
        !equityRows.contains(entry['equity_row'])) {
      nasFail('NAS_ANALYTIC');
    }
    if (kind != 'OPENING' && kind != 'CLOSING') {
      final reason = entry['equity_row'] as String? ?? '100';
      const allowed = {
        '020': {'83', '84'},
        '030': {'85'},
        '040': {'84'},
        '050': {'85', '87'},
        '060': {'87'},
        '070': {'85'},
        '080': {'88', '89'},
        '090': {'87'},
      };
      for (final l in lines) {
        final prefix = (l['account'] as String).substring(0, 2);
        if ({'83', '84', '85', '86', '87', '88', '89'}.contains(prefix) &&
            reason != '100' &&
            !(allowed[reason] ?? {}).contains(prefix)) {
          nasFail('NAS_ANALYTIC');
        }
      }
    }
  }
}

NasJson validatePolicy(NasJson source, NasCatalog catalog) {
  final policy = Map<String, dynamic>.from(source);
  final date = policy['effective_from'] as String? ?? '';
  catalog.requireDate(date);
  final start = nasDate(policy['books_start'] as String? ?? '');
  catalog.requireDate(start);
  if (start.compareTo(date) > 0 ||
      !{'TURNOVER', 'PROFIT'}.contains(policy['regime']) ||
      policy['vat_registered'] is! bool ||
      policy['inventory_method'] != 'AVECO' ||
      !{'SMALL', 'GENERAL'}.contains(policy['reporting_class'])) {
    nasFail('NAS_POLICY');
  }
  for (final field in ['organization', 'tax_basis', 'approved_by']) {
    if ((policy[field] as String? ?? '').trim().isEmpty) nasFail('NAS_POLICY');
  }
  for (final field in ['vat_rate', 'profit_rate', 'turnover_rate']) {
    final rate = scaled(policy[field] as String? ?? '', 4);
    if (rate > BigInt.from(1000000)) nasFail('NAS_POLICY');
  }
  return policy;
}

NasJson policyAt(List<NasJson> policies, String date) {
  final eligible =
      policies
          .where((p) => (p['effective_from'] as String).compareTo(date) <= 0)
          .toList()
        ..sort(
          (a, b) => (a['effective_from'] as String).compareTo(
            b['effective_from'] as String,
          ),
        );
  if (eligible.isEmpty) nasFail('NAS_POLICY_REQUIRED');
  return eligible.last;
}

NasJson splitVat(
  BigInt gross,
  String mode,
  NasJson policy, {
  bool purchase = false,
  bool deductible = false,
}) {
  if (!{'NONE', 'STANDARD', 'ZERO', 'EXEMPT'}.contains(mode)) {
    nasFail('NAS_VAT_MODE');
  }
  if (!purchase && policy['vat_registered'] != true && mode != 'NONE') {
    nasFail('NAS_VAT_MODE');
  }
  final rate = mode == 'STANDARD'
      ? scaled(policy['vat_rate'] as String, 4)
      : BigInt.zero;
  final vat = roundRatio(gross * rate, BigInt.from(1000000) + rate);
  if (deductible &&
      (!purchase || policy['vat_registered'] != true || mode != 'STANDARD')) {
    nasFail('NAS_VAT_DEDUCTION');
  }
  return {
    'gross_minor': gross.toString(),
    'vat_minor': vat.toString(),
    'base_minor': (gross - vat).toString(),
    'deductible_minor': (deductible ? vat : BigInt.zero).toString(),
    'mode': mode,
    'rate': mode == 'STANDARD' ? policy['vat_rate'] : '0',
  };
}

BigInt signedLine(NasJson line) => minor(line['debit']) - minor(line['credit']);
List<NasJson> entryLines(NasJson e) => (e['lines'] as List).cast<NasJson>();

/// Derive the primary totals from journal lines, including historical documents.
NasJson? costFormationSummary(NasJson entry) {
  if (entry['reversal_of'] != null) return null;
  final kind = entry['origin_kind'];
  final lines = entryLines(entry);
  BigInt sum(bool Function(NasJson) include) =>
      lines.where(include).fold(BigInt.zero, (n, l) => n + signedLine(l));
  if (kind == 'STOCK_RECEIPT') {
    final cost = sum((l) => inventoryAccounts.containsKey(l['account']));
    final vat = sum((l) => l['account'] == '4410' && l['tax_type'] == 'VAT');
    return {
      'kind': kind,
      'gross_minor': (cost + vat).toString(),
      'deductible_vat_minor': vat.toString(),
      'inventory_cost_minor': cost.toString(),
    };
  }
  if (kind == 'SALE') {
    final revenue = -sum((l) => selects('9000', l['account'] as String));
    final cost = sum((l) => selects('9100', l['account'] as String));
    final vat = -sum((l) => l['account'] == '6410' && l['tax_type'] == 'VAT');
    return {
      'kind': kind,
      'gross_minor': (revenue + vat).toString(),
      'revenue_minor': revenue.toString(),
      'output_vat_minor': vat.toString(),
      'cost_minor': cost.toString(),
      'gross_profit_minor': (revenue - cost).toString(),
    };
  }
  return null;
}

bool openingAt(NasJson e, String start) =>
    (e['date'] as String).compareTo(start) < 0 ||
    (e['date'] == start && e['kind'] == 'OPENING');

Map<String, BigInt> balances(
  Iterable<NasJson> entries,
  bool Function(NasJson) include,
) {
  final result = <String, BigInt>{};
  for (final e in entries.where(include)) {
    for (final l in entryLines(e)) {
      final code = l['account'] as String;
      result[code] = (result[code] ?? BigInt.zero) + signedLine(l);
    }
  }
  return result;
}

BigInt selectedAmount(Map<String, BigInt> balances, String selector) => balances
    .entries
    .where((e) => selects(selector, e.key))
    .fold(BigInt.zero, (n, e) => n + e.value);

Map<String, BigInt> evaluateForm(
  List<NasJson> rows,
  Map<String, BigInt> amounts,
) {
  final result = <String, BigInt>{};
  final active = <String>{};
  BigInt row(String code) {
    if (result.containsKey(code)) return result[code]!;
    if (!active.add(code)) nasFail('NAS_FORMULA');
    final def = rows.where((r) => r['code'] == code).firstOrNull;
    if (def == null) nasFail('NAS_FORMULA');
    var value = BigInt.zero;
    for (final term in def['accounts'] as List? ?? []) {
      value +=
          selectedAmount(amounts, term[0] as String) *
          BigInt.from(term[1] as int);
    }
    for (final term in def['formula'] as List? ?? []) {
      value += row(term[0] as String) * BigInt.from(term[1] as int);
    }
    active.remove(code);
    return result[code] = value;
  }

  for (final r in rows) {
    row(r['code'] as String);
  }
  return result;
}

class NasReports {
  NasReports(this.catalog, this.entries, this.policies);
  final NasCatalog catalog;
  final List<NasJson> entries, policies;

  void range(String from, String to) {
    catalog.requireDate(from);
    catalog.requireDate(to);
    if (from.compareTo(to) > 0) nasFail('NAS_DATE');
  }

  Map<String, BigInt> profitValues(String from, String to) {
    final entriesInPeriod = entries
        .where(
          (e) =>
              !{'OPENING', 'CLOSING'}.contains(e['kind']) &&
              (e['date'] as String).compareTo(from) >= 0 &&
              (e['date'] as String).compareTo(to) <= 0,
        )
        .toList();
    final amounts = balances(entriesInPeriod, (_) => true);
    final rows = evaluateForm(catalog.form('profit'), amounts);
    final lease = entriesInPeriod.fold<BigInt>(
      BigInt.zero,
      (sum, e) =>
          sum +
          entryLines(e)
              .where((l) => l['profit_row'] == '190')
              .fold(BigInt.zero, (n, l) => n + signedLine(l)),
    );
    rows['190'] = lease;
    rows['210'] = rows['210']! - lease;
    return rows;
  }

  BigInt unclosedProfit(Map<String, BigInt> amounts) => amounts.entries
      .where((e) => e.key.compareTo('9000') >= 0)
      .fold(BigInt.zero, (n, e) => n - e.value);

  Map<String, BigInt> balanceValues(String date, {String? opening}) {
    final amounts = balances(
      entries,
      (e) => opening != null
          ? openingAt(e, opening)
          : (e['date'] as String).compareTo(date) <= 0,
    );
    final adjusted = Map<String, BigInt>.from(amounts);
    adjusted['8710'] =
        (adjusted['8710'] ?? BigInt.zero) - unclosedProfit(amounts);
    return evaluateForm(catalog.form('balance'), adjusted);
  }

  List<NasJson> trial(String from, String to) {
    range(from, to);
    final opening = balances(entries, (e) => openingAt(e, from));
    final closing = balances(
      entries,
      (e) => (e['date'] as String).compareTo(to) <= 0,
    );
    final dr = <String, BigInt>{}, cr = <String, BigInt>{};
    for (final e in entries.where(
      (e) => !openingAt(e, from) && (e['date'] as String).compareTo(to) <= 0,
    )) {
      for (final l in entryLines(e)) {
        final code = l['account'] as String;
        dr[code] = (dr[code] ?? BigInt.zero) + minor(l['debit']);
        cr[code] = (cr[code] ?? BigInt.zero) + minor(l['credit']);
      }
    }
    final codes = {
      ...opening.keys,
      ...closing.keys,
      ...dr.keys,
      ...cr.keys,
    }.toList()..sort();
    return [
      for (final code in codes)
        {
          'code': code,
          'name': catalog.accounts(to)[code]?['name'] ?? code,
          'opening_minor': (opening[code] ?? BigInt.zero).toString(),
          'debit_minor': (dr[code] ?? BigInt.zero).toString(),
          'credit_minor': (cr[code] ?? BigInt.zero).toString(),
          'closing_minor': (closing[code] ?? BigInt.zero).toString(),
        },
    ];
  }

  List<NasJson> debtBalances(String to, {String? opening}) {
    final settlements = <String, NasJson>{};
    for (final e in entries.where(
      (e) => opening != null
          ? openingAt(e, opening)
          : (e['date'] as String).compareTo(to) <= 0,
    )) {
      for (final l in entryLines(
        e,
      ).where((l) => {'4010', '6010'}.contains(l['account']))) {
        final key = '${l['account']}:${l['settlement_id']}';
        final previous = settlements[key];
        if (previous != null && previous['party_id'] != l['party_id']) {
          nasFail('NAS_PARTY_ANALYTIC');
        }
        final change =
            signedLine(l) * (l['account'] == '6010' ? -BigInt.one : BigInt.one);
        settlements[key] = {
          'id': key,
          'settlement_id': l['settlement_id'],
          'party_id': l['party_id'],
          'type': l['account'] == '4010' ? 'RECEIVABLE' : 'PAYABLE',
          'due_date': l['due_date'] ?? previous?['due_date'],
          'minor':
              ((previous == null
                          ? BigInt.zero
                          : BigInt.parse(previous['minor'] as String)) +
                      change)
                  .toString(),
          'document': previous?['document'] ?? e['document'],
          'settlement_flow':
              l['settlement_flow'] ?? previous?['settlement_flow'],
        };
      }
    }
    return [
      for (final d in settlements.values)
        if (BigInt.parse(d['minor'] as String) != BigInt.zero)
          {
            ...d,
            'remaining_amount': decimalText(BigInt.parse(d['minor'] as String)),
            'overdue':
                d['due_date'] != null &&
                (d['due_date'] as String).compareTo(to) < 0 &&
                BigInt.parse(d['minor'] as String) > BigInt.zero,
          },
    ];
  }

  NasJson make(String from, String to) {
    range(from, to);
    final policy = policyAt(policies, to), warnings = <String>[];
    final ledgerIssues = ledgerHistoryIssues(entries, through: to);
    for (final issue in ledgerIssues.take(10)) {
      final explanation = switch (issue['kind']) {
        'DEBT' => 'qarz paydo bo‘lishidan oldingi to‘lov yoki ortiqcha qoplash bor; bo‘nak hisobini tekshiring',
        'FX_UNITS' =>
          'asl valyuta miqdori manfiy; valyuta harakatini tekshiring',
        _ =>
          'valyuta miqdori nol, so‘m qiymati qolgan; kurs farqini tekshiring',
      };
      warnings.add('${issue['date']} · ${issue['document']}: $explanation.');
    }
    if (ledgerIssues.length > 10) {
      warnings.add(
        'Yana ${ledgerIssues.length - 10} ta tarixiy hisob nazorati bor.',
      );
    }
    final reversedIds = entries.map((e) => e['reversal_of']).toSet();
    if (entries.any(
      (e) =>
          e['origin_kind'] == 'TAX_ASSESSMENT' &&
          e['tax']?['type'] == 'TURNOVER' &&
          !reversedIds.contains(e['id']) &&
          (e['date'] as String).compareTo(to) <= 0 &&
          entryLines(e).any((l) => l['account'] == '9430'),
    )) {
      warnings.add(
        'Oldingi aylanmadan olinadigan soliq 9430da hisoblangan. 9820 va moliyaviy natijaning 260-satriga tasniflashni tekshiring; asl jurnal o‘zgartirilmadi.',
      );
    }
    final start = policy['books_start'] as String;
    if (from.compareTo(start) < 0) {
      warnings.add('Davr boshidagi ma’lumotlar to‘liq kiritilmagan.');
    }
    final priorFrom =
        '${int.parse(from.substring(0, 4)) - 1}${from.substring(4)}';
    // Clamp leap-day comparisons to the last valid day of the same prior-year month.
    final priorYear = int.parse(to.substring(0, 4)) - 1,
        month = int.parse(to.substring(5, 7)),
        day = int.parse(to.substring(8, 10));
    final priorLast = DateTime(priorYear, month + 1, 0).day;
    final priorTo = DateTime(
      priorYear,
      month,
      day > priorLast ? priorLast : day,
    ).toIso8601String().substring(0, 10);
    final priorAvailable =
        priorFrom.compareTo(start) >= 0 &&
        priorFrom.compareTo('2025-01-01') >= 0;
    if (!priorAvailable) {
      warnings.add(
        'O‘tgan yilning shu davri ma’lumotlari yo‘q; nol bilan almashtirilmadi.',
      );
    }
    final balanceStart = balanceValues(from, opening: from),
        balanceEnd = balanceValues(to);
    final profit = profitValues(from, to),
        priorProfit = priorAvailable ? profitValues(priorFrom, priorTo) : null;
    final debts = debtBalances(to);
    balanceEnd['211'] = debts
        .where((d) => d['type'] == 'RECEIVABLE' && d['overdue'] == true)
        .fold(BigInt.zero, (n, d) => n + BigInt.parse(d['minor'] as String));
    balanceEnd['602'] = debts
        .where((d) => d['type'] == 'PAYABLE' && d['overdue'] == true)
        .fold(BigInt.zero, (n, d) => n + BigInt.parse(d['minor'] as String));
    final openingDebts = debtBalances(dayBefore(from), opening: from);
    for (final spec in [('211', 'RECEIVABLE'), ('602', 'PAYABLE')]) {
      balanceStart[spec.$1] = openingDebts
          .where((d) => d['type'] == spec.$2 && d['overdue'] == true)
          .fold(BigInt.zero, (n, d) => n + BigInt.parse(d['minor'] as String));
    }
    if (debts.any((d) => BigInt.parse(d['minor'] as String).isNegative)) {
      warnings.add(
        'Manfiy kontragent qoldig‘i bor: bo‘nak hisobvaraqlariga qayta tasniflashni tekshiring.',
      );
    }
    final openingAmounts = balances(entries, (e) => openingAt(e, from));
    final closingAmounts = balances(
      entries,
      (e) => (e['date'] as String).compareTo(to) <= 0,
    );
    BigInt cash(Map<String, BigInt> amounts, {bool foreign = false}) => amounts
        .entries
        .where((e) => foreign ? isForeignCash(e.key) : isCash(e.key))
        .fold(BigInt.zero, (n, e) => n + e.value);
    final cf = {
      for (final r in catalog.form('cash_flow'))
        r['code'] as String: BigInt.zero,
    };
    final cfIncome = {for (final code in cashFlowRows) code: BigInt.zero};
    final cfExpense = {for (final code in cashFlowRows) code: BigInt.zero};
    final fx = {
      for (final r in catalog.form('fx_cash')) r['code'] as String: BigInt.zero,
    };
    for (final e in entries.where(
      (e) =>
          !openingAt(e, from) &&
          e['kind'] != 'CLOSING' &&
          (e['date'] as String).compareTo(to) <= 0,
    )) {
      for (final l in entryLines(
        e,
      ).where((l) => isCash(l['account'] as String))) {
        final tag = l['cash_flow'], amount = signedLine(l);
        if (cashFlowRows.contains(tag)) {
          cf[tag as String] = cf[tag]! + amount;
          // A correction cancels the original column; it is not a new opposite flow.
          final reversal = e['reversal_of'] != null;
          final receipt = reversal ? amount.isNegative : amount > BigInt.zero;
          final gross = reversal ? -amount.abs() : amount.abs();
          final column = receipt ? cfIncome : cfExpense;
          column[tag] = column[tag]! + gross;
        }
        if (tag == 'FX') cf['221'] = cf['221']! + amount;
        if (isForeignCash(l['account'] as String)) {
          if (tag == 'FX') {
            fx['280'] = fx['280']! + amount;
          } else if (fxReceiptRows.contains(l['fx_row'])) {
            fx[l['fx_row'] as String] = fx[l['fx_row']]! + amount;
          } else if (fxPaymentRows.contains(l['fx_row'])) {
            fx[l['fx_row'] as String] = fx[l['fx_row']]! - amount;
          }
        }
      }
    }
    BigInt sum(Map<String, BigInt> m, List<String> codes) =>
        codes.fold(BigInt.zero, (n, c) => n + m[c]!);
    cf['050'] = sum(cf, ['010', '020', '030', '040']);
    cf['100'] = sum(cf, ['060', '070', '080', '090']);
    cf['180'] = sum(cf, ['110', '120', '130', '140', '150', '160', '170']);
    cf['210'] = sum(cf, ['190', '200']);
    cf['220'] = sum(cf, ['050', '100', '180', '210']);
    cf['230'] = cash(openingAmounts);
    cf['240'] = cash(closingAmounts);
    fx['250'] = cash(openingAmounts, foreign: true);
    fx['260'] = sum(fx, fxReceiptRows.toList());
    fx['270'] = sum(fx, fxPaymentRows.toList());
    fx['290'] = cash(closingAmounts, foreign: true);
    final equityGroups = ['8300', '8400', '8500', '8700', '8600', '8800'];
    List<BigInt> equityBalance(Map<String, BigInt> amounts) => [
      for (final g in equityGroups)
        g == '8700'
            ? -selectedAmount(amounts, g) + unclosedProfit(amounts)
            : g == '8800'
            ? -selectedAmount(amounts, g) - selectedAmount(amounts, '8900')
            : -selectedAmount(amounts, g),
    ];
    final eq = <String, List<BigInt>>{
      for (final r in catalog.form('equity'))
        r['code'] as String: List.filled(6, BigInt.zero),
    };
    eq['010'] = equityBalance(openingAmounts);
    eq['110'] = equityBalance(closingAmounts);
    for (final e in entries.where(
      (e) =>
          !openingAt(e, from) &&
          e['kind'] != 'CLOSING' &&
          (e['date'] as String).compareTo(to) <= 0,
    )) {
      final reason = e['equity_row'] as String? ?? '100';
      for (final l in entryLines(e)) {
        final code = l['account'] as String;
        for (var i = 0; i < equityGroups.length; i++) {
          if (selects(equityGroups[i], code) ||
              (i == 5 && selects('8900', code))) {
            eq[reason]![i] -= signedLine(l);
          }
        }
      }
    }
    eq['060']![3] += profit['270']!;
    eq['120'] = [for (var i = 0; i < 6; i++) eq['110']![i] - eq['010']![i]];
    final equityDifference = [
      for (var i = 0; i < 6; i++)
        eq['110']![i] -
            eq['010']![i] -
            equityRows.fold(BigInt.zero, (n, r) => n + eq[r]![i]),
    ];
    final trialRows = trial(from, to);
    final drTotal = trialRows.fold(
      BigInt.zero,
      (n, r) => n + BigInt.parse(r['debit_minor'] as String),
    );
    final crTotal = trialRows.fold(
      BigInt.zero,
      (n, r) => n + BigInt.parse(r['credit_minor'] as String),
    );
    final inventoryByAccount = <String, BigInt>{'2910': BigInt.zero};
    for (final e in entries.where(
      (e) => (e['date'] as String).compareTo(to) <= 0,
    )) {
      for (final m in e['stock_movements'] as List? ?? []) {
        final code = m['inventory_account'] as String? ?? '2910';
        inventoryByAccount[code] =
            (inventoryByAccount[code] ?? BigInt.zero) +
            BigInt.parse(m['value_delta_minor'] as String);
      }
    }
    for (final code in ['1010', '2810']) {
      if (!inventoryByAccount.containsKey(code) &&
          (closingAmounts[code] ?? BigInt.zero) != BigInt.zero) {
        warnings.add(
          '$code qoldig‘i faqat bosh kitobda yuritilgan; miqdoriy ombor nusxasiga kirmaydi.',
        );
      }
    }
    final checks = <String, String>{
      'inventory_difference_minor': inventoryByAccount.entries
          .fold<BigInt>(
            BigInt.zero,
            (n, e) =>
                n + ((closingAmounts[e.key] ?? BigInt.zero) - e.value).abs(),
          )
          .toString(),
      'trial_difference_minor': (drTotal - crTotal).toString(),
      'balance_difference_minor': (balanceEnd['400']! - balanceEnd['780']!)
          .toString(),
      'opening_balance_difference_minor':
          (balanceStart['400']! - balanceStart['780']!).toString(),
      'cash_difference_minor':
          (cf['240']! - cf['230']! - cf['220']! - cf['221']!).toString(),
      'fx_difference_minor':
          (fx['290']! - fx['250']! - fx['260']! + fx['270']! - fx['280']!)
              .toString(),
      'equity_difference_minor': equityDifference
          .fold(BigInt.zero, (n, v) => n + v.abs())
          .toString(),
    };
    if (checks.values.any((v) => v != '0')) {
      warnings.add(
        'Hisobot nazoratlarida farq bor. Qayta tasniflash va provodkalarni tekshiring.',
      );
    }
    for (final code in ['2510', '2610', '9210', '9220', '9910']) {
      if ((closingAmounts[code] ?? BigInt.zero) != BigInt.zero) {
        warnings.add('$code hisobvarag‘i taqsimlanmagan/yopilmagan.');
      }
    }
    for (final key in ['stir', 'address', 'director', 'accountant', 'notes']) {
      if ((policy[key] as String? ?? '').trim().isEmpty) {
        warnings.add('Hisobot rekviziti/izohi to‘ldirilmagan: $key.');
      }
    }
    warnings.add(
      'Aksiyalar va tashkilotga bog‘liq bo‘lmagan muddati o‘tgan qarzlar izohi alohida tasdiqlanadi.',
    );
    List<NasJson> rows(
      String form,
      Map<String, BigInt> values, {
      Map<String, BigInt>? opening,
      Map<String, BigInt>? previous,
    }) => [
      for (final def in catalog.form(form))
        {
          ...def,
          'current_minor': (values[def['code']] ?? BigInt.zero).toString(),
          if (opening != null)
            'opening_minor': (opening[def['code']] ?? BigInt.zero).toString(),
          if (form == 'profit')
            'previous_minor': previous?[def['code']]?.toString(),
        },
    ];
    return {
      'standard': catalog.data['standard'],
      'report_regulation': '3567',
      'from': from,
      'to': to,
      'currency': 'UZS',
      'unit': 1000,
      'precision': 5,
      'ledger_issues': ledgerIssues,
      'prior_available': priorAvailable,
      'policy': policy,
      'balance': rows('balance', balanceEnd, opening: balanceStart),
      'profit': rows('profit', profit, previous: priorProfit),
      'cash_flow': [
        for (final row in rows('cash_flow', cf))
          {
            ...row,
            'income_minor':
                (cfIncome[row['code']] ??
                        (BigInt.parse(row['current_minor'] as String).isNegative
                            ? BigInt.zero
                            : BigInt.parse(row['current_minor'] as String)))
                    .toString(),
            'expense_minor':
                (cfExpense[row['code']] ??
                        (BigInt.parse(row['current_minor'] as String).isNegative
                            ? -BigInt.parse(row['current_minor'] as String)
                            : BigInt.zero))
                    .toString(),
          },
      ],
      'fx_cash': rows('fx_cash', fx),
      'equity': [
        for (final def in catalog.form('equity'))
          {
            ...def,
            'columns_minor': eq[def['code']]!.map((v) => v.toString()).toList(),
            'current_minor': eq[def['code']]!
                .fold(BigInt.zero, (n, v) => n + v)
                .toString(),
            'disclosure_required': {
              '130',
              '131',
              '132',
              '140',
              '150',
              '151',
              '152',
            }.contains(def['code']),
          },
      ],
      'trial': trialRows,
      'overdue_debts': debts.where((d) => d['overdue'] == true).toList(),
      'checks': checks,
      'warnings': warnings,
      'status': 'DRAFT_REQUIRES_REVIEW',
    };
  }

  NasJson closingEntry(
    int year,
    String id,
    String document,
    String memo, {
    String? through,
    bool reformEquity = true,
  }) {
    final date = through ?? '$year-12-31';
    catalog.requireDate(date);
    final chart = catalog.accounts(date),
        amounts = balances(
          entries,
          (e) => (e['date'] as String).compareTo(date) <= 0,
        );
    final lines = <NasJson>[];
    var result = BigInt.zero;
    for (final account in chart.values.where(
      (a) => a['postable'] == true && a['kind'] == 'T' && a['code'] != '9910',
    )) {
      final code = account['code'] as String,
          amount = amounts[code] ?? BigInt.zero;
      if (amount == BigInt.zero) continue;
      if ({'9210', '9220'}.contains(code)) nasFail('NAS_UNALLOCATED');
      result -= amount;
      lines.add({
        'account': code,
        'debit': decimalText(amount.isNegative ? -amount : BigInt.zero),
        'credit': decimalText(amount.isNegative ? BigInt.zero : amount),
      });
      lines.add({
        'account': '9910',
        'debit': decimalText(amount.isNegative ? BigInt.zero : amount),
        'credit': decimalText(amount.isNegative ? -amount : BigInt.zero),
      });
    }
    result -= (amounts['9910'] ?? BigInt.zero);
    if (reformEquity && result != BigInt.zero) {
      lines.add({
        'account': '9910',
        'debit': decimalText(result.isNegative ? BigInt.zero : result),
        'credit': decimalText(result.isNegative ? -result : BigInt.zero),
      });
      lines.add({
        'account': '8710',
        'debit': decimalText(result.isNegative ? -result : BigInt.zero),
        'credit': decimalText(result.isNegative ? BigInt.zero : result),
      });
    }
    return {
      'id': id,
      'date': date,
      'document': document,
      'memo': memo,
      'kind': 'CLOSING',
      'lines': lines,
      'year': year,
      if (!reformEquity) 'origin_kind': 'MONTH_CLOSE',
    };
  }
}

String nasErrorText(String code) =>
    const {
      'NAS_INVENTORY_ACCOUNT':
          'Mahsulot uchun 1010, 2810 yoki 2910 hisobini tanlang.',
      'NAS_INVENTORY_CHANGED': 'Mahsulotning ombor hisobi avvalgi harakatga mos emas. Kartochka va hujjatni tekshiring.',
      'NAS_INVENTORY_SALE': 'Material uchun boshqa aktivni realizatsiya qilish hujjati kerak. Ushbu sotuv shakli tovar va tayyor mahsulot uchun.',
      'NAS_PERIOD_FUTURE': 'Faqat tugagan oyni tanlang: YYYY-MM.',
      'NAS_PERIOD_YEAR': 'Dekabrni yopish uchun Yakunlangan yilni yopish amalidan foydalaning.',
      'NAS_PERIOD_REVIEW': 'Amortizatsiya, ish haqi, soliq va xarajat taqsimoti tekshirilganini tasdiqlang.',
      'NAS_LEDGER_HISTORY': 'Tarixiy qarz yoki valyuta hisobida xato bor. Hisobotdagi sana va hujjatni tekshiring.',
      'NAS_DEBT_DATE': 'Bu sana kesimida hujjat qarzi yetarli emas. To‘lov sanasini tekshiring; oldindan to‘lov bo‘lsa, bo‘nak hisobidan foydalaning.',
      'NAS_INSUFFICIENT_FX': 'Hisobda shuncha asl valyuta yo‘q. Valyuta miqdori va kursni tekshiring.',
      'NAS_FX_RESIDUAL': 'Valyuta miqdori nol bo‘lganda so‘m qiymati ham yopilishi kerak. Kurs farqini shu hujjatda yoki oldinroq alohida hisoblang.',
      'NAS_INVENTORY_OPENING': 'Bu hisobda faqat bosh kitobga kiritilgan qoldiq bor. Miqdoriy omborga o‘tishdan oldin qoldiqni hisobchi bilan moslashtiring.',
      'NAS_PURCHASE_COST': 'Xarid chegirmasi tovarlar jamidan kichik, qo‘shimcha xarajat esa manfiy bo‘lmasligi kerak.',
      'NAS_PERIOD_PENDING':
          'Ko‘rib chiqilmagan qoralamalar bor. Avval ularni tekshiring.',
      'NAS_PERIOD_CHANGED':
          'Nazoratdan keyin ma’lumotlar o‘zgardi. Davrni qayta tekshiring.',
      'NAS_EXPORT_SIZE': 'Fayl hajmi chegaradan oshdi. Tayyor fayl 64 MiB, zaxira mazmuni 48 MiBdan kichik bo‘lsin.',
      'NAS_FILE_PLATFORM': 'Tizim fayl oynasi ushbu qurilmada mavjud emas. Android ilovasida faylni saqlang yoki oching.',
      'NAS_BACKUP_INVALID': 'Zaxira fayli buzilgan yoki tekshiruvdan o‘tmadi. Boshqa nusxani tanlang; joriy hisob o‘zgartirilmadi.',
      'NAS_BACKUP_VERSION': 'Bu zaxira formati yoki versiyasi qo‘llanmaydi. Mos AI Buxgalter nusxasini tanlang.',
      'NAS_BACKUP_PASSWORD': 'Parol noto‘g‘ri yoki parolli fayl buzilgan. Parolni tekshiring yoki boshqa nusxani tanlang.',
      'NAS_BACKUP_PASSWORD_LENGTH':
          'Zaxira paroli kamida 8 belgi va 512 baytdan kichik bo‘lsin.',
      'NAS_BACKUP_DEVICE_KEY': 'Ichki nusxa kaliti mavjud emas. Alohida saqlangan parolli yoki JSON zaxirani tanlang.',
      'NAS_BACKUP_IO': 'Nusxani o‘qib yoki yozib bo‘lmadi. Bo‘sh xotira va tanlangan fayl/jildga ruxsatni tekshiring.',
      'NAS_BACKUP_EXTERNAL': 'Tashqi jildga nusxa yozilmadi. Jildni qayta tanlang va yana saqlang.',
      'NAS_RECOVERY_POINTER': 'Faol ish joyi haqidagi ma’lumot mos emas. Saqlangan bazalar o‘chirilmaydi.',
      'NAS_RECOVERY_KEY': 'Mavjud baza kaliti topilmadi. Baza saqlandi; tashqi zaxiradan tiklang.',
      'NAS_RECOVERY_CHANGED':
          'Faol ish joyi o‘zgardi. Nusxani qaytadan tekshiring.',
      'NAS_RECOVERY_BUSY': 'Boshqa tiklash yoki ishga tushirish davom etmoqda. Tugashini kuting.',
      'NAS_RECOVERY_PREVIOUS': 'Oldingi ish joyi mavjud emas.',
      'NAS_RECOVERY_PLATFORM': 'Ushbu muhitda yangi shifrlangan ish joyi ochilmaydi. Android ilovasida tiklang.',
      'NAS_FX_MANUAL': 'Valyuta uchun asl summa, kurs va pul oqimi tasnifini Qo‘lda provodka bo‘limida kiriting.',
      'NAS_TAX_DUPLICATE': 'Bu soliq turi va davri uchun hisob-kitob bor. Tuzatishda avval asl yozuvni teskari yozing.',
      'NAS_TAX_PERIOD': 'Soliq davrlari yoki stavka versiyalari ustma-ust tushmoqda. Bir xil davr boshidan o‘sib boruvchi bazani yoki alohida davrlarni tanlang.',
      'NAS_CLOSED_SOURCE': 'Asl yozuv yopilgan davrda. Xatoni hisob siyosatiga muvofiq alohida tuzatish hujjati bilan rasmiylashtiring.',
      'NAS_LEGACY_DRAFT':
          'Eski qoralamani yangi asos hujjati bilan ko‘rib chiqib tasdiqlang.',
      'NAS_PRICE_CHANGED': 'Mahsulot narxi yoki versiyasi o‘zgargan. Amalni qayta ko‘rib chiqing.',
      'NAS_IMPORT_EMPTY':
          'Nusxa faqat ma’lumotlari bo‘lmagan ish joyiga tiklanadi.',
      'NAS_CLOSE_FUTURE': 'Faqat yakunlangan yilni yopish mumkin.',
      'NAS_NO_CHANGE': 'Hisobga olinadigan noldan katta o‘zgarish yo‘q.',
      'NAS_NRV_LIMIT': 'Yangi balans qiymati dastlabki tannarxdan oshmaydi; qoldiq miqdori noldan katta bo‘lsin.',
      'NAS_NUMBER':
          'Sonni to‘g‘ri kiriting; pul summasi ko‘pi bilan 2 kasr xonali.',
      'NAS_DATE': 'Sanani YYYY-MM-DD shaklida kiriting.',
      'NAS_STANDARD_DATE': 'Bu sana uchun standart versiyasi tekshirilmagan. 2025–2026 davrini tanlang.',
      'NAS_DOCUMENT': 'Asos hujjati raqami va operatsiya izohini kiriting.',
      'NAS_ACCOUNT': 'Amaldagi rasmiy hisobvaraqni tanlang. Guruh yoki balansdan tashqari kodga ikkiyoqlama yozuv berilmaydi.',
      'NAS_UNBALANCED':
          'Debet va kredit yig‘indisi teng va noldan katta bo‘lishi kerak.',
      'NAS_LINE_SIDE':
          'Har satrda faqat debet yoki faqat kredit summasi bo‘lsin.',
      'NAS_LINES': 'Provodka 2–500 satrdan iborat bo‘lsin.',
      'NAS_POLICY_REQUIRED': 'Avval Hisob siyosati bo‘limini to‘ldiring.',
      'NAS_POLICY': 'Hisob siyosati, rejim, sana va stavkalarni tekshiring.',
      'NAS_POLICY_RETROACTIVE': 'Bu sanada yoki undan keyin yozuv bor. Yangi siyosat uchun keyingi sanani tanlang.',
      'NAS_VAT_MODE': 'QQS holati hisob siyosatiga mos kelmaydi.',
      'NAS_VAT_DEDUCTION': 'QQSni hisobga olish uchun ro‘yxatdan o‘tganlik va asos hujjati zarur.',
      'NAS_CASH_ANALYTIC':
          'Pul satri uchun tegishli kassa yoki bank hisobini tanlang.',
      'NAS_PARTY_ANALYTIC':
          '4010/6010 uchun kontragent va hisob-kitob hujjati kerak.',
      'NAS_CASH_FLOW': 'Pul satri uchun pul oqimi tasnifini tanlang.',
      'NAS_FX_ANALYTIC': 'Valyuta pul satri uchun 261–273 izoh tasnifi kerak.',
      'NAS_INTERNAL_TRANSFER':
          'Ichki o‘tkazmada faqat pul hisobvaraqlari qatnashadi.',
      'NAS_RESERVED_KIND':
          'Yopish va teskari yozuvni tegishli jurnal amali orqali bajaring.',
      'NAS_OPENING_TRANSIT':
          'Boshlang‘ich qoldiqda 9xxx vaqtinchalik hisobvaraqlar qo‘llanmaydi.',
      'NAS_ANALYTIC': 'Analitik tasnifni tekshiring.',
      'NAS_LOCKED': 'Bu davr yopilgan; yozuvni ochiq davrda tuzating.',
      'NAS_STOCK_MANUAL': 'Ombor bilan bog‘liq hisobvaraq uchun Ombor amali bo‘limidan foydalaning.',
      'NAS_STOCK_ORDER': 'Bu tovar bo‘yicha keyingi harakat bor. Avval keyingi harakatni teskari yozing.',
      'NAS_STOCK_DATE':
          'Ombor tannarxi uchun amallar sana ketma-ketligida kiritiladi.',
      'NAS_INSUFFICIENT_STOCK': 'Omborda yetarli miqdor yoki qiymat yo‘q.',
      'NAS_INSUFFICIENT_CASH': 'Pul hisobida yetarli mablag‘ yo‘q.',
      'NAS_OVERPAYMENT': 'To‘lov qoldiq qarz yoki savdo summasidan katta.',
      'NAS_OPENING_DATE': 'Boshlang‘ich qoldiq hisob boshlangan sanada, odatiy amallardan oldin kiritiladi.',
      'NAS_UNALLOCATED':
          'Aktiv chiqishi 9210/9220 bo‘yicha natijani avval taqsimlang.',
      'NAS_REVERSED':
          'Bu yozuv avval teskari yozilgan yoki davr yopilishiga tegishli.',
      'NAS_TYPE': 'Operatsiya turi nomi, mazmuni va asosiy amalini tekshiring.',
      'NAS_TYPE_DUPLICATE': 'Bu nomdagi operatsiya turi mavjud.',
      'NAS_TYPE_CHANGED':
          'Operatsiya turi o‘zgargan yoki faol emas. Uni qayta tanlang.',
      'NAS_EDIT_CHANGED': 'Yozuv o‘zgargan. Qayta ochib tahrirlang.',
      'NAS_EDIT_USED': 'Bu rekvizit hisobda ishlatilgan. Eski hisobni saqlash uchun yangi kartochka yarating.',
      'NAS_EDIT_DOCUMENT': 'Bu hujjat oddiy tahrir bilan almashtirilmaydi. Bog‘langan yozuvlar va davr holatini tekshiring.',
      'NAS_EDIT_PRICES':
          'Asl sotuv hujjatining birlik narxlarini tekshirib belgilang.',
      'NAS_ACTIVITY': 'Tarixning yaxlitligi yoki formati buzilgan.',
      'NAS_CATALOG': 'Tanlangan ma’lumotnoma yozuvi topilmadi yoki mos emas.',
      'NAS_DUPLICATE':
          'Hujjat identifikatori boshqa mazmun bilan avval ishlatilgan.',
      'NAS_EXPORT': 'Eksport mazmuni yoki versiyasi mos emas.',
    }[code] ??
    code;
