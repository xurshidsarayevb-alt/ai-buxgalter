import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas.dart';
import '../core/nas_export.dart';
import '../core/nas_files.dart';
import '../core/nas_journal.dart';
import 'nas_backup_panel.dart';
import 'nas_exports.dart';
import 'nas_analysis_page.dart';
import 'nas_period_page.dart';
import 'app.dart';
import 'forms.dart';
import 'nas_widgets.dart';
import 'nas_operation_types.dart';
import 'nas_activity_page.dart';

String _today() => DateTime.now().toIso8601String().substring(0, 10);
String _yearStart() => '${DateTime.now().year}-01-01';
List<Json> _postingAccounts(
  AppController c,
  String date, {
  bool offbalance = false,
}) => c.nas!.catalog
    .accounts(date)
    .values
    .where(
      (a) =>
          a['postable'] == true &&
          (offbalance ? a['kind'] == 'BT' : a['kind'] != 'BT'),
    )
    .toList();

class NasAccountingPage extends StatelessWidget {
  const NasAccountingPage(this.c, {super.key});
  final AppController c;
  void _open(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Milliy buxgalteriya hisobi')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'BHMS · hisoblash usuli · UZS',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          Text(
            c.nasPolicies.isEmpty
                ? 'Avval korxonangizning hisob siyosati va soliq rejimini belgilang.'
                : '${c.nasPolicies.last['organization']}\n${c.nasJournal.length} ta tasdiqlangan yozuv · Yopilgan davr: ${c.nasLockedThrough ?? 'yo‘q'}',
          ),
          const SizedBox(height: 20),
          NasExportMenu(
            c: c,
            filePrefix: 'AI-Buxgalter-malumotlar',
            label: 'Ma’lumotlar va qoldiqlar',
            document: () async => NasExportDocument.records(
              c.cache,
              organization:
                  c.nasPolicies.lastOrNull?['organization'] as String? ??
                  'Mahalliy hisob',
            ),
          ),
          _button(
            Icons.tune,
            'Hisob siyosati',
            () => _open(context, NasPolicyPage(c)),
          ),
          _button(
            Icons.menu_book,
            'Jurnal va bosh kitob',
            () => _open(context, NasJournalPage(c)),
          ),
          _button(
            Icons.edit_note,
            'Qo‘lda provodka',
            () => _open(context, NasManualPage(c)),
          ),
          _button(
            Icons.playlist_add,
            'Operatsiya turlari',
            () => _open(context, NasOperationTypesPage(c)),
          ),
          _button(
            Icons.history,
            'Faoliyat tarixi',
            () => _open(context, NasActivityPage(c)),
          ),
          _button(
            Icons.assessment_outlined,
            'Hisobotlar va aylanma-saldo',
            () => _open(context, NasReportPage(c)),
          ),
          _button(
            Icons.manage_search,
            'Hisobvaraq kartasi va analitika',
            () => _open(context, NasAnalysisPage(c)),
          ),
          _button(
            Icons.event_available,
            'Oyni tekshirish va yopish',
            () => _open(context, NasPeriodPage(c)),
          ),
          _button(
            Icons.calculate_outlined,
            'Soliq hisobi',
            () => _open(context, NasTaxPage(c)),
          ),
          _button(
            Icons.inventory_2_outlined,
            'Balansdan tashqari hisob',
            () => _open(context, NasOffbalancePage(c)),
          ),
          _button(
            Icons.archive_outlined,
            'Zaxira va tiklash',
            () => _open(context, NasBackupPage(c)),
          ),
          const SizedBox(height: 16),
          const Text(
            'Hisobvaraqlar: 21-son BHMS (3593). Moliyaviy shakllar: 3567-son nizom. 2025–2026 davri. Hisobotlarda yetishmayotgan izohlar va nazorat farqlari ko‘rsatiladi.',
          ),
        ],
      ),
    ),
  );
  Widget _button(IconData icon, String label, VoidCallback action) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: OutlinedButton.icon(
      onPressed: action,
      icon: Icon(icon),
      label: Padding(padding: const EdgeInsets.all(12), child: Text(label)),
    ),
  );
}

class NasPolicyPage extends StatefulWidget {
  const NasPolicyPage(this.c, {super.key});
  final AppController c;
  @override
  State<NasPolicyPage> createState() => _NasPolicyPageState();
}

class _NasPolicyPageState extends State<NasPolicyPage> {
  final inputs = <String, TextEditingController>{};
  String? regime, vat;
  String reporting = 'SMALL';
  bool accepted = false, saving = false;
  TextEditingController input(String key, [String initial = '']) =>
      inputs.putIfAbsent(key, () => TextEditingController(text: initial));
  AppController get c => widget.c;
  @override
  void initState() {
    super.initState();
    final old = c.nasPolicies.lastOrNull;
    if (old != null) {
      for (final key in [
        'organization',
        'stir',
        'address',
        'director',
        'accountant',
        'notes',
        'approved_by',
        'tax_basis',
        'vat_rate',
        'profit_rate',
        'turnover_rate',
        'books_start',
      ]) {
        input(key, old[key] as String? ?? '');
      }
      regime = old['regime'] as String;
      vat = old['vat_registered'] == true ? 'YES' : 'NO';
      reporting = old['reporting_class'] as String;
    }
    input('organization', c.company?['name'] as String? ?? '');
    input('effective_from', old == null ? _yearStart() : _today());
    input('books_start', _yearStart());
    input('vat_rate', '12');
    input('profit_rate', '15');
    input('turnover_rate', '4');
    input(
      'tax_basis',
      'Soliq kodeksi: QQS 258-modda, foyda 337-modda, aylanma 467-modda. Korxonaga tegishli toifa tekshirildi.',
    );
  }

