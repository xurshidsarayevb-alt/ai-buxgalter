import 'nas.dart';

/// 1C dagi hujjatlar zanjiri ("Ввести на основании" va "Структура подчиненности")
/// asosida yaratilgan core modul.
///
/// Qoidalar:
/// - Shartnoma (`CONTRACT`) va buyurtma (`ORDER`) moliyaviy/ombor qoldig‘ini o‘zgartirmaydi.
/// - Asosida yaratilgan yangi hujjat doim `DRAFT` holatda ochiladi; asl hujjat
///   va uning tarixiy narxlari yashirincha o‘zgartirilmaydi.
/// - Bitta hujjat ikki marta jurnalga o‘tkazilmaydi.
class NasDocumentChain {
  NasDocumentChain._();

  static const Set<String> docTypes = {
    'CONTRACT',
    'ORDER',
    'RECEIPT',
    'SALE',
    'PAYMENT',
    'RETURN',
  };

  static const Set<String> statuses = {
    'DRAFT',
    'APPROVED',
    'PARTIAL',
    'COMPLETED',
    'CANCELLED',
  };

  static const Map<String, List<String>> _transitions = {
    'CONTRACT': ['ORDER', 'RECEIPT', 'SALE', 'PAYMENT'],
    'ORDER': ['RECEIPT', 'SALE', 'PAYMENT'],
    'RECEIPT': ['PAYMENT', 'RETURN'],
    'SALE': ['PAYMENT', 'RETURN'],
    'PAYMENT': [],
    'RETURN': ['PAYMENT'],
  };

  /// Bu turdagi hujjat jurnal/ombor/pul qoldig‘iga ta’sir qiladimi.
  static bool affectsLedger(String type) =>
      !{'CONTRACT', 'ORDER'}.contains(type);

  /// Asos hujjatdan qaysi turdagi keyingi hujjatlarni yaratish mumkin.
  static List<String> allowedNextTypes(String sourceType) =>
      List.unmodifiable(_transitions[sourceType] ?? const []);

  /// Hujjat ikki marta provodka qilinishining oldini oladi.
  static void ensureNotPosted(NasJson document, Set<String> postedDocumentIds) {
    final type = document['type'] as String? ?? '';
    if (!affectsLedger(type)) {
      nasFail('NAS_DOC_NON_POSTING');
    }
    final id = document['id'] as String? ?? '';
    if (id.isEmpty) nasFail('NAS_DOC_ID');
    if (postedDocumentIds.contains(id)) {
      nasFail('NAS_DOC_ALREADY_POSTED');
    }
  }

  /// Faqat bekor qilinmagan bog‘langan hujjatlar qoldiqni kamaytiradi.
  static Iterable<NasJson> _activeChildren(
    String parentId,
    List<NasJson> documents, {
    String? targetType,
  }) => documents.where(
    (d) =>
        d['parent_id'] == parentId &&
        d['status'] != 'CANCELLED' &&
        (targetType == null || d['type'] == targetType),
  );

  /// Har bir mahsulot qatori bo‘yicha qolgan bajarilmagan miqdor (`scaled` 6 xonagacha).
  static Map<String, BigInt> remainingQuantities(
    NasJson source,
    List<NasJson> documents, {
    String? targetType,
  }) {
    final remaining = <String, BigInt>{};
    for (final raw in source['lines'] as List? ?? const []) {
      final line = raw as NasJson;
      final pid = line['product_id'] as String? ?? '';
      if (pid.isEmpty) continue;
      remaining[pid] = (remaining[pid] ?? BigInt.zero) + _qty(line['qty']);
    }
    final sourceId = source['id'] as String? ?? '';
    for (final child in _activeChildren(
      sourceId,
      documents,
      targetType: targetType,
    )) {
      for (final raw in child['lines'] as List? ?? const []) {
        final line = raw as NasJson;
        final pid = line['product_id'] as String? ?? '';
        if (!remaining.containsKey(pid)) continue;
        remaining[pid] = remaining[pid]! - _qty(line['qty']);
      }
    }
    return remaining;
  }

