import 'nas.dart';
import 'nas_correspondence.dart';
import 'nas_production.dart';

/// 1C `ДенежныеСредства` (valyuta qayta baholash) va `ЗакрытиеМесяца`
/// ketma-ketlik nazoratchisi asosidagi core modul.
class NasFxRevaluation {
  NasFxRevaluation._();

  static final BigInt _qtyScale = BigInt.from(1000000); // 6 xonali valyuta summasi
  static final BigInt _rateScale = BigInt.from(100000000); // 8 xonali kurs
  static final BigInt _minorScale = BigInt.from(100); // tiyin (2 xona)

  /// Berilgan valyuta qoldig‘ining yangi so‘mdagi qiymatini (`BigInt` tiyinda) hisoblaydi.
  ///
  /// 1C formulasi: `Окр(ВалютнаяСумма * Курс / Кратность, 2)`.
  static BigInt computeRevaluedUzsMinor({
    required BigInt foreignUnitsScaled6,
    required BigInt rateScaled8,
    int multiplicity = 1,
  }) {
    if (rateScaled8 <= BigInt.zero || multiplicity <= 0) {
      nasFail('NAS_NUMBER');
    }
    final denom = _qtyScale * _rateScale * BigInt.from(multiplicity);
    final numer = foreignUnitsScaled6 * rateScaled8 * _minorScale;
    if (numer.isNegative) {
      return -((numer.abs() + (denom ~/ BigInt.two)) ~/ denom);
    }
    return (numer + (denom ~/ BigInt.two)) ~/ denom;
  }

  /// Valyuta qayta baholash provodkasini tayyorlaydi (`9540` foyda / `9620` zarar).
  ///
  /// Kurs farqi 0 bo‘lsa `null` qaytaradi (ortiqcha nol provodka yozilmaydi).
  static NasJson? planRevaluation({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String account,
    required String cashAccountId,
    required String currency,
    required BigInt foreignBalanceScaled6,
    required BigInt currentUzsMinor,
    required BigInt rateScaled8,
    int multiplicity = 1,
    String gainAccount = '9540',
    String lossAccount = '9620',
    String? memo,
  }) {
    nasDate(date);
    if (id.isEmpty || cashAccountId.isEmpty || currency.isEmpty) {
      nasFail('NAS_ANALYTIC');
    }
    final newUzsMinor = computeRevaluedUzsMinor(
      foreignUnitsScaled6: foreignBalanceScaled6,
      rateScaled8: rateScaled8,
      multiplicity: multiplicity,
    );
    final diff = newUzsMinor - currentUzsMinor;
    if (diff == BigInt.zero) return null;

    final amount = diff.abs();
    final isGain = diff > BigInt.zero;
    final lines = isGain
        ? [
            {
              'account': account,
              'debit': decimalText(amount),
              'credit': '0.00',
              'cash_account_id': cashAccountId,
              'currency': currency,
              'cash_flow': 'FX',
            },
            {
              'account': gainAccount,
              'debit': '0.00',
              'credit': decimalText(amount),
              'cash_account_id': cashAccountId,
              'currency': currency,
            },
          ]
        : [
            {
              'account': lossAccount,
              'debit': decimalText(amount),
              'credit': '0.00',
              'cash_account_id': cashAccountId,
              'currency': currency,
            },
            {
              'account': account,
              'debit': '0.00',
              'credit': decimalText(amount),
              'cash_account_id': cashAccountId,
              'currency': currency,
              'cash_flow': 'FX',
            },
          ];

    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ??
          (isGain
              ? '$currency valyuta kursidan ijobiy farq'
              : '$currency valyuta kursidan salbiy farq'),
      'kind': 'NORMAL',
      'origin_kind': 'FX_REVALUATION',
      'currency': currency,
      'new_uzs_amount': decimalText(newUzsMinor),
      'diff_amount': decimalText(diff),
      'lines': lines,
      'total_amount': decimalText(amount),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  /// 1C `ЗакрытиеМесяца` tartibi asosida `YYYY-MM` oyi uchun tayyorgarlik nazorati.
  static NasJson buildMonthCloseChecklist(
    List<NasJson> journal,
    String yearMonth,
  ) {
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(yearMonth)) {
      nasFail('NAS_DATE');
    }
    final throughDate = '$yearMonth-31';
    final inMonth = journal
        .where((e) => (e['date'] as String? ?? '').startsWith(yearMonth))
        .toList();

    bool hasKind(String kind) =>
        inMonth.any((e) => e['origin_kind'] == kind);

    final unallocatedProd = NasProduction.unallocatedBalances(
      journal,
      throughDate,
    );
    final disposalBalances = <String, BigInt>{'9210': BigInt.zero, '9220': BigInt.zero};
    for (final e in journal) {
      if ((e['date'] as String? ?? '').compareTo(throughDate) > 0) continue;
      for (final l in entryLines(e)) {
        final code = l['account'] as String? ?? '';
        if (disposalBalances.containsKey(code)) {
          disposalBalances[code] = disposalBalances[code]! + signedLine(l);
        }
      }
    }
    disposalBalances.removeWhere((_, v) => v == BigInt.zero);

    final blockers = <String>[
      if (unallocatedProd.containsKey('2510'))
        '2510 (Umumishlab chiqarish xarajatlari) taqsimlanmagan.',
      if (unallocatedProd.containsKey('2610'))
        '2610 (Yaroqsiz mahsulot xarajatlari) taqsimlanmagan.',
      if (disposalBalances.containsKey('9210'))
        '9210 (Asosiy vosita chiqib ketishi) yopilmagan.',
      if (disposalBalances.containsKey('9220'))
        '9220 (Boshqa aktivlar chiqib ketishi) yopilmagan.',
    ];

    return {
      'month': yearMonth,
      'steps': [
        {
          'order': 1,
          'code': 'ASSET_DEPRECIATION',
          'title': 'Asosiy vositalar amortizatsiyasi',
          'done': hasKind('ASSET_DEPRECIATION'),
        },
        {
          'order': 2,
          'code': 'PAYROLL_ACCRUAL',
          'title': 'Ish haqi va soliqlar hisoblash',
          'done': hasKind('PAYROLL_ACCRUAL'),
        },
        {
          'order': 3,
          'code': 'FX_REVALUATION',
          'title': 'Valyuta hisobvaraqlarini qayta baholash',
          'done': hasKind('FX_REVALUATION'),
        },
        {
          'order': 4,
          'code': 'PRODUCTION_ALLOCATION',
          'title': 'Ishlab chiqarish xarajatlarini taqsimlash (2510/2610)',
          'done': !unallocatedProd.containsKey('2510') &&
              !unallocatedProd.containsKey('2610'),
        },
        {
          'order': 5,
          'code': 'DISPOSAL_CLEAR',
          'title': 'Aktivlar chiqib ketish hisoblarini yopish (9210/9220)',
          'done': disposalBalances.isEmpty,
        },
      ],
      'unallocated_production': {
        for (final e in unallocatedProd.entries) e.key: decimalText(e.value),
      },
      'unclosed_disposals': {
        for (final e in disposalBalances.entries) e.key: decimalText(e.value),
      },
      'blockers': blockers,
      'ready_to_close': blockers.isEmpty,
    };
  }
}
