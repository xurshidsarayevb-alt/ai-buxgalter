import 'nas.dart';
import 'nas_correspondence.dart';

/// Sanaga bog‘langan O‘zbekiston ish haqi va soliq parametrlari.
/// Eski 1C dagi `ЕСП` / `ШкалаПН` o‘rniga amaldagi 2026-yil qoidalari kiritilgan.
class NasPayrollRate {
  const NasPayrollRate({
    required this.effectiveFrom,
    required this.pitBps,
    required this.socialTaxBps,
    required this.budgetSocialTaxBps,
    required this.bhmMinor,
    required this.mhtekmMinor,
  });

  final String effectiveFrom;
  final int pitBps; // 12% = 1200
  final int socialTaxBps; // 12% = 1200
  final int budgetSocialTaxBps; // 25% = 2500
  final BigInt bhmMinor;
  final BigInt mhtekmMinor;
}

/// 1C `Зарплата` / `ЗарплатаТабель` / `ЗарплатаВыплата` asosidagi core modul.
class NasPayroll {
  NasPayroll._();

  static final List<NasPayrollRate> defaultRates = [
    NasPayrollRate(
      effectiveFrom: '2026-09-01',
      pitBps: 1200,
      socialTaxBps: 1200,
      budgetSocialTaxBps: 2500,
      bhmMinor: BigInt.from(44000000), // 440 000.00 UZS
      mhtekmMinor: BigInt.from(136000000), // 1 360 000.00 UZS (PF-115)
    ),
  ];

  /// Berilgan sanaga amal qiladigan soliq stavkasini qaytaradi.
  static NasPayrollRate rateAt(
    String date, {
    List<NasPayrollRate>? rates,
  }) {
    nasDate(date);
    final list = [...(rates ?? defaultRates)]
      ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
    NasPayrollRate? selected;
    for (final r in list) {
      if (r.effectiveFrom.compareTo(date) <= 0) selected = r;
    }
    return selected ?? list.first;
  }

  /// Tabel bo‘yicha hisoblangan bruto ish haqi (`BigInt` tiyinda).
  static BigInt calculateGrossFromTimesheet({
    required BigInt monthlySalaryMinor,
    required int scheduledDays,
    required int workedDays,
    BigInt? bonusMinor,
  }) {
    if (monthlySalaryMinor.isNegative ||
        scheduledDays <= 0 ||
        workedDays < 0 ||
        workedDays > scheduledDays) {
      nasFail('NAS_NUMBER');
    }
    final sched = BigInt.from(scheduledDays);
    final base = (monthlySalaryMinor * BigInt.from(workedDays) +
            (sched ~/ BigInt.two)) ~/
        sched;
    final bonus = bonusMinor ?? BigInt.zero;
    if (bonus.isNegative) nasFail('NAS_NUMBER');
    return base + bonus;
  }

  /// JShDS, ijtimoiy soliq va qo‘lga tegadigan (net) ish haqini hisoblaydi.
  static NasJson calculateTaxes({
    required BigInt grossMinor,
    required String date,
    bool isBudgetOrganization = false,
    BigInt? otherDeductionsMinor,
    List<NasPayrollRate>? rates,
  }) {
    if (grossMinor.isNegative) nasFail('NAS_NUMBER');
    final rate = rateAt(date, rates: rates);
    final denom = BigInt.from(10000);
    final pitMinor =
        (grossMinor * BigInt.from(rate.pitBps) + (denom ~/ BigInt.two)) ~/
            denom;
    final socialBps =
        isBudgetOrganization ? rate.budgetSocialTaxBps : rate.socialTaxBps;
    final socialTaxMinor =
        (grossMinor * BigInt.from(socialBps) + (denom ~/ BigInt.two)) ~/ denom;
    final other = otherDeductionsMinor ?? BigInt.zero;
    if (other.isNegative) nasFail('NAS_NUMBER');
    final netMinor = grossMinor - pitMinor - other;
    if (netMinor.isNegative) nasFail('NAS_PAYROLL_DEDUCTION_EXCEEDS_GROSS');
    return {
      'gross_minor': grossMinor.toString(),
      'pit_minor': pitMinor.toString(),
      'social_tax_minor': socialTaxMinor.toString(),
      'other_deductions_minor': other.toString(),
      'net_minor': netMinor.toString(),
      'employer_total_minor': (grossMinor + socialTaxMinor).toString(),
      'gross_amount': decimalText(grossMinor),
      'pit_amount': decimalText(pitMinor),
      'social_tax_amount': decimalText(socialTaxMinor),
      'net_amount': decimalText(netMinor),
      'rate_effective_from': rate.effectiveFrom,
    };
  }

