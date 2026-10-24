import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/command.dart';
import '../core/controller.dart';
import '../core/nas.dart';
import '../core/nas_store.dart';
import 'app.dart';
import 'nas_widgets.dart';
import 'nas_operation_types.dart';
import 'nas_activity_page.dart';

String number(String text, {int scale = 2, bool positive = false}) {
  final value = text.trim();
  if (!RegExp('^[0-9]{1,16}(\\.[0-9]{1,$scale})?\$').hasMatch(value)) {
    throw const FormatException('INVALID_NUMBER');
  }
  final d = Decimal.parse(value);
  if (positive && d <= Decimal.zero) {
    throw const FormatException('INVALID_NUMBER');
  }
  return d.toString();
}

Widget choice(
  String label,
  String? value,
  List<Json> rows,
  ValueChanged<String?> change, {
  bool optional = false,
}) {
  final valid = rows.any((r) => r['id'] == value) ? value : null;
  return Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label:$valid'),
      initialValue: valid,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        if (optional) const DropdownMenuItem(value: '', child: Text('—')),
        for (final row in rows)
          DropdownMenuItem(
            value: row['id'] as String,
            child: Text(
              row['name'] as String? ?? row['id'] as String,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: change,
    ),
  );
}

class SaleLineInput {
  SaleLineInput({
    this.product,
    String quantity = '1',
    String discount = '0',
    String price = '',
  }) : quantity = TextEditingController(text: quantity),
       discount = TextEditingController(text: discount),
       price = TextEditingController(text: price);
  String? product;
  final TextEditingController quantity, discount, price;
  void dispose() {
    quantity.dispose();
    discount.dispose();
    price.dispose();
  }
}

class PaymentInput {
  PaymentInput({this.account, String amount = '0'})
    : amount = TextEditingController(text: amount);
  String? account;
  final TextEditingController amount;
  void dispose() => amount.dispose();
}

class ReceiptLineInput {
  ReceiptLineInput({this.product, String quantity = '1', String cost = '0'})
    : quantity = TextEditingController(text: quantity),
      cost = TextEditingController(text: cost);
  String? product;
  final TextEditingController quantity, cost;
  void dispose() {
    quantity.dispose();
    cost.dispose();
  }
}

class OperationForm extends StatefulWidget {
  const OperationForm(
    this.c,
    this.kind, {
    this.resolves,
    this.draft,
    this.correction,
    super.key,
  });
  final AppController c;
  final String kind;
  final Json? resolves;
  final Json? draft;
  final Json? correction;
  @override
  State<OperationForm> createState() => _OperationFormState();
}

class _OperationFormState extends State<OperationForm> {
  AppController get c => widget.c;
  late String kind, identity;
  final inputs = <String, TextEditingController>{};
  final selected = <String, String?>{};
  final lines = <SaleLineInput>[], payments = <PaymentInput>[];
  final purchases = <ReceiptLineInput>[];
  bool saving = false;
  bool checkedOldPrices = false;
  String? error;
  TextEditingController input(String key, [String initial = '']) =>
      inputs.putIfAbsent(key, () => TextEditingController(text: initial));
  List<String> get stockKinds => [
    for (final pair in {
      'STOCK_OPENING': 'inventory.opening',
      'STOCK_RECEIPT': 'inventory.receipt',
      'STOCK_WRITE_OFF': 'inventory.write_off',
      'STOCK_TRANSFER': 'inventory.transfer',
      'STOCK_ADJUSTMENT': 'inventory.adjustment',
      if (c.localOnly) 'STOCK_VALUATION': 'inventory.adjustment',
    }.entries)
      if (c.permissions.contains(pair.value)) pair.key,
  ];
  List<String> get cashKinds => [
    if (c.permissions.contains('cash.opening')) 'CASH_OPENING',
    if (c.permissions.contains('cash.transfer')) 'CASH_TRANSFER',
    if (c.permissions.contains('debts.collect') ||
        c.permissions.contains('debts.pay'))
      'DEBT_PAYMENT',
    if (c.permissions.contains('expenses.write')) 'EXPENSE',
  ];
  @override
  void initState() {
    super.initState();
    identity = c.store!.identity.storageId;
    kind = widget.kind == 'STOCK'
        ? stockKinds.first
        : widget.kind == 'CASH'
        ? cashKinds.first
        : widget.kind;
    final old =
        (widget.resolves ?? widget.draft)?['command']['payload'] as Json?;
    if (old != null) {
      for (final e in old.entries) {
        if (e.key.endsWith('_id')) {
          selected[e.key] = e.value as String?;
        } else if (e.value is String) {
          input(e.key, e.value as String);
        }
      }
      for (final raw in old['items'] as List? ?? []) {
        if (kind == 'SALE') {
          lines.add(
            SaleLineInput(
              product: raw['product_id'] as String,
              quantity: raw['quantity'] as String,
              discount: raw['discount_amount'] as String? ?? '0',
              price: raw['unit_price'] as String? ?? '',
            ),
          );
        } else if (c.localOnly && kind == 'STOCK_RECEIPT') {
          purchases.add(
            ReceiptLineInput(
              product: raw['product_id'] as String,
              quantity: raw['quantity'] as String,
              cost: raw['unit_cost'] as String,
            ),
          );
        } else {
          selected['product_id'] = raw['product_id'] as String;
          for (final key in ['quantity', 'counted_quantity', 'unit_cost']) {
            if (raw[key] != null) input(key, raw[key] as String);
          }
        }
      }
      for (final p in old['payments'] as List? ?? []) {
        payments.add(
          PaymentInput(
            account: p['account_id'] as String,
            amount: p['amount'] as String,
          ),
        );
      }
    }
    if (lines.isEmpty) lines.add(SaleLineInput());
    if (purchases.isEmpty) purchases.add(ReceiptLineInput());
    if (c.localOnly) {
      if (kind == 'STOCK_RECEIPT' && old != null) {
        input('receipt_paid', old['paid_amount'] as String? ?? '0');
        selected['receipt_account'] = old['payment_account_id'] as String?;
      }
      final accounting = old?['accounting'] as Json? ?? {};
      final openingDate = c.nasPolicies.firstOrNull?['books_start'] as String?;
      final defaultDate = {'STOCK_OPENING', 'CASH_OPENING'}.contains(kind)
          ? (openingDate ?? '${DateTime.now().year}-01-01')
          : DateTime.now().toIso8601String().substring(0, 10);
      input('posting_date', (accounting['date'] as String?) ?? defaultDate);
      input('document', accounting['document'] as String? ?? '');
      input('tax_basis', accounting['tax_basis'] as String? ?? '');
      input('vat_amount', accounting['vat_amount'] as String? ?? '');
      selected['tax_mode'] =
          accounting['tax_mode'] as String? ??
          (c.nasPolicies.lastOrNull?['vat_registered'] == true
              ? 'STANDARD'
              : 'NONE');
      selected['counter_account'] = accounting['counter_account'] as String?;
      selected['expense_account'] = accounting['expense_account'] as String?;
      selected['vat_deductible'] = accounting['vat_deductible'] == true
          ? 'YES'
          : 'NO';
      selected['operation_type_id'] =
          accounting['operation_type_id'] as String?;
      if (kind == 'SALE') {
        for (final line in lines.where(
          (l) => l.product != null && l.price.text.isEmpty,
        )) {
          line.price.text =
              c
                      .rows('products')
                      .where((p) => p['id'] == line.product)
                      .firstOrNull?['sale_price']
                  as String? ??
              '';
        }
      }
    }
  }

