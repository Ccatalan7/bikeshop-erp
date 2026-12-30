/// Qué le falta a un pedido por transferencia, con la misma regla de «Hoy»
/// (`online_transfer_waits_internal`). El `status` del pedido no lo dice: nace
/// «confirmed» sin que nadie haya mirado el estante.
enum OnlineOrderWait {
  stock('web_stock', 'Por confirmar'),
  receipt('web_receipt', 'Comprobante por revisar'),
  transfer('web_transfer', 'Esperando transferencia');

  const OnlineOrderWait(this.key, this.label);

  final String key;
  final String label;

  /// El siguiente paso es del taller, no del cliente.
  bool get asksShop => this != transfer;

  static OnlineOrderWait? parse(Object? key) =>
      values.where((wait) => wait.key == key).firstOrNull;
}

/// Una lectura por ficha. Una reserva, una venta y la aprobación del stock
/// son hechos distintos. El servidor entrega esta última y sus faltantes.
class OnlineOrderTransfer {
  const OnlineOrderTransfer({
    required this.active,
    this.confirmedAt,
    this.automatic = false,
    this.notifiedAt,
    this.reservedUntil,
    this.remindedAt,
    this.missing = const [],
    this.shelf = const [],
    this.review = false,
    this.reviewMailId,
    this.phoneToConfirm = false,
    this.bankThrough,
    this.bankCredit,
    this.error,
  });

  final bool active;
  final DateTime? confirmedAt;

  /// Lo confirmó el reloj, sin nadie mirando el estante.
  final bool automatic;
  final DateTime? notifiedAt;

  /// Hasta cuándo se le guarda, y cuándo se le recordó.
  final DateTime? reservedUntil;
  final DateTime? remindedAt;

  /// Lo que falta según el ERP. Con el producto y su stock se puede contar ahí
  /// mismo lo que sí está en el estante.
  final List<({String name, num quantity, String? productId, int? stock})>
      missing;

  /// Cada producto del pedido con lo que el ERP cree tener, mientras nadie lo
  /// confirma: si en el estante hay otra cosa, se corrige ahí mismo.
  final List<({String name, String productId, int stock})> shelf;
  final bool review;
  final String? reviewMailId;

  /// Un celular de relleno, como 1000 1000.
  final bool phoneToConfirm;

  /// Hasta qué día llega la cartola, y qué día trae un abono de este monto que
  /// no es de otra venta. Informa: el pago lo registra una persona o el cruce
  /// con la cartola.
  final DateTime? bankThrough;
  final DateTime? bankCredit;
  final String? error;

  OnlineOrderWait? get wait => !active
      ? null
      : review
          ? OnlineOrderWait.receipt
          : confirmedAt == null
              ? OnlineOrderWait.stock
              : OnlineOrderWait.transfer;

  factory OnlineOrderTransfer.fromJson(Object? raw) {
    if (raw is! Map || raw['active'] is! bool) {
      throw const FormatException('Estado de transferencia incompleto');
    }
    if (raw['active'] != true) return const OnlineOrderTransfer(active: false);
    DateTime? instant(String field) => raw[field] == null
        ? null
        : DateTime.parse(raw[field] as String).toUtc();
    final bank = raw['bank'] as Map? ?? const {};
    DateTime? day(String field) => DateTime.tryParse('${bank[field]}');
    return OnlineOrderTransfer(
      active: true,
      confirmedAt: instant('confirmed_at'),
      automatic: raw['automatic'] == true,
      notifiedAt: instant('notified_at'),
      reservedUntil: instant('reserved_until'),
      remindedAt: instant('reminded_at'),
      missing: [
        for (final item in raw['missing'] as List? ?? const [])
          (
            name: item['name'] as String,
            quantity: item['quantity'] as num,
            productId: item['product_id'] as String?,
            stock: (item['stock'] as num?)?.toInt(),
          ),
      ],
      shelf: [
        for (final item in raw['shelf'] as List? ?? const [])
          (
            name: item['name'] as String,
            productId: item['product_id'] as String,
            stock: (item['stock'] as num).toInt(),
          ),
      ],
      review: raw['review'] == true,
      reviewMailId: raw['review_mail_id'] as String?,
      phoneToConfirm: raw['phone_to_confirm'] == true,
      bankThrough: day('through'),
      bankCredit: day('credit'),
      error: raw['error'] as String?,
    );
  }
}

/// Cómo quedó un pedido al decir que su transferencia no llegó
/// (`online_transfer_not_arrived_v1`).
class OnlineTransferNotArrived {
  const OnlineTransferNotArrived({
    required this.changed,
    this.saleIsOwed = false,
    this.told = const [],
  });

  /// Falso si otra persona ya lo había dicho.
  final bool changed;

  /// El producto ya salió: la venta sigue en pie y se debe.
  final bool saleIsOwed;

  /// Los correos que el cliente alcanzó a recibir desde que se confirmó.
  final List<String> told;

  factory OnlineTransferNotArrived.fromJson(Object? raw) {
    if (raw is! Map || raw['changed'] is! bool) {
      throw const FormatException('Respuesta incompleta');
    }
    return OnlineTransferNotArrived(
      changed: raw['changed'] as bool,
      saleIsOwed: raw['sale'] == 'owed',
      told: [for (final kind in raw['told'] as List? ?? const []) '$kind'],
    );
  }

  static const _mails = {
    'payment_confirmed': 'pago confirmado',
    'processing': 'en preparación',
    'ready_for_pickup': 'listo para retiro',
    'shipped': 'despachado',
    'delivered': 'entregado',
  };

  String describe(String orderNumber) => [
        !changed
            ? '$orderNumber ya esperaba su pago'
            : saleIsOwed
                ? '$orderNumber queda por cobrar'
                : '$orderNumber espera su pago',
        if (told.isNotEmpty)
          'correo ya enviado: ${told.map((kind) => _mails[kind] ?? kind).join(', ')}',
      ].join(' · ');
}
