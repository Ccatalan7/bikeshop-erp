import 'package:vinabike_erp/modules/accounting/models/bill_sheet.dart';
import 'package:vinabike_erp/modules/accounting/services/bill_sheet_service.dart';

/// Contesta como `bill_sheet_v1` (20261231126000). Los montos son inventados.
class FakeBillSheetService extends BillSheetService {
  FakeBillSheetService([this.rows = const {}]);

  /// Lo que se sabe de cada cuenta. Sin fila: no se pudo leer.
  final Map<String, Map<String, Object?>> rows;

  @override
  Future<BillSheet?> load(String key) async =>
      rows[key] == null ? null : BillSheet.fromMap(rows[key]);
}