  @override
  void dispose() {
    for (final v in inputs.values) {
      v.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hisob siyosati')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Stavka korxona toifasi, faoliyati va imtiyozlariga bog‘liq. Quyidagi odatiy stavkalarni o‘zingiz tekshirib tasdiqlang. Siyosat keyin tahrirlanmaydi; yangi sanadan yangi versiya qo‘shiladi.',
        ),
        const SizedBox(height: 16),
        for (final item in [
          ('organization', 'Tashkilot nomi'),
          ('stir', 'STIR'),
          ('address', 'Manzil'),
          ('director', 'Rahbar'),
          ('accountant', 'Bosh buxgalter'),
          ('effective_from', 'Amal qilish sanasi (YYYY-MM-DD)'),
          ('books_start', 'Hisob boshlangan sana (birinchi ochilish)'),
        ])
          field(input(item.$1), item.$2),
        choice('Soliq rejimi', regime, [
          {'id': 'TURNOVER', 'name': 'Aylanmadan olinadigan soliq'},
          {'id': 'PROFIT', 'name': 'Foyda solig‘i'},
        ], (v) => setState(() => regime = v)),
        choice('QQS to‘lovchisi', vat, [
          {'id': 'NO', 'name': 'QQSda ro‘yxatdan o‘tmagan'},
          {'id': 'YES', 'name': 'QQSda ro‘yxatdan o‘tgan'},
        ], (v) => setState(() => vat = v)),
        for (final item in [
          ('vat_rate', 'Oddiy QQS stavkasi (%)'),
          ('profit_rate', 'Foyda solig‘i stavkasi (%)'),
          ('turnover_rate', 'Aylanma solig‘i stavkasi (%)'),
        ])
          field(
            input(item.$1),
            item.$2,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
        choice('Hisobot tarkibi', reporting, [
          {'id': 'SMALL', 'name': 'Mikrofirma / kichik korxona'},
          {'id': 'GENERAL', 'name': 'Umumiy tarkib'},
        ], (v) => setState(() => reporting = v!)),
        const Text(
          'Ombor siyosati: har bir kirimdan keyin mahsulot va ombor bo‘yicha o‘rtacha tortilgan tannarx (AVECO). Boshqa baholash usulidagi eski qoldiqni kiritishdan oldin moslashtiring.',
        ),
        field(
          input('tax_basis'),
          'Soliq rejimi va stavkalarining huquqiy asosi',
        ),
        field(input('approved_by'), 'Hisob siyosatini tasdiqlovchi shaxs'),
        field(input('notes'), 'Hisobot izohlari va muhim hisob siyosati'),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: accepted,
          onChanged: (v) => setState(() => accepted = v!),
          title: const Text(
            'Korxona rejimi, stavkalar va sanalarni tekshirdim',
          ),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: const Text('Siyosatni tasdiqlash'),
        ),
      ],
    ),
  );
  Future<void> save() async {
    try {
      if (!accepted || regime == null || vat == null) nasFail('NAS_POLICY');
      if (input('stir').text.isNotEmpty &&
          !RegExp(r'^\d{9}$').hasMatch(input('stir').text.trim())) {
        nasFail('NAS_POLICY');
      }
      setState(() => saving = true);
      await c.saveNasPolicy({
        for (final e in inputs.entries) e.key: e.value.text.trim(),
        'regime': regime,
        'vat_registered': vat == 'YES',
        'reporting_class': reporting,
        'inventory_method': 'AVECO',
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

class _ManualLine {
  Json extra = {};
  String? code, cash, party, flow, fxRow;
  String hint = '';
  String taxType = 'OTHER';
  bool leaseInterest = false;
  final dr = TextEditingController(text: '0'),
      cr = TextEditingController(text: '0'),
      due = TextEditingController(),
      foreign = TextEditingController(text: '0'),
      rate = TextEditingController(text: '0'),
      currency = TextEditingController(text: 'USD');
  void dispose() {
    for (final t in [dr, cr, due, foreign, rate, currency]) {
      t.dispose();
    }
  }
}

class NasManualPage extends StatefulWidget {
  const NasManualPage(this.c, {this.correction, super.key});
  final AppController c;
  final Json? correction;
  @override
  State<NasManualPage> createState() => _NasManualPageState();
}

class _NasManualPageState extends State<NasManualPage> {
  AppController get c => widget.c;
  final date = TextEditingController(text: _today()),
      document = TextEditingController(),
      memo = TextEditingController();
  final lines = [_ManualLine(), _ManualLine()];
  String kind = 'NORMAL', equity = '100';
  String? template;
  String? operationType;
  final templates = {for (final t in nasJournalTemplates) t.name: t};
  bool saving = false;
  @override
  void initState() {
    super.initState();
    final old = widget.correction;
    if (old == null) return;
    date.text = old['date'] as String;
    document.text = old['document'] as String;
    memo.text = old['memo'] as String;
    kind = old['kind'] as String;
    equity = old['equity_row'] as String? ?? '100';
    operationType = old['operation_type_id'] as String?;
    for (final l in lines) {
      l.dispose();
    }
    lines.clear();
    for (final source in entryLines(old)) {
      final l = _ManualLine();
      l.extra = {...source};
      for (final key in [
        'account',
        'debit',
        'credit',
        'cash_account_id',
        'cash_flow',
        'party_id',
        'due_date',
        'tax_type',
        'profit_row',
        'currency',
        'foreign_amount',
        'exchange_rate',
        'fx_row',
      ]) {
        l.extra.remove(key);
      }
      l.code = source['account'] as String;
      l.cash = source['cash_account_id'] as String?;
      l.party = source['party_id'] as String?;
      l.flow = source['cash_flow'] as String?;
      l.fxRow = source['fx_row'] as String?;
      l.dr.text = source['debit'] as String;
      l.cr.text = source['credit'] as String;
      l.due.text = source['due_date'] as String? ?? '';
      l.taxType = source['tax_type'] as String? ?? 'OTHER';
      l.leaseInterest = source['profit_row'] == '190';
      l.currency.text = source['currency'] as String? ?? 'USD';
      l.foreign.text = source['foreign_amount'] as String? ?? '0';
      l.rate.text = source['exchange_rate'] as String? ?? '0';
      lines.add(l);
    }
  }

  @override
  void dispose() {
    date.dispose();
    document.dispose();
    memo.dispose();
    for (final l in lines) {
      l.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.correction == null ? 'Qo‘lda provodka' : 'Hujjatni tahrirlash',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Summalar so‘mda. Ish haqi, amortizatsiya, ishlab chiqarish va boshqa hujjatlar uchun ko‘p satrli yozuv. Savdo tovari 2910 uchun ombor formalaridan foydalaning.',
        ),
        NasOperationTypePicker(
          c,
          baseKind: 'MANUAL',
          value: operationType,
          onChanged: (r) => setState(() {
            operationType = r?['id'] as String?;
            if (memo.text.trim().isEmpty && r != null) {
              memo.text = (r['description'] as String? ?? '').isEmpty
                  ? r['name'] as String
                  : r['description'] as String;
            }
          }),
        ),
        choice(
          'Boshlang‘ich provodka namunasi (ixtiyoriy)',
          template,
          [
            for (final t in templates.keys) {'id': t, 'name': t},
          ],
          (v) => setState(() {
            final removed = [...lines];
            WidgetsBinding.instance.addPostFrameCallback((_) {
              for (final l in removed) {
                l.dispose();
              }
            });
            lines.clear();
            template = v;
            final selected = templates[v]!;
            for (final item in selected.lines) {
              lines.add(
                _ManualLine()
                  ..code = item.account
                  ..flow = item.flow
                  ..hint =
                      '${item.side == 'D' ? 'Debet' : 'Kredit'}: ${item.label}'
                  ..dr.text = item.side == 'D' ? '' : '0'
                  ..cr.text = item.side == 'C' ? '' : '0',
              );
            }
            memo.text = v!;
            equity = selected.equity;
          }),
        ),
        if (template != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              '${templates[template]!.explanation}\nManba: ${templates[template]!.source}',
            ),
          ),
        choice(
          'Yozuv turi',
          kind,
          [
            {'id': 'NORMAL', 'name': 'Odatiy operatsiya'},
            if (widget.correction == null)
              {'id': 'OPENING', 'name': 'Boshlang‘ich qoldiq'},
          ],
          (v) => setState(() {
            kind = v!;
            if (kind == 'OPENING' && c.nasPolicies.isNotEmpty) {
              date.text = c.nasPolicies.first['books_start'] as String;
            }
          }),
        ),
        field(date, 'Hujjat sanasi (YYYY-MM-DD)'),
        field(document, 'Asos hujjati raqami'),
        field(memo, 'Operatsiya mazmuni'),
        choice('Kapital o‘zgarishining sababi (qatnashsa)', equity, [
          for (final r
              in c.nas!.catalog
                  .form('equity')
                  .where((r) => equityRows.contains(r['code'])))
            {'id': r['code'], 'name': '${r['code']} · ${r['name']}'},
        ], (v) => setState(() => equity = v!)),
        for (var i = 0; i < lines.length; i++) lineCard(i),
        OutlinedButton.icon(
          onPressed: () => setState(() => lines.add(_ManualLine())),
          icon: const Icon(Icons.add),
          label: const Text('Satr qo‘shish'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: saving ? null : preview,
          child: const Text('Provodkani ko‘rish'),
        ),
      ],
    ),
  );
  Widget lineCard(int index) {
    final l = lines[index], code = l.code ?? '';
    final cash = code.length == 4 && isCash(code),
        party = {'4010', '6010'}.contains(code);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${index + 1}-satr${l.hint.isEmpty ? '' : ' · ${l.hint}'}',
                  ),
                ),
                if (lines.length > 2)
                  IconButton(
                    onPressed: () {
                      setState(() => lines.removeAt(index));
                      l.dispose();
                    },
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
            NasAccountButton(
              accounts: _postingAccounts(c, '2026-12-31'),
              value: l.code,
              onChanged: (v) => setState(() {
                l.extra.clear();
                l.code = v;
                l.cash = null;
                l.party = null;
                l.flow = null;
              }),
            ),
            field(
              l.dr,
              'Debet (UZS)',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
            ),
            field(
              l.cr,
              'Kredit (UZS)',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
            ),
            if (cash) ...[
              choice('Pul hisobi', l.cash, [
                for (final a
                    in c
                        .rows('accounts')
                        .where(
                          (a) =>
                              (a['gl_account'] ??
                                  (a['type'] == 'BANK' ? '5110' : '5010')) ==
                              code,
                        ))
                  {'id': a['id'], 'name': a['name']},
              ], (v) => setState(() => l.cash = v)),
              if (kind != 'OPENING')
                choice('Pul oqimi satri', l.flow, [
                  for (final r
                      in c.nas!.catalog
                          .form('cash_flow')
                          .where((r) => cashFlowRows.contains(r['code'])))
                    {'id': r['code'], 'name': '${r['code']} · ${r['name']}'},
                  {'id': 'INTERNAL', 'name': 'Ichki kassa/bank o‘tkazmasi'},
                  {
                    'id': 'FX',
                    'name': 'Valyutani qayta baholash (haqiqiy pul oqimi emas)',
                  },
                ], (v) => setState(() => l.flow = v)),
              if (isForeignCash(code)) ...[
                field(l.currency, 'Asl valyuta kodi (USD, EUR...)'),
                field(l.foreign, 'Asl valyutadagi summa (qayta baholashda 0)'),
                field(l.rate, 'Markaziy bank kursi / 1 birlik uchun UZS'),
                if (kind != 'OPENING' && l.flow != 'FX')
                  choice('Valyuta harakati izohi', l.fxRow, [
                    for (final r
                        in c.nas!.catalog
                            .form('fx_cash')
                            .where(
                              (r) => {
                                ...fxReceiptRows,
                                ...fxPaymentRows,
                              }.contains(r['code']),
                            ))
                      {'id': r['code'], 'name': '${r['code']} · ${r['name']}'},
                  ], (v) => setState(() => l.fxRow = v)),
              ],
            ],
            if (party) ...[
              choice(
                'Kontragent',
                l.party,
                [
                  for (final p in c.rows(
                    code == '4010' ? 'customers' : 'suppliers',
                  ))
                    {'id': p['id'], 'name': p['name']},
                ],
                (v) => setState(() {
                  l.party = v;
                  l.extra.remove('settlement_id');
                }),
              ),
              field(l.due, 'To‘lov muddati YYYY-MM-DD (ixtiyoriy)'),
            ],
            if ({'4410', '6410'}.contains(code))
              choice('Soliq analitikasi', l.taxType, [
                for (final t in ['VAT', 'PROFIT', 'TURNOVER', 'OTHER'])
                  {'id': t, 'name': t},
              ], (v) => setState(() => l.taxType = v!)),
            if (code == '9690')
              CheckboxListTile(
                value: l.leaseInterest,
                onChanged: (v) => setState(() => l.leaseInterest = v!),
                title: const Text('Moliyaviy ijara foizi — 2-shakl 190-satr'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> preview() async {
    try {
      final entry = <String, dynamic>{
        'id': const Uuid().v4(),
        'date': nasDate(date.text.trim()),
        'document': document.text.trim(),
        'memo': memo.text.trim(),
        'kind': kind,
        'equity_row': equity,
        if (operationType != null) ...{
          'operation_type_id': operationType,
          'operation_type_name': c
              .rows('operation_types')
              .where((r) => r['id'] == operationType)
              .firstOrNull?['name'],
          'operation_type_version': c
              .rows('operation_types')
              .where((r) => r['id'] == operationType)
              .firstOrNull?['version'],
        },
        'lines': [
          for (final l in lines)
            {
              ...l.extra,
              'account': l.code ?? '',
              'debit': number(l.dr.text),
              'credit': number(l.cr.text),
              if (l.cash != null) 'cash_account_id': l.cash,
              if (l.flow != null) 'cash_flow': l.flow,
              if (l.party != null) ...{
                'party_id': l.party,
                'settlement_id': l.extra['settlement_id'] ?? 'pending',
              },
              if (l.due.text.trim().isNotEmpty)
                'due_date': nasDate(l.due.text.trim()),
              if ({'4410', '6410'}.contains(l.code)) 'tax_type': l.taxType,
              if (l.code == '9690' && l.leaseInterest) 'profit_row': '190',
              if (l.code != null && isForeignCash(l.code!)) ...{
                'currency': l.currency.text.trim(),
                'foreign_amount': l.foreign.text.trim(),
                'exchange_rate': l.rate.text.trim(),
                if (l.fxRow != null) 'fx_row': l.fxRow,
              },
            },
        ],
      };
      for (final l in entryLines(entry)) {
        if (l['settlement_id'] == 'pending' ||
            widget.correction != null &&
                l['settlement_id'] == widget.correction!['id']) {
          l['settlement_id'] = entry['id'];
        }
      }
      c.nas!.catalog.validateEntry(entry);
      if (!await confirmNasEntry(
            context,
            entry,
            catalog: c.nas!.catalog,
            locale: c.locale,
          ) ||
          !mounted) {
        return;
      }
      setState(() => saving = true);
      if (widget.correction == null) {
        await c.postNasManual(entry);
      } else {
        final reason = await askText(context, 'Tahrirlash sababi');
        if (reason == null || !mounted) return;
        await c.correctNasManual(widget.correction!, entry, reason);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

Future<bool> confirmNasEntry(
  BuildContext context,
  Json entry, {
  NasCatalog? catalog,
  String locale = 'uz',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Provodkani tasdiqlash'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${entry['date']} · ${entry['document']}\n${entry['memo']}'),
              if (entry['operation_type_name'] != null)
                Text('Operatsiya turi: ${entry['operation_type_name']}'),
              nasJournalLines(entryLines(entry)),
              if (catalog != null)
                nasReadingPanel(catalog, entry, locale: locale),
              const Text(
                'Tasdiqlangach yozuv jurnalga kiritiladi va qoldiqlar o‘zgaradi. Tuzatish teskari yozuv bilan bajariladi.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Bekor'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Tasdiqlash'),
          ),
        ],
      ),
    ) ??
    false;

class NasJournalPage extends StatelessWidget {
  const NasJournalPage(this.c, {super.key, this.account});
  final AppController c;
  final String? account;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: Text(
          account == null ? 'Jurnal va bosh kitob' : 'Bosh kitob · $account',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          NasExportMenu(
            c: c,
            filePrefix: account == null
                ? 'BHMS-jurnal'
                : 'BHMS-ledger-$account',
            label: account == null
                ? 'Jurnalni yuklash'
                : 'Bosh kitobni yuklash',
            document: () async => NasExportDocument.journal(
              c.nas!.catalog,
              c.nasJournal,
              account: account,
              organization:
                  c.nasPolicies.lastOrNull?['organization'] as String? ??
                  'Mahalliy hisob',
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => NasAnalysisPage(c, account: account),
              ),
            ),
            icon: const Icon(Icons.manage_search),
            label: const Text('Davr va analitika bo‘yicha karta'),
          ),
          if (account == null)
            OutlinedButton.icon(
              onPressed: () async {
                final code = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Bosh kitob hisobvarag‘i'),
                    content: NasAccountButton(
                      accounts: _postingAccounts(c, '2026-12-31'),
                      value: null,
                      onChanged: (v) => Navigator.pop(ctx, v),
                    ),
                  ),
                );
                if (code != null && context.mounted) {
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => NasJournalPage(c, account: code),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.search),
              label: const Text('Hisobvaraq bo‘yicha bosh kitob'),
            ),
          if (c.nasJournal.isEmpty)
            const Text(
              'Jurnal bo‘sh. Hisob siyosati va boshlang‘ich qoldiqlardan boshlang.',
            ),
          for (final e in c.nasJournal.reversed.where(
            (e) =>
                account == null ||
                entryLines(e).any((l) => l['account'] == account),
          ))
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${e['date']} · ${e['document']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('${e['memo']}\n${e['kind']} · ${e['id']}'),
                    nasJournalLines(
                      account == null
                          ? entryLines(e)
                          : entryLines(e)
                                .where((l) => l['account'] == account)
                                .toList(),
                    ),
                    nasReadingPanel(c.nas!.catalog, e, locale: c.locale),
                    TextButton.icon(
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Hujjat va tahrir tarixini ochish'),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => NasDocumentPage(c, e['id'] as String),
                        ),
                      ),
                    ),
                    if (e['tax'] != null)
                      Text(
                        'Soliq: ${e['tax']['type']} · stavka ${e['tax']['rate']}%',
                      ),
                    if (e['reversal_of'] != null)
                      Text('Asl yozuv: ${e['reversal_of']}'),
                    if (!{'CLOSING', 'REVERSAL'}.contains(e['kind']) &&
                        !c.nasJournal.any((r) => r['reversal_of'] == e['id']))
                      TextButton.icon(
                        onPressed: () => _reverse(context, e),
                        icon: const Icon(Icons.undo),
                        label: const Text('Teskari yozuv'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
  Future<void> _reverse(BuildContext context, Json source) async {
    final values = await nasDocumentDialog(
      context,
      'Teskari yozuv',
      initialDate: _today(),
    );
    if (values == null || !context.mounted) return;
    try {
      await c.reverseNas(
        source['id'] as String,
        values['date'] as String,
        values['document'] as String,
        values['reason'] as String,
      );
    } catch (e) {
      if (context.mounted) showError(context, c, e);
    }
  }
}

Future<Json?> nasDocumentDialog(
  BuildContext context,
  String title, {
  String? initialDate,
}) async {
  final date = TextEditingController(text: initialDate ?? _today()),
      doc = TextEditingController(),
      reason = TextEditingController();
  final result = await showDialog<Json>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            field(date, 'Sana (YYYY-MM-DD)'),
            field(doc, 'Asos hujjati raqami'),
            field(reason, 'Sabab / operatsiya mazmuni'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Bekor'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, {
            'date': date.text.trim(),
            'document': doc.text.trim(),
            'reason': reason.text.trim(),
          }),
          child: const Text('Tasdiqlash'),
        ),
      ],
    ),
  );
  // Let the dialog route finish disposing its fields before disposing controllers.
  await Future<void>.delayed(const Duration(milliseconds: 300));
  date.dispose();
  doc.dispose();
  reason.dispose();
  return result;
}

class NasReportPage extends StatefulWidget {
  const NasReportPage(this.c, {super.key});
  final AppController c;
  @override
  State<NasReportPage> createState() => _NasReportPageState();
}

class _NasReportPageState extends State<NasReportPage> {
  AppController get c => widget.c;
  final from = TextEditingController(text: _yearStart()),
      to = TextEditingController(text: _today());
  String type = 'balance';
  bool thousands = true, busy = false;
  Json? report;
  final names = {
    'balance': '1-shakl · Buxgalteriya balansi',
    'profit': '2-shakl · Moliyaviy natijalar',
    'equity': 'Xususiy kapital',
    'cash_flow': 'Pul oqimlari',
    'fx_cash': 'Valyuta pul harakati',
    'trial': 'Aylanma-saldo',
  };
  @override
  void dispose() {
    from.dispose();
    to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Milliy hisobotlar')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        field(from, 'Davr boshi (YYYY-MM-DD)'),
        field(to, 'Davr oxiri (YYYY-MM-DD)'),
        FilledButton(
          onPressed: busy ? null : load,
          child: Text(busy ? 'Hisoblanmoqda...' : 'Hisobotlarni hisoblash'),
        ),
        const SizedBox(height: 16),
        choice('Shakl', type, [
          for (final e in names.entries) {'id': e.key, 'name': e.value},
        ], (v) => setState(() => type = v!)),
        SwitchListTile(
          value: thousands,
          onChanged: (v) => setState(() => thousands = v),
          title: Text(
            thousands
                ? 'Birlik: ming so‘m (5 kasr xonagacha)'
                : 'Birlik: so‘m (tiyin aniqligida)',
          ),
        ),
        if (report != null) ...[
          Text(
            '${report!['policy']['organization']}\n${report!['from']} — ${report!['to']}\nBHMS / 3567 · Tekshirish uchun loyiha',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (report!['policy']['reporting_class'] == 'SMALL')
            const Text(
              'Kichik korxona tarkibi: balans va moliyaviy natijalar. Qo‘shimcha shakllar ichki tahlil uchun ham mavjud.',
            ),
          const SizedBox(height: 16),
          table(),
          const SizedBox(height: 16),
          NasExportMenu(
            c: c,
            filePrefix: 'BHMS-$type',
            label: 'Shaklni yuklash',
            document: () async => NasExportDocument.reports(
              report!,
              type: type,
              thousands: thousands,
            ),
          ),
          NasExportMenu(
            c: c,
            filePrefix: 'BHMS-barcha-hisobotlar',
            label: 'Barcha shakllarni yuklash',
            document: () async =>
                NasExportDocument.reports(report!, thousands: thousands),
          ),
          OutlinedButton.icon(
            onPressed: exportCsv,
            icon: const Icon(Icons.download_outlined),
            label: const Text('Shaklni CSV faylga saqlash'),
          ),
          OutlinedButton.icon(
            onPressed: () => _saveNasFile(
              c,
              context,
              'BHMS-hisobotlar-${report!['to']}.json',
              'application/json',
              const JsonEncoder.withIndent('  ').convert(report),
            ),
            icon: const Icon(Icons.data_object),
            label: const Text('Barcha hisobotlar · JSON'),
          ),
          const SizedBox(height: 16),
          Text('Nazoratlar', style: Theme.of(context).textTheme.titleMedium),
          for (final e in (report!['checks'] as Json).entries)
            ListTile(
              dense: true,
              leading: Icon(
                e.value == '0'
                    ? Icons.check_circle_outline
                    : Icons.error_outline,
                color: e.value == '0' ? Colors.green : Colors.red,
              ),
              title: Text(_checkName(e.key)),
              subtitle: Text('${nasDisplay(e.value)} UZS farq'),
            ),
          ExpansionTile(
            title: const Text('Muddati o‘tgan qarzlar'),
            children: [
              for (final d in (report!['overdue_debts'] as List).cast<Json>())
                ListTile(
                  title: Text(
                    '${recordName(c, d['type'] == 'RECEIVABLE' ? 'customers' : 'suppliers', d['party_id'])} · ${d['remaining_amount']} UZS',
                  ),
                  subtitle: Text(
                    '${d['document']} · ${d['due_date']}\nTashkilotga bog‘liq bo‘lmagan sabablar hujjat bilan alohida izohlanadi.',
                  ),
                ),
            ],
          ),
          Text(
            'Izohlar va to‘liqlik',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final warning in report!['warnings'] as List)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('• $warning'),
            ),
          Text('Hisob siyosati izohi: ${report!['policy']['notes'] ?? '—'}'),
        ],
      ],
    ),
  );
  String _checkName(String key) =>
      const {
        'trial_difference_minor': 'Debet = kredit',
        'inventory_difference_minor':
            'Ombor analitikasi = ombordagi balans qiymati',
        'balance_difference_minor': 'Aktiv = kapital + majburiyat',
        'opening_balance_difference_minor': 'Ochilish balansi',
        'cash_difference_minor': 'Pul oqimi = pul qoldig‘i o‘zgarishi',
        'fx_difference_minor': 'Valyuta pul harakati',
        'equity_difference_minor': 'Kapital ochilish + harakat = yopilish',
      }[key] ??
      key;
  Future<void> load() async {
    try {
      setState(() => busy = true);
      final result = await c.nas!.reports(from.text.trim(), to.text.trim());
      if (mounted) setState(() => report = result);
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<String> get columns => nasReportColumns(type);
  List<Object?> values(Json row) => nasReportValues(type, row);

  Widget table() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: DataTable(
      dataRowMinHeight: 52,
      dataRowMaxHeight: 100,
      columns: [
        const DataColumn(label: Text('Satr')),
        const DataColumn(label: Text('Ko‘rsatkich')),
        for (final name in columns)
          DataColumn(label: Text(name), numeric: true),
      ],
      rows: [
        for (final r in (report![type] as List).cast<Json>())
          DataRow(
            onSelectChanged: type == 'trial'
                ? (v) => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          NasJournalPage(c, account: r['code'] as String),
                    ),
                  )
                : null,
            cells: [
              DataCell(Text(r['code'] as String)),
              DataCell(
                SizedBox(
                  width: 230,
                  child: Text(
                    r['name'] as String,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              for (final v in values(r))
                DataCell(Text(nasDisplay(v, thousands: thousands))),
            ],
          ),
      ],
    ),
  );
  Future<void> exportCsv() async {
    String cell(Object? text) {
      var s = text?.toString() ?? '';
      if (RegExp(r'^[=+@\t\r]').hasMatch(s)) s = "'$s";
      return '"${s.replaceAll('"', '""')}"';
    }

    final rows = <List<Object?>>[
      [
        '${names[type]} · BHMS / 3567 · loyiha',
        report!['from'],
        report!['to'],
        thousands ? 'ming so‘m' : 'UZS',
      ],
      ['Satr', 'Ko‘rsatkich', ...columns],
      for (final r in (report![type] as List).cast<Json>())
        [
          "'${r['code']}",
          r['name'],
          for (final v in values(r))
            v == null ? '' : nasDisplay(v, thousands: thousands),
        ],
      [
        'Izoh',
        'Yakuniy topshirishdan oldin barcha izohlar va nazoratlarni tekshiring.',
      ],
    ];
    await _saveNasFile(
      c,
      context,
      'BHMS-$type-${report!['to']}.csv',
      'text/csv',
      '\uFEFF${rows.map((r) => r.map(cell).join(';')).join('\r\n')}\r\n',
    );
  }
}

class NasTaxPage extends StatelessWidget {
  const NasTaxPage(this.c, {super.key});
  final AppController c;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Soliq hisobi')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Soliq bazasi buxgalteriya foydasi bilan doim teng bo‘lmaydi. Imtiyozlar, chegirilmaydigan xarajatlar va soliq davrini tekshirib, hisob-kitobni tasdiqlang.',
          ),
          if (c.nasPolicies.isNotEmpty)
            Text(
              '\nRejim: ${c.nasPolicies.last['regime']} · QQS: ${c.nasPolicies.last['vat_registered'] == true ? 'ro‘yxatdan o‘tgan' : 'ro‘yxatdan o‘tmagan'}\nAmal sanasi: ${c.nasPolicies.last['effective_from']}',
            ),
          const SizedBox(height: 16),
          for (final item in [
            ('TAX_ASSESSMENT', 'Soliq hisoblash'),
            ('VAT_OFFSET', 'QQS bo‘yicha 4410 qoldig‘ini hisobga olish'),
            ('TAX_OFFSET', 'Soliq bo‘naklarini 6410 qarziga hisobga olish'),
            ('TAX_PAYMENT', 'Soliq to‘lash / bo‘nak'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => NasTaxForm(c, item.$1),
                  ),
                ),
                child: Text(item.$2),
              ),
            ),
          Text('Soliq registri', style: Theme.of(context).textTheme.titleLarge),
          for (final e in c.nasJournal.reversed.where((e) => e['tax'] != null))
            Card(
              child: ListTile(
                title: Text(
                  '${e['date']} · ${e['document']} · ${e['tax']['type']} ${e['tax']['reversal'] == true ? '(teskari)' : ''}',
                ),
                subtitle: Text(
                  'Baza: ${nasDisplay(e['tax']['base_minor'])} UZS\nStavka: ${e['tax']['rate']}% · QQS/soliq: ${nasDisplay(e['tax']['vat_minor'] ?? e['tax']['tax_minor'])} UZS\n${e['tax']['basis'] ?? ''}',
                ),
              ),
            ),
          const SizedBox(height: 16),
          const Text(
            'Bu registr moliyaviy hisobga xizmat qiladi. Soliq deklaratsiyasi, EHF va davlatga elektron yuborish alohida rasmiy shakl va integratsiyani talab qiladi.',
          ),
        ],
      ),
    ),
  );
}

