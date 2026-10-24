part of 'nas.dart';

String? _debtKey(NasJson l) => {'4010', '6010'}.contains(l['account'])
    ? 'D:${l['account']}:${l['settlement_id']}'
    : null;

Set<String> ledgerHistoryKeys(NasJson entry) => {
  for (final l in entryLines(entry)) ...{
    if (_debtKey(l) != null) _debtKey(l)!,
    if (isForeignCash(l['account'] as String)) 'F:${l['cash_account_id']}',
  },
};

/// Day-end balances. Extra checkpoints let old and new ledgers be compared on
/// identical dates without rejecting an unchanged error in an older backup.
List<NasJson> ledgerHistoryIssues(
  List<NasJson> journal, {
  String? through,
  Set<String>? onlyKeys,
  Set<String>? checkpoints,
}) {
  final days = <String, List<NasJson>>{};
  for (final e in journal) {
    final date = e['date'] as String;
    if (through == null || date.compareTo(through) <= 0) {
      days.putIfAbsent(date, () => []).add(e);
    }
  }
  for (final date in checkpoints ?? <String>{}) {
    if (through == null || date.compareTo(through) <= 0) {
      days.putIfAbsent(date, () => []);
    }
  }
  final dates = days.keys.toList()..sort();
  final debt = <String, BigInt>{},
      uzs = <String, BigInt>{},
      units = <String, BigInt>{};
  final documents = <String, String>{};
  final issues = <NasJson>[];
  for (final date in dates) {
    final changed = <String>{};
    for (final entry in days[date]!) {
      for (final l in entryLines(entry)) {
        final key = _debtKey(l);
        if (key != null && (onlyKeys == null || onlyKeys.contains(key))) {
          changed.add(key);
          debt[key] =
              (debt[key] ?? BigInt.zero) +
              signedLine(l) *
                  (l['account'] == '6010' ? -BigInt.one : BigInt.one);
          documents[key] = entry['document'] as String;
        }
        if (isForeignCash(l['account'] as String)) {
          final key = 'F:${l['cash_account_id']}';
          if (onlyKeys != null && !onlyKeys.contains(key)) continue;
          changed.add(key);
          uzs[key] = (uzs[key] ?? BigInt.zero) + signedLine(l);
          final q = scaled(l['foreign_amount'] as String, 6);
          units[key] =
              (units[key] ?? BigInt.zero) +
              q * (minor(l['debit']) > BigInt.zero ? BigInt.one : -BigInt.one);
          documents[key] = entry['document'] as String;
        }
      }
    }
    void add(String kind, String key, BigInt severity) => issues.add({
      'kind': kind,
      'key': key,
      'date': date,
      'document': documents[key] ?? '',
      'severity': severity.toString(),
    });
    for (final key in onlyKeys ?? changed) {
      if (key.startsWith('D:') && (debt[key] ?? BigInt.zero).isNegative) {
        add('DEBT', key, -debt[key]!);
      }
      if (key.startsWith('F:')) {
        final quantity = units[key] ?? BigInt.zero,
            value = uzs[key] ?? BigInt.zero;
        if (quantity.isNegative) add('FX_UNITS', key, -quantity);
        if (quantity == BigInt.zero && value != BigInt.zero) {
          add('FX_RESIDUAL', key, value.abs());
        }
      }
    }
  }
  return issues;
}

void validateLedgerHistoryChange(
  List<NasJson> before,
  List<NasJson> after,
  NasJson entry,
) {
  final keys = ledgerHistoryKeys(entry);
  if (keys.isEmpty) return;
  final dates = {for (final e in after) e['date'] as String};
  final oldIssues = {
    for (final issue in ledgerHistoryIssues(
      before,
      onlyKeys: keys,
      checkpoints: dates,
    ))
      '${issue['kind']}:${issue['key']}:${issue['date']}': BigInt.parse(
        issue['severity'] as String,
      ),
  };
  for (final issue in ledgerHistoryIssues(
    after,
    onlyKeys: keys,
    checkpoints: dates,
  )) {
    final old =
        oldIssues['${issue['kind']}:${issue['key']}:${issue['date']}'] ??
        BigInt.zero;
    if (BigInt.parse(issue['severity'] as String) > old) {
      nasFail(switch (issue['kind']) {
        'DEBT' => 'NAS_DEBT_DATE',
        'FX_UNITS' => 'NAS_INSUFFICIENT_FX',
        _ => 'NAS_FX_RESIDUAL',
      });
    }
  }
}
