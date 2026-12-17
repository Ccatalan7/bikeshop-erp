import 'package:flutter/foundation.dart';

// Contar la caja (`cash_count_context_v1`, `record_cash_count_v1` y
// `list_cash_counts_v1`, 20261218008000). La base dice cuánto debería haber y
// qué parece faltar por anotar; aquí se cuenta, se explica y se arma lo que se
// manda. Qué dice la pantalla lo pone `cash_count_copy.dart`.

/// Los billetes y las monedas que circulan en Chile, de mayor a menor.
const List<int> cashPieces = [
  20000,
  10000,
  5000,
  2000,
  1000,
  500,
  100,
  50,
  10,
];

/// Bajo esto la caja cuadra: es el redondeo de los vueltos, que no tienen
/// monedas de menos de $10.
const int cashRounding = 100;

enum CashState {
  even,
  short,
  over;

  static CashState of(int difference) => difference.abs() < cashRounding
      ? CashState.even
      : difference < 0
          ? CashState.short
          : CashState.over;
}

/// Qué explica una parte de la diferencia.
enum CashItemKind {
  /// Un flete que el taller pagó al recibir la caja.
  freight('freight'),

  /// Un cobro que quedó con otro medio de pago.
  saleMethod('sale_method'),

  /// Algo que se compró con plata de la caja.
  purchase('purchase'),

  /// Plata que se le pasó a alguien del taller a cuenta de su sueldo.
  wage('wage'),

  /// Efectivo que alguien se llevó para depositarlo.
  deposit('deposit');

  const CashItemKind(this.code);

  final String code;

  static CashItemKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// De qué fue una compra chica. La base la lleva a su cuenta
/// (`cash_purchase_account_internal`).
enum CashPurchaseCategory {
  supplies('supplies', 'Insumos'),
  part('part', 'Repuesto'),
  cleaning('cleaning', 'Aseo y oficina'),
  meal('meal', 'Comida'),
  other('other', 'Otra');

  const CashPurchaseCategory(this.code, this.label);

  final String code;
  final String label;

  static CashPurchaseCategory? fromCode(Object? code) {
    for (final category in values) {
      if (category.code == code) return category;
    }
    return null;
  }
}

/// Una cosa que se anota junto con el conteo. Hasta que se guarda vive sólo en
/// la pantalla: quitarla es deshacerla.
@immutable
class CashItem {
  const CashItem({
    required this.key,
    required this.kind,
    required this.amount,
    required this.title,
    this.detail,
    this.freightOrder,
    this.paymentId,
    this.methodId,
    this.employeeId,
    this.category,
  });

  /// Cuál es, dentro de este conteo. La de una pista es la misma de la pista.
  final String key;
  final CashItemKind kind;

  /// Cuánto cambia lo que debería haber: negativo si salió de la caja.
  final int amount;

  /// Qué se compró, a quién se le pasó, quién se lo llevó.
  final String title;
  final String? detail;
  final String? freightOrder;
  final String? paymentId;

  /// El medio de verdad de un cobro. Nulo es efectivo.
  final String? methodId;
  final String? employeeId;
  final CashPurchaseCategory? category;

  /// Lo que recibe `record_cash_count_v1`.
  Map<String, Object?> toCommand() => {
        'kind': kind.code,
        // Vuelve en la respuesta si no se pudo anotar.
        'title': title,
        ...switch (kind) {
          CashItemKind.freight => {'freight_order': freightOrder},
          CashItemKind.saleMethod => {
              'payment_id': paymentId,
              'method_id': methodId,
            },
          CashItemKind.purchase => {
              'amount': -amount,
              'what': title,
              'category': (category ?? CashPurchaseCategory.other).code,
            },
          CashItemKind.wage => {
              'amount': -amount,
              'employee_id': employeeId,
            },
          CashItemKind.deposit => {'amount': -amount, 'what': detail},
        },
      };

  Map<String, Object?> toJson() => {
        'key': key,
        'kind': kind.code,
        'amount': amount,
        'title': title,
        if (detail != null) 'detail': detail,
        if (freightOrder != null) 'freight_order': freightOrder,
        if (paymentId != null) 'payment_id': paymentId,
        if (methodId != null) 'method_id': methodId,
        if (employeeId != null) 'employee_id': employeeId,
        if (category != null) 'category': category!.code,
      };