  @override
  void dispose() {
    for (final x in inputs.values) {
      x.dispose();
    }
    for (final x in lines) {
      x.dispose();
    }
    for (final x in payments) {
      x.dispose();
    }
    for (final x in purchases) {
      x.dispose();
    }
    super.dispose();
  }

  List<Json> active(String resource) =>
      c.rows(resource).where((r) => r['is_active'] != false).toList();
  Widget select(
    String key,
    String label,
    String resource, {
    bool optional = false,
    List<Json>? options,
  }) => choice(
    label,
    selected[key],
    options ?? active(resource),
    (value) => setState(() => selected[key] = value == '' ? null : value),
    optional: optional,
  );
  Widget amount(String key, String uz, String ru, {String initial = '0'}) =>
      field(
        input(key, initial),
        c.tr(uz, ru),
        keyboard: const TextInputType.numberWithOptions(decimal: true),
      );
  Widget reason() => field(input('reason'), c.tr('Sabab', 'Причина'));
  String requiredId(String key) {
    final value = selected[key];
    if (value == null || value.isEmpty) {
      throw const FormatException('REQUIRED_FIELDS');
    }
    return value;
  }

  String requiredText(String key) {
    final value = input(key).text.trim();
    if (value.isEmpty) throw const FormatException('REQUIRED_FIELDS');
    return value;
  }

