import 'package:flutter/material.dart';

import '../core/nas.dart';
import '../core/nas_journal.dart';

Widget nasReadingPanel(
  NasCatalog catalog,
  NasJson entry, {
  String locale = 'uz',
}) {
  final reading = NasJournalReading(catalog, entry);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      Text(reading.classification),
      Text(reading.totals),
      NasCostPanel(entry, locale: locale),
      ExpansionTile(
        title: const Text('Provodkani o‘qish'),
        children: [
          for (final text in [...reading.explanations, ...reading.notes])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Align(alignment: Alignment.centerLeft, child: Text(text)),
            ),
        ],
      ),
    ],
  );
}

class NasCostPanel extends StatelessWidget {
  const NasCostPanel(this.entry, {this.locale = 'uz', super.key});
  final NasJson entry;
  final String locale;
  @override
  Widget build(BuildContext context) {
    final summary = costFormationSummary(entry);
    if (summary == null) return const SizedBox.shrink();
    String tr(String uz, String ru) => locale == 'ru' ? ru : uz;
    Widget row(String label, Object? raw) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text('$label: ${decimalText(BigInt.parse(raw as String))} UZS'),
      ),
    );
    final receipt = summary['kind'] == 'STOCK_RECEIPT';
    final formation = entry['cost_formation'] is Map<String, dynamic>
        ? entry['cost_formation'] as NasJson
        : null;
    final components = <String, BigInt>{};
    for (final key in [
      'goods_gross_minor',
      'purchase_discount_minor',
      'acquisition_cost_minor',
    ]) {
      final value = BigInt.tryParse(formation?[key]?.toString() ?? '');
      if (value != null) components[key] = value;
    }
    final componentTotal = components.length == 3
        ? components['goods_gross_minor']! -
              components['purchase_discount_minor']! +
              components['acquisition_cost_minor']!
        : null;
    return ExpansionTile(
      title: Text(
        tr('Tannarx va narx hisob-kitobi', 'Расчёт себестоимости и цены'),
      ),
      children: [
        if (receipt &&
            componentTotal?.toString() == summary['gross_minor']) ...[
          row(
            tr('Tovarlar narxi', 'Стоимость товаров'),
            components['goods_gross_minor'].toString(),
          ),
          row(
            tr('Xarid chegirmasi', 'Скидка закупки'),
            components['purchase_discount_minor'].toString(),
          ),
          row(
            tr('Bevosita xarid xarajati', 'Прямые затраты закупки'),
            components['acquisition_cost_minor'].toString(),
          ),
        ],
        row(tr('Hujjat jami', 'Итого по документу'), summary['gross_minor']),
        if (receipt) ...[
          row(
            tr('Chegiriladigan QQS', 'НДС к зачёту'),
            summary['deductible_vat_minor'],
          ),
          row(
            tr('Omborga kirgan tannarx', 'Себестоимость прихода'),
            summary['inventory_cost_minor'],
          ),
          Text(
            tr(
              'Tannarx = hujjat jami − chegiriladigan QQS. QQSni chegirish huquqi bo‘lmasa, u tannarxda qoladi.',
              'Себестоимость = сумма документа − НДС к зачёту. Без права на зачёт НДС остаётся в себестоимости.',
            ),
          ),
        ] else ...[
          row(
            tr('QQSsiz sof tushum', 'Выручка без НДС'),
            summary['revenue_minor'],
          ),
          row(
            tr('Hisoblangan QQS', 'Начисленный НДС'),
            summary['output_vat_minor'],
          ),
          row(
            tr('Sotilgan zaxira tannarxi', 'Себестоимость реализации'),
            summary['cost_minor'],
          ),
          row(
            tr('Yalpi foyda / zarar', 'Валовая прибыль / убыток'),
            summary['gross_profit_minor'],
          ),
          Text(
            tr(
              'Yalpi foyda = QQSsiz tushum − tannarx. Davr xarajatlari va daromad soliqlari hali chegirilmagan. Sotuv narxi alohida kiritiladi.',
              'Валовая прибыль = выручка без НДС − себестоимость. Расходы периода и налоги на доход ещё не вычтены. Цена продажи задаётся отдельно.',
            ),
          ),
        ],
      ],
    );
  }
}

String nasDisplay(Object? raw, {bool thousands = false}) => raw == null
    ? '—'
    : raw == 'X'
    ? 'x'
    : decimalText(BigInt.parse(raw as String), thousands ? 5 : 2);

class NasAccountButton extends StatelessWidget {
  const NasAccountButton({
    required this.accounts,
    required this.value,
    required this.onChanged,
    this.label = 'Hisobvaraq',
    super.key,
  });
  final List<NasJson> accounts;
  final String? value;
  final ValueChanged<String> onChanged;
  final String label;
  @override
  Widget build(BuildContext context) {
    final selected = accounts.where((a) => a['code'] == value).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: OutlinedButton.icon(
        onPressed: () async {
          final code = await showSearch<String?>(
            context: context,
            delegate: _AccountSearch(accounts),
          );
          if (code != null) onChanged(code);
        },
        icon: const Icon(Icons.search),
        label: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            selected == null
                ? '$label · tanlash'
                : '$label: ${selected['code']} · ${selected['name']}',
          ),
        ),
      ),
    );
  }
}

class _AccountSearch extends SearchDelegate<String?> {
  _AccountSearch(this.accounts)
    : super(searchFieldLabel: 'Kod yoki nom bo‘yicha izlash');
  final List<NasJson> accounts;
  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(onPressed: () => query = '', icon: const Icon(Icons.clear)),
  ];
  @override
  Widget buildLeading(BuildContext context) => IconButton(
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back),
  );
  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);
  @override
  Widget buildSuggestions(BuildContext context) {
    final q = query.toLowerCase();
    final rows = accounts
        .where((a) => '${a['code']} ${a['name']}'.toLowerCase().contains(q))
        .toList();
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final a = rows[i];
        return ListTile(
          title: Text('${a['code']} · ${a['name']}'),
          subtitle: Text('${a['kind']} · ${a['normal']}'),
          onTap: () => close(context, a['code'] as String),
        );
      },
    );
  }
}

Widget nasJournalLines(List<NasJson> lines) => SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  child: DataTable(
    columns: const [
      DataColumn(label: Text('Hisobvaraq')),
      DataColumn(label: Text('Debet (UZS)'), numeric: true),
      DataColumn(label: Text('Kredit (UZS)'), numeric: true),
    ],
    rows: [
      for (final line in lines)
        DataRow(
          cells: [
            DataCell(Text(line['account'] as String)),
            DataCell(Text(line['debit'] as String)),
            DataCell(Text(line['credit'] as String)),
          ],
        ),
    ],
  ),
);
