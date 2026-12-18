import 'nas.dart';
import 'nas_correspondence.dart';
import 'nas_operation_type.dart';

/// Builds a proposal only. NasStore revalidates and commits it atomically.
class NasOperationPlanner {
  NasOperationPlanner(this.catalog, this.policies, this.entries, this.cache);
  final NasCatalog catalog;
  final List<NasJson> policies, entries;
  final Map<String, List<NasJson>> cache;
  NasJson record(String resource, Object? id) {
    final value = (cache[resource] ?? [])
        .where((r) => r['id'] == id && r['is_active'] != false)
        .firstOrNull;
    if (value == null) nasFail('NAS_CATALOG');
    return value;
  }

  NasJson plan(String kind, NasJson payload, String id) {
    final a = payload['accounting'] as NasJson? ?? {};
    final date = a['date'] as String? ?? '';
    final policy = policyAt(policies, date);
    catalog.requireDate(date);
    final lines = <NasJson>[], moves = <NasJson>[];
    NasJson? tax;
    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': a['document'] ?? '',
      'memo': payload['reason'] ?? payload['description'] ?? kind,
      'kind': {'CASH_OPENING', 'STOCK_OPENING'}.contains(kind)
          ? 'OPENING'
          : 'NORMAL',
      'origin_kind': kind,
      'policy_from': policy['effective_from'],
      ...operationTypeMetadata(a, kind, cache['operation_types'] ?? []),
      if (a['correction_of'] != null) 'correction_of': a['correction_of'],
      if (a['correction_reason'] != null)
        'correction_reason': a['correction_reason'],
      'lines': lines,
      if (a['equity_row'] != null) 'equity_row': a['equity_row'],
    };
    void add(String code, BigInt dr, BigInt cr, [NasJson? analytic]) {
      if (dr == BigInt.zero && cr == BigInt.zero) return;
      lines.add({
        'account': code,
        'debit': decimalText(dr),
        'credit': decimalText(cr),
        ...?(analytic),
      });
    }

    final zero = BigInt.zero;
    String cashCode(Object? accountId) {
      final account = record('accounts', accountId);
      final code =
          account['gl_account'] as String? ??
          (account['type'] == 'BANK' ? '5110' : '5010');
      if (!isCash(code) || isForeignCash(code)) nasFail('NAS_FX_MANUAL');
      return code;
    }

    void cash(
      Object? accountId,
      BigInt amount,
      String flow, {
      bool incoming = false,
    }) {
      final code = cashCode(accountId);
      add(code, incoming ? amount : zero, incoming ? zero : amount, {
        'cash_account_id': accountId,
        if (entry['kind'] != 'OPENING') 'cash_flow': flow,
      });
    }

    NasJson settlement(String code, Object? party, String flow) {
      record(code == '4010' ? 'customers' : 'suppliers', party);
      return {
        'party_id': party,
        'settlement_id': id,
        'settlement_flow': flow,
        if (payload['due_date'] != null) 'due_date': payload['due_date'],
      };
    }

    NasJson stock(Object? warehouse, Object? product) {
      record('warehouses', warehouse);
      record('products', product);
      return (cache['stocks'] ?? [])
              .where(
                (s) =>
                    s['warehouse_id'] == warehouse &&
                    s['product_id'] == product,
              )
              .firstOrNull ??
          {
            'id': '$warehouse:$product',
            'warehouse_id': warehouse,
            'product_id': product,
            'quantity': '0',
            'value': '0',
            'version': 0,
          };
    }

    BigInt quantity(Object? raw) {
      if (raw is! String) nasFail('NAS_NUMBER');
      final value = scaled(raw, 6);
      if (value <= zero) nasFail('NAS_NUMBER');
      return value;
    }

    BigInt outgoing(NasJson s, BigInt q) {
      final oldQ = scaled(s['quantity'] as String, 6),
          oldV = minor(s['value'] ?? s['stock_value'] ?? '0');
      if (q > oldQ || oldQ == zero) nasFail('NAS_INSUFFICIENT_STOCK');
      return q == oldQ ? oldV : roundRatio(oldV * q, oldQ);
    }

    BigInt originalCost(NasJson s, BigInt q) {
      final oldQ = scaled(s['quantity'] as String, 6),
          cost = minor(s['cost_value'] ?? s['value'] ?? '0');
      if (q > oldQ || oldQ == zero) nasFail('NAS_INSUFFICIENT_STOCK');
      return q == oldQ ? cost : roundRatio(cost * q, oldQ);
    }

