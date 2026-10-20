import 'package:flutter/material.dart';

import '../core/nas.dart';
import '../core/nas_journal.dart';

Widget nasReadingPanel(NasCatalog catalog, NasJson entry) {
  final reading = NasJournalReading(catalog, entry);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 8),
      Text(reading.classification),
      Text(reading.totals),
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
