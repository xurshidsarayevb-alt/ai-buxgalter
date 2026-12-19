import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas.dart';
import '../core/nas_fx_revaluation.dart';
import 'glass_dashboard.dart';
import 'forms.dart';
import 'nas_accounting.dart';
import 'nas_activity_page.dart';
import 'recovery.dart';

class Workspace extends StatefulWidget {
  const Workspace(this.c, {super.key});
  final AppController c;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  int index = 0;
  AppController get c => widget.c;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(c.sync());
  }

  @override
  Widget build(BuildContext context) {
    if (c.localOnly && c.store == null) {
      return Scaffold(
        body: Center(
          child: c.busy || c.status.isEmpty
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(errorText(c, c.status)),
                    FilledButton(
                      onPressed: c.restore,
                      child: Text(c.tr('Qayta urinish', 'Повторить')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => NasBackupPage(c),
                        ),
                      ),
                      icon: const Icon(Icons.restore),
                      label: const Text('Zaxira faylidan tiklash'),
                    ),
                  ],
                ),
        ),
      );
    }
    if (!c.signedIn) return LoginPage(c);
    if (c.store == null) return CompanyPage(c);
    final pages = [
      home(),
      stocks(),
      outbox(),
      if (c.localOnly) NasActivityPage(c, embedded: true),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('AI Buxgalter'),
            Text(
              c.company?['name'] as String? ?? c.tr('Kompaniya', 'Компания'),
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: c.toggleLocale,
            child: Text(c.locale.toUpperCase()),
          ),
          IconButton(
            tooltip: c.tr('Sozlamalar', 'Настройки'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => SettingsPage(c)),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          if (c.syncing) const LinearProgressIndicator(minHeight: 2),
          Material(
            color: c.online ? const Color(0xffdff3e9) : const Color(0xffffefd0),
            child: ListTile(
              dense: true,
              leading: Icon(
                c.online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
              ),
              title: Text(
                c.localOnly
                    ? c.tr(
                        'Hisobsiz · ma’lumotlar shu qurilmada saqlanadi',
                        'Без аккаунта · данные хранятся на устройстве',
                      )
                    : c.online
                    ? c.tr('Server bilan tasdiqlangan', 'Подтверждено сервером')
                    : c.tr(
                        'Offline · amallar navbatda saqlanadi',
                        'Офлайн · операции сохраняются в очереди',
                      ),
              ),
              trailing: IconButton(
                tooltip: c.tr('Yangilash', 'Обновить'),
                onPressed: c.syncing ? null : c.sync,
                icon: const Icon(Icons.sync),
              ),
            ),
          ),
          if (c.status.isNotEmpty && c.status != 'OFFLINE')
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                errorText(c, c.status),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(child: pages[index]),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            label: c.tr('Bosh sahifa', 'Главная'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined),
            label: c.tr('Ombor', 'Склад'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.sync_alt),
            label: c.tr('Navbat', 'Очередь'),
          ),
          if (c.localOnly)
            NavigationDestination(
              icon: const Icon(Icons.history),
              label: c.tr('Tarix', 'История'),
            ),
        ],
      ),
    );
  }

  Widget home() {
    final balance = c
        .rows('accounts')
        .fold(
          Decimal.zero,
          (a, r) => a + Decimal.parse(r['current_balance'] as String? ?? '0'),
        );
    final pending = c.queue
        .where((r) => {'PENDING', 'BLOCKED', 'SENDING'}.contains(r['status']))
        .length;
    final conflicts = c.queue
        .where((r) => {'CONFLICT', 'REJECTED'}.contains(r['status']))
        .length;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          c.tr('Biznesingiz nazoratda', 'Ваш бизнес под контролем'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.tr(
                    'Tasdiqlangan hisoblar qoldig‘i',
                    'Подтвержденный остаток счетов',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$balance UZS',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 14),
                Text(
                  c.tr(
                    'Kutilmoqda: $pending · Ko‘rib chiqish: $conflicts',
                    'В очереди: $pending · Требует проверки: $conflicts',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (c.localOnly) ...[
          FilledButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => NasAccountingPage(c)),
            ),
            icon: const Icon(Icons.menu_book_outlined),
            label: Text(
              c.tr('Milliy hisob va hisobotlar', 'Национальный учёт и отчёты'),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _openGlassDashboard(context, balance),
            icon: const Icon(Icons.dashboard_customize_outlined),
            label: Text(
              c.tr('Moliya boshqaruv paneli', 'Финансовая панель'),
            ),
          ),
          if (c.nasPolicies.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Boshlash uchun: Milliy hisob → Hisob siyosati.'),
            ),
          const SizedBox(height: 12),
        ],
        if (c.permissions.contains('sales.create'))
          action(
            'SALE',
            Icons.shopping_bag_outlined,
            c.tr('Yangi savdo', 'Новая продажа'),
          ),
        if (c.permissions.any(
          (p) =>
              p.startsWith('inventory.') &&
              p != 'inventory.read' &&
              p != 'inventory.cost.read',
        ))
          action(
            'STOCK',
            Icons.inventory_outlined,
            c.tr('Ombor amali', 'Операция склада'),
          ),
        if (c.permissions.any(
          (p) => {
            'cash.opening',
            'cash.transfer',
            'debts.collect',
            'debts.pay',
            'expenses.write',
          }.contains(p),
        ))
          action(
            'CASH',
            Icons.account_balance_wallet_outlined,
            c.tr('Pul va to‘lovlar', 'Деньги и платежи'),
          ),
        OutlinedButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => CatalogPage(c)),
          ),
          icon: const Icon(Icons.add_business_outlined),
          label: Text(c.tr('Ma’lumotnomalar', 'Справочники')),
        ),
        const SizedBox(height: 20),
        Text(
          c.tr(
            c.localOnly
                ? 'Tasdiqlangan amallar BHMS jurnalida saqlanadi va qoldiqlarni yangilaydi. Eski navbatdagi qoralamalar alohida ko‘rib chiqiladi.'
                : 'Offline savdo va to‘lovlar server tasdiqlaguncha qoldiqlarni o‘zgartirmaydi. Ziddiyatli amallarni Navbat bo‘limida ko‘rib chiqing.',
            c.localOnly
                ? 'Подтверждённые операции хранятся в журнале и обновляют остатки. Старые черновики проверяются отдельно.'
                : 'Офлайн-продажи и платежи изменяют остатки только после подтверждения сервера. Конфликты доступны в разделе «Очередь».',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget action(String kind, IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: FilledButton.icon(
      style: FilledButton.styleFrom(padding: const EdgeInsets.all(18)),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => OperationForm(c, kind)),
      ),
      icon: Icon(icon),
      label: Text(text),
    ),
  );
  Widget stocks() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        c.tr('Tasdiqlangan ombor qoldiqlari', 'Подтвержденные остатки склада'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 12),
      for (final p in c.rows('products'))
        Card(
          child: ListTile(
            title: Text(p['name'] as String),
            subtitle: Text(
              '${p['sku']} · ${p['sale_price']} UZS\n${c.rows('stocks').where((s) => s['product_id'] == p['id']).map((s) => '${recordName(c, 'warehouses', s['warehouse_id'])}: ${s['quantity']} ${p['unit']}').join('\n')}',
            ),
            isThreeLine: false,
          ),
        ),
      if (c.rows('products').isEmpty)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            c.tr(
              'Mahsulotlar hali yo‘q. Ma’lumotnomalardan boshlang.',
              'Товаров пока нет. Начните со справочников.',
            ),
          ),
        ),
    ],
  );
  Widget outbox() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        c.tr('Amallar navbati', 'Очередь операций'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 12),
      if (c.queue.isEmpty) Text(c.tr('Navbat bo‘sh', 'Очередь пуста')),
      for (final row in c.queue)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kindName(c, row['command']['kind'] as String),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(statusName(c, row['status'] as String)),
                Text(
                  (row['command']['client_created_at'] as String)
                      .replaceFirst('T', ' ')
                      .split('.')
                      .first,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (row['error_code'] != null)
                  Text(errorText(c, row['error_code'] as String)),
                if (row['resolution'] != null)
                  Text(row['resolution'] as String),
                if (c.localOnly && row['status'] == 'PENDING')
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => OperationForm(
                          c,
                          row['command']['kind'] as String,
                          draft: row,
                        ),
                      ),
                    ),
                    child: const Text('Qoralamani hujjat bilan ko‘rib chiqish'),
                  ),
                if ({'CONFLICT', 'REJECTED'}.contains(row['status']))
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed:
                            !canCreate(c, row['command']['kind'] as String)
                            ? null
                            : () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => OperationForm(
                                    c,
                                    row['command']['kind'] as String,
                                    resolves: row,
                                  ),
                                ),
                              ),
                        child: Text(c.tr('Ko‘rib chiqish', 'Проверить')),
                      ),
                      TextButton(
                        onPressed: () async {
                          final reason = await askText(
                            context,
                            c.tr('Yopish sababi', 'Причина закрытия'),
                          );
                          if (reason != null) {
                            await c.resolveQueuedOperation(
                              row['id'] as String,
                              reason,
                            );
                          }
                        },
                        child: Text(
                          c.tr('Sabab bilan yopish', 'Закрыть с причиной'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
    ],
  );

  void _openGlassDashboard(BuildContext context, Decimal cashBalance) {
    final now = DateTime.now();
    final ym = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
    final debtsTotal = c
        .rows('debts')
        .fold(
          Decimal.zero,
          (a, r) => a + Decimal.parse(r['remaining_amount'] as String? ?? '0'),
        );
    var revenueMinor = BigInt.zero;
    var expenseMinor = BigInt.zero;
    for (final entry in c.nasJournal) {
      if (!(entry['date'] as String? ?? '').startsWith(ym)) continue;
      for (final l in entryLines(entry)) {
        final code = l['account'] as String? ?? '';
        if (code.startsWith('90')) revenueMinor -= signedLine(l);
        if (code.startsWith('91') || code.startsWith('94')) {
          expenseMinor += signedLine(l);
        }
      }
    }
    final checklist = NasFxRevaluation.buildMonthCloseChecklist(
      c.nasJournal,
      ym,
    );
    final recent = c.nasJournal.reversed.take(6).map((e) {
      return <String, dynamic>{
        'number': (e['document'] as String?)?.isNotEmpty == true
            ? e['document']
            : e['id'],
        'party': e['memo'] ?? '',
        'amount': e['total_amount'] ?? '0.00',
        'status': e['status'] ?? 'POSTED',
      };
    }).toList();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => GlassDashboardView(
          data: GlassDashboardData(
            organization:
                c.company?['name'] as String? ?? c.tr('Kompaniya', 'Компания'),
            periodLabel: ym,
            revenueText: '${decimalText(revenueMinor)} UZS',
            cashText: '$cashBalance UZS',
            profitText: '${decimalText(revenueMinor - expenseMinor)} UZS',
            debtsText: '$debtsTotal UZS',
            closeSteps: (checklist['steps'] as List)
                .cast<Map<String, dynamic>>(),
            recentDocuments: recent,
          ),
          onOpenCloseChecklist: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => NasAccountingPage(c)),
          ),
          onOpenDocuments: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => NasAccountingPage(c)),
          ),
        ),
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage(this.c, {super.key});
  final AppController c;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final server = TextEditingController(
    text: const String.fromEnvironment('API_ORIGIN'),
  );
  final identifier = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController();
  bool register = false, show = false;
  @override
  void dispose() {
    for (final f in [server, identifier, password, name]) {
      f.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Scaffold(
      appBar: AppBar(
        actions: [
          TextButton(
            onPressed: c.toggleLocale,
            child: Text(c.locale.toUpperCase()),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 56,
                  color: Color(0xff087f72),
                ),
                const SizedBox(height: 16),
                Text(
                  'AI Buxgalter',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  c.tr(
                    'Hisobingiz — har doim yoningizda',
                    'Ваш учет — всегда под рукой',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                field(
                  server,
                  c.tr(
                    'Server manzili (https://...)',
                    'Адрес сервера (https://...)',
                  ),
                  keyboard: TextInputType.url,
                ),
                if (register)
                  field(name, c.tr('Ism va familiya', 'Имя и фамилия')),
                field(
                  identifier,
                  c.tr('Email yoki telefon', 'Email или телефон'),
                  keyboard: TextInputType.emailAddress,
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: TextField(
                    controller: password,
                    obscureText: !show,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: c.tr('Parol', 'Пароль'),
                      suffixIcon: IconButton(
                        tooltip: c.tr('Parolni ko‘rsatish', 'Показать пароль'),
                        onPressed: () => setState(() => show = !show),
                        icon: Icon(
                          show ? Icons.visibility_off : Icons.visibility,
                        ),
                      ),
                    ),
                  ),
                ),
                if (c.status.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      errorText(c, c.status),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed: c.busy
                      ? null
                      : () async {
                          await c.login(
                            server.text,
                            identifier.text,
                            password.text,
                            name: register ? name.text : null,
                          );
                          if (mounted) password.clear();
                        },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: c.busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            register
                                ? c.tr('Ro‘yxatdan o‘tish', 'Регистрация')
                                : c.tr('Kirish', 'Войти'),
                          ),
                  ),
                ),
                TextButton(
                  onPressed: c.busy
                      ? null
                      : () => setState(() => register = !register),
                  child: Text(
                    register
                        ? c.tr('Hisobim bor', 'У меня есть аккаунт')
                        : c.tr('Yangi hisob yaratish', 'Создать аккаунт'),
                  ),
                ),
                for (final purpose in ['VERIFY', 'RESET'])
                  TextButton(
                    onPressed: c.busy
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  RecoveryPage(c, server.text, purpose),
                            ),
                          ),
                    child: Text(
                      purpose == 'VERIFY'
                          ? c.tr('Hisobni tasdiqlash', 'Подтвердить аккаунт')
                          : c.tr('Parolni unutdingizmi?', 'Забыли пароль?'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CompanyPage extends StatelessWidget {
  const CompanyPage(this.c, {super.key});
  final AppController c;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(c.tr('Kompaniyani tanlang', 'Выберите компанию')),
      actions: [
        IconButton(onPressed: c.logout, icon: const Icon(Icons.logout)),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        for (final company in c.companies)
          Card(
            child: ListTile(
              title: Text(company['name'] as String),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                try {
                  await c.selectCompany(company['id'] as String);
                } catch (e) {
                  if (context.mounted) showError(context, c, e);
                }
              },
            ),
          ),
        if (c.status.isNotEmpty) Text(errorText(c, c.status)),
        FilledButton.icon(
          icon: const Icon(Icons.add),
          label: Text(c.tr('Kompaniya yaratish', 'Создать компанию')),
          onPressed: () async {
            final value = await askText(
              context,
              c.tr('Kompaniya nomi', 'Название компании'),
            );
            if (value != null) {
              try {
                await c.createCompany(value);
              } catch (e) {
                if (context.mounted) showError(context, c, e);
              }
            }
          },
        ),
      ],
    ),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.c, {super.key});
  final AppController c;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<Json>? devices;
  bool loading = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Scaffold(
      appBar: AppBar(title: Text(c.tr('Sozlamalar', 'Настройки'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            c.tr('Kompaniyalar', 'Компании'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final company in c.companies)
            ListTile(
              title: Text(company['name'] as String),
              selected: company['id'] == c.store?.identity.companyId,
              onTap: c.syncing
                  ? null
                  : () async {
                      try {
                        await c.selectCompany(company['id'] as String);
                      } catch (e) {
                        if (context.mounted) showError(context, c, e);
                      }
                    },
            ),
          if (!c.localOnly) ...[
            const Divider(),
            OutlinedButton(
              onPressed: loading
                  ? null
                  : () async {
                      setState(() => loading = true);
                      try {
                        final all = <Json>[];
                        String? cursor;
                        do {
                          final r = await c.api!.request(
                            'GET',
                            Uri(
                              path: '/api/v1/devices',
                              queryParameters: {
                                'limit': '100',
                                'after': ?cursor,
                              },
                            ).toString(),
                            company: c.store!.identity.companyId,
                          );
                          all.addAll((r['data'] as List).cast<Json>());
                          cursor = r['meta']?['next_cursor'] as String?;
                        } while (cursor != null);
                        if (mounted) setState(() => devices = all);
                      } catch (e) {
                        if (context.mounted) showError(context, c, e);
                      } finally {
                        if (mounted) setState(() => loading = false);
                      }
                    },
              child: Text(c.tr('Qurilmalarni ko‘rish', 'Показать устройства')),
            ),
            for (final d in devices ?? <Json>[])
              ListTile(
                title: Text(d['name'] as String),
                subtitle: Text(
                  d['revoked_at'] != null
                      ? c.tr('Bekor qilingan', 'Отозвано')
                      : d['id'] == c.deviceId
                      ? c.tr('Joriy qurilma', 'Это устройство')
                      : c.tr('Faol qurilma', 'Активное устройство'),
                ),
                trailing: d['revoked_at'] != null
                    ? null
                    : IconButton(
                        tooltip: c.tr(
                          'Kirishni bekor qilish',
                          'Отозвать доступ',
                        ),
                        icon: const Icon(Icons.block),
                        onPressed: c.syncing
                            ? null
                            : () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text(
                                      c.tr(
                                        'Qurilma kirishini bekor qilasizmi?',
                                        'Отозвать доступ устройства?',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: Text(c.tr('Bekor', 'Отмена')),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: Text(
                                          c.tr('Tasdiqlash', 'Подтвердить'),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                                try {
                                  await c.api!.request(
                                    'POST',
                                    '/api/v1/devices/${d['id']}/revoke',
                                    company: c.store!.identity.companyId,
                                  );
                                  if (d['id'] == c.deviceId) {
                                    await c.logout();
                                  } else if (mounted) {
                                    setState(() => d['revoked_at'] = 'revoked');
                                  }
                                } catch (e) {
                                  if (context.mounted) showError(context, c, e);
                                }
                              },
                      ),
              ),
            const SizedBox(height: 20),
            Text(
              c.tr(
                'Chiqishda yuborilmagan amallar shu qurilmada shifrlangan holda qoladi. Shu hisob va kompaniya bilan qayta kiring.',
                'После выхода неотправленные операции остаются зашифрованными на устройстве. Войдите снова в тот же аккаунт и компанию.',
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: c.syncing ? null : c.logout,
              icon: const Icon(Icons.logout),
              label: Text(c.tr('Chiqish', 'Выйти')),
            ),
          ],
        ],
      ),
    );
  }
}

Widget field(
  TextEditingController controller,
  String label, {
  TextInputType? keyboard,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 16),
  child: TextField(
    controller: controller,
    keyboardType: keyboard,
    decoration: InputDecoration(labelText: label),
  ),
);
String recordName(AppController c, String resource, Object? id) =>
    c.rows(resource).where((r) => r['id'] == id).firstOrNull?['name']
        as String? ??
    '—';
Future<String?> askText(BuildContext context, String title) async {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextPromptDialog(title),
  );
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog(this.title);
  final String title;
  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(controller: controller, autofocus: true, maxLength: 500),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('×'),
      ),
      FilledButton(
        onPressed: () {
          if (controller.text.trim().isNotEmpty) {
            Navigator.pop(context, controller.text.trim());
          }
        },
        child: const Text('OK'),
      ),
    ],
  );
}

void showError(BuildContext context, AppController c, Object error) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          errorText(
            c,
            error is ApiError
                ? error.code
                : error is FormatException
                ? error.message
                : 'CONNECTION_FAILED',
          ),
        ),
      ),
    );