  String? date() {
    final text = input('due_date').text.trim();
    if (text.isEmpty) return null;
    final parsed = DateTime.tryParse(text);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text) ||
        parsed == null ||
        parsed.toIso8601String().split('T').first != text) {
      throw const FormatException('REQUIRED_FIELDS');
    }
    return text;
  }

  Decimal saleTotal() {
    var total = Decimal.zero;
    for (final line in lines) {
      final p = c
          .rows('products')
          .where((p) => p['id'] == line.product)
          .firstOrNull;
      if (p == null) throw const FormatException('REQUIRED_FIELDS');
      final q = Decimal.parse(
        number(line.quantity.text, scale: 6, positive: true),
      );
      final discount = c.permissions.contains('sales.discount')
          ? Decimal.parse(number(line.discount.text))
          : Decimal.zero;
      final gross =
          (q *
                  Decimal.parse(
                    c.localOnly
                        ? number(line.price.text, positive: true)
                        : p['sale_price'] as String,
                  ))
              .round(scale: 2);
      if (discount > gross) throw const FormatException('INVALID_PAYMENT');
      total += gross - discount;
    }
    if (c.permissions.contains('sales.discount')) {
      total -= Decimal.parse(number(input('discount_amount', '0').text));
    }
    if (total <= Decimal.zero) throw const FormatException('INVALID_PAYMENT');
    return total;
  }

  Json payload() {
    final data = businessPayload();
    if (!c.localOnly) return data;
    return {
      ...data,
      'accounting': {
        'date': nasDate(input('posting_date').text.trim()),
        'document': requiredText('document'),
        'tax_mode': selected['tax_mode'],
        'tax_basis': input('tax_basis').text.trim(),
        'vat_deductible': selected['vat_deductible'] == 'YES',
        if (selected['operation_type_id'] != null) ...{
          'operation_type_id': selected['operation_type_id'],
          'operation_type_version': c
              .rows('operation_types')
              .where((r) => r['id'] == selected['operation_type_id'])
              .firstOrNull?['version'],
        },
        'vat_amount': input('vat_amount').text.trim().isEmpty
            ? ''
            : number(input('vat_amount').text),
        if (selected['counter_account'] != null)
          'counter_account': selected['counter_account'],
        if (selected['expense_account'] != null)
          'expense_account': selected['expense_account'],
        if (widget.draft != null && widget.correction == null)
          'legacy_draft_id': widget.draft!['id'],
      },
      if (kind == 'STOCK_RECEIPT') ...{
        'purchase_discount_amount': number(
          input('purchase_discount_amount', '0').text,
        ),
        'acquisition_cost_amount': number(
          input('acquisition_cost_amount', '0').text,
        ),
        'supplier_id': requiredId('supplier_id'),
        'paid_amount': number(input('receipt_paid', '0').text),
        'payment_account_id': selected['receipt_account'],
        'due_date': date(),
      },
    };
  }

  Json businessPayload() {
    if (!canCreate(c, kind)) throw const ApiError('FORBIDDEN', 403);
    if (c.store?.identity.storageId != identity || !c.signedIn) {
      throw const ApiError('LOGIN_REQUIRED', 401);
    }
    if (kind == 'SALE') {
      if (widget.correction != null &&
          !checkedOldPrices &&
          (widget.draft?['command']['payload']['items'] as List? ?? []).any(
            (i) => i['unit_price'] == null,
          )) {
        throw const FormatException('NAS_EDIT_PRICES');
      }
      final total = saleTotal();
      if (lines.map((l) => l.product).toSet().length != lines.length ||
          payments.map((p) => p.account).toSet().length != payments.length) {
        throw const FormatException('DUPLICATE_LINE');
      }
      final paid = payments.fold(
        Decimal.zero,
        (a, p) => a + Decimal.parse(number(p.amount.text, positive: true)),
      );
      if (paid > total ||
          (paid < total && selected['customer_id'] == null) ||
          payments.any((p) => p.account == null)) {
        throw const FormatException('INVALID_PAYMENT');
      }
      return {
        'warehouse_id': requiredId('warehouse_id'),
        'customer_id': selected['customer_id'],
        'items': [
          for (final l in lines)
            {
              'product_id': l.product,
              if (c.localOnly)
                'unit_price': number(l.price.text, positive: true),
              'quantity': number(l.quantity.text, scale: 6, positive: true),
              'discount_amount': c.permissions.contains('sales.discount')
                  ? number(l.discount.text)
                  : '0',
              'expected_product_version': c
                  .rows('products')
                  .firstWhere((p) => p['id'] == l.product)['version'],
            },
        ],
        'discount_amount': c.permissions.contains('sales.discount')
            ? number(input('discount_amount', '0').text)
            : '0',
        'payments': [
          for (final p in payments)
            {
              'account_id': p.account,
              'amount': number(p.amount.text, positive: true),
            },
        ],
        'due_date': date(),
      };
    }
    if (c.localOnly && kind == 'STOCK_RECEIPT') {
      if (purchases.isEmpty ||
          purchases.any((p) => p.product == null) ||
          purchases.map((p) => p.product).toSet().length != purchases.length) {
        throw const FormatException('DUPLICATE_LINE');
      }
      return {
        'warehouse_id': requiredId('warehouse_id'),
        'reason': requiredText('reason'),
        'items': [
          for (final p in purchases)
            {
              'product_id': p.product,
              'quantity': number(p.quantity.text, scale: 6, positive: true),
              'unit_cost': number(p.cost.text, scale: 8, positive: true),
            },
        ],
      };
    }
    if (kind == 'STOCK_VALUATION') {
      final product = requiredId('product_id'),
          warehouse = requiredId('warehouse_id');
      final stock = c
          .rows('stocks')
          .where(
            (s) => s['product_id'] == product && s['warehouse_id'] == warehouse,
          )
          .firstOrNull;
      return {
        'warehouse_id': warehouse,
        'reason': requiredText('reason'),
        'items': [
          {
            'product_id': product,
            'target_value': number(input('target_value').text),
            'expected_version': stock?['version'] ?? 0,
          },
        ],
      };
    }
    if (kind.startsWith('STOCK_')) {
      final product = requiredId('product_id'),
          warehouse = requiredId('warehouse_id');
      final stock = c
          .rows('stocks')
          .where(
            (s) => s['product_id'] == product && s['warehouse_id'] == warehouse,
          )
          .firstOrNull;
      final adjustment = kind == 'STOCK_ADJUSTMENT';
      final quantity = number(
        input(adjustment ? 'counted_quantity' : 'quantity', '1').text,
        scale: 6,
        positive: !adjustment,
      );
      final needsCost =
          {'STOCK_OPENING', 'STOCK_RECEIPT'}.contains(kind) ||
          (adjustment &&
              Decimal.parse(quantity) >
                  Decimal.parse(stock?['quantity'] as String? ?? '0'));
      if (kind == 'STOCK_TRANSFER' &&
          requiredId('destination_warehouse_id') == warehouse) {
        throw const FormatException('REQUIRED_FIELDS');
      }
      return {
        'warehouse_id': warehouse,
        'reason': requiredText('reason'),
        'items': [
          {
            'product_id': product,
            if (adjustment)
              'counted_quantity': quantity
            else
              'quantity': quantity,
            if (adjustment) 'expected_version': stock?['version'] ?? 0,
            if (needsCost)
              'unit_cost': number(input('unit_cost', '0').text, scale: 8),
          },
        ],
        if (kind == 'STOCK_TRANSFER')
          'destination_warehouse_id': requiredId('destination_warehouse_id'),
      };
    }
    final value = number(input('amount', '0').text, positive: true);
    if (kind == 'EXPENSE') {
      final paid = number(input('paid_amount', '0').text);
      if (Decimal.parse(paid) > Decimal.parse(value) ||
          (Decimal.parse(paid) < Decimal.parse(value) &&
              selected['supplier_id'] == null)) {
        throw const FormatException('INVALID_PAYMENT');
      }
      return {
        'branch_id': requiredId('branch_id'),
        'category_id': requiredId('category_id'),
        'amount': value,
        'paid_amount': paid,
        'payment_account_id': Decimal.parse(paid) > Decimal.zero
            ? requiredId('payment_account_id')
            : null,
        'supplier_id': selected['supplier_id'],
        'due_date': date(),
        'description': requiredText('description'),
      };
    }
    final body = <String, dynamic>{
      'amount': value,
      'reason': requiredText('reason'),
    };
    if (kind == 'CASH_TRANSFER') {
      final from = requiredId('from_account_id'),
          to = requiredId('to_account_id');
      if (from == to) throw const FormatException('REQUIRED_FIELDS');
      return {...body, 'from_account_id': from, 'to_account_id': to};
    }
    return {
      ...body,
      'account_id': requiredId('account_id'),
      if (kind == 'DEBT_PAYMENT') 'debt_id': requiredId('debt_id'),
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.correction == null ? kindName(c, kind) : 'Hujjatni tahrirlash',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (widget.kind == 'STOCK' || widget.kind == 'CASH')
          choice(
            c.tr('Amal turi', 'Тип операции'),
            kind,
            [
              for (final k in widget.kind == 'STOCK' ? stockKinds : cashKinds)
                {'id': k, 'name': kindName(c, k)},
            ],
            (value) => setState(() {
              kind = value!;
              selected['operation_type_id'] = null;
            }),
          ),
        if (c.localOnly)
          NasOperationTypePicker(
            c,
            baseKind: kind,
            value: selected['operation_type_id'],
            onChanged: (r) => setState(() {
              selected['operation_type_id'] = r?['id'] as String?;
              final target = kind == 'EXPENSE' ? 'description' : 'reason';
              if (input(target).text.trim().isEmpty && r != null) {
                final description = r['description'] as String? ?? '';
                input(target).text = description.isEmpty
                    ? r['name'] as String
                    : description;
              }
            }),
          ),
        if (widget.correction != null)
          const Text(
            'Asl hujjat saqlanadi. Yangi qiymatlar hisobga qayta o‘tkazilib tekshiriladi.',
          ),
        if (widget.correction != null &&
            kind == 'SALE' &&
            (widget.draft?['command']['payload']['items'] as List? ?? []).any(
              (i) => i['unit_price'] == null,
            ))
          CheckboxListTile(
            value: checkedOldPrices,
            title: const Text('Eski hujjatning birlik narxlarini tekshirdim'),
            subtitle: const Text(
              'Eski versiyada birlik narxi alohida saqlanmagan. Narxlarni asl hujjat bilan solishtirib kiriting.',
            ),
            onChanged: (v) => setState(() => checkedOldPrices = v!),
          ),
        if (widget.resolves != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              c.tr(
                'Oldingi amal saqlanadi. Tuzatilgan amal alohida tasdiqlashga yuboriladi.',
                'Исходная операция сохранится. Исправленная будет отправлена отдельно.',
              ),
            ),
          ),
        if (kind == 'SALE')
          ...saleFields()
        else if (c.localOnly && kind == 'STOCK_RECEIPT')
          ...receiptFields()
        else if (kind.startsWith('STOCK_'))
          ...stockFields()
        else
          ...cashFields(),
        if (c.localOnly) ...accountingFields(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        FilledButton.icon(
          onPressed: saving ? null : preview,
          icon: const Icon(Icons.fact_check_outlined),
          label: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              c.tr('Ko‘rib chiqish va tasdiqlash', 'Проверить и подтвердить'),
            ),
          ),
        ),
      ],
    ),
  );
  List<Widget> saleFields() => [
    select('warehouse_id', c.tr('Ombor', 'Склад'), 'warehouses'),
    select(
      'customer_id',
      c.tr('Mijoz (qarzga savdoda majburiy)', 'Клиент (обязателен при долге)'),
      'customers',
      optional: true,
    ),
    for (final line in lines)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              choice(
                c.tr('Mahsulot', 'Товар'),
                line.product,
                active('products')
                    .where((p) => !c.localOnly || inventoryAccount(p) != '1010')
                    .toList(),
                (v) => setState(() {
                  line.product = v;
                  line.price.text =
                      c
                              .rows('products')
                              .where((p) => p['id'] == v)
                              .firstOrNull?['sale_price']
                          as String? ??
                      '';
                }),
              ),
              if (c.localOnly)
                field(
                  line.price,
                  'Birlik sotuv narxi (UZS)',
                  keyboard: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              field(
                line.quantity,
                c.tr('Miqdor', 'Количество'),
                keyboard: const TextInputType.numberWithOptions(decimal: true),
              ),
              if (c.permissions.contains('sales.discount'))
                field(
                  line.discount,
                  c.tr('Satr chegirmasi (UZS)', 'Скидка строки (UZS)'),
                  keyboard: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
              if (lines.length > 1)
                TextButton(
                  onPressed: () {
                    setState(() => lines.remove(line));
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => line.dispose(),
                    );
                  },
                  child: Text(c.tr('Satrni o‘chirish', 'Удалить строку')),
                ),
            ],
          ),
        ),
      ),
    TextButton.icon(
      onPressed: lines.length >= 100
          ? null
          : () => setState(() => lines.add(SaleLineInput())),
      icon: const Icon(Icons.add),
      label: Text(c.tr('Mahsulot qo‘shish', 'Добавить товар')),
    ),
    if (c.permissions.contains('sales.discount'))
      amount('discount_amount', 'Umumiy chegirma (UZS)', 'Общая скидка (UZS)'),
    const Divider(),
    Text(
      c.tr('To‘lovlar', 'Платежи'),
      style: Theme.of(context).textTheme.titleMedium,
    ),
    for (final payment in payments)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              choice(
                c.tr('To‘lov hisobi', 'Счет оплаты'),
                payment.account,
                active('accounts'),
                (v) => setState(() => payment.account = v),
              ),
              field(
                payment.amount,
                c.tr('To‘lov summasi', 'Сумма оплаты'),
                keyboard: const TextInputType.numberWithOptions(decimal: true),
              ),
              TextButton(
                onPressed: () {
                  setState(() => payments.remove(payment));
                  payment.dispose();
                },
                child: Text(c.tr('To‘lovni o‘chirish', 'Удалить платеж')),
              ),
            ],
          ),
        ),
      ),
    TextButton.icon(
      onPressed: payments.length >= 10
          ? null
          : () {
              String initial = '0';
              try {
                initial =
                    (saleTotal() -
                            payments.fold(
                              Decimal.zero,
                              (a, p) =>
                                  a + Decimal.parse(number(p.amount.text)),
                            ))
                        .toString();
              } catch (_) {}
              setState(() => payments.add(PaymentInput(amount: initial)));
            },
      icon: const Icon(Icons.add),
      label: Text(c.tr('To‘lov qo‘shish', 'Добавить платеж')),
    ),
    field(
      input('due_date'),
      c.tr(
        'Qarz muddati: YYYY-MM-DD (ixtiyoriy)',
        'Срок долга: YYYY-MM-DD (необязательно)',
      ),
    ),
  ];
  List<Widget> receiptFields() => [
    select('warehouse_id', c.tr('Ombor', 'Склад'), 'warehouses'),
    const Text(
      'Bir hujjatda turli mahsulotlarni kiriting. Birlik narxi QQS bilan berilgan bo‘lsa, QQS holatini pastda belgilang.',
    ),
    for (var i = 0; i < purchases.length; i++)
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              choice(
                'Xarid qatori ${i + 1}',
                purchases[i].product,
                active('products'),
                (v) => setState(() => purchases[i].product = v),
              ),
              if (purchases[i].product != null)
                Text(() {
                  final p = c
                      .rows('products')
                      .firstWhere((p) => p['id'] == purchases[i].product);
                  return '${inventoryAccount(p)} · ${p['unit'] ?? 'dona'}';
                }()),
              field(
                purchases[i].quantity,
                'Miqdor · ${i + 1}',
                keyboard: const TextInputType.numberWithOptions(decimal: true),
              ),
              field(
                purchases[i].cost,
                'Birlik narxi (UZS) · ${i + 1}',
                keyboard: const TextInputType.numberWithOptions(decimal: true),
              ),
              if (purchases.length > 1)
                TextButton.icon(
                  onPressed: () {
                    final removed = purchases[i];
                    setState(() => purchases.removeAt(i));
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => removed.dispose(),
                    );
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Qatorni olib tashlash'),
                ),
            ],
          ),
        ),
      ),
    OutlinedButton.icon(
      onPressed: purchases.length >= 100
          ? null
          : () => setState(() => purchases.add(ReceiptLineInput())),
      icon: const Icon(Icons.add),
      label: const Text('Xarid qatori qo‘shish'),
    ),
    ExpansionTile(
      title: Text(
        c.tr(
          'Xarid chegirmasi va qo‘shimcha xarajat',
          'Скидка закупки и дополнительные затраты',
        ),
      ),
      children: [
        amount(
          'purchase_discount_amount',
          'Xarid chegirmasi (UZS)',
          'Скидка при приёмке (UZS)',
        ),
        amount(
          'acquisition_cost_amount',
          'Qo‘shimcha xarid xarajati (UZS)',
          'Затраты сверх цены единицы (UZS)',
        ),
        Text(
          c.tr(
            'Faqat shu yetkazib beruvchining shu hujjatidagi bevosita transport va xarid xarajatlari. QQS tartibi tovarlarniki bilan bir xil bo‘lishi kerak. Summalar chegirmadan keyingi qiymatga mutanosib taqsimlanadi. Bank komissiyasi, foiz va ma’muriy xarajatlarni bu yerga kiritmang.',
            'Только прямые затраты закупки и доставки в этом же документе этого поставщика, с тем же режимом НДС. Распределение пропорционально стоимости после скидки. Банковские комиссии, проценты и административные расходы сюда не включаются.',
          ),
        ),
      ],
    ),
    reason(),
  ];

  List<Widget> stockFields() => [
    select('warehouse_id', c.tr('Ombor', 'Склад'), 'warehouses'),
    if (kind == 'STOCK_TRANSFER')
      select(
        'destination_warehouse_id',
        c.tr('Qabul qiluvchi ombor', 'Склад назначения'),
        'warehouses',
      ),
    select('product_id', c.tr('Mahsulot', 'Товар'), 'products'),
    if (kind == 'STOCK_VALUATION') ...[
      const Text(
        'Jami yangi balans qiymati: tannarx va sof realizatsiya qiymatining eng kami. Tiklash dastlabki tannarxdan oshmaydi; baholash hisob-kitobini hujjat izohida ko‘rsating.',
      ),
      amount(
        'target_value',
        'Yangi jami balans qiymati (UZS)',
        'Новая балансовая стоимость',
      ),
    ] else
      amount(
        kind == 'STOCK_ADJUSTMENT' ? 'counted_quantity' : 'quantity',
        kind == 'STOCK_ADJUSTMENT' ? 'Sanalgan miqdor' : 'Miqdor',
        kind == 'STOCK_ADJUSTMENT' ? 'Фактическое количество' : 'Количество',
        initial: '1',
      ),
    if ({'STOCK_OPENING', 'STOCK_RECEIPT', 'STOCK_ADJUSTMENT'}.contains(kind))
      amount(
        'unit_cost',
        'Birlik tannarxi (faqat kirim yoki ortiqcha qoldiq uchun)',
        'Себестоимость единицы (для прихода или излишка)',
      ),
    reason(),
  ];
  List<Widget> cashFields() => [
    if (kind == 'CASH_TRANSFER') ...[
      select('from_account_id', c.tr('Manba hisob', 'Со счета'), 'accounts'),
      select(
        'to_account_id',
        c.tr('Qabul qiluvchi hisob', 'На счет'),
        'accounts',
      ),
    ] else if (kind != 'EXPENSE')
      select('account_id', c.tr('Hisob', 'Счет'), 'accounts'),
    if (kind == 'DEBT_PAYMENT')
      select(
        'debt_id',
        c.tr('Ochiq qarz', 'Открытый долг'),
        'debts',
        options: [
          if (widget.correction != null &&
              !c.rows('debts').any((d) => d['id'] == selected['debt_id']))
            {'id': selected['debt_id'], 'name': 'Asl hujjatdagi qarz / to‘lov'},
          for (final d
              in c
                  .rows('debts')
                  .where(
                    (d) => d['type'] == 'RECEIVABLE'
                        ? c.permissions.contains('debts.collect')
                        : c.permissions.contains('debts.pay'),
                  ))
            {
              ...d,
              'name':
                  '${recordName(c, d['type'] == 'RECEIVABLE' ? 'customers' : 'suppliers', d['party_id'])} · ${d['remaining_amount']} UZS',
            },
        ],
      ),
    if (kind == 'EXPENSE') ...[
      select('branch_id', c.tr('Filial', 'Филиал'), 'branches'),
      select(
        'category_id',
        c.tr('Xarajat turi', 'Категория расхода'),
        'expense_categories',
      ),
      select(
        'supplier_id',
        c.tr(
          'Yetkazib beruvchi (qarzda majburiy)',
          'Поставщик (обязателен при долге)',
        ),
        'suppliers',
        optional: true,
      ),
    ],
    amount('amount', 'Summa (UZS)', 'Сумма (UZS)'),
    if (kind == 'EXPENSE') ...[
      amount('paid_amount', 'To‘langan summa', 'Оплаченная сумма'),
      select(
        'payment_account_id',
        c.tr('To‘lov hisobi', 'Счет оплаты'),
        'accounts',
        optional: true,
      ),
      field(input('description'), c.tr('Xarajat izohi', 'Описание расхода')),
      field(
        input('due_date'),
        c.tr(
          'Qarz muddati: YYYY-MM-DD (ixtiyoriy)',
          'Срок долга: YYYY-MM-DD (необязательно)',
        ),
      ),
    ] else
      reason(),
  ];
  List<Widget> accountingFields() {
    final chart = c.nas!.catalog
        .accounts('2026-12-31')
        .values
        .where((a) => a['postable'] == true && a['kind'] != 'BT')
        .toList();
    final taxed = {'SALE', 'STOCK_RECEIPT', 'EXPENSE'}.contains(kind);
    return [
      const Divider(),
      Text(
        c.tr('Buxgalteriya hujjati', 'Бухгалтерский документ'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (c.nasPolicies.isEmpty)
        const Text('Avval Milliy hisob → Hisob siyosatini to‘ldiring.'),
      field(input('posting_date'), 'Hujjat sanasi (YYYY-MM-DD)'),
      field(input('document'), 'Asos hujjati raqami'),
      if ({
        'STOCK_OPENING',
        'CASH_OPENING',
        'STOCK_WRITE_OFF',
        'STOCK_ADJUSTMENT',
      }.contains(kind))
        NasAccountButton(
          accounts: chart
              .where(
                (a) =>
                    !inventoryAccounts.containsKey(a['code']) &&
                    !isCash(a['code'] as String),
              )
              .toList(),
          value: selected['counter_account'],
          label: 'Qarshi hisobvaraq (asos hujjatiga ko‘ra)',
          onChanged: (v) => setState(() => selected['counter_account'] = v),
        ),
      if (kind == 'EXPENSE')
        NasAccountButton(
          accounts: chart
              .where((a) => {'9410', '9420', '9430'}.contains(a['code']))
              .toList(),
          value: selected['expense_account'],
          label: 'Xarajat hisobvarag‘i',
          onChanged: (v) => setState(() => selected['expense_account'] = v),
        ),
      if (taxed) ...[
        choice(
          'QQS holati (narx QQS bilan bo‘lsa jami narx)',
          selected['tax_mode'],
          [
            {'id': 'NONE', 'name': 'QQSsiz — ro‘yxatdan o‘tmagan'},
            {'id': 'STANDARD', 'name': 'Oddiy QQS — siyosatdagi stavka'},
            {'id': 'ZERO', 'name': 'Nol stavka — asos hujjati bilan'},
            {'id': 'EXEMPT', 'name': 'QQSdan ozod — asos hujjati bilan'},
          ],
          (v) => setState(() => selected['tax_mode'] = v),
        ),
        if (kind != 'SALE')
          choice('Xariddagi QQSni hisobga olish', selected['vat_deductible'], [
            {'id': 'NO', 'name': 'Tannarx/xarajat tarkibida qoladi'},
            {'id': 'YES', 'name': 'Huquq tekshirildi — 4410ga ajratish'},
          ], (v) => setState(() => selected['vat_deductible'] = v)),
        field(
          input('tax_basis'),
          'QQS imtiyozi yoki hisobga olishning asosi (zarur bo‘lsa)',
        ),
        field(
          input('vat_amount'),
          'Hujjatdagi aniq QQS summasi (ixtiyoriy; bo‘sh bo‘lsa hisoblanadi)',
        ),
      ],
      if (kind == 'STOCK_RECEIPT') ...[
        select('supplier_id', 'Yetkazib beruvchi', 'suppliers'),
        amount(
          'receipt_paid',
          'Shu hujjatda to‘langan summa (UZS)',
          'Оплачено в этом документе',
        ),
        select('receipt_account', 'To‘lov hisobi', 'accounts', optional: true),
        field(input('due_date'), 'Qarz muddati: YYYY-MM-DD (ixtiyoriy)'),
      ],
    ];
  }

  List<Widget> summary(Json data) {
    final widgets = <Widget>[];
    const resources = {
      'warehouse_id': 'warehouses',
      'destination_warehouse_id': 'warehouses',
      'customer_id': 'customers',
      'supplier_id': 'suppliers',
      'branch_id': 'branches',
      'category_id': 'expense_categories',
      'account_id': 'accounts',
      'from_account_id': 'accounts',
      'to_account_id': 'accounts',
      'payment_account_id': 'accounts',
    };
    for (final e in resources.entries) {
      if (data[e.key] != null) {
        widgets.add(Text(recordName(c, e.value, data[e.key])));
      }
    }
    for (final item in data['items'] as List? ?? []) {
      widgets.add(
        Text(
          '${recordName(c, 'products', item['product_id'])}: ${item['quantity'] ?? item['counted_quantity']}',
        ),
      );
      if (item['unit_cost'] != null) {
        widgets.add(
          Text(
            c.tr(
              'Birlik narxi / tannarxi: ${item['unit_cost']}',
              'Себестоимость единицы: ${item['unit_cost']}',
            ),
          ),
        );
      }
      if (item['discount_amount'] != null && item['discount_amount'] != '0') {
        widgets.add(
          Text(
            c.tr(
              'Chegirma: ${item['discount_amount']}',
              'Скидка: ${item['discount_amount']}',
            ),
          ),
        );
      }
    }
    if (c.localOnly && kind == 'STOCK_RECEIPT') {
      final total = NasPurchaseAmounts.payload(data).gross;
      widgets.add(Text('Hujjat jami: ${decimalText(total)} UZS'));
    }
    if (kind == 'SALE') {
      widgets.add(
        Text(
          c.tr('Jami: ${saleTotal()} UZS', 'Итого: ${saleTotal()} UZS'),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
      );
      for (final p in data['payments'] as List) {
        widgets.add(
          Text(
            '${recordName(c, 'accounts', p['account_id'])}: ${p['amount']} UZS',
          ),
        );
      }
      final paid = payments.fold(
        Decimal.zero,
        (a, p) => a + Decimal.parse(number(p.amount.text)),
      );
      widgets.add(
        Text(
          c.tr(
            'Qarz: ${saleTotal() - paid} UZS',
            'Долг: ${saleTotal() - paid} UZS',
          ),
        ),
      );
    }
    if (data['amount'] != null) {
      widgets.add(
        Text(
          '${data['amount']} UZS',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
      );
    }
    if (data['paid_amount'] != null) {
      widgets.add(
        Text(
          c.tr(
            'To‘langan: ${data['paid_amount']} UZS',
            'Оплачено: ${data['paid_amount']} UZS',
          ),
        ),
      );
    }
    if (data['due_date'] != null) {
      widgets.add(
        Text(c.tr('Muddat: ${data['due_date']}', 'Срок: ${data['due_date']}')),
      );
    }
    if (data['reason'] != null || data['description'] != null) {
      widgets.add(Text((data['reason'] ?? data['description']) as String));
    }
    return widgets;
  }

  Future<void> preview() async {
    try {
      final data = payload();
      final proposed = c.localOnly
          ? (widget.correction == null
                ? await c.nas!.proposal(kind, data)
                : await c.nas!.correctionProposal(
                    widget.correction!['id'] as String,
                    kind,
                    data,
                    payloadHash(widget.correction!),
                  ))
          : null;
      if (!mounted) return;
      setState(() => error = null);
      var accepted = false;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialog) => AlertDialog(
            title: Text(kindName(c, kind)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...summary(data),
                  if (proposed != null) ...[
                    if (proposed['operation_type_name'] != null)
                      Text(
                        'Operatsiya turi: ${proposed['operation_type_name']}',
                      ),
                    nasJournalLines(entryLines(proposed)),
                    nasReadingPanel(c.nas!.catalog, proposed, locale: c.locale),
                  ],
                  const SizedBox(height: 20),
                  Text(
                    c.tr(
                      c.localOnly
                          ? 'Tasdiqlangach provodka jurnalga kiritiladi. Hisob, qarz va ombor qoldiqlari shu qurilmada yangilanadi.'
                          : 'Server tasdiqlagandan keyin qoldiqlar o‘zgaradi. Amaldagi narx va miqdorlar serverda tekshiriladi.',
                      c.localOnly
                          ? 'После подтверждения проводка попадёт в журнал. Остатки, долги и склад обновятся на устройстве.'
                          : 'Остатки изменятся после подтверждения сервера. Цены и количество будут проверены.',
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: accepted,
                    onChanged: (v) => setDialog(() => accepted = v!),
                    title: Text(
                      c.tr('Ma’lumotlarni tekshirdim', 'Данные проверены'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(c.tr('Bekor', 'Отмена')),
              ),
              FilledButton(
                onPressed: accepted ? () => Navigator.pop(ctx, true) : null,
                child: Text(c.tr('Tasdiqlash', 'Подтвердить')),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || !mounted) return;
      String? reason;
      if (widget.resolves != null || widget.correction != null) {
        reason = await askText(
          context,
          c.tr('Tuzatish sababi', 'Причина исправления'),
        );
        if (reason == null || !mounted) return;
      }
      if (c.store?.identity.storageId != identity || !c.signedIn) {
        throw const ApiError('LOGIN_REQUIRED', 401);
      }
      setState(() => saving = true);
      if (widget.correction != null) {
        await c.correctNasOperation(widget.correction!, kind, data, reason!);
      } else {
        await c.enqueue(
          kind,
          data,
          resolves: widget.resolves?['id'] as String?,
          reason: reason,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = errorText(
            c,
            e is ApiError
                ? e.code
                : e is FormatException
                ? e.message
                : 'CONNECTION_FAILED',
          );
        });
      }
    }
  }
}

class CatalogPage extends StatefulWidget {
  const CatalogPage(this.c, {super.key});
  final AppController c;
  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  AppController get c => widget.c;
  String? type, branch;
  String glAccount = '5010';
  String stockAccount = '2910';
  final unit = TextEditingController(text: 'dona');
  final currency = TextEditingController(text: 'UZS');
  bool saving = false;
  final name = TextEditingController(),
      sku = TextEditingController(),
      price = TextEditingController(text: '0'),
      cost = TextEditingController(text: '0');
  @override
  void dispose() {
    for (final x in [name, sku, price, cost, currency, unit]) {
      x.dispose();
    }
    super.dispose();
  }

  final definitions = <String, List<String>>{
    'branches': ['branches.write', 'Filial', 'Филиал'],
    'warehouses': ['warehouses.write', 'Ombor', 'Склад'],
    'products': ['products.write', 'Mahsulot', 'Товар'],
    'financial-accounts': ['cash.manage', 'Pul hisobi', 'Денежный счет'],
    'customers': ['customers.write', 'Mijoz', 'Клиент'],
    'suppliers': ['suppliers.write', 'Yetkazib beruvchi', 'Поставщик'],
    'expense-categories': [
      'expenses.write',
      'Xarajat turi',
      'Категория расхода',
    ],
  };
  @override
  Widget build(BuildContext context) {
    final options = [
      for (final e in definitions.entries)
        if (c.permissions.contains(e.value[0]))
          {'id': e.key, 'name': c.tr(e.value[1], e.value[2])},
    ];
    return Scaffold(
      appBar: AppBar(title: Text(c.tr('Ma’lumotnomalar', 'Справочники'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            c.tr(
              c.localOnly
                  ? 'Yangi yozuvlar shu qurilmada saqlanadi.'
                  : 'Yangi yozuvlar internet orqali yaratiladi.',
              c.localOnly
                  ? 'Новые записи сохраняются на этом устройстве.'
                  : 'Новые записи создаются при подключении к интернету.',
            ),
          ),
          const SizedBox(height: 20),
          if (c.localOnly)
            OutlinedButton.icon(
              icon: const Icon(Icons.edit_note),
              label: const Text('Mavjud yozuvlarni ochish va tahrirlash'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => NasCatalogListPage(
                    c,
                    resource:
                        {
                          'financial-accounts': 'accounts',
                          'expense-categories': 'expense_categories',
                        }[type] ??
                        type ??
                        'products',
                  ),
                ),
              ),
            ),
          if (options.isEmpty)
            Text(
              c.tr(
                'Yaratish uchun ruxsat yo‘q.',
                'Нет разрешения на создание.',
              ),
            )
          else ...[
            choice(
              c.tr('Yangi yozuv turi', 'Тип новой записи'),
              type,
              options,
              (v) => setState(() => type = v),
            ),
            field(name, c.tr('Nomi', 'Название')),
            if ({'warehouses', 'financial-accounts'}.contains(type))
              choice(
                c.tr('Filial', 'Филиал'),
                branch,
                c.rows('branches'),
                (v) => setState(() => branch = v),
              ),
            if (c.localOnly && type == 'financial-accounts') ...[
              NasAccountButton(
                accounts: c.nas!.catalog
                    .accounts('2026-12-31')
                    .values
                    .where(
                      (a) =>
                          a['postable'] == true &&
                          a['kind'] != 'BT' &&
                          isCash(a['code'] as String),
                    )
                    .toList(),
                value: glAccount,
                label: 'Kassa / bank hisobvarag‘i',
                onChanged: (v) => setState(() => glAccount = v),
              ),
              field(
                currency,
                'Valyuta kodi (UZS, USD, EUR...). Qoldiq hisobi UZSda.',
              ),
            ],
            if (type == 'products') ...[
              field(sku, 'SKU'),
              if (c.localOnly) ...[
                choice('Ombor hisobvarag‘i', stockAccount, [
                  for (final e in inventoryAccounts.entries)
                    {'id': e.key, 'name': '${e.key} · ${e.value}'},
                ], (v) => setState(() => stockAccount = v!)),
                field(unit, 'O‘lchov birligi (dona, kg, litr...)'),
              ],
              field(
                price,
                c.tr('Sotuv narxi (UZS)', 'Цена продажи (UZS)'),
                keyboard: const TextInputType.numberWithOptions(decimal: true),
              ),
              if (c.permissions.contains('inventory.cost.read'))
                field(
                  cost,
                  c.tr('Xarid narxi (UZS)', 'Цена закупки (UZS)'),
                  keyboard: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
            ],
            FilledButton(
              onPressed: saving ? null : create,
              child: Text(c.tr('Yaratish', 'Создать')),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> create() async {
    try {
      if (type == null ||
          name.text.trim().isEmpty ||
          ({'warehouses', 'financial-accounts'}.contains(type) &&
              branch == null)) {
        throw const FormatException('REQUIRED_FIELDS');
      }
      setState(() => saving = true);
      final data = <String, dynamic>{
        'name': name.text.trim(),
        if ({'warehouses', 'financial-accounts'}.contains(type))
          'branch_id': branch,
        if (type == 'financial-accounts') ...{
          'type': c.localOnly && glAccount != '5010' && glAccount != '5020'
              ? 'BANK'
              : 'CASH',
          if (c.localOnly) ...{
            'gl_account': glAccount,
            'currency': currency.text.trim().toUpperCase(),
          },
        },
        if (type == 'products') ...{
          'sku': sku.text.trim(),
          'unit': c.localOnly ? unit.text.trim() : 'dona',
          if (c.localOnly) 'inventory_account': stockAccount,
          'sale_price': number(price.text),
          if (c.permissions.contains('inventory.cost.read'))
            'purchase_price': number(cost.text),
        },
      };
      await c.createCatalog(type!, data);
      if (mounted) {
        name.clear();
        sku.clear();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(c.tr('Yaratildi', 'Создано'))));
      }
    } catch (e) {
      if (mounted) showError(context, c, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}
