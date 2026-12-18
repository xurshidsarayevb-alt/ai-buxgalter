import 'nas.dart';
import 'nas_correspondence.dart';

/// 1C `УчетОСиНМА` va `ОС/НМА` registrlari asosidagi core modul.
///
/// 4 ta amortizatsiya usulini `BigInt` tiyin aniqligida hisoblaydi:
/// - `STRAIGHT_LINE` (chiziqli)
/// - `DECLINING_BALANCE` (kamayuvchi qoldiq)
/// - `SUM_OF_YEARS` (yillar soni yig‘indisi)
/// - `UNITS_OF_PRODUCTION` (ishlab chiqarish hajmiga mutanosib)
class NasAssets {
  NasAssets._();

  static const Set<String> methods = {
    'STRAIGHT_LINE',
    'DECLINING_BALANCE',
    'SUM_OF_YEARS',
    'UNITS_OF_PRODUCTION',
  };

  /// Asosiy vosita / NMA ning bir oylik amortizatsiya summasi (tiyinda, `BigInt`).
  ///
  /// Qoldiq qiymat (`residualMinor`)dan hech qachon oshmaydi va manfiy bo‘lmaydi.
  static BigInt calculateMonthlyDepreciationMinor({
    required String method,
    required BigInt initialCostMinor,
    required BigInt accumulatedDepreciationMinor,
    required String commissionDate,
    required String periodDate,
    required int usefulLifeMonths,
    BigInt? annualRateBps, // 1% = 100 bps (masalan, 20% = 2000)
    BigInt? actualVolume,
    BigInt? totalVolume,
  }) {
    if (!methods.contains(method)) nasFail('NAS_ASSET_METHOD');
    nasDate(commissionDate);
    nasDate(periodDate);
    if (initialCostMinor <= BigInt.zero ||
        accumulatedDepreciationMinor.isNegative ||
        usefulLifeMonths <= 0) {
      nasFail('NAS_NUMBER');
    }
    final residual = initialCostMinor - accumulatedDepreciationMinor;
    if (residual <= BigInt.zero) return BigInt.zero;

    BigInt raw = BigInt.zero;
    switch (method) {
      case 'STRAIGHT_LINE':
        if (annualRateBps != null && annualRateBps > BigInt.zero) {
          // initialCost * (rate / 10000) / 12
          final denom = BigInt.from(120000);
          raw = (initialCostMinor * annualRateBps + (denom ~/ BigInt.two)) ~/
              denom;
        } else {
          final life = BigInt.from(usefulLifeMonths);
          raw = (initialCostMinor + (life ~/ BigInt.two)) ~/ life;
        }
        break;
      case 'DECLINING_BALANCE':
        final rate = annualRateBps ??
            BigInt.from((20000 ~/ (usefulLifeMonths / 12)).round().clamp(1, 10000));
        final denom = BigInt.from(120000);
        raw = (residual * rate + (denom ~/ BigInt.two)) ~/ denom;
        break;
      case 'SUM_OF_YEARS':
        final totalYears = (usefulLifeMonths + 11) ~/ 12;
        final sumOfYears = (totalYears * (totalYears + 1)) ~/ 2;
        final yearIndex = _exploitationYear(commissionDate, periodDate);
        // 1C dagi manfiy amortizatsiya xatosining oldini olish
        final remainingYearsWeight = totalYears - yearIndex + 1;
        if (remainingYearsWeight <= 0 || sumOfYears <= 0) {
          raw = BigInt.zero;
        } else {
          final denom = BigInt.from(sumOfYears * 12);
          raw = (initialCostMinor * BigInt.from(remainingYearsWeight) +
                  (denom ~/ BigInt.two)) ~/
              denom;
        }
        break;
      case 'UNITS_OF_PRODUCTION':
        if (actualVolume == null ||
            totalVolume == null ||
            actualVolume.isNegative ||
            totalVolume <= BigInt.zero) {
          nasFail('NAS_NUMBER');
        }
        raw = (initialCostMinor * actualVolume + (totalVolume ~/ BigInt.two)) ~/
            totalVolume;
        break;
    }

    if (raw <= BigInt.zero) return BigInt.zero;
    return raw > residual ? residual : raw;
  }

