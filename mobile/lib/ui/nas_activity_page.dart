import 'package:flutter/material.dart';

import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas.dart';
import 'app.dart';
import 'forms.dart';
import 'nas_accounting.dart';
import 'nas_operation_types.dart';
import 'nas_widgets.dart';

const nasActivityNames = {
  'CREATE': 'Yaratildi',
  'EDIT': 'Tahrirlandi',
  'POST': 'Tasdiqlandi',
  'REVERSE': 'Teskari yozuv',
  'CLOSE': 'Davr yopildi',
  'POLICY': 'Hisob siyosati',
  'OFFBALANCE': 'Balansdan tashqari',
  'RESTORE': 'Zaxiradan tiklandi',
  'EXPORT': 'Fayl saqlandi',
  'BACKUP': 'Zaxira',
};
const nasResourceNames = {
  'journal': 'Hujjatlar',
  'drafts': 'Qoralamalar',
  'operation_types': 'Operatsiya turlari',
  'products': 'Mahsulotlar',
  'warehouses': 'Omborlar',
  'branches': 'Filiallar',
  'accounts': 'Pul hisoblari',
  'customers': 'Mijozlar',
  'suppliers': 'Yetkazib beruvchilar',
  'expense_categories': 'Xarajat turlari',
  'policies': 'Hisob siyosati',
  'periods': 'Yopilgan davrlar',
  'offbalance': 'Balansdan tashqari',
  'backup': 'Zaxira va tiklash',
  'export': 'Eksport',
};
const _fieldNames = {
  'name': 'Nomi',
  'phone': 'Telefon',
  'sku': 'SKU',
  'unit': 'O‘lchov birligi',
  'sale_price': 'Sotuv narxi',
  'purchase_price': 'Xarid narxi',
  'inventory_account': 'Ombor hisobvarag‘i',
  'gl_account': 'Pul hisobvarag‘i',
  'currency': 'Valyuta',
  'current_balance': 'Joriy qoldiq',
  'branch_id': 'Filial',
  'type': 'Hisob turi',
  'is_active': 'Faol',
  'base_kind': 'Asosiy amal',
  'description': 'Mazmun',
  'date': 'Sana',
  'document': 'Hujjat raqami',
  'memo': 'Operatsiya mazmuni',
  'closed_through': 'Davr yopilgan sana',
  'reason': 'Sabab',
  'organization': 'Tashkilot',
  'effective_from': 'Amal qilish sanasi',
  'amount': 'Summa',
  'account': 'Hisobvaraq',
  'format': 'Fayl formati',
  'title': 'Hisobot',
  'correction_reason': 'Tahrirlash sababi',
};
String _time(Object? value) {
  final d = DateTime.tryParse(value?.toString() ?? '');
  return d == null ? '' : d.toLocal().toString().substring(0, 19);
}

Future<void> openNasHistoryObject(
  BuildContext context,
  AppController c,
  Json event,
) async {
  final resource = event['resource'] as String,
      id = event['object_id'] as String;
  final Widget page;
  if (resource == 'drafts') {
    final draft = c.queue.where((r) => r['id'] == id).firstOrNull;
    page = draft != null && draft['status'] == 'PENDING'
        ? OperationForm(c, draft['command']['kind'] as String, draft: draft)
        : NasActivityDetailPage(c, event);
  } else if (resource == 'journal') {
    page = NasDocumentPage(c, id, fallback: event['after'] as Json?);
  } else if (resource == 'operation_types') {
    final record = c.rows(resource).where((r) => r['id'] == id).firstOrNull;
    page = record == null
        ? NasActivityDetailPage(c, event)
        : NasOperationTypeEditPage(c, record: record);
  } else if ({
    'products',
    'warehouses',
    'branches',
    'accounts',
    'customers',
    'suppliers',
    'expense_categories',
  }.contains(resource)) {
    page = NasCatalogRecordPage(
      c,
      resource,
      id,
      fallback: event['after'] as Json?,
    );
  } else {
    page = NasActivityDetailPage(c, event);
  }
  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
}

class NasActivityPage extends StatefulWidget {
  const NasActivityPage(this.c, {this.embedded = false, super.key});
  final AppController c;
  final bool embedded;
  @override
  State<NasActivityPage> createState() => _NasActivityPageState();
}