  /// Asos hujjat bo‘yicha to‘lanmagan (qolgan) summa — tiyin aniqlikda (`BigInt`).
  static BigInt remainingAmountMinor(
    NasJson source,
    List<NasJson> documents, {
    String targetType = 'PAYMENT',
  }) {
    final total = _docTotalMinor(source);
    final sourceId = source['id'] as String? ?? '';
    var used = BigInt.zero;
    for (final child in _activeChildren(
      sourceId,
      documents,
      targetType: targetType,
    )) {
      used += _docTotalMinor(child);
    }
    return total - used;
  }

  /// 1C "Ввести на основании": asl hujjatdan o‘zgartirmasdan yangi `DRAFT` hujjat yaratadi.
  ///
  /// Agar [selectedQuantities] berilsa, qisman bajarish tekshiriladi va
  /// qolgan miqdordan oshib ketsa `NAS_DOC_OVERFULFILL` xatosi qaytadi.
  /// Agar [paymentAmountMinor] berilsa (`PAYMENT` uchun), qolgan summadan oshishi bloklanadi.
  static NasJson createBasedOn({
    required NasJson source,
    required String targetType,
    required String newId,
    required String date,
    required String number,
    required List<NasJson> existingDocuments,
    Map<String, String>? selectedQuantities,
    String? paymentAmount,
  }) {
    final sourceType = source['type'] as String? ?? '';
    if (!docTypes.contains(sourceType) || !docTypes.contains(targetType)) {
      nasFail('NAS_DOC_TYPE');
    }
    if (!allowedNextTypes(sourceType).contains(targetType)) {
      nasFail('NAS_DOC_CHAIN_INVALID');
    }
    if (source['status'] == 'CANCELLED') {
      nasFail('NAS_DOC_CANCELLED');
    }
    nasDate(date);
    if (newId.isEmpty) nasFail('NAS_DOC_ID');

    final sourceId = source['id'] as String? ?? '';
    final rootId = (source['root_id'] as String?)?.isNotEmpty == true
        ? source['root_id'] as String
        : sourceId;

    final draft = <String, dynamic>{
      'id': newId,
      'type': targetType,
      'status': 'DRAFT',
      'date': date,
      'number': number,
      'parent_id': sourceId,
      'parent_type': sourceType,
      'root_id': rootId,
      'affects_ledger': affectsLedger(targetType),
      if (source['party_id'] != null) 'party_id': source['party_id'],
      if (source['contract_id'] != null) 'contract_id': source['contract_id'],
      if (source['warehouse_id'] != null)
        'warehouse_id': source['warehouse_id'],
      if (source['branch_id'] != null) 'branch_id': source['branch_id'],
      if (source['currency'] != null) 'currency': source['currency'],
      'source_date': source['date'],
      'source_number': source['number'],
    };

    if (targetType == 'PAYMENT') {
      final remaining = remainingAmountMinor(source, existingDocuments);
      if (remaining <= BigInt.zero) {
        nasFail('NAS_DOC_OVERFULFILL');
      }
      final requested = paymentAmount == null ? remaining : minor(paymentAmount);
      if (requested <= BigInt.zero || requested > remaining) {
        nasFail('NAS_DOC_OVERFULFILL');
      }
      draft['total_amount'] = decimalText(requested);
      draft['lines'] = const <NasJson>[];
      return draft;
    }

    final remaining = remainingQuantities(
      source,
      existingDocuments,
      targetType: targetType,
    );
    final newLines = <NasJson>[];
    var totalMinor = BigInt.zero;

    for (final raw in source['lines'] as List? ?? const []) {
      final line = raw as NasJson;
      final pid = line['product_id'] as String? ?? '';
      final available = remaining[pid] ?? BigInt.zero;
      final requested = selectedQuantities != null &&
              selectedQuantities.containsKey(pid)
          ? _qty(selectedQuantities[pid])
          : available;
      if (requested < BigInt.zero || requested > available) {
        nasFail('NAS_DOC_OVERFULFILL');
      }
      if (requested == BigInt.zero) continue;
      final unitPriceMinor = minor(line['unit_price']);
      final lineTotal = (unitPriceMinor * requested + BigInt.from(500000)) ~/
          BigInt.from(1000000);
      totalMinor += lineTotal;
      newLines.add({
        'product_id': pid,
        if (line['unit'] != null) 'unit': line['unit'],
        'qty': _formatQty(requested),
        'unit_price': decimalText(unitPriceMinor),
        'amount': decimalText(lineTotal),
        if (line['vat_rate'] != null) 'vat_rate': line['vat_rate'],
      });
    }

    if (newLines.isEmpty) {
      nasFail('NAS_DOC_OVERFULFILL');
    }
    draft['lines'] = newLines;
    draft['total_amount'] = decimalText(totalMinor);
    return draft;
  }

