import 'package:flutter/material.dart';

import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas.dart';
import '../core/nas_analysis.dart';
import '../core/nas_analysis_export.dart';
import 'app.dart';
import 'forms.dart';
import 'nas_exports.dart';
import 'nas_widgets.dart';

class NasAnalysisPage extends StatefulWidget {
  const NasAnalysisPage(this.c, {this.account, super.key});
  final AppController c;
  final String? account;
  @override
  State<NasAnalysisPage> createState() => _NasAnalysisPageState();
}

class _NasAnalysisPageState extends State<NasAnalysisPage> {
  AppController get c => widget.c;
  final from = TextEditingController(text: '${DateTime.now().year}-01-01');
  final to = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  late String account;
  String? dimension;
  String selectedValue = 'all';
  bool grouped = false;
  int page = 0;
  Json? card;
  List<Json>? groups;
  NasAccountAnalysis get analysis =>
      NasAccountAnalysis(c.nas!.catalog, c.nasJournal);
  @override
  void initState() {
    super.initState();
    account = widget.account ?? '5110';
    recalculate(initial: true);
  }

  @override
  void dispose() {
    from.dispose();
    to.dispose();
    super.dispose();
  }

  void recalculate({bool initial = false}) {
    try {
      final value = selectedValue.startsWith('value:')
          ? selectedValue.substring(6)
          : null;
      final next = analysis.card(
        account,
        from.text.trim(),
        to.text.trim(),
        dimension: dimension,
        value: value,
      );
      List<Json>? rows;
      if (grouped && dimension != null) {
        rows = analysis.turnover(
          account,
          from.text.trim(),
          to.text.trim(),
          dimension!,
        );
        if (value != null) {
          rows = rows.where((r) => r['value'] == value).toList();
        }
      }
      void update() {
        card = next;
        groups = rows;
        page = 0;
      }

      if (initial) {
        update();
      } else {
        setState(update);
      }
    } catch (e) {
      if (!initial) showError(context, c, e);
    }
  }

  String money(Object? value) => decimalText(BigInt.parse(value as String));
  String label(String value) =>
      nasAnalyticName(dimension!, value, account, c.cache);
  @override
  Widget build(BuildContext context) {
    final rows = groups ?? (card?['movements'] as List? ?? []).cast<Json>();
    final shown = rows.skip(page * 100).take(100).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Hisobvaraq kartasi va analitika')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          NasAccountButton(
            accounts: analysis.accounts(
              c.nas!.catalog.data['supported_until'] as String,
            ),
            value: account,
            label: 'Hisobvaraq',
            onChanged: (v) => setState(() {
              account = v;
              card = null;
              groups = null;
              selectedValue = 'all';
            }),
          ),
          field(from, 'Davr boshi (YYYY-MM-DD)'),
          field(to, 'Davr oxiri (YYYY-MM-DD)'),
          choice(
            'Analitika turi',
            dimension ?? 'none',
            [
              {'id': 'none', 'name': 'Umumiy hisob'},
              for (final e in NasAccountAnalysis.dimensions.entries)
                {'id': e.key, 'name': e.value},
            ],
            (v) => setState(() {
              dimension = v == 'none' ? null : v;
              selectedValue = 'all';
              card = null;
              groups = null;
              if (dimension == null) grouped = false;
            }),
          ),
          if (dimension != null) ...[
            choice(
              'Analitik qiymat',
              selectedValue,
              [
                {'id': 'all', 'name': 'Barcha qiymatlar'},
                for (final v in analysis.values(
                  account,
                  card?['to'] as String? ??
                      c.nas!.catalog.data['supported_until'] as String,
                  dimension!,
                ))
                  {'id': 'value:$v', 'name': label(v)},
              ],
              (v) => setState(() {
                selectedValue = v!;
                card = null;
                groups = null;
              }),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Analitika bo‘yicha aylanma-saldo'),
              value: grouped,
              onChanged: (v) => setState(() {
                grouped = v!;
                card = null;
                groups = null;
              }),
            ),
          ],
          FilledButton(
            onPressed: recalculate,
            child: const Text('Kartani hisoblash'),
          ),
          if (card != null) ...[
            const SizedBox(height: 16),
            Text('$account · ${card!['name']}'),
            Text('${card!['from']} — ${card!['to']} · UZS'),
            Text(
              'Sof ochilish: ${money(card!['opening_minor'])} · Sof yopilish: ${money(card!['closing_minor'])} (D−K)',
            ),
            Text(
              'Davr debeti: ${money(card!['debit_minor'])} · krediti: ${money(card!['credit_minor'])}',
            ),
            NasExportMenu(
              c: c,
              filePrefix: 'BHMS-karta-$account',
              document: () async => nasAnalysisDocument(
                card!,
                c.cache,
                c.nasPolicies.lastOrNull?['organization'] as String? ??
                    'Mahalliy hisob',
                grouped: groups,
              ),
            ),
            const Text(
              'Ochilish qoldig‘iga davr boshidagi boshlang‘ich hujjatlar ham kiradi. Har bir satr manba jurnalidan olinadi.',
            ),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Bu tanlov bo‘yicha harakat yo‘q.'),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final title
                        in groups == null
                            ? [
                                'Sana / hujjat',
                                'Debet',
                                'Kredit',
                                'Qoldiq D',
                                'Qoldiq K',
                              ]
                            : ['Analitika', ...nasAnalyticBalanceColumns])
                      DataColumn(label: Text(title)),
                  ],
                  rows: [
                    for (final row in shown)
                      DataRow(
                        onSelectChanged: groups == null
                            ? (_) => showSource(row)
                            : null,
                        cells: [
                          DataCell(
                            SizedBox(
                              width: groups == null ? 150 : 220,
                              child: Text(
                                groups == null
                                    ? '${row['date']}\n${row['document']}'
                                    : label(row['value'] as String),
                              ),
                            ),
                          ),
                          for (final key
                              in groups == null
                                  ? [
                                      'debit_minor',
                                      'credit_minor',
                                      'balance_debit_minor',
                                      'balance_credit_minor',
                                    ]
                                  : nasAnalyticBalanceKeys)
                            DataCell(Text(money(row[key]))),
                        ],
                      ),
                  ],
                ),
              ),
            if (groups != null)
              Text(
                'Yopilish D jami: ${decimalText(groups!.fold(BigInt.zero, (n, r) => n + BigInt.parse(r['closing_debit_minor'] as String)))}; K jami: ${decimalText(groups!.fold(BigInt.zero, (n, r) => n + BigInt.parse(r['closing_credit_minor'] as String)))}',
              ),
            if (rows.isNotEmpty)
              Text(
                '${page * 100 + 1}–${page * 100 + shown.length} / ${rows.length}. Eksportda barcha satrlar bor.',
              ),
            Row(
              children: [
                TextButton(
                  onPressed: page > 0 ? () => setState(() => page--) : null,
                  child: const Text('Oldingi'),
                ),
                TextButton(
                  onPressed: (page + 1) * 100 < rows.length
                      ? () => setState(() => page++)
                      : null,
                  child: const Text('Keyingi'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> showSource(Json row) async {
    final entry = c.nasJournal
        .where((e) => e['id'] == row['entry_id'])
        .firstOrNull;
    if (entry == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${entry['date']} · ${entry['document']}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${entry['memo']}\n${entry['id']}'),
              nasJournalLines(entryLines(entry)),
              nasReadingPanel(c.nas!.catalog, entry, locale: c.locale),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Yopish'),
          ),
        ],
      ),
    );
  }
}