  static CashItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final kind = CashItemKind.fromCode(raw['kind']);
    final amount = _integer(raw['amount']);
    final title = _text(raw['title']);
    if (key == null || kind == null || amount == null || title == null) {
      return null;
    }
    return CashItem(
      key: key,
      kind: kind,
      amount: amount,
      title: title,
      detail: _text(raw['detail']),
      freightOrder: _text(raw['freight_order']),
      paymentId: _text(raw['payment_id']),
      methodId: _text(raw['method_id']),
      employeeId: _text(raw['employee_id']),
      category: CashPurchaseCategory.fromCode(raw['category']),
    );
  }
}

enum CashHintKind {
  freight('freight'),

  /// Quedó en efectivo y ese monto llegó por transferencia.
  saleTransferred('sale_transferred'),

  /// Se entregó y quedó debiendo.
  owes('owes');

  const CashHintKind(this.code);

  final String code;

  static CashHintKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Algo que parece faltar por anotar, con su prueba.
@immutable
class CashHint {
  const CashHint({
    required this.key,
    required this.kind,
    required this.amount,
    this.at,
    this.freightOrder,
    this.carrier,
    this.supplier,
    this.receivedBy,
    this.paymentId,
    this.invoiceId,
    this.number,
    this.customer,
    this.jobId,
    this.jobNumber,
  });

  final String key;
  final CashHintKind kind;

  /// Cuánto cambiaría lo que debería haber.
  final int amount;
  final DateTime? at;
  final String? freightOrder;
  final String? carrier;
  final String? supplier;
  final String? receivedBy;
  final String? paymentId;
  final String? invoiceId;
  final String? number;
  final String? customer;
  final String? jobId;
  final String? jobNumber;

  static CashHint? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final kind = CashHintKind.fromCode(raw['kind']);
    final amount = _integer(raw['amount']);
    if (key == null || kind == null || amount == null || amount == 0) {
      return null;
    }
    return CashHint(
      key: key,
      kind: kind,
      amount: amount,
      at: _instant(raw['at']),
      freightOrder: _text(raw['freight_order']),
      carrier: _text(raw['carrier']),
      supplier: _text(raw['supplier']),
      receivedBy: _text(raw['received_by']),
      paymentId: _text(raw['payment_id']),
      invoiceId: _text(raw['invoice_id']),
      number: _text(raw['number']),
      customer: _text(raw['customer']),
      jobId: _text(raw['job_id']),
      jobNumber: _text(raw['job_number']),
    );
  }
}

/// Una entrada o salida de la caja que ya está anotada.
@immutable
class CashMovement {
  const CashMovement({
    required this.id,
    required this.amount,
    required this.title,
    this.kind = 'other',
    this.day,
    this.at,
    this.detail,
    this.paymentId,
    this.invoiceId,
    this.expenseId,
  });

  final String id;
  final int amount;
  final String title;
  final String kind;

  /// El día al que pertenece, sin hora.
  final DateTime? day;

  /// Cuándo se anotó.
  final DateTime? at;
  final String? detail;
  final String? paymentId;
  final String? invoiceId;
  final String? expenseId;

  static CashMovement? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['entry_id']);
    final amount = _integer(raw['amount']);
    final title = _text(raw['title']);
    if (id == null || amount == null || title == null) return null;
    return CashMovement(
      id: id,
      amount: amount,
      title: title,
      kind: _text(raw['kind']) ?? 'other',
      day: DateTime.tryParse(_text(raw['date']) ?? ''),
      at: _instant(raw['at']),
      detail: _text(raw['detail']),
      paymentId: _text(raw['payment_id']),
      invoiceId: _text(raw['invoice_id']),
      expenseId: _text(raw['expense_id']),
    );
  }
}

/// Un cobro que se puede corregir: en efectivo si falta, con otro medio si
/// sobra.
@immutable
class CashPayment {
  const CashPayment({
    required this.id,
    required this.amount,
    required this.title,
    this.detail,
    this.method,
    this.day,
    this.at,
  });

  final String id;
  final int amount;
  final String title;
  final String? detail;

  /// Cómo quedó. Nulo es efectivo.
  final String? method;
  final DateTime? day;
  final DateTime? at;

