/// Una lectura por ficha. Una reserva, una venta y la aprobación del stock
/// son hechos distintos. El servidor entrega esta última y sus faltantes.
class OnlineOrderTransfer {
  const OnlineOrderTransfer({
    required this.active,
    this.confirmedAt,
    this.notifiedAt,
    this.missing = const [],
    this.review = false,
    this.reviewMailId,
    this.error,
  });

  final bool active;
  final DateTime? confirmedAt;
  final DateTime? notifiedAt;

  /// Lo que falta según el ERP. Con el producto y su stock se puede contar ahí
  /// mismo lo que sí está en el estante.
  final List<({String name, num quantity, String? productId, int? stock})>
      missing;
  final bool review;
  final String? reviewMailId;
  final String? error;

  factory OnlineOrderTransfer.fromJson(Object? raw) {
    if (raw is! Map || raw['active'] is! bool) {
      throw const FormatException('Estado de transferencia incompleto');
    }
    if (raw['active'] != true) return const OnlineOrderTransfer(active: false);
    DateTime? instant(String field) => raw[field] == null
        ? null
        : DateTime.parse(raw[field] as String).toUtc();
    return OnlineOrderTransfer(
      active: true,
      confirmedAt: instant('confirmed_at'),
      notifiedAt: instant('notified_at'),
      missing: [
        for (final item in raw['missing'] as List? ?? const [])
          (
            name: item['name'] as String,
            quantity: item['quantity'] as num,
            productId: item['product_id'] as String?,
            stock: (item['stock'] as num?)?.toInt(),
          ),
      ],
      review: raw['review'] == true,
      reviewMailId: raw['review_mail_id'] as String?,
      error: raw['error'] as String?,
    );
  }
}
