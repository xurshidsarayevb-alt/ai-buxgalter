import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'command.dart';
import 'nas.dart';

const nasReportNames = {
  'balance': '1-shakl Buxgalteriya balansi',
  'profit': '2-shakl Moliyaviy natijalar',
  'equity': 'Xususiy kapital',
  'cash_flow': 'Pul oqimlari',
  'fx_cash': 'Valyuta pul harakati',
  'trial': 'Aylanma-saldo',
};

const nasCheckNames = {
  'trial_difference_minor': 'Debet = kredit',
  'inventory_difference_minor': 'Ombor qiymati = jurnalning ombor analitikasi',
  'balance_difference_minor': 'Aktiv = kapital + majburiyat',
  'opening_balance_difference_minor': 'Ochilish balansi',
  'cash_difference_minor': 'Pul oqimi va pul qoldig‘i o‘zgarishi',
  'fx_difference_minor': 'Valyuta pul harakati',
  'equity_difference_minor': 'Kapital ochilishi, harakati va yopilishi',
};

class NasExportJob {
  const NasExportJob(this.document, this.format, {this.regular, this.bold});
  final NasExportDocument document;
  final String format;
  final ByteData? regular, bold;
}

// A top-level worker sends only document data, never a Flutter State or context.
Future<Uint8List> buildNasDocument(NasExportJob job) async {
  const exporter = NasDocumentExporter();
  return switch (job.format) {
    'pdf' => await exporter.pdf(
      job.document,
      regular: job.regular!,
      bold: job.bold!,
    ),
    'docx' => exporter.docx(job.document),
    'xlsx' => exporter.xlsx(job.document),
    _ => throw const FormatException('NAS_EXPORT'),
  };
}

List<String> nasReportColumns(String type) => switch (type) {
  'equity' => [
    'Ustav',
    'Qo‘shilgan',
    'Rezerv',
    'Taqsimlanmagan',
    'Xususiy aksiyalar (−)',
    'Maqsadli va rezervlar',
    'Jami',
  ],
  'trial' => ['Ochilish D−K', 'Debet', 'Kredit', 'Yopilish D−K'],
  'balance' => ['Davr boshiga', 'Davr oxiriga'],
  'profit' => [
    'O‘tgan: daromad',
    'O‘tgan: xarajat',
    'Joriy: daromad',
    'Joriy: xarajat',
  ],
  'cash_flow' => ['Kirim', 'Chiqim'],
  'fx_cash' => ['Miqdori'],
  _ => throw const FormatException('NAS_EXPORT'),
};

List<Object?> nasReportValues(String type, Json row) {
  if (type == 'equity') {
    return row['disclosure_required'] == true
        ? List.filled(7, null)
        : [...row['columns_minor'] as List, row['current_minor']];
  }
  if (type == 'trial') {
    return [
      row['opening_minor'],
      row['debit_minor'],
      row['credit_minor'],
      row['closing_minor'],
    ];
  }
  if (type == 'balance') return [row['opening_minor'], row['current_minor']];
  if (type == 'profit') {
    List<Object?> period(Object? raw) {
      if (raw == null) return [null, null];
      final amount = BigInt.parse(raw as String);
      if (row['presentation'] == 'INCOME') return [raw, 'X'];
      if (row['presentation'] == 'EXPENSE') return ['X', raw];
      return [
        amount.isNegative ? '0' : raw,
        amount.isNegative ? (-amount).toString() : '0',
      ];
    }

    return [...period(row['previous_minor']), ...period(row['current_minor'])];
  }
  if (type == 'cash_flow') {
    if (row['income_minor'] != null && row['expense_minor'] != null) {
      return [row['income_minor'], row['expense_minor']];
    }
    final amount = BigInt.parse(row['current_minor'] as String);
    return [
      amount.isNegative ? '0' : amount.toString(),
      amount.isNegative ? (-amount).toString() : '0',
    ];
  }
  return [row['current_minor']];
}