    void move(NasJson s, BigInt q, BigInt value, {BigInt? cost}) => moves.add({
      'stock_id': s['id'],
      'warehouse_id': s['warehouse_id'],
      'product_id': s['product_id'],
      'inventory_account': inventoryAccount(
        record('products', s['product_id']),
      ),
      'quantity_delta': decimalText(q, 6),
      'value_delta_minor': value.toString(),
      'cost_delta_minor':
          (cost ??
                  (q.isNegative
                      ? -originalCost(s, -q)
                      : q == zero
                      ? zero
                      : value))
              .toString(),
      'expected_version': s['version'] ?? 0,
    });
    NasJson inventoryAnalytic(NasJson s) => {
      'stock_id': s['id'],
      'warehouse_id': s['warehouse_id'],
      'product_id': s['product_id'],
    };
    NasJson vat(BigInt gross, {bool purchase = false}) {
      final mode =
          a['tax_mode'] as String? ??
          (policy['vat_registered'] == true ? 'STANDARD' : 'NONE');
      final deductible = a['vat_deductible'] == true;
      if ((deductible || {'ZERO', 'EXEMPT'}.contains(mode)) &&
          (a['tax_basis'] as String? ?? '').trim().isEmpty) {
        nasFail('NAS_VAT_DEDUCTION');
      }
      final result = splitVat(
        gross,
        mode,
        policy,
        purchase: purchase,
        deductible: purchase && deductible,
      );
      if ((a['vat_amount'] as String? ?? '').isNotEmpty) {
        if (mode != 'STANDARD' ||
            (a['tax_basis'] as String? ?? '').trim().isEmpty) {
          nasFail('NAS_VAT_DEDUCTION');
        }
        final actual = minor(a['vat_amount']);
        final tolerance = BigInt.from((payload['items'] as List?)?.length ?? 1);
        if (actual > gross ||
            (actual - BigInt.parse(result['vat_minor'] as String)).abs() >
                tolerance) {
          nasFail('NAS_VAT_MODE');
        }
        result['vat_minor'] = actual.toString();
        result['base_minor'] = (gross - actual).toString();
        result['deductible_minor'] = (purchase && deductible ? actual : zero)
            .toString();
        result['document_amount'] = true;
      }
      tax = {
        ...result,
        'type': 'VAT',
        'direction': purchase ? 'INPUT' : 'OUTPUT',
        'basis': a['tax_basis'] ?? '',
        'policy_from': policy['effective_from'],
      };
      return result;
    }

    void supplierInvoice(BigInt gross, BigInt paid, String flow) {
      if (paid > gross) nasFail('NAS_OVERPAYMENT');
      final analytic = settlement('6010', payload['supplier_id'], flow);
      add('6010', zero, gross, analytic);
      if (paid > zero) {
        add('6010', paid, zero, analytic);
        cash(payload['payment_account_id'], paid, flow);
      }
    }

