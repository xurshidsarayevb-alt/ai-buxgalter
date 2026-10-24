import 'nas.dart';

const nasOperationBaseKinds = {
  'MANUAL',
  'SALE',
  'STOCK_RECEIPT',
  'STOCK_OPENING',
  'STOCK_WRITE_OFF',
  'STOCK_TRANSFER',
  'STOCK_ADJUSTMENT',
  'STOCK_VALUATION',
  'CASH_OPENING',
  'CASH_TRANSFER',
  'DEBT_PAYMENT',
  'EXPENSE',
};

NasJson operationTypeMetadata(NasJson input, String kind, List<NasJson> types) {
  final id = input['operation_type_id'];
  if (id == null || id == '') return {};
  final type = types.where((t) => t['id'] == id).firstOrNull;
  if (type == null ||
      type['is_active'] == false ||
      type['base_kind'] != kind ||
      type['version'] != input['operation_type_version']) {
    nasFail('NAS_TYPE_CHANGED');
  }
  return {
    'operation_type_id': type['id'],
    'operation_type_name': type['name'],
    'operation_type_version': type['version'],
  };
}
