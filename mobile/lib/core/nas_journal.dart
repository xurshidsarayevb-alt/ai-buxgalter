import 'nas.dart';

class NasJournalReading {
  NasJournalReading(NasCatalog catalog, NasJson entry) {
    final chart = catalog.accounts(entry['date'] as String);
    for (final line in entryLines(entry)) {
      final code = line['account'] as String, account = chart[code];
      if (account == null ||
          account['postable'] != true ||
          account['kind'] == 'BT') {
        nasFail('NAS_ACCOUNT');
      }
      final dr = minor(line['debit']), cr = minor(line['credit']);
      debit += dr;
      credit += cr;
      if (dr > BigInt.zero) debitLines++;
      if (cr > BigInt.zero) creditLines++;
      final side = dr > BigInt.zero ? 'D' : 'K';
      explanations.add(
        '$side $code · ${account['name']} · ${_effect(account, side)} · ${decimalText(dr + cr)} UZS',
      );
    }
    if (entry['kind'] == 'QUANTITY') {
      notes.add(
        'Faqat miqdor hodisasi. Nol qiymatli soxta debet/kredit yozilmaydi.',
      );
    }
    if (debitLines > 1 && creditLines > 1) {
      notes.add(
        'Bir nechta debet va kredit satri bor. Alohida D/K juftliklari asos hujjatisiz taxmin qilinmaydi.',
      );
    }
    notes.add(
      'Summalar tengligi hujjat, hisobvaraq va analitika to‘g‘riligini alohida tekshirish o‘rnini bosmaydi.',
    );
  }
  BigInt debit = BigInt.zero, credit = BigInt.zero;
  int debitLines = 0, creditLines = 0;
  final explanations = <String>[], notes = <String>[];
  String get classification => debitLines > 1 && creditLines > 1
      ? 'Ko‘p debet va ko‘p kreditli yozuv'
      : debitLines > 1 || creditLines > 1
      ? 'Murakkab provodka'
      : 'Oddiy provodka';
  bool get balanced => debit == credit;
  String get totals =>
      'Jami D: ${decimalText(debit)} · K: ${decimalText(credit)} · Farq: ${decimalText(debit - credit)} UZS';
  String _effect(NasJson account, String side) {
    final increase = account['normal'] == (side == 'K' ? 'C' : 'D'),
        kind = account['kind'];
    if (kind == 'A') return increase ? 'aktiv ortadi' : 'aktiv kamayadi';
    if (kind == 'P') {
      final subject =
          {
            '83',
            '84',
            '85',
            '87',
            '88',
            '89',
          }.contains((account['code'] as String).substring(0, 2))
          ? 'kapital/manba'
          : 'majburiyat';
      return '$subject ${increase ? 'ortadi' : 'kamayadi'}';
    }
    if (kind == 'KA') {
      return increase
          ? 'kontraktiv summa ortadi, aktivning sof qiymati kamayadi'
          : 'kontraktiv summa kamayadi, aktivning sof qiymati ortadi';
    }
    if (kind == 'KP') {
      return increase
          ? 'kontrpassiv summa ortadi, kapitalning sof qiymati kamayadi'
          : 'kontrpassiv summa kamayadi, kapitalning sof qiymati ortadi';
    }
    if ({'9040', '9050'}.contains(account['code'])) {
      return side == 'D'
          ? 'sof sotish tushumi kamayadi'
          : 'sof sotish tushumi ortadi';
    }
    if (kind == 'T') {
      final subject = account['normal'] == 'C' ? 'daromad' : 'xarajat';
      return '$subject ${increase ? 'ortadi' : 'kamayadi'}';
    }
    return 'hisobning $side tomonida harakat';
  }
}

class NasTemplateLine {
  const NasTemplateLine(this.account, this.side, {this.flow, this.label = ''});
  final String account, side, label;
  final String? flow;
}

class NasJournalTemplate {
  const NasJournalTemplate(
    this.name,
    this.lines,
    this.explanation, {
    this.equity = '100',
    this.source = '21-son BHMS 3593',
  });
  final String name, explanation, equity, source;
  final List<NasTemplateLine> lines;
}