class NasExportCell {
  const NasExportCell(this.text, {this.numeric, this.places = 2});
  final String text;
  // Only trusted decimal values use numeric XML. User text is always inlineStr.
  final String? numeric;
  final int places;
  factory NasExportCell.minor(Object? raw, {bool thousands = false}) {
    if (raw == null) return const NasExportCell('—');
    if (raw == 'X') return const NasExportCell('x');
    final places = thousands ? 5 : 2;
    final value = decimalText(BigInt.parse(raw as String), places);
    return NasExportCell(value, numeric: value, places: places);
  }
  bool get excelNumber =>
      numeric != null &&
      RegExp(r'^-?\d+(?:\.\d+)?$').hasMatch(numeric!) &&
      numeric!
              .replaceAll(RegExp(r'[-.]'), '')
              .replaceFirst(RegExp(r'^0+'), '')
              .length <=
          15;
}

class NasExportSection {
  const NasExportSection(
    this.title,
    this.columns,
    this.rows, {
    this.notes = const [],
    this.widths,
  });
  final String title;
  final List<String> columns, notes;
  final List<List<NasExportCell>> rows;
  final List<double>? widths;
}

class NasExportDocument {
  NasExportDocument({
    required this.title,
    required this.organization,
    required this.period,
    required this.unit,
    required this.sections,
    this.notes = const [],
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().toUtc();
  final String title, organization, period, unit;
  final List<NasExportSection> sections;
  final List<String> notes;
  final DateTime createdAt;

  factory NasExportDocument.reports(
    Json report, {
    String? type,
    bool thousands = true,
  }) {
    final types = type == null ? nasReportNames.keys.toList() : [type];
    final checks = (report['checks'] as Json).entries.map(
      (e) =>
          '${nasCheckNames[e.key] ?? e.key}: ${decimalText(BigInt.parse(e.value as String))} UZS farq',
    );
    final policy = report['policy'] as Json;
    return NasExportDocument(
      title: type == null ? 'BHMS moliyaviy hisobotlar' : nasReportNames[type]!,
      organization: '${policy['organization']} · STIR ${policy['stir'] ?? '—'}',
      period: '${report['from']} — ${report['to']}',
      unit: thousands ? 'ming so‘m (5 kasr xonasi)' : 'UZS (tiyin aniqligida)',
      notes: [
        'BHMS / 3567. Tekshirish uchun loyiha. Yo‘q oldingi davr: —; taqiqlangan ustun: x.',
        'Hisob siyosati: ${policy['notes'] ?? '—'}',
        'Rahbar: ${policy['director'] ?? '—'}; buxgalter: ${policy['accountant'] ?? '—'}.',
        ...checks,
        ...(report['warnings'] as List).map((w) => w.toString()),
        'Excelda aniqligi 15 xonadan oshadigan sonlar yaxlitlanmasdan matn sifatida beriladi.',
      ],
      sections: [
        for (final t in types)
          NasExportSection(
            nasReportNames[t]!,
            ['Satr', 'Ko‘rsatkich', ...nasReportColumns(t)],
            [
              for (final r in (report[t] as List).cast<Json>())
                [
                  NasExportCell(r['code'] as String),
                  NasExportCell(r['name'] as String),
                  for (final v in nasReportValues(t, r))
                    NasExportCell.minor(v, thousands: thousands),
                ],
            ],
            widths: [
              0.6,
              3.5,
              ...List.filled(nasReportColumns(t).length, 1.25),
            ],
          ),
      ],
    );
  }

  factory NasExportDocument.journal(
    NasCatalog catalog,
    List<Json> entries, {
    String? account,
    String organization = 'Mahalliy hisob',
  }) {
    final rows = <List<NasExportCell>>[];
    var debit = BigInt.zero, credit = BigInt.zero;
    for (final e in entries) {
      final chart = catalog.accounts(e['date'] as String);
      for (final l in entryLines(
        e,
      ).where((l) => account == null || l['account'] == account)) {
        debit += minor(l['debit']);
        credit += minor(l['credit']);
        final extra = Map<String, dynamic>.from(l)
          ..remove('account')
          ..remove('debit')
          ..remove('credit');
        rows.add([
          NasExportCell('${e['date']}\n${e['document']}'),
          NasExportCell(
            '${e['memo']}\n${e['kind']} · ${e['id']}${e['reversal_of'] == null ? '' : '\nTeskari: ${e['reversal_of']}'}',
          ),
          NasExportCell(
            '${l['account']}\n${chart[l['account']]?['name'] ?? ''}',
          ),
          NasExportCell.minor(minor(l['debit']).toString()),
          NasExportCell.minor(minor(l['credit']).toString()),
          NasExportCell(jsonEncode(extra)),
        ]);
      }
      if (account == null && entryLines(e).isEmpty) {
        rows.add([
          NasExportCell('${e['date']}\n${e['document']}'),
          NasExportCell('${e['memo']}\n${e['id']}'),
          const NasExportCell('Miqdor hodisasi'),
          const NasExportCell('—'),
          const NasExportCell('—'),
          NasExportCell(jsonEncode(e['stock_movements'])),
        ]);
      }
    }
    rows.add([
      const NasExportCell('Jami'),
      const NasExportCell(''),
      const NasExportCell(''),
      NasExportCell.minor(debit.toString()),
      NasExportCell.minor(credit.toString()),
      const NasExportCell(''),
    ]);
    return NasExportDocument(
      title: account == null ? 'Buxgalteriya jurnali' : 'Bosh kitob $account',
      organization: organization,
      period: entries.isEmpty
          ? 'Jurnal bo‘sh'
          : '${entries.map((e) => e['date'] as String).reduce((a, b) => a.compareTo(b) < 0 ? a : b)} — ${entries.map((e) => e['date'] as String).reduce((a, b) => a.compareTo(b) > 0 ? a : b)}',
      unit: 'UZS',
      notes: [
        'Jurnal holatining nusxasi. Barcha teskari/yopish yozuvlari saqlangan.',
        if (account != null)
          'Faqat $account satrlari. Bu filtrda debet va kredit teng bo‘lishi shart emas.',
        'Uzun matnlar PDFda davom satrlariga bo‘linadi; summalar takrorlanmaydi.',
      ],
      sections: [
        NasExportSection(
          'Tasdiqlangan yozuvlar',
          [
            'Sana va hujjat',
            'Mazmun va ID',
            'Hisobvaraq',
            'Debet',
            'Kredit',
            'Analitika',
          ],
          rows,
          widths: [1.4, 3.5, 2.3, 1.3, 1.3, 2.3],
        ),
      ],
    );
  }

  factory NasExportDocument.records(
    Map<String, List<Json>> cache, {
    String organization = 'Mahalliy hisob',
  }) {
    final definitions = <String, Map<String, String>>{
      'products': {
        'id': 'ID',
        'name': 'Mahsulot',
        'sku': 'Artikul',
        'unit': 'Birlik',
        'inventory_account': 'Ombor hisobvarag‘i',
        'sale_price': 'Sotuv narxi',
      },
      'stocks': {
        'warehouse_id': 'Ombor ID',
        'product_id': 'Mahsulot ID',
        'quantity': 'Miqdor',
        'inventory_account': 'Ombor hisobvarag‘i',
        'value': 'Balans qiymati',
        'cost_value': 'Tannarx',
      },
      'accounts': {
        'id': 'ID',
        'name': 'Pul hisobi',
        'gl_account': 'Hisobvaraq',
        'currency': 'Valyuta',
        'current_balance': 'Qoldiq',
      },
      'customers': {'id': 'ID', 'name': 'Xaridor', 'phone': 'Telefon'},
      'suppliers': {'id': 'ID', 'name': 'Yetkazuvchi', 'phone': 'Telefon'},
      'debts': {
        'id': 'ID',
        'party_id': 'Kontragent ID',
        'type': 'Turi',
        'remaining_amount': 'Qoldiq',
        'due_date': 'Muddat',
      },
      'branches': {'id': 'ID', 'name': 'Filial'},
      'warehouses': {'id': 'ID', 'name': 'Ombor', 'branch_id': 'Filial ID'},
    };
    return NasExportDocument(
      title: 'Ma’lumotnomalar va qoldiqlar',
      organization: organization,
      period: 'Joriy holat',
      unit: 'Pul: UZS; miqdor: mahsulot birligi',
      notes: [
        'Bu o‘qish uchun eksport. To‘liq tiklash uchun zaxira faylidan foydalaning.',
      ],
      sections: [
        for (final e in definitions.entries)
          NasExportSection(e.key, e.value.values.toList(), [
            for (final r in cache[e.key] ?? <Json>[])
              [
                for (final k in e.value.keys)
                  NasExportCell(r[k]?.toString() ?? '—'),
              ],
          ]),
      ],
    );
  }
}

String _xml(String value) => value
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
Uint8List _zip(Map<String, String> parts) {
  final archive = Archive();
  for (final e in parts.entries) {
    final data = utf8.encode(e.value);
    archive.addFile(ArchiveFile(e.key, data.length, data));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

const _declaration = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
const _sheetNs = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _wordNs = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _relsNs = 'http://schemas.openxmlformats.org/package/2006/relationships';

class NasDocumentExporter {
  const NasDocumentExporter();

  Uint8List xlsx(NasExportDocument doc) {
    final parts = <String, String>{};
    final sheets = <String>[],
        rels = <String>[],
        overrides = <String>[],
        titles = <String>[];
    var index = 0;
    for (final section in doc.sections) {
      index++;
      final name = '${index.toString().padLeft(2, '0')} ${section.title}'
          .replaceAll(RegExp(r'[\\/*?:\[\]]'), ' ')
          .substring(
            0,
            ('${index.toString().padLeft(2, '0')} ${section.title}').length
                .clamp(0, 31),
          );
      final columns = section.columns.length;
      if (columns < 1 || columns > 100 || section.rows.length > 1000000) {
        nasFail('NAS_EXPORT_SIZE');
      }
      final rows = <String>[], merges = <String>[];
      final mergedWidth =
          18 + (columns > 1 ? 52 : 0) + (columns > 2 ? (columns - 2) * 24 : 0);
      var number = 1;
      void note(String text, {bool title = false}) {
        final capacity = (mergedWidth * (title ? 0.64 : 0.9)).floor().clamp(
          1,
          10000,
        );
        final lines = text
            .split('\n')
            .fold<int>(
              0,
              (n, line) => n + (line.length / capacity).ceil().clamp(1, 10000),
            );
        final height = (lines * (title ? 21 : 14) + 12).clamp(
          title ? 34 : 32,
          409,
        );
        rows.add(
          '<row r="$number" ht="$height" customHeight="1"><c r="A$number" t="inlineStr" s="${title ? 2 : 6}"><is><t xml:space="preserve">${_xml(text)}</t></is></c></row>',
        );
        if (columns > 1) {
          merges.add(
            '<mergeCell ref="A$number:${_column(columns - 1)}$number"/>',
          );
        }
        number++;
      }

      note(doc.title, title: true);
      note(doc.organization);
      note('${doc.period} · ${doc.unit}');
      note('Yaratildi: ${doc.createdAt.toIso8601String()}');
      note(section.title, title: true);
      for (final text in section.notes) {
        note(text);
      }
      final header = number;
      rows.add(
        '<row r="$number" ht="42" customHeight="1">${[for (var i = 0; i < columns; i++) '<c r="${_column(i)}$number" s="1" t="inlineStr"><is><t>${_xml(section.columns[i])}</t></is></c>'].join()}</row>',
      );
      number++;
      for (final row in section.rows) {
        if (row.length != columns) nasFail('NAS_EXPORT');
        final height =
            row
                    .map((c) => (c.text.length / 35).ceil())
                    .fold<int>(1, (a, b) => a > b ? a : b) *
                14 +
            12;
        rows.add(
          '<row r="$number" ht="${height.clamp(24, 409)}" customHeight="1">${[for (var i = 0; i < columns; i++) _xlsxCell('${_column(i)}$number', row[i])].join()}</row>',
        );
        number++;
      }
      final last = number - 1;
      for (final text in doc.notes) {
        note(text);
      }
      sheets.add(
        '<sheet name="${_xml(name)}" sheetId="$index" r:id="rId$index"/>',
      );
      rels.add(
        '<Relationship Id="rId$index" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$index.xml"/>',
      );
      overrides.add(
        '<Override PartName="/xl/worksheets/sheet$index.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
      titles.add(
        '<definedName name="_xlnm.Print_Titles" localSheetId="${index - 1}">${_xml("'${name.replaceAll("'", "''")}'!\$$header:\$$header")}</definedName>',
      );
      parts['xl/worksheets/sheet$index.xml'] =
          '$_declaration<worksheet xmlns="$_sheetNs"><sheetPr><pageSetUpPr fitToPage="1"/></sheetPr><dimension ref="A1:${_column(columns - 1)}${number - 1}"/><sheetViews><sheetView workbookViewId="0" showGridLines="0"><pane ySplit="$header" topLeftCell="A${header + 1}" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="24"/><cols>${[for (var i = 0; i < columns; i++) '<col min="${i + 1}" max="${i + 1}" width="${i == 0
                ? 18
                : i == 1
                ? 52
                : 24}" customWidth="1"/>'].join()}</cols><sheetData>${rows.join()}</sheetData>${section.rows.isEmpty ? '' : '<autoFilter ref="A$header:${_column(columns - 1)}$last"/>'}<mergeCells count="${merges.length}">${merges.join()}</mergeCells><printOptions horizontalCentered="1"/><pageMargins left="0.3" right="0.3" top="0.4" bottom="0.4" header="0.2" footer="0.2"/><pageSetup paperSize="9" orientation="landscape" fitToWidth="1" fitToHeight="0"/></worksheet>';
    }
    parts['[Content_Types].xml'] =
        '$_declaration<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${overrides.join()}</Types>';
    parts['_rels/.rels'] =
        '$_declaration<Relationships xmlns="$_relsNs"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>';
    parts['xl/workbook.xml'] =
        '$_declaration<workbook xmlns="$_sheetNs" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>${sheets.join()}</sheets><definedNames>${titles.join()}</definedNames></workbook>';
    parts['xl/_rels/workbook.xml.rels'] =
        '$_declaration<Relationships xmlns="$_relsNs">${rels.join()}<Relationship Id="rId${index + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>';
    parts['xl/styles.xml'] = _xlsxStyles;
    return _zip(parts);
  }

  String _xlsxCell(String address, NasExportCell cell) {
    if (cell.excelNumber) {
      return '<c r="$address" s="${cell.places == 5
          ? 4
          : cell.places == 6
          ? 5
          : 3}"><v>${cell.numeric}</v></c>';
    }
    return '<c r="$address" t="inlineStr" s="0"><is><t xml:space="preserve">${_xml(cell.text)}</t></is></c>';
  }

  Uint8List docx(NasExportDocument doc) {
    final content = StringBuffer();
    content.write(_paragraph(doc.title, style: 'Title'));
    content.write(_paragraph(doc.organization));
    content.write(_paragraph('${doc.period} · ${doc.unit}'));
    content.write(_paragraph('Yaratildi: ${doc.createdAt.toIso8601String()}'));
    for (final section in doc.sections) {
      content.write(_paragraph(section.title, style: 'Heading1'));
      for (final note in section.notes) {
        content.write(_paragraph(note));
      }
      final weights =
          section.widths ?? List.filled(section.columns.length, 1.0);
      final sum = weights.fold<double>(0, (a, b) => a + b);
      final widths = [
        for (final weight in weights) (15638 * weight / sum).round(),
      ];
      content.write(
        '<w:tbl><w:tblPr><w:tblW w:w="15638" w:type="dxa"/><w:tblBorders>${['top', 'left', 'bottom', 'right', 'insideH', 'insideV'].map((s) => '<w:$s w:val="single" w:sz="4" w:color="D9D9D9"/>').join()}</w:tblBorders><w:tblCellMar><w:top w:w="90" w:type="dxa"/><w:left w:w="100" w:type="dxa"/><w:bottom w:w="90" w:type="dxa"/><w:right w:w="100" w:type="dxa"/></w:tblCellMar></w:tblPr><w:tblGrid>${widths.map((w) => '<w:gridCol w:w="$w"/>').join()}</w:tblGrid>',
      );
      void row(List<NasExportCell> cells, int rowIndex) {
        content.write(
          '<w:tr>${rowIndex < 0 ? '<w:trPr><w:tblHeader/></w:trPr>' : ''}',
        );
        for (var i = 0; i < cells.length; i++) {
          final color = rowIndex < 0
              ? '243645'
              : rowIndex.isOdd
              ? 'F3F6F8'
              : 'FFFFFF';
          content.write(
            '<w:tc><w:tcPr><w:tcW w:w="${widths[i]}" w:type="dxa"/><w:shd w:fill="$color"/><w:vAlign w:val="center"/></w:tcPr>',
          );
          content.write(
            _paragraph(
              cells[i].text,
              right: cells[i].numeric != null,
              bold: rowIndex < 0,
              white: rowIndex < 0,
              small: true,
            ),
          );
          content.write('</w:tc>');
        }
        content.write('</w:tr>');
      }

      row(section.columns.map(NasExportCell.new).toList(), -1);
      for (var i = 0; i < section.rows.length; i++) {
        row(section.rows[i], i);
      }
      content.write('</w:tbl>');
      content.write(_paragraph(''));
    }
    content.write(_paragraph('Nazoratlar va izohlar', style: 'Heading1'));
    for (final note in doc.notes) {
      content.write(_paragraph(note));
    }
    content.write(
      '<w:sectPr><w:footerReference w:type="default" r:id="rId2"/><w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/><w:pgMar w:top="600" w:right="600" w:bottom="600" w:left="600" w:header="280" w:footer="280"/></w:sectPr>',
    );
    return _zip({
      '[Content_Types].xml':
          '$_declaration<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/></Types>',
      '_rels/.rels':
          '$_declaration<Relationships xmlns="$_relsNs"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
      'word/document.xml':
          '$_declaration<w:document xmlns:w="$_wordNs" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><w:body>$content</w:body></w:document>',
      'word/_rels/document.xml.rels':
          '$_declaration<Relationships xmlns="$_relsNs"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/></Relationships>',
      'word/styles.xml':
          '$_declaration<w:styles xmlns:w="$_wordNs"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:sz w:val="20"/><w:color w:val="000000"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="100"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style><w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="32"/><w:color w:val="000000"/></w:rPr></w:style><w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="180" w:after="100"/></w:pPr><w:rPr><w:b/><w:sz w:val="24"/><w:color w:val="000000"/></w:rPr></w:style></w:styles>',
      'word/footer1.xml':
          '$_declaration<w:ftr xmlns:w="$_wordNs"><w:p><w:pPr><w:jc w:val="right"/></w:pPr><w:r><w:t>AI Buxgalter · </w:t></w:r><w:fldSimple w:instr="PAGE"/></w:p></w:ftr>',
    });
  }

  Future<Uint8List> pdf(
    NasExportDocument doc, {
    required ByteData regular,
    required ByteData bold,
  }) async {
    final document = pw.Document(title: doc.title, author: 'AI Buxgalter');
    final theme = pw.ThemeData.withFont(
      base: pw.Font.ttf(regular),
      bold: pw.Font.ttf(bold),
    );
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        theme: theme,
        maxPages: 10000,
        header: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Text(
            '${doc.organization} · ${doc.period}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'AI Buxgalter · ${ctx.pageNumber}/${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ),
        build: (_) => [
          pw.Text(
            doc.title,
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            'Birlik: ${doc.unit} · ${doc.createdAt.toIso8601String()}',
            style: const pw.TextStyle(fontSize: 9),
          ),
          for (final section in doc.sections) ...[
            pw.SizedBox(height: 14),
            pw.Text(
              section.title,
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
            ),
            for (final note in section.notes)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 5),
                child: pw.Text(note, style: const pw.TextStyle(fontSize: 9)),
              ),
            pw.SizedBox(height: 7),
            pw.TableHelper.fromTextArray(
              headers: section.columns,
              data: [for (final row in section.rows) ..._pdfRows(row)],
              columnWidths: section.widths == null
                  ? null
                  : {
                      for (var i = 0; i < section.widths!.length; i++)
                        i: pw.FlexColumnWidth(section.widths![i]),
                    },
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 8,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xff243645),
              ),
              cellStyle: const pw.TextStyle(fontSize: 8),
              cellPadding: const pw.EdgeInsets.all(5),
              oddRowDecoration: const pw.BoxDecoration(
                color: PdfColor.fromInt(0xfff3f6f8),
              ),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.4),
            ),
          ],
          pw.SizedBox(height: 16),
          pw.Text(
            'Nazoratlar va izohlar',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12),
          ),
          for (final note in doc.notes)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 5),
              child: pw.Text(note, style: const pw.TextStyle(fontSize: 9)),
            ),
        ],
      ),
    );
    return document.save();
  }

  List<List<String>> _pdfRows(List<NasExportCell> row) {
    // Bound row height without dropping long audit text or repeating its amount.
    final chunks = [
      for (final cell in row)
        [
          for (var n = 0; n < cell.text.length; n += 180)
            cell.text.substring(n, (n + 180).clamp(0, cell.text.length)),
        ],
    ];
    final count = chunks.fold<int>(1, (a, b) => a > b.length ? a : b.length);
    return [
      for (var n = 0; n < count; n++)
        [for (final c in chunks) n < c.length ? c[n] : ''],
    ];
  }
}

