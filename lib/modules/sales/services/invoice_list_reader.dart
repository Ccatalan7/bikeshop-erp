import '../../../shared/services/list_reader.dart';
import '../models/invoice_list_block.dart';
import '../models/sales_models.dart';

class InvoiceListReader {
  InvoiceListReader(this._reader);
  final ListReader _reader;

  void invalidate() => _reader.invalidate();
  Stream<String> watch() => _reader.watch({'sales_invoices'});

  static const _columns =
      'id,tenant_id,invoice_number,customer_name,customer_rut,date,due_date,'
      'source,status,total,balance,paid_amount';

  Future<InvoiceListBlock> page(InvoiceListQuery query, int page,
      {required bool Function() visible}) async {
    try {
      return InvoiceListBlock.fromJson(await _reader.read(
          'sales_invoice_page_v1', query.toJson(page: page)));
    } catch (error) {
      if (!ListReader.missing(error) || !visible()) rethrow;
    }
    final rows = await _reader.readAll('sales_invoices', columns: _columns);
    return query.filter(rows.map(Invoice.fromJson), page: page);
  }
}