class _NasActivityPageState extends State<NasActivityPage> {
  final search = TextEditingController();
  String resource = 'all', action = 'all';
  int page = 0;
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.c,
    builder: (context, _) {
      final q = search.text.trim().toLowerCase();
      final rows = widget.c.nasHistory
          .where(
            (e) =>
                (resource == 'all' || e['resource'] == resource) &&
                (action == 'all' || e['action'] == action) &&
                '${e['title']} ${e['object_id']} ${_time(e['at'])} ${nasResourceNames[e['resource']]} ${nasActivityNames[e['action']]}'
                    .toLowerCase()
                    .contains(q),
          )
          .toList();
      final shown = rows.skip(page * 100).take(100);
      final content = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: search,
            decoration: const InputDecoration(
              labelText: 'Tarixdan qidirish',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() => page = 0),
          ),
          choice(
            'Tarix bo‘limi',
            resource,
            [
              {'id': 'all', 'name': 'Barcha bo‘limlar'},
              for (final e in nasResourceNames.entries)
                {'id': e.key, 'name': e.value},
            ],
            (v) => setState(() {
              resource = v!;
              page = 0;
            }),
          ),
          choice(
            'Harakat',
            action,
            [
              {'id': 'all', 'name': 'Barcha harakatlar'},
              for (final e in nasActivityNames.entries)
                {'id': e.key, 'name': e.value},
            ],
            (v) => setState(() {
              action = v!;
              page = 0;
            }),
          ),
          Row(
            children: [
              Expanded(child: Text('${rows.length} ta hodisa')),
              IconButton(
                tooltip: 'Tarixni yangilash',
                onPressed: widget.c.reload,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (rows.isEmpty)
            const Text('Hozircha bu tanlov bo‘yicha tarix yo‘q.'),
          for (final e in shown)
            Card(
              child: ListTile(
                leading: const Icon(Icons.history),
                title: Text(e['title'] as String),
                subtitle: Text(
                  '${nasActivityNames[e['action']] ?? e['action']} · ${_time(e['at'])}\n${nasResourceNames[e['resource']] ?? e['resource']}${e['legacy'] == true ? ' · eski jurnal manbasi' : ''}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openNasHistoryObject(context, widget.c, e),
              ),
            ),
          Row(
            children: [
              TextButton(
                onPressed: page == 0 ? null : () => setState(() => page--),
                child: const Text('Oldingi'),
              ),
              Text('${page + 1}'),
              TextButton(
                onPressed: (page + 1) * 100 >= rows.length
                    ? null
                    : () => setState(() => page++),
                child: const Text('Keyingi'),
              ),
            ],
          ),
        ],
      );
      return widget.embedded
          ? content
          : Scaffold(
              appBar: AppBar(title: const Text('Faoliyat tarixi')),
              body: content,
            );
    },
  );
}

class NasSnapshotView extends StatelessWidget {
  const NasSnapshotView(this.c, this.value, {super.key});
  final AppController c;
  final Json value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final e in value.entries.where(
        (e) => _fieldNames.containsKey(e.key),
      ))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: SelectableText(
            '${_fieldNames[e.key]}: ${e.key == 'is_active'
                ? (e.value == false ? 'yo‘q' : 'ha')
                : e.key == 'base_kind'
                ? operationBaseName(c, e.value as String)
                : e.value ?? '—'}',
          ),
        ),
      if (value['operation_type_name'] != null)
        Text('Operatsiya turi: ${value['operation_type_name']}'),
      if (value['lines'] is List) nasJournalLines(entryLines(value)),
    ],
  );
}

class NasObjectVersions extends StatelessWidget {
  const NasObjectVersions(this.c, this.resource, this.id, {super.key});
  final AppController c;
  final String resource, id;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final event in c.nasHistory.where(
        (e) =>
            e['resource'] == resource &&
            (e['object_id'] == id ||
                (e['before'] as Json?)?['id'] == id ||
                (e['after'] as Json?)?['correction_of'] == id ||
                (e['after'] as Json?)?['reversal_of'] == id),
      ))
        ExpansionTile(
          title: Text(
            '${nasActivityNames[event['action']] ?? event['action']} · ${_time(event['at'])}',
          ),
          subtitle: Text(event['title'] as String),
          children: [
            if (event['before'] != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Oldingi qiymatlar',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    NasSnapshotView(c, event['before'] as Json),
                  ],
                ),
              ),
            if (event['after'] != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Saqlangan qiymatlar',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    NasSnapshotView(c, event['after'] as Json),
                  ],
                ),
              ),
          ],
        ),
    ],
  );
}

