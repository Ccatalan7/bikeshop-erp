import '../../../shared/services/list_reader.dart';
import '../models/expense_page.dart';

/// Lee la lista de gastos de a una página, con sus totales, en un solo viaje.
///
/// La de antes bajaba todos los gastos y después sus líneas, sus pagos y sus
/// compras de a cien: 6,8 segundos con 349 (R-267).
class ExpenseListReader {
  ExpenseListReader(this._reader);

  final ListReader _reader;

  Future<ExpensePage> fetch(ExpensePageQuery query, int page,
          {int pageSize = ExpensePageQuery.size}) async =>
      ExpensePage.fromJson(await _reader.read(
          'expenses_page_v1', query.toJson(page, pageSize: pageSize)));

  void invalidate() => _reader.invalidate();
}
