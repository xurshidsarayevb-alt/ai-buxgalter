import 'nas.dart';
import 'nas_correspondence.dart';

/// 1C ishlab chiqarish zanjiri asosidagi core modul:
/// `ПроизводствоСписаниеМатериалов` -> `ПроизводствоРаспределениеЗатрат` ->
/// `ПродукцияВыпуск` / `ПроизводствоРасчетСебестоимости`.
///
/// Muhim kafolatlar:
/// - 1C dagi `КонтрСумма` usuli `BigInt` tiyin aniqligida ishlatiladi (`D == K`).
/// - 1C da uchragan nolga bo‘lish xatosi (`Итог("СуммаКонД") == 0`) yopilgan.
/// - Xomashyo yetishmasa butun operatsiya rad etiladi (qisman yozuv qolmaydi).
class NasProduction {
  NasProduction._();

  static final BigInt _qtyScale = BigInt.from(1000000);
  static final BigInt _halfQty = BigInt.from(500000);

  /// Retseptura (spetsifikatsiya) tuzilmasini tekshiradi.
  static void validateRecipe(NasJson recipe) {
    final outputId = recipe['output_product_id'] as String? ?? '';
    if (outputId.isEmpty) nasFail('NAS_PRODUCT');
    final outQty = _qty(recipe['output_qty']);
    if (outQty <= BigInt.zero) nasFail('NAS_NUMBER');
    final items = (recipe['materials'] as List? ?? const []);
    if (items.isEmpty) nasFail('NAS_RECIPE_EMPTY');
    final seen = <String>{};
    for (final raw in items) {
      final item = raw as NasJson;
      final mid = item['product_id'] as String? ?? '';
      if (mid.isEmpty || mid == outputId) nasFail('NAS_PRODUCT');
      if (!seen.add(mid)) nasFail('NAS_DUPLICATE_MATERIAL');
      if (_qty(item['qty']) <= BigInt.zero) nasFail('NAS_NUMBER');
    }
  }

  /// Berilgan tayyor mahsulot miqdori uchun kerakli xomashyo miqdorlarini hisoblaydi.
  static Map<String, BigInt> requiredMaterials(
    NasJson recipe,
    String targetOutputQty,
  ) {
    validateRecipe(recipe);
    final baseOut = _qty(recipe['output_qty']);
    final targetOut = _qty(targetOutputQty);
    if (targetOut <= BigInt.zero) nasFail('NAS_NUMBER');
    final result = <String, BigInt>{};
    for (final raw in recipe['materials'] as List) {
      final item = raw as NasJson;
      final mid = item['product_id'] as String;
      final perBase = _qty(item['qty']);
      // Round half up to 6 decimals
      final needed = (perBase * targetOut + (baseOut ~/ BigInt.two)) ~/ baseOut;
      if (needed <= BigInt.zero) nasFail('NAS_NUMBER');
      result[mid] = needed;
    }
    return result;
  }