class NasTaxForm extends StatefulWidget {
  const NasTaxForm(this.c, this.kind, {super.key});
  final AppController c;
  final String kind;
  @override
  State<NasTaxForm> createState() => _NasTaxFormState();
}

class _NasTaxFormState extends State<NasTaxForm> {
  final date = TextEditingController(text: _today()),
      doc = TextEditingController(),
      reason = TextEditingController(),
      amount = TextEditingController(text: '0'),
      base = TextEditingController(text: '0'),
      periodFrom = TextEditingController(text: _yearStart()),
      periodTo = TextEditingController(text: _today());
  String taxType = 'PROFIT';
  String? account;
  bool advance = false, saving = false;
  AppController get c => widget.c;
  @override
  void initState() {
    super.initState();
    taxType = c.nasPolicies.lastOrNull?['regime'] as String? ?? 'PROFIT';
  }

  @override
  void dispose() {
    for (final t in [date, doc, reason, amount, base, periodFrom, periodTo]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Soliq hujjati')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        field(date, 'Hisob sanasi (YYYY-MM-DD)'),
        field(doc, 'Asos hujjati raqami'),
        field(reason, 'Soliq bazasi / to‘lov asosi va izohi'),
        if (widget.kind != 'VAT_OFFSET')
          choice('Soliq turi', taxType, [
            for (final t
                in widget.kind == 'TAX_ASSESSMENT'
                    ? ['PROFIT', 'TURNOVER']
                    : ['PROFIT', 'TURNOVER', 'VAT', 'OTHER'])
              {'id': t, 'name': t},
          ], (v) => setState(() => taxType = v!)),
        if (widget.kind == 'TAX_ASSESSMENT') ...[
          field(periodFrom, 'Soliq davri boshi (YYYY-MM-DD)'),
          field(periodTo, 'Soliq davri oxiri (YYYY-MM-DD)'),
          const Text(
            'Davr boshidan o‘sib boruvchi, soliq tuzatishlari kiritilgan bazani yozing. Avval hisoblangan summa qayta qo‘shilmaydi. Ustma-ust tushadigan turli davr boshlarini aralashtirmang. Stavka hujjat sanasidagi hisob siyosatidan olinadi.',
          ),
          field(
            base,
            'Soliq bazasi (UZS)',
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
        ] else
          field(
            amount,
            'Summa (UZS)',
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
        if (widget.kind == 'TAX_PAYMENT') ...[
          choice(
            'Pul hisobi',
            account,
            c.rows('accounts'),
            (v) => setState(() => account = v),
          ),
          CheckboxListTile(
            value: advance,
            onChanged: (v) => setState(() => advance = v!),
            title: const Text(
              'Bo‘nak to‘lov — 4410 (hisoblangan qarzni to‘lash — 6410)',
            ),
          ),
        ],
        FilledButton(
          onPressed: saving ? null : preview,
          child: const Text('Provodkani ko‘rish'),
        ),
      ],
    ),
  );
  Future<void> preview() async {
    try {
      final payload = <String, dynamic>{
        'accounting': {
          'date': nasDate(date.text.trim()),
          'document': doc.text.trim(),
        },
        'reason': reason.text.trim(),
        if (widget.kind == 'TAX_ASSESSMENT') ...{
          'tax_type': taxType,
          'base': number(base.text),
          'period_from': periodFrom.text.trim(),
          'period_to': periodTo.text.trim(),
        } else ...{
          'amount': number(amount.text, positive: true),
          'tax_type': widget.kind == 'VAT_OFFSET' ? 'VAT' : taxType,
          'account_id': account,
          'advance': advance,
        },
      };
      final proposed = await c.nas!.proposal(widget.kind, payload);
      if (!mounted) return;
      if (!await confirmNasEntry(
            context,
            proposed,
            catalog: c.nas!.catalog,
            locale: c.locale,
          ) ||
          !mounted) {
        return;
      }
      setState(() => saving = true);
      await c.enqueue(widget.kind, payload);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

class NasOffbalancePage extends StatefulWidget {
  const NasOffbalancePage(this.c, {super.key});
  final AppController c;
  @override
  State<NasOffbalancePage> createState() => _NasOffbalancePageState();
}

class _NasOffbalancePageState extends State<NasOffbalancePage> {
  final date = TextEditingController(text: _today()),
      doc = TextEditingController(),
      memo = TextEditingController(),
      amount = TextEditingController(text: '0');
  String? code;
  bool removing = false, saving = false;
  List<Json> rows = [];
  AppController get c => widget.c;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final value = await c.nas!.offbalance();
    if (mounted) setState(() => rows = value);
  }

  @override
  void dispose() {
    for (final t in [date, doc, memo, amount]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totals = <String, BigInt>{};
    for (final row in rows) {
      totals[row['account'] as String] =
          (totals[row['account']] ?? BigInt.zero) +
          scaled(row['amount'] as String, 2, signed: true);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Balansdan tashqari hisob')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            '001–016 alohida oddiy yozuv bilan yuritiladi va balansning debet-kredit tengligiga qo‘shilmaydi. Tuzatishda asl yozuvni o‘chirmang; qarama-qarshi harakat kiriting.',
          ),
          for (final t in totals.entries)
            ListTile(
              title: Text(
                '${t.key} · ${c.nas!.catalog.accounts('2026-12-31')[t.key]?['name']}',
              ),
              trailing: Text('${decimalText(t.value)} UZS'),
            ),
          const Divider(),
          NasAccountButton(
            accounts: _postingAccounts(c, '2026-12-31', offbalance: true),
            value: code,
            onChanged: (v) => setState(() => code = v),
          ),
          field(date, 'Sana (YYYY-MM-DD)'),
          field(doc, 'Asos hujjati raqami'),
          field(memo, 'Operatsiya mazmuni'),
          field(amount, 'Summa (UZS)'),
          SwitchListTile(
            value: removing,
            onChanged: (v) => setState(() => removing = v),
            title: Text(removing ? 'Chiqim / kamayish' : 'Kirim / ko‘payish'),
          ),
          FilledButton(
            onPressed: saving ? null : post,
            child: const Text('Yozuvni tasdiqlash'),
          ),
          const SizedBox(height: 20),
          for (final r in rows.reversed)
            ListTile(
              title: Text('${r['date']} · ${r['account']} · ${r['amount']}'),
              subtitle: Text('${r['document']} · ${r['memo']}'),
            ),
        ],
      ),
    );
  }

  Future<void> post() async {
    try {
      final value =
          minor(number(amount.text, positive: true)) *
          (removing ? -BigInt.one : BigInt.one);
      final item = <String, dynamic>{
        'id': const Uuid().v4(),
        'date': nasDate(date.text.trim()),
        'document': doc.text.trim(),
        'memo': memo.text.trim(),
        'account': code ?? '',
        'amount': decimalText(value),
      };
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Balansdan tashqari yozuv'),
          content: Text(
            '${item['date']} · $code\n${item['amount']} UZS\n${item['document']}\n${item['memo']}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Bekor'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tasdiqlash'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      setState(() => saving = true);
      await c.postNasOffbalance(item);
      await load();
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

Future<void> _saveNasFile(
  AppController c,
  BuildContext context,
  String name,
  String mime,
  String content,
) async {
  try {
    final saved = await const NasFiles().save(
      name,
      mime,
      Uint8List.fromList(utf8.encode(content)),
    );
    if (saved) {
      await c.recordNasActivity(
        'EXPORT',
        'export',
        name,
        name,
        after: {'format': name.split('.').last, 'title': name},
      );
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(saved ? 'Fayl saqlandi.' : 'Saqlash bekor qilindi.'),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Faylni saqlab bo‘lmadi. Android saqlash oynasini tekshiring.',
          ),
        ),
      );
    }
  }
}

class NasBackupPage extends StatefulWidget {
  const NasBackupPage(this.c, {super.key});
  final AppController c;
  @override
  State<NasBackupPage> createState() => _NasBackupPageState();
}

class _NasBackupPageState extends State<NasBackupPage> {
  AppController get c => widget.c;
  bool busy = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Zaxira, tiklash va davrni yopish')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        NasBackupPanel(c),
        const SizedBox(height: 28),
        Text('Yopilgan davr: ${c.nasLockedThrough ?? 'yo‘q'}'),
        const Text(
          'Yilni yopishda 9xxx hisoblari 9910 orqali 8710ga o‘tkaziladi. Shu yilga yangi yozuv kiritish bloklanadi. Joriy yil yakunlanmaguncha uni yopmang.',
        ),
        OutlinedButton(
          onPressed: busy || c.busy || c.nas == null ? null : closeYear,
          child: const Text('Yakunlangan yilni yopish'),
        ),
      ],
    ),
  );
  Future<void> closeYear() async {
    try {
      final yearText = await askText(
        context,
        'Yakunlangan yil (masalan, 2025)',
      );
      if (yearText == null || !mounted) return;
      final year = int.tryParse(yearText);
      if (year == null || year >= DateTime.now().year) {
        nasFail('NAS_CLOSE_FUTURE');
      }
      final values = await nasDocumentDialog(
        context,
        '$year-yilni yopish',
        initialDate: '$year-12-31',
      );
      if (values == null || !mounted) return;
      if (values['date'] != '$year-12-31') nasFail('NAS_DATE');
      setState(() => busy = true);
      await c.closeNasYear(
        year,
        values['document'] as String,
        values['reason'] as String,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$year-yil yopildi.')));
      }
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