  static CashPayment? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['payment_id']);
    final amount = _integer(raw['amount']);
    if (id == null || amount == null || amount <= 0) return null;
    return CashPayment(
      id: id,
      amount: amount,
      title: _text(raw['title']) ?? 'Venta de mesón',
      detail: _text(raw['detail']),
      method: _text(raw['method']),
      at: _instant(raw['at']),
    );
  }
}

@immutable
class CashMethod {
  const CashMethod({required this.id, required this.code, required this.name});

  final String id;
  final String code;
  final String name;
}

@immutable
class CashWorker {
  const CashWorker({required this.id, required this.name});

  final String id;
  final String name;
}

/// Lo que quedó de una cosa que se anotó al contar.
@immutable
class CashRecorded {
  const CashRecorded({
    required this.title,
    required this.ok,
    this.kind,
    this.amount,
    this.detail,
    this.number,
    this.expenseId,
    this.invoiceId,
    this.late = false,
  });

  final String title;

  /// Quedó anotada. Si no, el conteo se guardó igual y esto quedó afuera.
  final bool ok;
  final CashItemKind? kind;
  final int? amount;
  final String? detail;
  final String? number;
  final String? expenseId;
  final String? invoiceId;

  /// Se anotó después de contar.
  final bool late;

  static CashRecorded? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final kind = CashItemKind.fromCode(raw['kind']);
    return CashRecorded(
      title: _text(raw['title']) ?? 'Sin nombre',
      ok: raw['ok'] == true,
      kind: kind,
      amount: _integer(raw['amount']),
      detail: _text(raw['detail']),
      number: _text(raw['number']),
      expenseId: _text(raw['expense_id']),
      invoiceId: _text(raw['invoice_id']),
      late: raw['late'] == true,
    );
  }
}

/// Un conteo guardado.
@immutable
class CashCount {
  const CashCount({
    required this.id,
    required this.at,
    required this.counted,
    required this.expected,
    required this.difference,
    this.by,
    this.note,
    this.pieces = const {},
    this.items = const [],
    this.fromChat = false,
    this.key,
    this.replayed = false,
  });

  final String id;
  final DateTime at;
  final int counted;
  final int expected;

  /// Lo contado menos lo que debería haber.
  final int difference;
  final String? by;
  final String? note;

  /// Cuántos de cada billete y moneda. Vacío si se escribió sólo el total.
  final Map<int, int> pieces;
  final List<CashRecorded> items;

  /// Dicho por mensaje, de antes de que existiera esta pantalla.
  final bool fromChat;

  /// Con qué identidad se mandó: el equipo reconoce el suyo aunque no le haya
  /// llegado la respuesta.
  final String? key;

  /// Es lo que guardó un envío anterior con la misma identidad.
  final bool replayed;

  CashState get state => CashState.of(difference);

  List<CashRecorded> get failed => [
        for (final item in items)
          if (!item.ok) item,
      ];

  static CashCount? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final at = _instant(raw['at']);
    final counted = _integer(raw['counted']);
    final expected = _integer(raw['expected']);
    if (id == null || at == null || counted == null || expected == null) {
      return null;
    }
    final pieces = raw['denominations'];
    return CashCount(
      id: id,
      at: at,
      counted: counted,
      expected: expected,
      difference: _integer(raw['difference']) ?? counted - expected,
      by: _text(raw['by']),
      note: _text(raw['note']),
      pieces: {
        if (pieces is Map)
          for (final entry in pieces.entries)
            if (int.tryParse('${entry.key}') case final piece?)
              piece: _integer(entry.value) ?? 0,
      },
      items: [
        if (raw['items'] case final List list)
          for (final entry in list)
            if (CashRecorded.fromMap(entry) case final item?) item,
      ],
      fromChat: raw['source'] == 'chat',
      key: _text(raw['key']),
      replayed: raw['replayed'] == true,
    );
  }
}

/// Lo que hace falta para contar: cuánto debería haber y qué puede faltar.
@immutable
class CashCountContext {
  const CashCountContext({
    required this.expected,
    this.since,
    this.earlier = 0,
    this.replaces,
    this.last,
    this.canPayWages = false,
    this.movements = const [],
    this.hints = const [],
    this.otherPayments = const [],
    this.methods = const [],
    this.workers = const [],
  });