String _column(int index) {
  var n = index + 1;
  var result = '';
  while (n > 0) {
    n--;
    result = String.fromCharCode(65 + n % 26) + result;
    n ~/= 26;
  }
  return result;
}

String _paragraph(
  String text, {
  String? style,
  bool right = false,
  bool bold = false,
  bool white = false,
  bool small = false,
}) =>
    '<w:p><w:pPr>${style == null ? '' : '<w:pStyle w:val="$style"/>'}${right ? '<w:jc w:val="right"/>' : ''}<w:spacing w:after="70"/></w:pPr><w:r><w:rPr>${bold ? '<w:b/>' : ''}${white ? '<w:color w:val="FFFFFF"/>' : ''}${small ? '<w:sz w:val="17"/>' : ''}</w:rPr>${text.split('\n').map((t) => '<w:t xml:space="preserve">${_xml(t)}</w:t>').join('<w:br/>')}</w:r></w:p>';

const _xlsxStyles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="3"><numFmt numFmtId="164" formatCode="#,##0.00;[Red](#,##0.00);0.00"/><numFmt numFmtId="165" formatCode="#,##0.00000;[Red](#,##0.00000);0.00000"/><numFmt numFmtId="166" formatCode="#,##0.######"/></numFmts><fonts count="3"><font><sz val="10"/><color rgb="FF000000"/><name val="Arial"/></font><font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Arial"/></font><font><b/><sz val="14"/><color rgb="FF000000"/><name val="Arial"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF243645"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="2"><border/><border><left style="thin"><color rgb="FFD9D9D9"/></left><right style="thin"><color rgb="FFD9D9D9"/></right><top style="thin"><color rgb="FFD9D9D9"/></top><bottom style="thin"><color rgb="FFD9D9D9"/></bottom></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="7"><xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf><xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf><xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf><xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf><xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf><xf numFmtId="166" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="right" vertical="center"/></xf><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>''';
