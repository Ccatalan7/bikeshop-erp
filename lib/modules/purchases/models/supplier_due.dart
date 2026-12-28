import 'package:flutter/foundation.dart';

/// Lo que un proveedor quedó debiendo (`supplier_dues_v1`, 20261229020000):
/// plata a favor o piezas por mandar, con la frase en que lo dijo.
@immutable
class SupplierDue {
  const SupplierDue({
    required this.id,
    required this.supplierId,
    required this.supplier,
    required this.isMoney,
    this.isClaimed = false,
    this.isDiscounted = false,
    this.amount,
    this.item,
    this.quantity = 1,
    this.reason,
    this.invoiceId,
    this.invoice,
    this.since,
    this.quote,
    this.note,
    this.official,
    this.lacksDocument = false,
  });

  final String id;
  final String supplierId;
  final String supplier;

  /// Plata a favor; si no, una pieza por mandar.
  final bool isMoney;

  /// Se le reclamó y todavía no dice que sí.
  final bool isClaimed;

  /// Dijeron que ya lo descontó, en una compra que todavía no se ingresa.
  final bool isDiscounted;

  /// En pesos, con IVA. Nulo si nadie ha dicho cuánto.
  final int? amount;
  final String? item;
  final int quantity;

  /// `missing`, `damaged`, `swapped`, `price`, `overpaid`, `freight`, `other`.
  final String? reason;

  /// La compra de donde viene.
  final String? invoiceId;
  final String? invoice;
  final DateTime? since;

  /// Con qué palabras lo dijo el proveedor.
  final String? quote;

  /// La nota de crédito del ERP, y la electrónica del proveedor si ya llegó.
  final String? note;
  final String? official;

  /// Cobró algo que no correspondía y todavía no manda su nota de crédito, que
  /// sólo él puede emitir (20261229050000).
  final bool lacksDocument;

  static SupplierDue? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final supplierId = _text(raw['supplier_id']);
    final kind = _text(raw['kind']);
    if (id == null || supplierId == null || kind == null) return null;
    final invoice = raw['invoice'];
    return SupplierDue(
      id: id,
      supplierId: supplierId,
      supplier: _text(raw['supplier']) ?? 'El proveedor',
      isMoney: kind == 'money',
      isClaimed: raw['state'] == 'claimed',
      isDiscounted: raw['discounted'] == true,
      amount: (raw['amount'] as num?)?.round(),
      item: _text(raw['item']),
      quantity: (raw['quantity'] as num?)?.round() ?? 1,
      reason: _text(raw['reason']),
      invoiceId: invoice is Map ? _text(invoice['id']) : null,
      invoice: invoice is Map ? _text(invoice['number']) : null,
      since: DateTime.tryParse('${raw['since']}'),
      quote: _text(raw['quote']),
      note: _text(raw['note']),
      official: _text(raw['official']),
      lacksDocument: raw['lacks_document'] == true,
    );
  }

  static List<SupplierDue> listFrom(Object? raw) => [
        if (raw is List)
          for (final entry in raw)
            if (fromMap(entry) case final due?) due,
      ];
}

/// En qué quedó algo que debía.
enum SupplierDueEnd {
  arrived('arrived'),
  discounted('discounted'),
  dropped('dropped'),

  /// Deshace cualquiera de las anteriores.
  open('open');

  const SupplierDueEnd(this.code);

  final String code;
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}