  final int expected;

  /// El conteo con que se compara.
  final DateTime? since;

  /// Lo que cambió de antes de ese conteo: un cobro corregido, un gasto
  /// borrado.
  final int earlier;

  /// El conteo que éste corrige: hace menos de dos horas que se contó.
  final String? replaces;
  final CashCount? last;
  final bool canPayWages;
  final List<CashMovement> movements;
  final List<CashHint> hints;

  /// Cobros con otro medio que el banco no ha mostrado.
  final List<CashPayment> otherPayments;
  final List<CashMethod> methods;
  final List<CashWorker> workers;

  /// Los cobros que entraron en efectivo, por si uno no lo fue.
  List<CashPayment> get cashPayments => [
        for (final move in movements)
          if (move.paymentId case final String id)
            if (move.amount > 0)
              CashPayment(
                id: id,
                amount: move.amount,
                title: move.title,
                detail: move.detail,
                day: move.day,
                at: move.at,
              ),
      ];

  static CashCountContext? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final expected = _integer(raw['expected']);
    if (expected == null) return null;
    List<T> list<T>(Object? value, T? Function(Object?) read) => [
          if (value is List)
            for (final entry in value)
              if (read(entry) case final T item) item,
        ];
    return CashCountContext(
      expected: expected,
      since: _instant(raw['since']),
      earlier: _integer(raw['earlier']) ?? 0,
      replaces: _text(raw['replaces']),
      last: CashCount.fromMap(raw['last']),
      canPayWages: raw['can_wage'] == true,
      movements: list(raw['movements'], CashMovement.fromMap),
      hints: list(raw['hints'], CashHint.fromMap),
      otherPayments: list(raw['other_payments'], CashPayment.fromMap),
      methods: list(raw['methods'], (entry) {
        if (entry is! Map) return null;
        final id = _text(entry['id']);
        final name = _text(entry['name']);
        return id == null || name == null
            ? null
            : CashMethod(id: id, code: _text(entry['code']) ?? '', name: name);
      }),
      workers: list(raw['workers'], (entry) {
        if (entry is! Map) return null;
        final id = _text(entry['id']);
        final name = _text(entry['name']);
        return id == null || name == null
            ? null
            : CashWorker(id: id, name: name);
      }),
    );
  }
}

/// La caja para quien manda: cuánto hay y cada vez que se contó.
@immutable
class CashHistory {
  const CashHistory({
    required this.expected,
    this.handed = 0,
    this.handedSince,
    this.freights = const [],
    this.total = 0,
    this.counts = const [],
  });

  /// Lo que hay según lo último contado y lo anotado después.
  final int expected;

  /// Lo que alguien se llevó para depositar y el banco no ha mostrado.
  final int handed;

  /// Desde qué día, sin hora.
  final DateTime? handedSince;

  /// Los fletes que el taller pagó al recibir y nadie anotó: mientras estén
  /// aquí, [expected] dice de más.
  final List<CashHint> freights;
  final int total;

  /// Del más nuevo al más antiguo.
  final List<CashCount> counts;

  CashCount? get last => counts.firstOrNull;

  /// Cuánto se ha movido desde el último conteo.
  int get moved => last == null ? 0 : expected - last!.counted;

  static CashHistory? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final expected = _integer(raw['expected']);
    if (expected == null) return null;
    return CashHistory(
      expected: expected,
      handed: _integer(raw['handed']) ?? 0,
      handedSince: DateTime.tryParse(_text(raw['handed_since']) ?? ''),
      freights: [
        if (raw['freights'] case final List list)
          for (final entry in list)
            if (CashHint.fromMap(entry) case final hint?)
              if (hint.freightOrder != null) hint,
      ],
      total: _integer(raw['total']) ?? 0,
      counts: [
        if (raw['counts'] case final List list)
          for (final entry in list)
            if (CashCount.fromMap(entry) case final count?) count,
      ],
    );
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

int? _integer(Object? value) =>
    value is num ? value.round() : num.tryParse('${value ?? ''}')?.round();

DateTime? _instant(Object? value) =>
    DateTime.tryParse(_text(value) ?? '')?.toUtc();
