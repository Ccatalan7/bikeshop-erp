import 'package:flutter/foundation.dart';

/// Lo que cotizó un proveedor en su chat, comparado con lo que se le pidió
/// (`supplier_dues_v1`, `quotes`, 20261229150000). Una cotización no es una
/// compra: el pedido nace con el correo, el portal o la factura.
@immutable
class SupplierQuote {
  const SupplierQuote({
    required this.id,
    required this.supplierId,
    required this.supplier,
    required this.at,
    required this.total,
    this.ref,
    this.isNoted = false,
    this.isDetailed = false,
    this.asked = 0,
    this.orderTotal,
    this.missing = const [],
    this.less = const [],
    this.extra = const [],
    this.raised = const [],
  });

  final String id;
  final String supplierId;
  final String supplier;
  final DateTime at;

  /// Lo que pide transferir, con IVA.
  final int total;

  /// El número de su cotización o nota de venta.
  final String? ref;

  /// Su transferencia quedó anotada. Una imagen que salió por el chat no basta:
  /// puede ser cualquier cosa, y «Hoy» la pregunta (20261231042000).
  final bool isNoted;

  /// Mandó sus productos; si no, sólo dijo el total.
  final bool isDetailed;

  /// Cuántos productos se le habían pedido.
  final int asked;

  /// Lo que sumaba el pedido hecho en su sitio o por correo.
  final int? orderTotal;

  /// Se pidió y no aparece. Puede ser que no quede, o un descuido.
  final List<SupplierQuoteLine> missing;

  /// Viene en menor cantidad.
  final List<SupplierQuoteLine> less;

  /// Aparece y no estaba en el pedido.
  final List<SupplierQuoteLine> extra;

  /// Más caro que la última vez que lo facturó.
  final List<SupplierQuoteLine> raised;

  bool get hasDetail =>
      missing.isNotEmpty ||
      less.isNotEmpty ||
      extra.isNotEmpty ||
      raised.isNotEmpty;

  /// Cuánto menos pide que lo que sumaba el pedido. Negativo si es más.
  int? get under => orderTotal == null ? null : orderTotal! - total;

  /// Algo de lo pedido no viene: hay qué preguntarle.
  bool get hasGap =>
      missing.isNotEmpty ||
      less.isNotEmpty ||
      (!isDetailed && (under ?? 0) > total * 0.01);

  static SupplierQuote? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final supplierId = _text(raw['supplier_id']);
    final at = DateTime.tryParse('${raw['at']}');
    final total = (raw['total'] as num?)?.round();
    if (id == null || supplierId == null || at == null || total == null) {
      return null;
    }
    return SupplierQuote(
      id: id,
      supplierId: supplierId,
      supplier: _text(raw['supplier']) ?? 'El proveedor',
      at: at,
      total: total,
      ref: _text(raw['ref']),
      isNoted: raw['noted'] == true,
      isDetailed: raw['detailed'] == true,
      asked: (raw['asked'] as num?)?.round() ?? 0,
      orderTotal: (raw['order_total'] as num?)?.round(),
      missing: SupplierQuoteLine.listFrom(raw['missing']),
      less: SupplierQuoteLine.listFrom(raw['less']),
      extra: SupplierQuoteLine.listFrom(raw['extra']),
      raised: SupplierQuoteLine.listFrom(raw['raised']),
    );
  }

  static List<SupplierQuote> listFrom(Object? raw) => [
        if (raw is List)
          for (final entry in raw)
            if (fromMap(entry) case final quote?) quote,
      ];
}

/// Una diferencia entre lo pedido y lo cotizado.
@immutable
class SupplierQuoteLine {
  const SupplierQuoteLine({
    required this.name,
    this.quantity = 0,
    this.asked,
    this.was,
    this.now,
  });

  final String name;
  final int quantity;
  final int? asked;

  /// El precio neto de antes y el de ahora.
  final int? was;
  final int? now;

  static List<SupplierQuoteLine> listFrom(Object? raw) => [
        if (raw is List)
          for (final entry in raw)
            if (entry is Map && _text(entry['name']) != null)
              SupplierQuoteLine(
                name: _text(entry['name'])!.replaceAll(RegExp(r'\s+'), ' '),
                quantity: (entry['quantity'] as num?)?.round() ?? 0,
                asked: (entry['asked'] as num?)?.round(),
                was: (entry['was'] as num?)?.round(),
                now: (entry['now'] as num?)?.round(),
              ),
      ];
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}
