import 'nas.dart';

/// 1C dagi "КорректныеКорреспонденцииСчетов" registri g‘oyasi asosida
/// amaldagi 21-son BHMS (3593-son) bo‘yicha provodkalarni tekshiruvchi modul.
///
/// Muhim qoida: bu validator mavjud jurnalni yoki xesh-zanjirni o‘zgartirmaydi;
/// faqat yangi yoki tahrirlanayotgan operatsiyalar uchun aniq o‘zbekcha
/// xato (`error`) va ogohlantirish (`warning`) qaytaradi.
class NasCorrespondenceIssue {
  const NasCorrespondenceIssue({
    required this.severity,
    required this.code,
    required this.message,
    this.debit,
    this.credit,
  });

  /// 'error' — qat’iy xato (bloklanishi kerak), 'warning' — tekshirish tavsiyasi.
  final String severity;
  final String code;
  final String message;
  final String? debit;
  final String? credit;

  bool get isError => severity == 'error';
  bool get isWarning => severity == 'warning';

  NasJson toJson() => {
    'severity': severity,
    'code': code,
    'message': message,
    if (debit != null) 'debit': debit,
    if (credit != null) 'credit': credit,
  };
}

class NasCorrespondenceRule {
  const NasCorrespondenceRule({
    required this.debit,
    required this.credit,
    required this.description,
    this.category = 'Umumiy',
  });

  final String debit;
  final String credit;
  final String description;
  final String category;
}

class NasCorrespondenceRules {
  NasCorrespondenceRules._();