  /// Xomashyoni ombordan asosiy ishlab chiqarishga chiqarish (`D 2010 / K 1010`).
  ///
  /// [availableStockQty] va [unitCostsMinor] bo‘yicha yetishmovchilik tekshiriladi;
  /// bitta material yetmasa butun hujjat xato bilan qaytadi.
  static NasJson planMaterialIssue({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String warehouseId,
    required String costCenter,
    required Map<String, BigInt> materialQuantities,
    required Map<String, BigInt> availableStockQty,
    required Map<String, BigInt> unitCostsMinor,
    String? batchId,
    String? memo,
  }) {
    nasDate(date);
    if (id.isEmpty || warehouseId.isEmpty || costCenter.isEmpty) {
      nasFail('NAS_ANALYTIC');
    }
    if (materialQuantities.isEmpty) nasFail('NAS_RECIPE_EMPTY');

    final lines = <NasJson>[];
    final moves = <NasJson>[];
    var totalCost = BigInt.zero;

    for (final entry in materialQuantities.entries) {
      final pid = entry.key;
      final qty = entry.value;
      if (qty <= BigInt.zero) nasFail('NAS_NUMBER');
      final available = availableStockQty[pid] ?? BigInt.zero;
      if (qty > available) nasFail('NAS_STOCK_SHORTAGE');
      final unitCost = unitCostsMinor[pid] ?? BigInt.zero;
      if (unitCost < BigInt.zero) nasFail('NAS_NUMBER');
      final lineCost = (unitCost * qty + _halfQty) ~/ _qtyScale;
      totalCost += lineCost;

      if (lineCost > BigInt.zero) {
        lines.add({
          'account': '2010',
          'debit': decimalText(lineCost),
          'credit': '0.00',
          'product_id': pid,
          'cost_center': costCenter,
          'cost_item': 'MATERIAL',
          if (batchId != null) 'batch_id': batchId,
        });
        lines.add({
          'account': '1010',
          'debit': '0.00',
          'credit': decimalText(lineCost),
          'product_id': pid,
          'warehouse_id': warehouseId,
          if (batchId != null) 'batch_id': batchId,
        });
      }
      moves.add({
        'product_id': pid,
        'warehouse_id': warehouseId,
        'direction': 'OUT',
        'quantity': formatQty(qty),
        'value': decimalText(lineCost),
      });
    }

    if (totalCost <= BigInt.zero) nasFail('NAS_NUMBER');
    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? 'Xomashyoni ishlab chiqarishga sarflash',
      'kind': 'NORMAL',
      'origin_kind': 'PRODUCTION_ISSUE',
      'lines': lines,
      'stock_movements': moves,
      'total_amount': decimalText(totalCost),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  /// Bilvosita xarajatlarni (`2510` yoki `2610`) `2010` obyektlariga baza bo‘yicha
  /// aniq tiyinda taqsimlaydi (`КонтрСумма` qoldig‘i oxirgi satrga yoziladi).
  static Map<String, BigInt> allocateByBase(
    BigInt totalMinor,
    Map<String, BigInt> bases,
  ) {
    if (totalMinor <= BigInt.zero) nasFail('NAS_NUMBER');
    if (bases.isEmpty) nasFail('NAS_ZERO_BASE');
    var baseSum = BigInt.zero;
    for (final v in bases.values) {
      if (v.isNegative) nasFail('NAS_NUMBER');
      baseSum += v;
    }
    // 1C dagi nolga bo‘lish xatosining oldini olish
    if (baseSum <= BigInt.zero) nasFail('NAS_ZERO_BASE');

    final keys = bases.keys.toList()..sort();
    final allocated = <String, BigInt>{};
    var remaining = totalMinor;
    String? lastPositiveKey;
    for (final k in keys) {
      final b = bases[k]!;
      if (b == BigInt.zero) {
        allocated[k] = BigInt.zero;
        continue;
      }
      final share = (totalMinor * b) ~/ baseSum;
      allocated[k] = share;
      remaining -= share;
      lastPositiveKey = k;
    }
    if (remaining != BigInt.zero && lastPositiveKey != null) {
      allocated[lastPositiveKey] = allocated[lastPositiveKey]! + remaining;
    }
    return allocated;
  }

  /// `D 2010 / K 2510|2610` xarajat taqsimlash provodkasini tayyorlaydi.
  static NasJson planOverheadAllocation({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String sourceAccount,
    required BigInt totalMinor,
    required Map<String, BigInt> costCenterBases,
    String? memo,
  }) {
    nasDate(date);
    if (!{'2510', '2610'}.contains(sourceAccount)) {
      nasFail('NAS_ACCOUNT');
    }
    final shares = allocateByBase(totalMinor, costCenterBases);
    final lines = <NasJson>[];
    for (final entry in shares.entries) {
      if (entry.value <= BigInt.zero) continue;
      lines.add({
        'account': '2010',
        'debit': decimalText(entry.value),
        'credit': '0.00',
        'cost_center': entry.key,
        'cost_item': 'OVERHEAD_$sourceAccount',
      });
    }
    lines.add({
      'account': sourceAccount,
      'debit': '0.00',
      'credit': decimalText(totalMinor),
    });
    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? '$sourceAccount xarajatlarini 2010 ga taqsimlash',
      'kind': 'NORMAL',
      'origin_kind': 'PRODUCTION_OVERHEAD',
      'lines': lines,
      'total_amount': decimalText(totalMinor),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  /// Tayyor mahsulotni omborga kirim qilish (`D 2810 / K 2010`).
  static NasJson planFinishedGoodsReceipt({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String warehouseId,
    required String costCenter,
    required String productId,
    required String quantity,
    required BigInt totalCostMinor,
    String? batchId,
    String? memo,
  }) {
    nasDate(date);
    final qty = _qty(quantity);
    if (qty <= BigInt.zero || totalCostMinor <= BigInt.zero) {
      nasFail('NAS_NUMBER');
    }
    if (id.isEmpty ||
        warehouseId.isEmpty ||
        costCenter.isEmpty ||
        productId.isEmpty) {
      nasFail('NAS_ANALYTIC');
    }
    // Birlik tannarxi (tiyinda ma’lumot uchun; asosiy summa totalCostMinor)
    final unitCostMinor = (totalCostMinor * _qtyScale + (qty ~/ BigInt.two)) ~/ qty;
    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? 'Tayyor mahsulot chiqimi va tannarxi',
      'kind': 'NORMAL',
      'origin_kind': 'PRODUCTION_OUTPUT',
      'lines': [
        {
          'account': '2810',
          'debit': decimalText(totalCostMinor),
          'credit': '0.00',
          'product_id': productId,
          'warehouse_id': warehouseId,
          if (batchId != null) 'batch_id': batchId,
        },
        {
          'account': '2010',
          'debit': '0.00',
          'credit': decimalText(totalCostMinor),
          'cost_center': costCenter,
          'product_id': productId,
          if (batchId != null) 'batch_id': batchId,
        },
      ],
      'stock_movements': [
        {
          'product_id': productId,
          'warehouse_id': warehouseId,
          'direction': 'IN',
          'quantity': formatQty(qty),
          'value': decimalText(totalCostMinor),
          'unit_cost': decimalText(unitCostMinor),
        },
      ],
      'unit_cost': decimalText(unitCostMinor),
      'total_amount': decimalText(totalCostMinor),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  /// Oy yopishdan oldin `2010 / 2510 / 2610` da qolib ketgan qoldiqlarni hisoblaydi.
  static Map<String, BigInt> unallocatedBalances(
    List<NasJson> journal,
    String throughDate,
  ) {
    nasDate(throughDate);
    const targets = {'2010', '2510', '2610'};
    final balances = <String, BigInt>{for (final k in targets) k: BigInt.zero};
    for (final entry in journal) {
      final date = entry['date'] as String? ?? '';
      if (date.compareTo(throughDate) > 0) continue;
      for (final line in entryLines(entry)) {
        final code = line['account'] as String? ?? '';
        if (targets.contains(code)) {
          balances[code] = balances[code]! + signedLine(line);
        }
      }
    }
    balances.removeWhere((_, v) => v == BigInt.zero);
    return balances;
  }

  static BigInt _qty(Object? raw) => scaled((raw ?? '0').toString(), 6);

  static String formatQty(BigInt value) {
    final neg = value.isNegative;
    final abs = value.abs();
    final whole = abs ~/ _qtyScale;
    final frac = (abs % _qtyScale).toString().padLeft(6, '0');
    final trimmed = frac.replaceFirst(RegExp(r'0+$'), '');
    final body = trimmed.isEmpty ? '$whole' : '$whole.$trimmed';
    return neg ? '-$body' : body;
  }
}
