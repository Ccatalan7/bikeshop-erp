import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../shared/widgets/save_failure_feedback.dart';
import '../../accounting/models/cash_count_copy.dart';
import 'supplier_box.dart';

// Con qué palabras se muestra la caja de un proveedor: etiquetas, cifras y
// estados.

String supplierBoxUnits(int count) =>
    count == 1 ? '1 unidad' : '$count unidades';

/// `Pedida el 10 de diciembre`.
String supplierBoxOrdered(SupplierBox box, {required DateTime now}) =>
    'Pedida ${cashSinceDay(box.orderedAt, now: now)}';

/// Cómo queda la factura contra lo que salió del banco.
String? supplierBoxPaid(SupplierBox box, int total, {required DateTime now}) {
  final paid = box.paid;
  if (paid == null) return null;
  final when = cashSincePlainDay(paid.on, now: now);
  final gap = total - paid.amount;
  if (gap.abs() <= 1) return 'Igual a lo pagado $when';
  return '${cashMoney(paid.amount)} pagados $when · '
      '${gap > 0 ? 'faltan' : 'sobran'} ${cashMoney(gap.abs())}';
}

/// De dónde sale y cuánto valía: para distinguir dos que se parecen.
String supplierBoxProductFacts(SupplierBoxProduct product) => [
      if (product.isSupply)
        'Insumo del taller'
      else
        product.stock > 0 ? 'Hay ${product.stock}' : 'No queda',
      if (product.cost case final cost? when cost > 0)
        'costaba ${cashMoney(cost)}',
    ].join(' · ');

/// Lo que se le escribe al proveedor por lo que cobró y no venía. Lo manda una
/// persona.
String supplierBoxClaim({
  required List<({SupplierBoxLine line, int missing})> missing,
  required String? number,
  String? ref,
  String? greeting,
}) {
  final one = missing.fold(0, (sum, item) => sum + item.missing) == 1;
  final buffer = StringBuffer(
    '${greeting == null ? 'Hola' : 'Hola $greeting'}, '
    'llegó el pedido${ref == null ? '' : ' $ref'}'
    '${number == null ? '' : ' (factura $number)'}, pero '
    '${one ? 'faltó esto, que viene cobrado' : 'faltaron estas cosas, que vienen cobradas'}:\n',
  );
  for (final (:line, :missing) in missing) {
    buffer.write('\n• $missing × ${line.description}'
        '${line.code == null ? '' : ' (${line.code})'}');
  }
  buffer.write('\n\n¿Me lo puede mandar en el próximo despacho, '
      'o prefiere hacer una nota de crédito? Gracias.');
  return buffer.toString();
}

/// Por qué no entró.
String supplierBoxFailure(Object error, {required String supplier}) {
  const failed = 'No se ingresó la caja';
  if (error is PostgrestException) {
    final reason = switch (error.message) {
      final text when text.contains('supplier_order_number_used') =>
        'ese número ya está en otra compra de $supplier',
      final text when text.contains('supplier_order_product_missing') =>
        'uno de los productos ya no está en el catálogo',
      final text when text.contains('supplier_order_lines_changed') =>
        'el pedido cambió',
      final text when text.contains('supplier_order_closed') =>
        'el pedido está cerrado',
      final text when text.contains('supplier_order_box_empty') =>
        'no viene nada',
      _ => null,
    };
    if (reason != null) return '$failed: $reason';
  }
  return describeSaveFailure(error, failed: failed);
}
