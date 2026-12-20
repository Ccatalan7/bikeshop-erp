import 'aliexpress_daily_invoice_service.dart';

/// Proyección mínima de «Compras del día». El PDF puede consolidar dos pedidos
/// en una fila. Para descontar del carro se conserva el origen por separado.
abstract final class StockCartPurchase {
  static const _paid = {
    'pagado',
    'pago confirmado',
    'pendiente de envio',
    'esperando envio',
    'enviado',
    'en transito',
    'pendiente de entrega',
    'pendiente de recepcion',
    'entregado',
    'completado',
    'finalizado',
    'paid',
    'payment confirmed',
    'awaiting shipment',
    'to ship',
    'shipped',
    'in transit',
    'to receive',
    'awaiting delivery',
    'delivered',
    'completed',
  };

  static List<Map<String, dynamic>> payments(
      Iterable<Map<String, dynamic>> orders, DateTime date) {
    final seen = <String>{};
    final result = <Map<String, dynamic>>[];
    final day = date.toIso8601String().split('T').first;
    for (final order in orders) {
      final ref = (order['orderNumber'] ?? '').toString().trim();
      final status = (order['statusText'] ?? '')
          .toString()
          .trim()
          .toLowerCase()
          .replaceAll('í', 'i')
          .replaceAll('ó', 'o')
          .replaceAll('á', 'a');
      final rows = order['items'];
      if (!_paid.contains(status) ||
          order['orderDate'] != day ||
          !RegExp(r'^\d{5,60}$').hasMatch(ref) ||
          rows is! List ||
          !seen.add(ref)) {
        continue;
      }
      final items = <Map<String, dynamic>>[];
      for (final item in rows.whereType<Map>()) {
        final id = item['itemId']?.toString().trim() ?? '';
        final key = item['variantKey']?.toString().trim() ?? '';
        final packs = num.tryParse(
            (item['sourcePurchaseQuantity'] ?? item['quantity']).toString());
        if (!RegExp(r'^\d{5,60}$').hasMatch(id) ||
            key.isEmpty ||
            packs == null ||
            !packs.isFinite ||
            packs < 1 ||
            packs > 100000 ||
            packs != packs.toInt()) {
          continue;
        }
        items.add({
          'item_id': canonicalAliItemId(id),
          'variant_key': key,
          'variant': [
                item['selectedVariant'],
                item['variant'],
                item['variantLabel']
              ]
                  .whereType<String>()
                  .where((v) => v.trim().isNotEmpty)
                  .firstOrNull ??
              '',
          'packs': packs.toInt(),
        });
      }
      if (items.isNotEmpty) {
        result.add({'ref': ref, 'paid': true, 'day': day, 'items': items});
      }
    }
    return result;
  }
}
