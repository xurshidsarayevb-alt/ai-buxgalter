// Dependency-free regression: dart tool/verify_nas.dart
import 'dart:convert';
import 'dart:io';

// This audit tool intentionally runs without package resolution.
// ignore: avoid_relative_lib_imports
import '../lib/core/nas.dart';

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

void main() {
  final catalog = NasCatalog(
    jsonDecode(File('assets/nas/uz-2025.json').readAsStringSync()) as NasJson,
  );
  final policy = validatePolicy({
    'effective_from': '2026-01-01',
    'books_start': '2026-01-01',
    'organization': 'Sinov MChJ',
    'regime': 'PROFIT',
    'vat_registered': true,
    'vat_rate': '12',
    'profit_rate': '15',
    'turnover_rate': '4',
    'inventory_method': 'AVECO',
    'reporting_class': 'GENERAL',
    'tax_basis': 'Soliq kodeksi 258, 337',
    'approved_by': 'Rahbar',
  }, catalog);
  NasJson line(
    String code,
    String dr,
    String cr, {
    String? flow,
    String? settlement,
    String? party,
  }) => {
    'account': code,
    'debit': dr,
    'credit': cr,
    if (isCash(code)) 'cash_account_id': 'bank',
    'cash_flow': ?flow,
    'settlement_id': ?settlement,
    'party_id': ?party,
  };
  final entries = <NasJson>[];
  void add(String id, List<NasJson> lines, {String kind = 'NORMAL'}) {
    final entry = <String, dynamic>{
      'id': id,
      'date': kind == 'OPENING' ? '2026-01-01' : '2026-02-10',
      'document': 'H-$id',
      'memo': 'Sinov',
      'kind': kind,
      'lines': lines,
    };
    catalog.validateEntry(entry);
    entries.add(entry);
  }

  add('capital', [
    line('4610', '1000000', '0'),
    line('8330', '0', '1000000'),
  ], kind: 'OPENING');
  add('funding', [
    line('5110', '1000000', '0', flow: '130'),
    line('4610', '0', '1000000'),
  ]);
  add('purchase', [
    line('2910', '100000', '0'),
    line('4410', '12000', '0'),
    line('6010', '0', '112000', settlement: 'purchase', party: 'supplier'),
  ]);
  add('sale', [
    line('4010', '224000', '0', settlement: 'sale', party: 'customer'),
    line('9020', '0', '200000'),
    line('6410', '0', '24000'),
    line('9120', '100000', '0'),
    line('2910', '0', '100000'),
    line('5110', '100000', '0', flow: '010'),
    line('4010', '0', '100000', settlement: 'sale', party: 'customer'),
  ]);
  add('expense', [
    line('9420', '10000', '0'),
    line('5110', '0', '10000', flow: '040'),
  ]);
  add('profit-tax', [line('9810', '13500', '0'), line('6410', '0', '13500')]);
  add('vat-offset', [line('6410', '12000', '0'), line('4410', '0', '12000')]);
  add('tax-payment', [
    line('6410', '25500', '0'),
    line('5110', '0', '25500', flow: '200'),
  ]);
  final reports = NasReports(catalog, entries, [policy]);
  NasJson report = reports.make('2026-01-01', '2026-12-31');
  String row(String form, String code) =>
      (report[form] as List).cast<NasJson>().firstWhere(
            (r) => r['code'] == code,
          )['current_minor']
          as String;
  check(row('profit', '270') == '7650000', 'net profit 76,500');
  check(row('balance', '400') == '118850000', 'assets 1,188,500');
  check(
    row('balance', '780') == '118850000',
    'equity and liabilities 1,188,500',
  );
  check(row('cash_flow', '240') == '106450000', 'cash 1,064,500');
  check(
    (report['checks'] as NasJson).values.every((v) => v == '0'),
    'all report equations',
  );
  final close = reports.closingEntry(
    2026,
    'close',
    'YOP-2026',
    'Yil yopilishi',
  );
  catalog.validateEntry(close, generated: true);
  entries.add(close);
  report = reports.make('2026-01-01', '2026-12-31');
  check(
    row('profit', '270') == '7650000',
    'closing must preserve profit report',
  );
  check(
    (report['checks'] as NasJson).values.every((v) => v == '0'),
    'closing reconciliation',
  );
  final stock = balances(entries, (_) => true);
  check(
    stock['9020'] == BigInt.zero && stock['9120'] == BigInt.zero,
    'temporary accounts close',
  );
  check(stock['8710'] == BigInt.from(-7650000), 'profit transferred');
  check(
    catalog.accounts('2025-01-01')['0870'] == null,
    'historical chart before amendment',
  );
  check(catalog.accounts('2025-09-24')['0870'] != null, 'amended chart date');
  final vat = splitVat(BigInt.from(11200), 'STANDARD', policy);
  check(
    vat['vat_minor'] == '1200' && vat['base_minor'] == '10000',
    'VAT inclusive split',
  );
  check(roundRatio(BigInt.one, BigInt.two) == BigInt.one, 'half-up ties');
  check(
    scaled('9999999999999999.99', 2).toString() == '999999999999999999',
    'large exact money',
  );
  stdout.writeln(
    'NAS independent golden scenario passed: entries, VAT, balance, profit, equity, cash, year close, historical chart, exact arithmetic.',
  );
}