class NasActivityDetailPage extends StatelessWidget {
  const NasActivityDetailPage(this.c, this.event, {super.key});
  final AppController c;
  final Json event;
  @override
  Widget build(BuildContext context) {
    final after = event['after'] as Json? ?? {};
    return Scaffold(
      appBar: AppBar(
        title: Text(nasResourceNames[event['resource']] ?? 'Tarix hodisasi'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(event['title'] as String),
          Text(_time(event['at'])),
          NasSnapshotView(c, after),
          if (after['entry_id'] != null)
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      NasDocumentPage(c, after['entry_id'] as String),
                ),
              ),
              child: const Text('Yopish provodkasini ochish'),
            ),
          if (event['resource'] == 'policies')
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => NasPolicyPage(c)),
              ),
              child: const Text('Hisob siyosatini ochish'),
            ),
          if (event['resource'] == 'backup')
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => NasBackupPage(c)),
              ),
              child: const Text('Zaxira va tiklashni ochish'),
            ),
          NasObjectVersions(
            c,
            event['resource'] as String,
            event['object_id'] as String,
          ),
        ],
      ),
    );
  }
}

class NasDocumentPage extends StatelessWidget {
  const NasDocumentPage(this.c, this.id, {this.fallback, super.key});
  final AppController c;
  final String id;
  final Json? fallback;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) {
      final entry =
          c.nasJournal.where((e) => e['id'] == id).firstOrNull ?? fallback;
      if (entry == null) {
        return Scaffold(
          appBar: AppBar(title: const Text('Hujjat')),
          body: const Center(child: Text('Hujjat topilmadi.')),
        );
      }
      final live = c.nasJournal.any((e) => e['id'] == id);
      final reversed = c.nasJournal
          .where((e) => e['reversal_of'] == id)
          .firstOrNull;
      final replacements = c.nasJournal
          .where(
            (e) => e['correction_of'] == id && e['origin_kind'] != 'REVERSAL',
          )
          .toList();
      final command = c.queue.where((r) => r['id'] == id).firstOrNull;
      final editable =
          live &&
          entry['kind'] == 'NORMAL' &&
          reversed == null &&
          (entry['origin_kind'] == 'MANUAL' ||
              command != null &&
                  {
                    'SALE',
                    'STOCK_RECEIPT',
                    'STOCK_WRITE_OFF',
                    'STOCK_TRANSFER',
                    'STOCK_ADJUSTMENT',
                    'STOCK_VALUATION',
                    'CASH_TRANSFER',
                    'DEBT_PAYMENT',
                    'EXPENSE',
                  }.contains(entry['origin_kind']));
      return Scaffold(
        appBar: AppBar(title: Text('Hujjat · ${entry['document']}')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!live)
              const Text(
                'Asl obyekt topilmadi. Tarixda saqlangan nusxa ko‘rsatilmoqda.',
              ),
            NasSnapshotView(c, entry),
            nasReadingPanel(c.nas!.catalog, entry, locale: c.locale),
            if (entry['correction_of'] != null)
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        NasDocumentPage(c, entry['correction_of'] as String),
                  ),
                ),
                child: const Text('Tahrirdan oldingi hujjatni ochish'),
              ),
            if (entry['reversal_of'] != null)
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        NasDocumentPage(c, entry['reversal_of'] as String),
                  ),
                ),
                child: const Text('Asl hujjatni ochish'),
              ),
            for (final replacement in replacements)
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        NasDocumentPage(c, replacement['id'] as String),
                  ),
                ),
                child: Text('Tuzatilgan hujjat: ${replacement['document']}'),
              ),
            if (reversed != null)
              Text(
                'Teskari yozuv: ${reversed['document']} · ${reversed['date']}',
              ),
            if (editable)
              FilledButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Hujjatni tahrirlash'),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => entry['origin_kind'] == 'MANUAL'
                        ? NasManualPage(c, correction: entry)
                        : OperationForm(
                            c,
                            entry['origin_kind'] as String,
                            draft: command,
                            correction: entry,
                          ),
                  ),
                ),
              ),
            if (editable)
              const Text(
                'Tasdiqlanganda asl yozuv saqlanadi, teskari yozuv va yangi hujjat birgalikda yaratiladi. Yopilgan davr yoki keyingi bog‘langan ombor harakati tahrirni bloklashi mumkin.',
              ),
            const Divider(),
            const Text('Ushbu hujjat tarixi'),
            NasObjectVersions(c, 'journal', id),
          ],
        ),
      );
    },
  );
}

class NasCatalogListPage extends StatefulWidget {
  const NasCatalogListPage(this.c, {this.resource = 'products', super.key});
  final AppController c;
  final String resource;
  @override
  State<NasCatalogListPage> createState() => _NasCatalogListPageState();
}