  /// Bog‘langan hujjatlarga qarab asos hujjat holatini aniqlaydi.
  static String computeStatus(
    NasJson source,
    List<NasJson> documents, {
    String fulfillmentType = 'RECEIPT',
  }) {
    final current = source['status'] as String? ?? 'DRAFT';
    if (current == 'CANCELLED' || current == 'DRAFT') return current;
    final lines = source['lines'] as List? ?? const [];
    if (lines.isNotEmpty) {
      final rem = remainingQuantities(
        source,
        documents,
        targetType: fulfillmentType,
      );
      final allZero = rem.values.every((v) => v <= BigInt.zero);
      final anyUsed = _activeChildren(
        source['id'] as String? ?? '',
        documents,
        targetType: fulfillmentType,
      ).isNotEmpty;
      if (allZero && anyUsed) return 'COMPLETED';
      if (anyUsed) return 'PARTIAL';
      return current;
    }
    final remAmount = remainingAmountMinor(source, documents);
    final total = _docTotalMinor(source);
    if (total > BigInt.zero && remAmount <= BigInt.zero) return 'COMPLETED';
    if (total > BigInt.zero && remAmount < total) return 'PARTIAL';
    return current;
  }

  /// 1C "ФормаСтруктурыПодчиненности" — bog‘langan hujjatlar daraxtini tuzadi.
  static List<NasJson> buildTree(List<NasJson> documents, String rootId) {
    final byParent = <String, List<NasJson>>{};
    NasJson? root;
    for (final doc in documents) {
      if (doc['id'] == rootId) {
        root = doc;
      }
      final parentId = doc['parent_id'] as String?;
      if (parentId != null && parentId.isNotEmpty) {
        byParent.putIfAbsent(parentId, () => []).add(doc);
      }
    }
    if (root == null) return const [];
    final result = <NasJson>[];
    void walk(NasJson node, int depth) {
      final id = node['id'] as String? ?? '';
      result.add({
        'id': id,
        'type': node['type'],
        'number': node['number'],
        'date': node['date'],
        'status': node['status'],
        'total_amount': node['total_amount'] ?? '0.00',
        'parent_id': node['parent_id'],
        'depth': depth,
        'affects_ledger': affectsLedger(node['type'] as String? ?? ''),
      });
      final children = [...(byParent[id] ?? const <NasJson>[])]
        ..sort((a, b) {
          final dc = (a['date'] as String? ?? '')
              .compareTo(b['date'] as String? ?? '');
          return dc != 0
              ? dc
              : (a['id'] as String? ?? '').compareTo(b['id'] as String? ?? '');
        });
      for (final ch in children) {
        walk(ch, depth + 1);
      }
    }

    walk(root, 0);
    return result;
  }

  static BigInt _docTotalMinor(NasJson doc) {
    if (doc['total_amount'] != null) return minor(doc['total_amount']);
    var sum = BigInt.zero;
    for (final raw in doc['lines'] as List? ?? const []) {
      final line = raw as NasJson;
      if (line['amount'] != null) {
        sum += minor(line['amount']);
      } else {
        sum += (minor(line['unit_price']) * _qty(line['qty']) +
                BigInt.from(500000)) ~/
            BigInt.from(1000000);
      }
    }
    return sum;
  }

  static BigInt _qty(Object? raw) => scaled((raw ?? '0').toString(), 6);

  static String _formatQty(BigInt value) {
    final neg = value.isNegative;
    final abs = value.abs();
    final whole = abs ~/ BigInt.from(1000000);
    final frac = (abs % BigInt.from(1000000)).toString().padLeft(6, '0');
    final trimmed = frac.replaceFirst(RegExp(r'0+$'), '');
    final body = trimmed.isEmpty ? '$whole' : '$whole.$trimmed';
    return neg ? '-$body' : body;
  }
}
