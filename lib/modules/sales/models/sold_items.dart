import '../../../shared/utils/row_search.dart' show foldSearchText;
import 'sales_models.dart';
import '../../../shared/utils/figures.dart';

/// Lo vendido de un artículo en un grupo de facturas.
class SoldItem {
  SoldItem({required this.key, required this.name, required this.sku});

  /// [soldItemKey] de sus líneas.
  final String key;
  final String name;
  final String sku;
  double quantity = 0;
  double total = 0;

  double get averagePrice => quantity == 0 ? 0 : total / quantity;
}

/// Con qué se junta una línea: su producto o, si se escribió a mano, su nombre.
///
/// «Sin producto» está guardado de dos formas, nada y un texto vacío. Con el
/// vacío tomado por un producto, 142 líneas de más de cien cosas distintas
/// salían sumadas con el nombre de la primera: un adaptador con 152 vendidos y
/// $1.488.000 (2026-12-30).
String soldItemKey(InvoiceItem item) {
  final product = item.productId?.trim() ?? '';
  return product.isNotEmpty ? product : _byHand(_nameOf(item));
}

/// Con qué se junta una venta: su cliente o, si no tiene ficha, el nombre que
/// se escribió. Las de mostrador quedan juntas porque llevan el mismo nombre.
String soldToKey(Invoice invoice) {
  final customer = invoice.customerId?.trim() ?? '';
  return customer.isNotEmpty ? customer : _byHand(invoice.customerName ?? '');
}

String _byHand(String name) =>
    'a-mano:${foldSearchText(name).trim().replaceAll(RegExp(r'\s+'), ' ')}';

String _nameOf(InvoiceItem item) {
  for (final text in [item.productName, item.description]) {
    if (text != null && text.trim().isNotEmpty) return text.trim();
  }
  return 'Sin nombre';
}

/// Lo vendido en [invoices], un renglón por artículo.
List<SoldItem> soldItemsIn(Iterable<Invoice> invoices) {
  final items = <String, SoldItem>{};
  for (final invoice in invoices) {
    for (final line in invoice.items) {
      final key = soldItemKey(line);
      items.putIfAbsent(
        key,
        () => SoldItem(
          key: key,
          name: _nameOf(line),
          sku: line.productSku?.trim() ?? '',
        ),
      )
        ..quantity += line.quantity
        ..total += line.lineTotal;
    }
  }
  return items.values.toList();
}

/// `181`, `2,5`: sin decimales cuando no los hay.
String soldQuantity(double quantity) => figure(quantity, decimals: 2);