const nasJournalTemplates = [
  NasJournalTemplate(
    'Boshqaruv ish haqi hisoblash',
    [NasTemplateLine('9420', 'D'), NasTemplateLine('6710', 'C')],
    'Boshqaruv ish haqi hisoblanadi. Pul to‘lovi va ushlanmalar alohida yoziladi.',
  ),
  NasJournalTemplate(
    'Asosiy ishlab chiqarish ish haqi',
    [NasTemplateLine('2010', 'D'), NasTemplateLine('6710', 'C')],
    'Bevosita mahsulot ishlab chiqarishda bajarilgan mehnat uchun hisoblangan ish haqi. Ishlab chiqarish tannarxiga kiradi; to‘lov va ushlanmalar alohida.',
  ),
  NasJournalTemplate(
    'Sexga xizmat ko‘rsatuvchi xodim ish haqi',
    [NasTemplateLine('2510', 'D'), NasTemplateLine('6710', 'C')],
    'Ishlab chiqarishga umumiy xizmat ko‘rsatish xarajati. Tasdiqlangan asos bo‘yicha keyin ishlab chiqarish tannarxiga taqsimlanadi.',
  ),
  NasJournalTemplate(
    'Sotish xodimi ish haqi',
    [NasTemplateLine('9410', 'D'), NasTemplateLine('6710', 'C')],
    'Sotish va marketing ish haqi davrning sotish xarajatiga kiradi. Mahsulot ishlab chiqarish tannarxiga qo‘shilmaydi.',
  ),
  NasJournalTemplate(
    'Ish haqini bankdan to‘lash',
    [NasTemplateLine('6710', 'D'), NasTemplateLine('5110', 'C', flow: '030')],
    'Oldin hisoblangan ish haqi qarzi to‘lanadi. Xarajat ikkinchi marta hisoblanmaydi; xodim bo‘yicha qarzni tekshiring.',
  ),
  NasJournalTemplate(
    'Ish haqidan soliq ushlash',
    [NasTemplateLine('6710', 'D'), NasTemplateLine('6410', 'C')],
    'Oldin hisoblangan ish haqidan tekshirilgan soliq ushlanadi. Stavka avtomatik taxmin qilinmaydi.',
  ),
  NasJournalTemplate(
    'Kompyuter amortizatsiyasi',
    [NasTemplateLine('9420', 'D'), NasTemplateLine('0250', 'C')],
    'Tasdiqlangan amortizatsiya hisob-kitobidan summa kiritiladi; bu pul to‘lovi emas.',
  ),
  NasJournalTemplate(
    'Ishlab chiqarishga material berish',
    [NasTemplateLine('2010', 'D'), NasTemplateLine('1010', 'C')],
    'Materiallar xarajati tugallanmagan ishlab chiqarishga o‘tadi. Xomashyo analitikasi dalolatnomada bo‘lishi kerak.',
  ),
  NasJournalTemplate(
    'Umumishlab chiqarish xarajatini taqsimlash',
    [NasTemplateLine('2010', 'D'), NasTemplateLine('2510', 'C')],
    'Tasdiqlangan taqsimlash bazasi bo‘yicha; tayyor mahsulot daromadi sifatida tan olinmaydi.',
  ),
  NasJournalTemplate(
    'Tayyor mahsulotni kirim qilish',
    [NasTemplateLine('2810', 'D'), NasTemplateLine('2010', 'C')],
    'Hisoblangan ishlab chiqarish tannarxi bilan. Qo‘lda yozuv mahsulot ombor kartotekasini avtomatik yaratmaydi.',
  ),
  NasJournalTemplate(
    'Ta’sischi ulushini e’lon qilish',
    [NasTemplateLine('4610', 'D'), NasTemplateLine('8330', 'C')],
    'E’lon qilingan ulush. Haqiqiy badal tushishi boshqa hujjat.',
    equity: '020',
  ),
  NasJournalTemplate(
    'Dividend hisoblash',
    [NasTemplateLine('8710', 'D'), NasTemplateLine('6610', 'C')],
    'Vakolatli organ qarori asosida dividend majburiyati. To‘lov alohida.',
    equity: '090',
  ),
  NasJournalTemplate(
    'Materiallarni uch yo‘nalishga taqsimlash',
    [
      NasTemplateLine('2010', 'D', label: 'Asosiy ishlab chiqarish'),
      NasTemplateLine('2310', 'D', label: 'Yordamchi ishlab chiqarish'),
      NasTemplateLine('2510', 'D', label: 'Umumishlab chiqarish'),
      NasTemplateLine('1010', 'C', label: 'Jami berilgan material'),
    ],
    'Uch debetning yig‘indisi kreditga teng bo‘ladi. Taqsimlash dalolatnomasi va xarajat markazlari kerak.',
    source: 'Urazov: PDF 88–89; O‘UM: 1254–1257 paragraflar',
  ),
  NasJournalTemplate(
    'Ish haqini xarajat markazlariga taqsimlash',
    [
      NasTemplateLine('2010', 'D', label: 'Asosiy ishlab chiqarish'),
      NasTemplateLine('2510', 'D', label: 'Sex'),
      NasTemplateLine('9420', 'D', label: 'Boshqaruv'),
      NasTemplateLine('6710', 'C', label: 'Jami hisoblangan ish haqi'),
    ],
    'Ish haqi hisoblash vedomosti bo‘yicha. Ishlab chiqarish va davr xarajatlari aralashtirilmaydi.',
    source: 'Urazov, Po‘latov 2020: PDF 221–224; Ergasheva: 137–151',
  ),
  NasJournalTemplate(
    'Ish haqidan soliq va avansni hisobga olish',
    [
      NasTemplateLine('6710', 'D', label: 'Ushlanmalar jami'),
      NasTemplateLine('6410', 'C', label: 'Tekshirilgan soliq'),
      NasTemplateLine('4210', 'C', label: 'Oldin berilgan avans'),
    ],
    'Avans oldin berilgan bo‘lishi kerak. Bu qayta xarajat yoki yangi pul to‘lovi emas. Xodimlar kesimidagi hisob-kitobni tekshiring.',
    source: 'Urazov hisob va audit: PDF 191 va mehnatga haq to‘lash bo‘limi',
  ),
  NasJournalTemplate(
    'Kredit va hisoblangan foizni to‘lash',
    [
      NasTemplateLine('6810', 'D', label: 'Asosiy qarz'),
      NasTemplateLine(
        '5110',
        'C',
        flow: '150',
        label: 'Kreditni so‘ndirish puli',
      ),
      NasTemplateLine('6920', 'D', label: 'Oldin hisoblangan foiz'),
      NasTemplateLine('5110', 'C', flow: '110', label: 'Foiz to‘lovi puli'),
    ],
    'Asosiy qarz va oldin hisoblangan foiz alohida. Ikki kredit satrida pul oqimi 150 va 110 bo‘ladi; foiz xarajati qayta tan olinmaydi.',
    source: '21-son BHMS 6810/6920; 3567 pul oqimi 110/150',
  ),
  NasJournalTemplate(
    'Veksel va hisoblangan foiz kelib tushishi',
    [
      NasTemplateLine(
        '5110',
        'D',
        flow: '010',
        label: 'Vekselning asosiy summasi',
      ),
      NasTemplateLine('4020', 'C', label: 'Veksel qarzi so‘nishi'),
      NasTemplateLine('5110', 'D', flow: '110', label: 'Foiz tushumi'),
      NasTemplateLine('4830', 'C', label: 'Oldin hisoblangan foiz'),
    ],
    'Vekselning asosiy qarzi va avval hisoblangan foiz to‘lovi ajratiladi. Vekselning kelib chiqishi boshqa faoliyat bo‘lsa asosiy pul oqimi satrini hujjatga muvofiq o‘zgartiring.',
    source: 'Urazov hisob va audit: PDF 190; 3567 pul oqimi 110',
  ),
];
