import 'nas.dart';
import 'nas_analysis.dart';
import 'nas_export.dart';

String nasAnalyticName(
  String dimension,
  String value,
  String account,
  Map<String, List<NasJson>> cache,
) {
  if (value.isEmpty) return 'Analitika berilmagan';
  final resources = dimension == 'party_id'
      ? [if (account != '6010') 'customers', if (account != '4010') 'suppliers']
      : switch (dimension) {
          'product_id' => ['products'],
          'warehouse_id' => ['warehouses'],
          'cash_account_id' => ['accounts'],
          'branch_id' => ['branches'],
          _ => <String>[],
        };
  for (final resource in resources) {
    final row = (cache[resource] ?? [])
        .where((r) => r['id'] == value)
        .firstOrNull;
    if (row != null) return '${row['name']} · $value';
  }
  return value;
}

const nasAnalyticBalanceKeys = [
  'opening_debit_minor',
  'opening_credit_minor',
  'debit_minor',
  'credit_minor',
  'closing_debit_minor',
  'closing_credit_minor',
];
const nasAnalyticBalanceColumns = [
  'Ochilish D',
  'Ochilish K',
  'Debet',
  'Kredit',
  'Yopilish D',
  'Yopilish K',
];

NasExportDocument nasAnalysisDocument(
  NasJson card,
  Map<String, List<NasJson>> cache,
  String organization, {
  List<NasJson>? grouped,
}) {
  final code = card['account'] as String, dim = card['dimension'] as String?;
  final sections = <NasExportSection>[];
  if (grouped != null && dim != null) {
    sections.add(
      NasExportSection(
        'Analitika bo‘yicha aylanma-saldo',
        ['Analitika', ...nasAnalyticBalanceColumns],
        [
          for (final r in grouped)
            [
              NasExportCell(
                nasAnalyticName(dim, r['value'] as String, code, cache),
              ),
              for (final key in nasAnalyticBalanceKeys)
                NasExportCell.minor(r[key] as String),
            ],
          [
            const NasExportCell('Jami — D va K alohida'),
            for (final key in nasAnalyticBalanceKeys)
              NasExportCell.minor(
                grouped
                    .fold(
                      BigInt.zero,
                      (n, r) => n + BigInt.parse(r[key] as String),
                    )
                    .toString(),
              ),
          ],
        ],
      ),
    );
  } else {
    sections.add(
      NasExportSection(
        'Qoldiq va aylanma',
        ['Ko‘rsatkich', 'Debet', 'Kredit'],
        [
          [
            const NasExportCell('Davr boshiga'),
            NasExportCell.minor(card['opening_debit_minor'] as String),
            NasExportCell.minor(card['opening_credit_minor'] as String),
          ],
          [
            const NasExportCell('Davr aylanmasi'),
            NasExportCell.minor(card['debit_minor'] as String),
            NasExportCell.minor(card['credit_minor'] as String),
          ],
          [
            const NasExportCell('Davr oxiriga'),
            NasExportCell.minor(card['closing_debit_minor'] as String),
            NasExportCell.minor(card['closing_credit_minor'] as String),
          ],
        ],
      ),
    );
    sections.add(
      NasExportSection(
        'Hujjatlar harakati',
        [
          'Sana / hujjat',
          'Mazmun va manba',
          'Analitika',
          'Debet',
          'Kredit',
          'Qoldiq D',
          'Qoldiq K',
        ],
        [
          for (final r in card['movements'] as List)
            [
              NasExportCell('${r['date']}\n${r['document']}'),
              NasExportCell('${r['memo']}\nID: ${r['entry_id']}\n${r['kind']}'),
              NasExportCell(
                (r['analytics'] as NasJson).entries
                    .map(
                      (e) =>
                          '${NasAccountAnalysis.dimensions[e.key]}: ${nasAnalyticName(e.key, e.value.toString(), code, cache)}',
                    )
                    .join('\n'),
              ),
              for (final key in [
                'debit_minor',
                'credit_minor',
                'balance_debit_minor',
                'balance_credit_minor',
              ])
                NasExportCell.minor(r[key] as String),
            ],
        ],
      ),
    );
  }
  return NasExportDocument(
    title: 'Hisobvaraq kartasi · $code · ${card['name']}',
    organization: organization,
    period: '${card['from']} — ${card['to']}',
    unit: 'UZS',
    sections: sections,
    notes: [
      'Analitika: ${dim == null ? 'barchasi' : NasAccountAnalysis.dimensions[dim]}. Qiymat: ${card['value'] == null ? 'barchasi' : nasAnalyticName(dim!, card['value'] as String, code, cache)}.',
      'Davr boshidagi OPENING hujjatlari ochilish qoldig‘iga kiradi. Teskari va yopish yozuvlari saqlangan.',
      'Murakkab hujjatning debet/kredit juftliklari taxmin qilinmaydi. Manba hujjati ID bilan ko‘rsatilgan.',
    ],
  );
}