class _NasCatalogListPageState extends State<NasCatalogListPage> {
  late String resource;
  String query = '';
  @override
  void initState() {
    super.initState();
    resource = widget.resource;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Yozuvlar va tahrirlash')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          choice('Ma’lumotnoma', resource, [
            for (final k in [
              'products',
              'warehouses',
              'branches',
              'accounts',
              'customers',
              'suppliers',
              'expense_categories',
            ])
              {'id': k, 'name': nasResourceNames[k]},
          ], (v) => setState(() => resource = v!)),
          TextField(
            decoration: const InputDecoration(labelText: 'Yozuvni qidirish'),
            onChanged: (v) => setState(() => query = v.toLowerCase()),
          ),
          for (final record
              in widget.c
                  .rows(resource)
                  .where(
                    (r) => '${r['name']} ${r['sku'] ?? ''}'
                        .toLowerCase()
                        .contains(query),
                  ))
            ListTile(
              title: Text(record['name'] as String),
              subtitle: Text(
                record['is_active'] == false ? 'Faol emas' : 'Faol',
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => NasCatalogRecordPage(
                    widget.c,
                    resource,
                    record['id'] as String,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class NasCatalogRecordPage extends StatefulWidget {
  const NasCatalogRecordPage(
    this.c,
    this.resource,
    this.id, {
    this.fallback,
    super.key,
  });
  final AppController c;
  final String resource, id;
  final Json? fallback;
  @override
  State<NasCatalogRecordPage> createState() => _NasCatalogRecordPageState();
}

class _NasCatalogRecordPageState extends State<NasCatalogRecordPage> {
  late final Json original;
  final inputs = <String, TextEditingController>{};
  late bool active;
  String? branch;
  bool busy = false;
  TextEditingController input(String key, [String initial = '']) =>
      inputs.putIfAbsent(
        key,
        () => TextEditingController(text: original[key]?.toString() ?? initial),
      );
  @override
  void initState() {
    super.initState();
    original = {
      ...(widget.c
              .rows(widget.resource)
              .where((r) => r['id'] == widget.id)
              .firstOrNull ??
          widget.fallback ??
          {}),
    };
    active = original['is_active'] != false;
    branch = original['branch_id'] as String?;
  }

  @override
  void dispose() {
    for (final t in inputs.values) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.c
        .rows(widget.resource)
        .any((r) => r['id'] == widget.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(nasResourceNames[widget.resource] ?? 'Kartochka'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!live)
            const Text('Asl yozuv topilmadi. Tarixiy nusxani ko‘ryapsiz.'),
          field(input('name'), 'Nomi'),
          if ({'accounts', 'warehouses'}.contains(widget.resource))
            choice(
              'Filial',
              branch,
              widget.c.rows('branches'),
              (v) => setState(() => branch = v),
            ),
          if ({'customers', 'suppliers'}.contains(widget.resource))
            field(input('phone'), 'Telefon'),
          if (widget.resource == 'products') ...[
            field(input('sku'), 'SKU'),
            field(input('unit', 'dona'), 'O‘lchov birligi'),
            field(input('inventory_account', '2910'), 'Ombor hisobvarag‘i'),
            field(
              input('sale_price', '0'),
              'Sotuv narxi (UZS)',
              keyboard: TextInputType.number,
            ),
            field(
              input('purchase_price', '0'),
              'Xarid narxi (UZS)',
              keyboard: TextInputType.number,
            ),
          ],
          if (widget.resource == 'accounts') ...[
            field(
              input('gl_account', original['type'] == 'BANK' ? '5110' : '5010'),
              'Pul hisobvarag‘i',
            ),
            field(input('currency', 'UZS'), 'Valyuta'),
          ],
          CheckboxListTile(
            title: const Text('Yangi hujjatlarda faol'),
            value: active,
            onChanged: live && !busy
                ? (v) => setState(() => active = v!)
                : null,
          ),
          if (live)
            FilledButton(
              onPressed: busy ? null : save,
              child: const Text('O‘zgarishlarni saqlash'),
            ),
          if ({'products', 'accounts'}.contains(widget.resource))
            const Text(
              'Hisobda ishlatilgan birlik, ombor hisobi yoki pul valyutasini almashtirish uchun yangi kartochka yarating.',
            ),
          const Divider(),
          const Text('Kartochka tarixi'),
          NasObjectVersions(widget.c, widget.resource, widget.id),
        ],
      ),
    );
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      final data = <String, dynamic>{
        if (branch != null) 'branch_id': branch,
        for (final e in inputs.entries) e.key: e.value.text.trim(),
        'is_active': active,
      };
      for (final k in ['sale_price', 'purchase_price']) {
        if (data[k] != null) data[k] = number(data[k] as String);
      }
      await widget.c.updateNasCatalog(
        widget.resource,
        widget.id,
        data,
        original['version'] as int? ?? 1,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, widget.c, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