  /// Foydalanishga topshirish provodkasi (`D 01xx|04xx / K 0820|0830`).
  static NasJson planCommissioning({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String assetId,
    required String assetAccount,
    required String investmentAccount,
    required BigInt costMinor,
    String? branchId,
    String? memo,
  }) {
    nasDate(date);
    if (id.isEmpty || assetId.isEmpty || costMinor <= BigInt.zero) {
      nasFail('NAS_NUMBER');
    }
    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? 'Asosiy vositani foydalanishga topshirish',
      'kind': 'NORMAL',
      'origin_kind': 'ASSET_COMMISSION',
      'asset_id': assetId,
      'lines': [
        {
          'account': assetAccount,
          'debit': decimalText(costMinor),
          'credit': '0.00',
          'asset_id': assetId,
          if (branchId != null) 'branch_id': branchId,
        },
        {
          'account': investmentAccount,
          'debit': '0.00',
          'credit': decimalText(costMinor),
          'asset_id': assetId,
          if (branchId != null) 'branch_id': branchId,
        },
      ],
      'total_amount': decimalText(costMinor),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  /// Oylik amortizatsiya provodkasi (`D xarajat / K 02xx|05xx`).
  ///
  /// Bir oy (`YYYY-MM`) uchun bitta aktivga ikki marta amortizatsiya yozilishini
  /// bloklaydi (`NAS_ASSET_ALREADY_DEPRECIATED`).
  static NasJson planMonthlyDepreciation({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String assetId,
    required String depreciationAccount,
    required String expenseAccount,
    required BigInt amountMinor,
    required List<NasJson> existingJournal,
    String? costCenter,
    String? branchId,
    String? memo,
  }) {
    nasDate(date);
    if (id.isEmpty || assetId.isEmpty || amountMinor <= BigInt.zero) {
      nasFail('NAS_NUMBER');
    }
    final period = date.substring(0, 7);
    final alreadyPosted = existingJournal.any(
      (e) =>
          e['origin_kind'] == 'ASSET_DEPRECIATION' &&
          e['asset_id'] == assetId &&
          (e['date'] as String? ?? '').startsWith(period),
    );
    if (alreadyPosted) nasFail('NAS_ASSET_ALREADY_DEPRECIATED');

    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? '$period oylik amortizatsiya',
      'kind': 'NORMAL',
      'origin_kind': 'ASSET_DEPRECIATION',
      'asset_id': assetId,
      'period': period,
      'lines': [
        {
          'account': expenseAccount,
          'debit': decimalText(amountMinor),
          'credit': '0.00',
          'asset_id': assetId,
          'cost_item': 'DEPRECIATION',
          if (costCenter != null) 'cost_center': costCenter,
          if (branchId != null) 'branch_id': branchId,
        },
        {
          'account': depreciationAccount,
          'debit': '0.00',
          'credit': decimalText(amountMinor),
          'asset_id': assetId,
          if (branchId != null) 'branch_id': branchId,
        },
      ],
      'total_amount': decimalText(amountMinor),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  /// Asosiy vositani hisobdan chiqarish (`D 02xx / K 01xx` + `D 9210 / K 01xx`).
  static NasJson planDisposal({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String assetId,
    required String assetAccount,
    required String depreciationAccount,
    required BigInt initialCostMinor,
    required BigInt accumulatedDepreciationMinor,
    String disposalAccount = '9210',
    String? memo,
  }) {
    nasDate(date);
    if (initialCostMinor <= BigInt.zero ||
        accumulatedDepreciationMinor.isNegative ||
        accumulatedDepreciationMinor > initialCostMinor) {
      nasFail('NAS_NUMBER');
    }
    final residual = initialCostMinor - accumulatedDepreciationMinor;
    final lines = <NasJson>[];
    if (accumulatedDepreciationMinor > BigInt.zero) {
      lines.add({
        'account': depreciationAccount,
        'debit': decimalText(accumulatedDepreciationMinor),
        'credit': '0.00',
        'asset_id': assetId,
      });
    }
    if (residual > BigInt.zero) {
      lines.add({
        'account': disposalAccount,
        'debit': decimalText(residual),
        'credit': '0.00',
        'asset_id': assetId,
      });
    }
    lines.add({
      'account': assetAccount,
      'debit': '0.00',
      'credit': decimalText(initialCostMinor),
      'asset_id': assetId,
    });
    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? 'Asosiy vositani hisobdan chiqarish',
      'kind': 'NORMAL',
      'origin_kind': 'ASSET_DISPOSAL',
      'asset_id': assetId,
      'lines': lines,
      'total_amount': decimalText(initialCostMinor),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  static int _exploitationYear(String commissionDate, String periodDate) {
    final cYear = int.parse(commissionDate.substring(0, 4));
    final cMonth = int.parse(commissionDate.substring(5, 7));
    final pYear = int.parse(periodDate.substring(0, 4));
    final pMonth = int.parse(periodDate.substring(5, 7));
    final months = (pYear - cYear) * 12 + (pMonth - cMonth);
    if (months < 0) return 1;
    return (months ~/ 12) + 1;
  }
}
