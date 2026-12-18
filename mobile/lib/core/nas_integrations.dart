import 'command.dart';
import 'nas.dart';

/// Tashqi bank ko‘chirmalari va EDO (`Faktura.uz` / `E-Invoice.uz` / `Venons`)
/// uchun mahalliy xavfsiz adapter va dublikatdan himoya qatlami.
///
/// Muhim qoida (`AGENTS.md`):
/// - Ma’lumot avtomatik tashqariga yuborilmaydi.
/// - Har bir tashqi yozuv unikal `external_id` bo‘yicha tekshiriladi (`idempotency`).
/// - Import qilingan hujjat doim `DRAFT` holatda qaytadi — foydalanuvchi
///   tasdiqlamaguncha jurnal, kassa yoki ombor qoldig‘ini o‘zgartirmaydi.
class NasExternalDocument {
  const NasExternalDocument({
    required this.source,
    required this.externalId,
    required this.date,
    required this.documentNumber,
    required this.amountMinor,
    required this.direction,
    this.partyTin,
    this.partyName,
    this.currency = 'UZS',
    this.purpose = '',
  });

  /// Masalan: `BANK_STATEMENT`, `FAKTURA_UZ`, `E_INVOICE_UZ`, `VENONS_EDO`.
  final String source;
  final String externalId;
  final String date;
  final String documentNumber;
  final BigInt amountMinor;

  /// `IN` (kirim/tushum) yoki `OUT` (chiqim/to‘lov).
  final String direction;
  final String? partyTin;
  final String? partyName;
  final String currency;
  final String purpose;

  /// Idempotency kaliti — bir xil tashqi hujjat ikki marta import qilinmaydi.
  String get idempotencyKey => '$source:$externalId';

  NasJson toDraft() {
    nasDate(date);
    if (source.isEmpty ||
        externalId.isEmpty ||
        amountMinor <= BigInt.zero ||
        !{'IN', 'OUT'}.contains(direction)) {
      nasFail('NAS_IMPORT_INVALID');
    }
    return {
      'status': 'DRAFT',
      'affects_ledger': false,
      'source': source,
      'external_id': externalId,
      'idempotency_key': idempotencyKey,
      'date': date,
      'number': documentNumber,
      'direction': direction,
      'currency': currency,
      'amount': decimalText(amountMinor),
      'amount_minor': amountMinor.toString(),
      if (partyTin != null && partyTin!.isNotEmpty) 'party_tin': partyTin,
      if (partyName != null && partyName!.isNotEmpty) 'party_name': partyName,
      'purpose': purpose,
    };
  }
}

class NasImportBatchResult {
  const NasImportBatchResult({
    required this.acceptedDrafts,
    required this.skippedDuplicates,
    required this.rejectedErrors,
  });

  final List<NasJson> acceptedDrafts;
  final List<String> skippedDuplicates;
  final List<NasJson> rejectedErrors;
}

class NasIntegrations {
  NasIntegrations._();

  static const Set<String> supportedSources = {
    'BANK_STATEMENT',
    'FAKTURA_UZ',
    'E_INVOICE_UZ',
    'VENONS_EDO',
  };

  /// Tashqi hujjatlar paketini takroriy yozuvdan himoya qilib `DRAFT` sifatida ajratadi.
  static NasImportBatchResult stageImportBatch({
    required List<NasExternalDocument> incoming,
    required Set<String> existingIdempotencyKeys,
  }) {
    final seen = {...existingIdempotencyKeys};
    final accepted = <NasJson>[];
    final duplicates = <String>[];
    final rejected = <NasJson>[];

    for (final doc in incoming) {
      if (!supportedSources.contains(doc.source)) {
        rejected.add({
          'external_id': doc.externalId,
          'reason': 'Qo‘llab-quvvatlanmagan manba: ${doc.source}',
        });
        continue;
      }
      final key = doc.idempotencyKey;
      if (seen.contains(key)) {
        duplicates.add(key);
        continue;
      }
      try {
        final draft = doc.toDraft();
        seen.add(key);
        accepted.add(draft);
      } on FormatException catch (e) {
        rejected.add({
          'external_id': doc.externalId,
          'reason': e.message.toString(),
        });
      }
    }

    return NasImportBatchResult(
      acceptedDrafts: accepted,
      skippedDuplicates: duplicates,
      rejectedErrors: rejected,
    );
  }

  /// Snapshot `v4` ga yangi bosqichlar registrlarini xavfsiz qo‘shadi.
  /// Eski `v1/v2/v3` zaxiralari `NasBackupCodec.validateSnapshot` orqali ochilishda davom etadi.
  static NasJson upgradeSnapshotToV4(
    NasJson existingSnapshot, {
    List<NasJson> documentChain = const [],
    List<NasJson> productionRecipes = const [],
    List<NasJson> assets = const [],
    List<NasJson> fxRates = const [],
    List<NasJson> payrollRates = const [],
    List<String> importedKeys = const [],
  }) {
    final copy = Map<String, dynamic>.from(existingSnapshot);
    copy['version'] = 4;
    copy['document_chain'] = documentChain;
    copy['production_recipes'] = productionRecipes;
    copy['assets'] = assets;
    copy['fx_rates'] = fxRates;
    copy['payroll_rates'] = payrollRates;
    copy['imported_keys'] = importedKeys;
    copy.remove('checksum');
    copy['checksum'] = payloadHash(copy);
    return copy;
  }
}