  /// Amaldagi 21-son BHMS (3593-son) bo‘yicha eng keng tarqalgan
  /// standart D/K juftliklari (1C dan ko‘r-ko‘rona eski stavka/hisob olinmagan).
  static const List<NasCorrespondenceRule> standardRules = [
    // Xarid, ombor va materiallar
    NasCorrespondenceRule(
      debit: '1010',
      credit: '6010',
      category: 'Xarid va ombor',
      description: 'Xomashyo va materiallarni yetkazib beruvchidan kirim qilish',
    ),
    NasCorrespondenceRule(
      debit: '2910',
      credit: '6010',
      category: 'Xarid va ombor',
      description: 'Qayta sotish uchun tovarlarni kirim qilish',
    ),
    NasCorrespondenceRule(
      debit: '4410',
      credit: '6010',
      category: 'Xarid va ombor',
      description: 'Kiruvchi QQSni hisobga olish uchun ajratish',
    ),
    // Ishlab chiqarish va tannarx
    NasCorrespondenceRule(
      debit: '2010',
      credit: '1010',
      category: 'Ishlab chiqarish',
      description: 'Xomashyo va materiallarni asosiy ishlab chiqarishga sarflash',
    ),
    NasCorrespondenceRule(
      debit: '2010',
      credit: '2510',
      category: 'Ishlab chiqarish',
      description: 'Umumishlab chiqarish xarajatlarini taqsimlash',
    ),
    NasCorrespondenceRule(
      debit: '2010',
      credit: '6710',
      category: 'Ishlab chiqarish',
      description: 'Ishlab chiqarish xodimlariga ish haqi hisoblash',
    ),
    NasCorrespondenceRule(
      debit: '2010',
      credit: '6520',
      category: 'Ishlab chiqarish',
      description: 'Ishlab chiqarish ish haqidan ijtimoiy soliq (12%)',
    ),
    NasCorrespondenceRule(
      debit: '2810',
      credit: '2010',
      category: 'Ishlab chiqarish',
      description: 'Tayyor mahsulotni omborga kirim qilish',
    ),
    // Savdo va daromad
    NasCorrespondenceRule(
      debit: '4010',
      credit: '9010',
      category: 'Savdo',
      description: 'Tayyor mahsulot realizatsiyasidan daromad',
    ),
    NasCorrespondenceRule(
      debit: '4010',
      credit: '9020',
      category: 'Savdo',
      description: 'Tovar realizatsiyasidan daromad',
    ),
    NasCorrespondenceRule(
      debit: '4010',
      credit: '9030',
      category: 'Savdo',
      description: 'Ish va xizmatlar realizatsiyasidan daromad',
    ),
    NasCorrespondenceRule(
      debit: '4010',
      credit: '6410',
      category: 'Savdo',
      description: 'Chiquvchi QQS (12% yoki soddalashtirilgan 6%) hisoblash',
    ),
    NasCorrespondenceRule(
      debit: '9110',
      credit: '2810',
      category: 'Savdo',
      description: 'Sotilgan tayyor mahsulot tannarxini hisobdan chiqarish',
    ),
    NasCorrespondenceRule(
      debit: '9120',
      credit: '2910',
      category: 'Savdo',
      description: 'Sotilgan tovar tannarxini hisobdan chiqarish',
    ),
    // Pul mablag‘lari va hisob-kitoblar
    NasCorrespondenceRule(
      debit: '5010',
      credit: '4010',
      category: 'Pul va qarz',
      description: 'Xaridordan kassaga naqd pul tushumi',
    ),
    NasCorrespondenceRule(
      debit: '5110',
      credit: '4010',
      category: 'Pul va qarz',
      description: 'Xaridordan hisobvaraqqa pul tushumi',
    ),
    NasCorrespondenceRule(
      debit: '6010',
      credit: '5110',
      category: 'Pul va qarz',
      description: 'Yetkazib beruvchiga bank orqali to‘lov',
    ),
    NasCorrespondenceRule(
      debit: '6010',
      credit: '5010',
      category: 'Pul va qarz',
      description: 'Yetkazib beruvchiga kassadan naqd to‘lov',
    ),
    NasCorrespondenceRule(
      debit: '5110',
      credit: '5010',
      category: 'Pul va qarz',
      description: 'Kassadan bank hisobvarag‘iga pul topshirish',
    ),
    NasCorrespondenceRule(
      debit: '5010',
      credit: '5110',
      category: 'Pul va qarz',
      description: 'Bank hisobvarag‘idan kassaga naqd pul olish',
    ),
    // Valyuta qayta baholash (1C ДенежныеСредства mantiqi)
    NasCorrespondenceRule(
      debit: '5210',
      credit: '9540',
      category: 'Valyuta',
      description: 'Valyuta hisobvarag‘idagi ijobiy kurs farqi (daromad)',
    ),
    NasCorrespondenceRule(
      debit: '9620',
      credit: '5210',
      category: 'Valyuta',
      description: 'Valyuta hisobvarag‘idagi salbiy kurs farqi (zarar)',
    ),
    // Davr xarajatlari va ish haqi (2026-yilgi soliq tizimi)
    NasCorrespondenceRule(
      debit: '9420',
      credit: '6710',
      category: 'Ish haqi va xarajatlar',
      description: 'Ma’muriy xodimlarga ish haqi hisoblash',
    ),
    NasCorrespondenceRule(
      debit: '9420',
      credit: '6520',
      category: 'Ish haqi va xarajatlar',
      description: 'Ma’muriy ish haqidan ijtimoiy soliq (12%)',
    ),
    NasCorrespondenceRule(
      debit: '6710',
      credit: '6410',
      category: 'Ish haqi va xarajatlar',
      description: 'Ish haqidan JShDS (12%) ushlab qolish',
    ),
    NasCorrespondenceRule(
      debit: '6710',
      credit: '5110',
      category: 'Ish haqi va xarajatlar',
      description: 'Ish haqini bank/karta orqali to‘lash',
    ),
    NasCorrespondenceRule(
      debit: '6710',
      credit: '5010',
      category: 'Ish haqi va xarajatlar',
      description: 'Ish haqini kassadan naqd to‘lash',
    ),
    NasCorrespondenceRule(
      debit: '6410',
      credit: '4410',
      category: 'Soliqlar',
      description: 'Kiruvchi QQSni byudjetga to‘lanadigan QQS hisobiga olish',
    ),
    NasCorrespondenceRule(
      debit: '6410',
      credit: '5110',
      category: 'Soliqlar',
      description: 'Soliqlarni byudjetga to‘lash',
    ),
    NasCorrespondenceRule(
      debit: '6520',
      credit: '5110',
      category: 'Soliqlar',
      description: 'Ijtimoiy soliqni byudjetga to‘lash',
    ),
    // Asosiy vositalar va amortizatsiya (1C УчетОСиНМА)
    NasCorrespondenceRule(
      debit: '0130',
      credit: '0820',
      category: 'Asosiy vositalar',
      description: 'Mashina va uskunalarni foydalanishga topshirish',
    ),
    NasCorrespondenceRule(
      debit: '2010',
      credit: '0230',
      category: 'Asosiy vositalar',
      description: 'Ishlab chiqarish uskunalari amortizatsiyasi',
    ),
    NasCorrespondenceRule(
      debit: '9420',
      credit: '0250',
      category: 'Asosiy vositalar',
      description: 'Kompyuter texnikasi amortizatsiyasi (ma’muriy)',
    ),
    // Davr va yil yopish (1C ФормированиеФинансовогоРезультата)
    NasCorrespondenceRule(
      debit: '9010',
      credit: '9910',
      category: 'Davr yopish',
      description: 'Asosiy daromadni moliyaviy natijaga yopish',
    ),
    NasCorrespondenceRule(
      debit: '9020',
      credit: '9910',
      category: 'Davr yopish',
      description: 'Tovar savdosi daromadini moliyaviy natijaga yopish',
    ),
    NasCorrespondenceRule(
      debit: '9910',
      credit: '9110',
      category: 'Davr yopish',
      description: 'Tayyor mahsulot tannarxini moliyaviy natijaga yopish',
    ),
    NasCorrespondenceRule(
      debit: '9910',
      credit: '9120',
      category: 'Davr yopish',
      description: 'Tovar tannarxini moliyaviy natijaga yopish',
    ),
    NasCorrespondenceRule(
      debit: '9910',
      credit: '9420',
      category: 'Davr yopish',
      description: 'Ma’muriy xarajatlarni moliyaviy natijaga yopish',
    ),
    NasCorrespondenceRule(
      debit: '9910',
      credit: '8710',
      category: 'Yil yopish',
      description: 'Yillik sof foydani taqsimlanmagan foydaga o‘tkazish',
    ),
  ];