    if (kind == 'SALE') {
      record('warehouses', payload['warehouse_id']);
      final items = (payload['items'] as List? ?? []).cast<NasJson>();
      if (items.isEmpty ||
          items.length > 100 ||
          items.map((i) => i['product_id']).toSet().length != items.length) {
        nasFail('NAS_LINES');
      }
      var gross = zero;
      final weights = <BigInt>[], revenueAccounts = <String>[];
      for (final item in items) {
        final p = record('products', item['product_id']);
        final stockCode = inventoryAccount(p);
        if (stockCode == '1010') nasFail('NAS_INVENTORY_SALE');
        revenueAccounts.add(stockCode == '2810' ? '9010' : '9020');
        if (item['expected_product_version'] != null &&
            item['expected_product_version'] != p['version']) {
          nasFail('NAS_PRICE_CHANGED');
        }
        final q = quantity(item['quantity']),
            discount = minor(item['discount_amount'] ?? '0');
        final amount = roundRatio(
          q * minor(item['unit_price'] ?? p['sale_price']),
          BigInt.from(1000000),
        );
        if (discount > amount) nasFail('NAS_OVERPAYMENT');
        gross += amount - discount;
        weights.add(amount - discount);
        final s = stock(payload['warehouse_id'], item['product_id']),
            cost = outgoing(s, q);
        move(s, -q, -cost);
        add(stockCode == '2810' ? '9110' : '9120', cost, zero, {
          'product_id': item['product_id'],
        });
        add(stockCode, zero, cost, inventoryAnalytic(s));
      }
      gross -= minor(payload['discount_amount'] ?? '0');
      if (gross <= zero) nasFail('NAS_NUMBER');
      final split = vat(gross),
          net = BigInt.parse(split['base_minor'] as String),
          taxAmount = BigInt.parse(split['vat_minor'] as String);
      final payments = (payload['payments'] as List? ?? []).cast<NasJson>();
      if (payments.map((p) => p['account_id']).toSet().length !=
          payments.length) {
        nasFail('NAS_DUPLICATE');
      }
      final paid = payments.fold(zero, (n, p) => n + minor(p['amount']));
      if (paid > gross || (paid < gross && payload['customer_id'] == null)) {
        nasFail('NAS_OVERPAYMENT');
      }
      NasJson? analytic;
      if (payload['customer_id'] != null) {
        analytic = settlement('4010', payload['customer_id'], '010');
        add('4010', gross, zero, analytic);
      }
      final netByLine = allocateMinor(net, weights);
      for (var i = 0; i < items.length; i++) {
        add(revenueAccounts[i], zero, netByLine[i], {
          'product_id': items[i]['product_id'],
        });
      }
      add('6410', zero, taxAmount, {'tax_type': 'VAT'});
      for (final payment in payments) {
        final amount = minor(payment['amount']);
        if (amount <= zero) nasFail('NAS_NUMBER');
        cash(payment['account_id'], amount, '010', incoming: true);
        if (analytic != null) add('4010', zero, amount, analytic);
      }
    } else if (kind == 'STOCK_VALUATION') {
      final item = (payload['items'] as List).cast<NasJson>().single;
      final s = stock(payload['warehouse_id'], item['product_id']);
      if (item['expected_version'] != s['version']) nasFail('NAS_STOCK_ORDER');
      final target = minor(item['target_value']),
          old = minor(s['value']),
          cost = minor(s['cost_value'] ?? s['value']);
      if (scaled(s['quantity'] as String, 6) <= zero || target > cost) {
        nasFail('NAS_NRV_LIMIT');
      }
      final delta = target - old;
      if (delta == zero) nasFail('NAS_NO_CHANGE');
      move(s, zero, delta, cost: zero);
      add(
        inventoryAccount(record('products', item['product_id'])),
        delta.isNegative ? zero : delta,
        delta.isNegative ? -delta : zero,
        inventoryAnalytic(s),
      );
      add(
        delta.isNegative
            ? '9430'
            : switch (inventoryAccount(
                record('products', item['product_id']),
              )) {
                '1010' => '9430',
                '2810' => '9110',
                _ => '9120',
              },
        delta.isNegative ? -delta : zero,
        delta.isNegative ? zero : delta,
      );
      entry['valuation_basis'] =
          'BHMS-4/3259: 56, 57, 60; lower of original cost and NRV';
    } else if (kind == 'STOCK_RECEIPT') {
      final items = (payload['items'] as List? ?? []).cast<NasJson>();
      if (items.isEmpty ||
          items.length > 100 ||
          items.map((i) => i['product_id']).toSet().length != items.length) {
        nasFail('NAS_LINES');
      }
      final stocks = <NasJson>[], quantities = <BigInt>[], amounts = <BigInt>[];
      for (final item in items) {
        final s = stock(payload['warehouse_id'], item['product_id']);
        final q = quantity(item['quantity']);
        final value = roundRatio(
          q * scaled(item['unit_cost'] as String, 8),
          BigInt.from(10).pow(12),
        );
        if (value <= zero) nasFail('NAS_NUMBER');
        stocks.add(s);
        quantities.add(q);
        amounts.add(value);
      }
      final purchase = NasPurchaseAmounts(
        amounts,
        discount: minor(payload['purchase_discount_amount'] ?? '0'),
        acquisition: minor(payload['acquisition_cost_amount'] ?? '0'),
      );
      final gross = purchase.gross;
      final split = vat(gross, purchase: true);
      final deductible = BigInt.parse(split['deductible_minor'] as String);
      final vatByLine = allocateMinor(deductible, purchase.invoiceLines);
      for (var i = 0; i < items.length; i++) {
        final cost = purchase.invoiceLines[i] - vatByLine[i], s = stocks[i];
        move(s, quantities[i], cost);
        add(
          inventoryAccount(record('products', s['product_id'])),
          cost,
          zero,
          inventoryAnalytic(s),
        );
      }
      add('4410', deductible, zero, {'tax_type': 'VAT'});
      supplierInvoice(gross, minor(payload['paid_amount'] ?? '0'), '020');
      entry['cost_formation'] = {
        'goods_gross_minor': purchase.goodsGross.toString(),
        'purchase_discount_minor': purchase.discount.toString(),
        'acquisition_cost_minor': purchase.acquisition.toString(),
        'invoice_gross_minor': gross.toString(),
        'deductible_vat_minor': deductible.toString(),
        'inventory_cost_minor': (gross - deductible).toString(),
        'allocation': 'proportional_discounted_invoice_value',
        'basis': 'BHMS-4/3259: 15, 16, 22, 23; same supplier, same invoice',
      };
    } else if (kind.startsWith('STOCK_')) {
      if (!{
        'STOCK_OPENING',
        'STOCK_WRITE_OFF',
        'STOCK_TRANSFER',
        'STOCK_ADJUSTMENT',
      }.contains(kind)) {
        nasFail('NAS_OPERATION');
      }
      final items = (payload['items'] as List? ?? []).cast<NasJson>();
      if (items.length != 1) nasFail('NAS_LINES');
      final item = items.single,
          s = stock(payload['warehouse_id'], item['product_id']);
      final codeOfStock = inventoryAccount(
        record('products', item['product_id']),
      );
      final oldQ = scaled(s['quantity'] as String, 6);
      final adjustment = kind == 'STOCK_ADJUSTMENT';
      if (adjustment && item['expected_version'] != s['version']) {
        nasFail('NAS_STOCK_ORDER');
      }
      final q = adjustment
          ? scaled(item['counted_quantity'] as String, 6) - oldQ
          : quantity(item['quantity']);
      if (q == zero) nasFail('NAS_NO_CHANGE');
      final incoming =
          {'STOCK_OPENING', 'STOCK_RECEIPT'}.contains(kind) ||
          (adjustment && q > zero);
      final value = incoming
          ? roundRatio(
              q.abs() * scaled(item['unit_cost'] as String, 8),
              BigInt.from(10).pow(12),
            )
          : outgoing(s, q.abs());
      if (incoming && value <= zero) nasFail('NAS_NUMBER');
      if (!incoming && value == zero) entry['kind'] = 'QUANTITY';
      if (kind == 'STOCK_TRANSFER') {
        if (payload['warehouse_id'] == payload['destination_warehouse_id']) {
          nasFail('NAS_CATALOG');
        }
        final destination = stock(
          payload['destination_warehouse_id'],
          item['product_id'],
        );
        move(s, -q, -value);
        move(destination, q, value, cost: originalCost(s, q));
        add(codeOfStock, value, zero, inventoryAnalytic(destination));
        add(codeOfStock, zero, value, inventoryAnalytic(s));
      } else {
        final code = a['counter_account'] as String? ?? '';
        if (inventoryAccounts.containsKey(code) || isCashSafe(code)) {
          nasFail('NAS_ACCOUNT');
        }
        move(
          s,
          incoming
              ? q
              : q.isNegative
              ? q
              : -q,
          incoming ? value : -value,
        );
        add(
          codeOfStock,
          incoming ? value : zero,
          incoming ? zero : value,
          inventoryAnalytic(s),
        );
        add(code, incoming ? zero : value, incoming ? value : zero);
      }
    } else if (kind == 'CASH_OPENING') {
      final amount = minor(payload['amount']);
      if (amount <= zero) nasFail('NAS_NUMBER');
      final code = a['counter_account'] as String? ?? '';
      if (isCashSafe(code)) nasFail('NAS_ACCOUNT');
      cash(payload['account_id'], amount, '130', incoming: true);
      add(code, zero, amount);
    } else if (kind == 'CASH_TRANSFER') {
      final amount = minor(payload['amount']);
      if (amount <= zero ||
          payload['from_account_id'] == payload['to_account_id']) {
        nasFail('NAS_NUMBER');
      }
      cash(payload['from_account_id'], amount, 'INTERNAL');
      cash(payload['to_account_id'], amount, 'INTERNAL', incoming: true);
    } else if (kind == 'DEBT_PAYMENT') {
      final debt = record('debts', payload['debt_id']),
          amount = minor(payload['amount']);
      if (amount <= zero || amount > minor(debt['remaining_amount'])) {
        nasFail('NAS_OVERPAYMENT');
      }
      final receivable = debt['type'] == 'RECEIVABLE';
      final analytic = {
        'party_id': debt['party_id'],
        'settlement_id': debt['settlement_id'],
        'settlement_flow':
            debt['settlement_flow'] ?? (receivable ? '010' : '020'),
        if (debt['due_date'] != null) 'due_date': debt['due_date'],
      };
      cash(
        payload['account_id'],
        amount,
        receivable ? '010' : debt['settlement_flow'] as String? ?? '020',
        incoming: receivable,
      );
      add(
        receivable ? '4010' : '6010',
        receivable ? zero : amount,
        receivable ? amount : zero,
        analytic,
      );
    } else if (kind == 'EXPENSE') {
      record('branches', payload['branch_id']);
      record('expense_categories', payload['category_id']);
      final amount = minor(payload['amount']),
          paid = minor(payload['paid_amount'] ?? '0');
      if (amount <= zero || paid > amount) nasFail('NAS_NUMBER');
      final split = vat(amount, purchase: true),
          deductible = BigInt.parse(split['deductible_minor'] as String);
      final code = a['expense_account'] as String? ?? '';
      if (!{'9410', '9420', '9430'}.contains(code)) nasFail('NAS_ACCOUNT');
      add(code, amount - deductible, zero, {
        'branch_id': payload['branch_id'],
        'category_id': payload['category_id'],
      });
      add('4410', deductible, zero, {'tax_type': 'VAT'});
      if (payload['supplier_id'] != null) {
        supplierInvoice(amount, paid, '040');
      } else {
        if (paid != amount) nasFail('NAS_PARTY_ANALYTIC');
        cash(payload['payment_account_id'], paid, '040');
      }
    } else if (kind == 'TAX_ASSESSMENT') {
      final type = payload['tax_type'] as String;
      if (type != policy['regime']) nasFail('NAS_POLICY');
      final base = minor(payload['base']),
          rate = scaled(
            policy[type == 'PROFIT' ? 'profit_rate' : 'turnover_rate']
                as String,
            4,
          );
      final periodFrom = nasDate(payload['period_from'] as String),
          periodTo = nasDate(payload['period_to'] as String);
      final reversed = entries.map((e) => e['reversal_of']).toSet();
      var previousTax = zero;
      for (final e in entries.where((e) => e['tax']?['type'] == type)) {
        final t = e['tax'] as NasJson;
        if (t['period_from'] == null || t['period_to'] == null) continue;
        final overlap =
            (t['period_from'] as String).compareTo(periodTo) <= 0 &&
            (t['period_to'] as String).compareTo(periodFrom) >= 0;
        if (e['origin_kind'] == 'TAX_ASSESSMENT' &&
            !reversed.contains(e['id']) &&
            overlap) {
          if (t['period_from'] == periodFrom && t['period_to'] == periodTo) {
            nasFail('NAS_TAX_DUPLICATE');
          }
          if (t['period_from'] != periodFrom ||
              (t['period_to'] as String).compareTo(periodTo) > 0 ||
              e['policy_from'] != policy['effective_from']) {
            nasFail('NAS_TAX_PERIOD');
          }
        }
        if (t['period_from'] == periodFrom &&
            (t['period_to'] as String).compareTo(periodTo) < 0) {
          previousTax +=
              BigInt.parse(t['tax_minor'] as String) *
              (t['reversal'] == true ? -BigInt.one : BigInt.one);
        }
      }
      final target = roundRatio(base * rate, BigInt.from(1000000)),
          amount = target - previousTax;
      if (amount == zero) nasFail('NAS_NO_CHANGE');
      add(
        type == 'PROFIT' ? '9810' : '9820',
        amount.isNegative ? zero : amount,
        amount.isNegative ? -amount : zero,
        {'tax_type': type},
      );
      add(
        '6410',
        amount.isNegative ? -amount : zero,
        amount.isNegative ? zero : amount,
        {'tax_type': type},
      );
      var liability = zero;
      for (final e in entries.where(
        (e) => (e['date'] as String).compareTo(date) <= 0,
      )) {
        for (final l in entryLines(
          e,
        ).where((l) => l['account'] == '6410' && l['tax_type'] == type)) {
          liability -= signedLine(l);
        }
      }
      if (liability + amount < zero) {
        final overpaid = -(liability + amount);
        add('4410', overpaid, zero, {
          'tax_type': type,
          'tax_origin': 'OVERPAYMENT',
        });
        add('6410', zero, overpaid, {
          'tax_type': type,
          'tax_origin': 'OVERPAYMENT',
        });
      }
      tax = {
        'type': type,
        'base_minor': base.toString(),
        'tax_minor': amount.toString(),
        'cumulative_tax_minor': target.toString(),
        'previous_accrued_minor': previousTax.toString(),
        'rate': policy[type == 'PROFIT' ? 'profit_rate' : 'turnover_rate'],
        'period_from': payload['period_from'],
        'period_to': payload['period_to'],
        'basis': payload['reason'],
      };
      nasDate(payload['period_from'] as String);
      nasDate(payload['period_to'] as String);
      if ((payload['period_to'] as String).compareTo(date) > 0) {
        nasFail('NAS_DATE');
      }
      if ((payload['period_from'] as String).compareTo(
            payload['period_to'] as String,
          ) >
          0) {
        nasFail('NAS_DATE');
      }
    } else if (kind == 'TAX_PAYMENT') {
      final amount = minor(payload['amount']);
      if (amount <= zero) nasFail('NAS_NUMBER');
      final type = payload['tax_type'];
      if (!{'VAT', 'PROFIT', 'TURNOVER', 'OTHER'}.contains(type)) {
        nasFail('NAS_POLICY');
      }
      final advance = payload['advance'] == true;
      if (!advance) {
        var liability = zero;
        for (final e in entries.where(
          (e) => (e['date'] as String).compareTo(date) <= 0,
        )) {
          for (final l in entryLines(
            e,
          ).where((l) => l['account'] == '6410' && l['tax_type'] == type)) {
            liability -= signedLine(l);
          }
        }
        if (amount > liability) nasFail('NAS_OVERPAYMENT');
      }
      add(advance ? '4410' : '6410', amount, zero, {'tax_type': type});
      cash(payload['account_id'], amount, type == 'PROFIT' ? '190' : '200');
    } else if (kind == 'VAT_OFFSET' || kind == 'TAX_OFFSET') {
      final amount = minor(payload['amount']);
      if (amount <= zero) nasFail('NAS_NUMBER');
      final type = kind == 'VAT_OFFSET' ? 'VAT' : payload['tax_type'];
      if (!{'VAT', 'PROFIT', 'TURNOVER', 'OTHER'}.contains(type)) {
        nasFail('NAS_POLICY');
      }
      var input = zero, output = zero;
      for (final e in entries.where(
        (e) => (e['date'] as String).compareTo(date) <= 0,
      )) {
        for (final l in entryLines(e).where((l) => l['tax_type'] == type)) {
          if (l['account'] == '4410') input += signedLine(l);
          if (l['account'] == '6410') output -= signedLine(l);
        }
      }
      if ((type == 'VAT' && policy['vat_registered'] != true) ||
          amount > input ||
          amount > output) {
        nasFail('NAS_VAT_DEDUCTION');
      }
      add('6410', amount, zero, {'tax_type': type});
      add('4410', zero, amount, {'tax_type': type});
    } else {
      nasFail('NAS_OPERATION');
    }
    if (tax != null) entry['tax'] = tax;
    if (moves.isNotEmpty) entry['stock_movements'] = moves;
    catalog.validateEntry(entry, generated: entry['kind'] == 'QUANTITY');
    final corrIssues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (corrIssues.any((i) => i.isError)) {
      nasFail('NAS_ACCOUNT');
    }
    final corrWarnings = corrIssues
        .where((i) => i.isWarning)
        .map((i) => i.toJson())
        .toList();
    if (corrWarnings.isNotEmpty) {
      entry['correspondence_warnings'] = corrWarnings;
    }
    return entry;
  }
}

bool isCashSafe(String code) => code.length == 4 && isCash(code);