String kindName(AppController c, String kind) {
  const labels = {
    'SALE': ['Savdo', 'Продажа'],
    'STOCK_OPENING': ['Boshlang‘ich qoldiq', 'Начальный остаток'],
    'STOCK_RECEIPT': ['Ombor kirimi', 'Приход'],
    'STOCK_WRITE_OFF': ['Hisobdan chiqarish', 'Списание'],
    'STOCK_TRANSFER': ['Omborlararo ko‘chirish', 'Перемещение'],
    'STOCK_ADJUSTMENT': ['Inventarizatsiya', 'Инвентаризация'],
    'STOCK_VALUATION': [
      'Sof realizatsiya qiymatiga baholash',
      'Оценка по чистой стоимости реализации',
    ],
    'CASH_OPENING': ['Pul boshlang‘ich qoldig‘i', 'Начальный остаток денег'],
    'CASH_TRANSFER': ['Hisoblararo o‘tkazma', 'Перевод'],
    'DEBT_PAYMENT': ['Qarz to‘lovi', 'Платеж по долгу'],
    'EXPENSE': ['Xarajat', 'Расход'],
  };
  final pair = labels[kind];
  return pair == null ? kind : c.tr(pair[0], pair[1]);
}

String statusName(AppController c, String status) {
  const labels = {
    'PENDING': ['Kutilmoqda', 'Ожидает'],
    'SENDING': ['Yuborilmoqda', 'Отправляется'],
    'APPLIED': ['Tasdiqlangan', 'Подтверждено'],
    'CONFLICT': ['Ko‘rib chiqish kerak', 'Конфликт'],
    'REJECTED': ['Qabul qilinmadi', 'Отклонено'],
    'BLOCKED': ['Bog‘liq amal kutilmoqda', 'Ожидает зависимую операцию'],
    'RESOLVED': ['Ko‘rib chiqilgan', 'Обработано'],
  };
  final pair = labels[status];
  return pair == null ? status : c.tr(pair[0], pair[1]);
}