  static final Set<String> _standardPairs = {
    for (final r in standardRules) '${r.debit}>${r.credit}',
  };

  /// Berilgan juftlik standart BHMS 21 jadvalida bormi.
  static bool isStandardPair(String debit, String credit) =>
      _standardPairs.contains('$debit>$credit');

  /// UI da foydalanuvchiga mos qarshi hisobvaraqlarni taklif qilish.
  static List<NasCorrespondenceRule> suggestForDebit(String debit) =>
      standardRules.where((r) => r.debit == debit).toList();

  static List<NasCorrespondenceRule> suggestForCredit(String credit) =>
      standardRules.where((r) => r.credit == credit).toList();

  /// Jurnal yozuvini 21-son BHMS va 1C korrespondensiya qoidalari bo‘yicha tekshiradi.
  /// Murakkab (ko‘p satrli) provodkalar uchun mavjud bo‘lmagan D/K juftliklari taxmin qilinmaydi.
  static List<NasCorrespondenceIssue> checkEntry(
    NasCatalog catalog,
    NasJson entry, {
    String? date,
  }) {
    final effectiveDate = date ?? (entry['date'] as String? ?? '');
    final accounts = catalog.accounts(effectiveDate);
    final lines = entryLines(entry);
    final issues = <NasCorrespondenceIssue>[];
    final kind = (entry['kind'] as String? ?? '').toUpperCase();
    final isClosing = kind == 'CLOSE' || kind == 'CLOSING' || kind == 'YEAR_CLOSE';

    var hasBalance = false;
    var hasOffBalance = false;
    final debits = <NasJson>[];
    final credits = <NasJson>[];

    for (final line in lines) {
      final code = line['account'] as String? ?? '';
      final account = accounts[code];
      if (account == null) {
        issues.add(
          NasCorrespondenceIssue(
            severity: 'error',
            code: 'UNKNOWN_ACCOUNT',
            message: 'Hisobvaraq $code amaldagi 21-son BHMS rejasida topilmadi.',
          ),
        );
        continue;
      }
      if (account['postable'] != true) {
        issues.add(
          NasCorrespondenceIssue(
            severity: 'error',
            code: 'GROUP_ACCOUNT',
            message:
                'Hisobvaraq $code guruh hisobvarag‘i — unga to‘g‘ridan to‘g‘ri provodka yozib bo‘lmaydi.',
          ),
        );
      }
      if (account['kind'] == 'BT') {
        hasOffBalance = true;
      } else {
        hasBalance = true;
      }

      final dr = minor(line['debit']);
      final cr = minor(line['credit']);
      if (dr > BigInt.zero && cr > BigInt.zero) {
        issues.add(
          NasCorrespondenceIssue(
            severity: 'error',
            code: 'BOTH_SIDES_NONZERO',
            message:
                'Hisobvaraq $code bitta satrda ham debet, ham kredit qiymatiga ega bo‘la olmaydi.',
          ),
        );
      }
      if (dr > BigInt.zero) debits.add(line);
      if (cr > BigInt.zero) credits.add(line);

      if (code == '9910' && !isClosing) {
        issues.add(
          const NasCorrespondenceIssue(
            severity: 'warning',
            code: 'DIRECT_9910',
            message:
                '9910 (Moliyaviy natija) hisobvarag‘iga odatda faqat oy/yil yopish hujjati orqali yoziladi.',
          ),
        );
      }
    }

    if (hasBalance && hasOffBalance) {
      issues.add(
        const NasCorrespondenceIssue(
          severity: 'error',
          code: 'MIXED_BT_BALANCE',
          message:
              'Balansdan tashqari (BT) hisobvaraqlarni oddiy balans hisobvaraqlari bilan bitta provodkada aralashtirib bo‘lmaydi.',
        ),
      );
    }

    // Oddiy 1D / 1K provodkada juftlikni aniq tekshiramiz.
    if (debits.length == 1 && credits.length == 1 && !hasOffBalance) {
      final drCode = debits.first['account'] as String;
      final crCode = credits.first['account'] as String;
      if (drCode == crCode) {
        issues.add(
          NasCorrespondenceIssue(
            severity: 'warning',
            code: 'SELF_CORRESPONDENCE',
            debit: drCode,
            credit: crCode,
            message:
                'D $drCode / K $crCode — bir xil hisobvaraq ichidagi ko‘chirish. Analitika farq qilayotganini tekshiring.',
          ),
        );
      } else if (!isStandardPair(drCode, crCode) && !isClosing) {
        issues.add(
          NasCorrespondenceIssue(
            severity: 'warning',
            code: 'UNUSUAL_PAIR',
            debit: drCode,
            credit: crCode,
            message:
                'D $drCode / K $crCode standart tezkor ro‘yxatda yo‘q. Iqtisodiy mazmunini 21-son BHMS bo‘yicha tekshiring.',
          ),
        );
      }
    }

    return issues;
  }
}