  /// Ish haqi hisoblash provodkasi:
  /// - `D expenseAccount (2010|9420) / K 6710` (bruto)
  /// - `D expenseAccount (2010|9420) / K 6520` (ijtimoiy soliq 12%)
  /// - `D 6710 / K 6410` (JShDS 12% ushlash)
  static NasJson planAccrualEntry({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String employeeId,
    required BigInt grossMinor,
    String expenseAccount = '9420',
    bool isBudgetOrganization = false,
    required List<NasJson> existingJournal,
    String? branchId,
    String? costCenter,
    List<NasPayrollRate>? rates,
    String? memo,
  }) {
    nasDate(date);
    if (id.isEmpty || employeeId.isEmpty || grossMinor <= BigInt.zero) {
      nasFail('NAS_NUMBER');
    }
    final period = date.substring(0, 7);
    final duplicate = existingJournal.any(
      (e) =>
          e['origin_kind'] == 'PAYROLL_ACCRUAL' &&
          e['employee_id'] == employeeId &&
          (e['date'] as String? ?? '').startsWith(period),
    );
    if (duplicate) nasFail('NAS_PAYROLL_ALREADY_ACCRUED');

    final calc = calculateTaxes(
      grossMinor: grossMinor,
      date: date,
      isBudgetOrganization: isBudgetOrganization,
      rates: rates,
    );
    final pitMinor = BigInt.parse(calc['pit_minor'] as String);
    final socialMinor = BigInt.parse(calc['social_tax_minor'] as String);

    final lines = <NasJson>[
      {
        'account': expenseAccount,
        'debit': decimalText(grossMinor),
        'credit': '0.00',
        'employee_id': employeeId,
        'cost_item': 'SALARY',
        if (branchId != null) 'branch_id': branchId,
        if (costCenter != null) 'cost_center': costCenter,
      },
      {
        'account': '6710',
        'debit': '0.00',
        'credit': decimalText(grossMinor),
        'employee_id': employeeId,
        if (branchId != null) 'branch_id': branchId,
      },
      {
        'account': expenseAccount,
        'debit': decimalText(socialMinor),
        'credit': '0.00',
        'employee_id': employeeId,
        'cost_item': 'SOCIAL_TAX',
        if (branchId != null) 'branch_id': branchId,
        if (costCenter != null) 'cost_center': costCenter,
      },
      {
        'account': '6520',
        'debit': '0.00',
        'credit': decimalText(socialMinor),
        'employee_id': employeeId,
        'tax_type': 'SOCIAL',
      },
      {
        'account': '6710',
        'debit': decimalText(pitMinor),
        'credit': '0.00',
        'employee_id': employeeId,
      },
      {
        'account': '6410',
        'debit': '0.00',
        'credit': decimalText(pitMinor),
        'employee_id': employeeId,
        'tax_type': 'PIT',
      },
    ];

    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? '$period ish haqi va soliqlar hisoblanishi',
      'kind': 'NORMAL',
      'origin_kind': 'PAYROLL_ACCRUAL',
      'employee_id': employeeId,
      'period': period,
      'payroll_summary': calc,
      'lines': lines,
      'total_amount': decimalText(grossMinor + socialMinor + pitMinor),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }

  /// Ish haqi to‘lov provodkasi (`D 6710 / K 5010|5110`).
  static NasJson planPaymentEntry({
    required NasCatalog catalog,
    required String id,
    required String date,
    required String document,
    required String employeeId,
    required String cashAccountId,
    required String cashGlAccount,
    required BigInt amountMinor,
    String? branchId,
    String? memo,
  }) {
    nasDate(date);
    if (id.isEmpty ||
        employeeId.isEmpty ||
        cashAccountId.isEmpty ||
        amountMinor <= BigInt.zero) {
      nasFail('NAS_NUMBER');
    }
    if (!{'5010', '5110'}.contains(cashGlAccount)) {
      nasFail('NAS_ACCOUNT');
    }
    final entry = <String, dynamic>{
      'id': id,
      'date': date,
      'document': document,
      'memo': memo ?? 'Ish haqi to‘lovi',
      'kind': 'NORMAL',
      'origin_kind': 'PAYROLL_PAYMENT',
      'employee_id': employeeId,
      'lines': [
        {
          'account': '6710',
          'debit': decimalText(amountMinor),
          'credit': '0.00',
          'employee_id': employeeId,
          if (branchId != null) 'branch_id': branchId,
        },
        {
          'account': cashGlAccount,
          'debit': '0.00',
          'credit': decimalText(amountMinor),
          'cash_account_id': cashAccountId,
          'employee_id': employeeId,
        },
      ],
      'total_amount': decimalText(amountMinor),
    };
    final issues = NasCorrespondenceRules.checkEntry(catalog, entry);
    if (issues.any((i) => i.isError)) nasFail('NAS_ACCOUNT');
    return entry;
  }
}