String errorText(AppController c, String code) {
  if (code.startsWith('NAS_')) return nasErrorText(code);
  const labels = {
    'VERIFICATION_REQUIRED': [
      'Avval hisobingizni tasdiqlang.',
      'Сначала подтвердите аккаунт.',
    ],
    'INVALID_CODE': [
      'Kod yaroqsiz yoki muddati tugagan.',
      'Код недействителен или истёк.',
    ],
    'DELIVERY_UNAVAILABLE': [
      'Kod yuborish xizmati vaqtincha mavjud emas.',
      'Сервис отправки кода временно недоступен.',
    ],
    'PASSWORD_MISMATCH': [
      'Parollar mos bo‘lishi va kamida 12 belgidan iborat bo‘lishi kerak.',
      'Пароли должны совпадать и содержать не менее 12 символов.',
    ],
    'OFFLINE': [
      'Aloqa yo‘q. Navbat saqlangan.',
      'Нет связи. Очередь сохранена.',
    ],
    'CONNECTION_FAILED': [
      'Serverga ulanib bo‘lmadi. Manzil va internetni tekshiring.',
      'Не удалось подключиться. Проверьте адрес и интернет.',
    ],
    'HTTPS_REQUIRED': [
      'https:// bilan boshlanuvchi server manzilini kiriting.',
      'Введите адрес сервера, начинающийся с https://.',
    ],
    'LOGIN_REQUIRED': [
      'Hisobga qayta kiring. Navbat saqlangan.',
      'Войдите снова. Очередь сохранена.',
    ],
    'INVALID_CREDENTIALS': [
      'Login yoki parol noto‘g‘ri.',
      'Неверный логин или пароль.',
    ],
    'SYNC_SCOPE_CHANGED': [
      'Vakolat o‘zgardi. Ma’lumotlarni qayta yangilang.',
      'Права изменились. Обновите данные.',
    ],
    'RESYNC_REQUIRED': ['Ma’lumotlarni yangilang.', 'Обновите данные.'],
    'SNAPSHOT_BUSY': [
      'Serverdagi ma’lumotlar yangilanmoqda. Birozdan keyin takrorlang.',
      'Данные изменяются. Повторите позже.',
    ],
    'INSUFFICIENT_STOCK': [
      'Omborda mahsulot yetarli emas.',
      'Недостаточно товара.',
    ],
    'INSUFFICIENT_FUNDS': [
      'Hisobda mablag‘ yetarli emas.',
      'Недостаточно средств.',
    ],
    'VERSION_CONFLICT': [
      'Ma’lumot o‘zgargan. Yangi qiymatlarni ko‘rib chiqing.',
      'Данные изменились. Проверьте новые значения.',
    ],
    'PRODUCT_VERSION_CONFLICT': [
      'Mahsulot narxi yoki holati o‘zgargan. Qayta ko‘rib chiqing.',
      'Цена или состояние товара изменились. Проверьте снова.',
    ],
    'FORBIDDEN': ['Bu amal uchun ruxsat yo‘q.', 'Нет разрешения на операцию.'],
    'RATE_LIMITED': ['Birozdan keyin takrorlang.', 'Повторите немного позже.'],
    'REQUIRED_FIELDS': [
      'Majburiy maydonlarni to‘ldiring.',
      'Заполните обязательные поля.',
    ],
    'INVALID_NUMBER': [
      'Miqdorni to‘g‘ri kiriting.',
      'Введите корректную сумму или количество.',
    ],
    'DUPLICATE_LINE': [
      'Takroriy satrlarni birlashtiring.',
      'Объедините повторяющиеся строки.',
    ],
    'INVALID_PAYMENT': [
      'To‘lov summasi yoki qarzdor ma’lumotini tekshiring.',
      'Проверьте сумму оплаты и данные должника.',
    ],
    'LOCAL_STORAGE_UNAVAILABLE': [
      'Qurilma xotirasini ochib bo‘lmadi.',
      'Не удалось открыть хранилище устройства.',
    ],
  };
  final pair = labels[code];
  return pair == null
      ? c.tr('Amal bajarilmadi ($code).', 'Операция не выполнена ($code).')
      : c.tr(pair[0], pair[1]);
}

bool canCreate(AppController c, String kind) {
  const permissions = {
    'SALE': 'sales.create',
    'STOCK_OPENING': 'inventory.opening',
    'STOCK_RECEIPT': 'inventory.receipt',
    'STOCK_WRITE_OFF': 'inventory.write_off',
    'STOCK_TRANSFER': 'inventory.transfer',
    'STOCK_ADJUSTMENT': 'inventory.adjustment',
    'STOCK_VALUATION': 'inventory.adjustment',
    'CASH_OPENING': 'cash.opening',
    'CASH_TRANSFER': 'cash.transfer',
    'EXPENSE': 'expenses.write',
  };
  if (kind == 'DEBT_PAYMENT') {
    return c.permissions.contains('debts.collect') ||
        c.permissions.contains('debts.pay');
  }
  return c.permissions.contains(permissions[kind]);
}
