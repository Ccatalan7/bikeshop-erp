import 'package:flutter/foundation.dart';

// El repuesto que espera cada trabajo (`job_parts_v1`, 20261218030000). Todo lo
// calcula la base: qué lleva el trabajo, qué no hay y qué pedido lo trae. Cómo se
// lee lo arma `job_parts_copy.dart`.

/// En qué va un repuesto.
enum JobPartStep {
  /// No hay, y nadie lo ha pedido.
  missing('missing'),
  ordered('ordered'),

  /// El proveedor ya lo despachó.
  coming('coming'),

  /// La caja está en el taller y falta ingresarla.
  arrived('arrived'),

  /// Está en el taller, listo para ponerlo.
  here('here');

  const JobPartStep(this.code);

  final String code;

  static JobPartStep fromCode(Object? code) => values.firstWhere(
        (step) => step.code == code,
        orElse: () => JobPartStep.missing,
      );
}

/// El pedido que trae un repuesto.
@immutable
class JobPartOrder {
  const JobPartOrder({
    required this.askedAt,
    this.id,
    this.ref,
    this.supplierId,
    this.supplier,
    this.shippedAt,
    this.arrivedAt,
    this.carrier,
    this.freight,
    this.purchaseId,
    this.byPerson = false,
    this.on,
    this.latest,
    this.lateDays = 0,
    this.units = 0,
    this.sharedWith = const [],
  });

  /// Nulo si se pidió por mensaje o por fuera y el pedido todavía no aparece.
  final String? id;
  final String? ref;
  final String? supplierId;
  final String? supplier;
  final DateTime askedAt;
  final DateTime? shippedAt;
  final DateTime? arrivedAt;
  final String? carrier;

  /// El número con que se busca en el transporte.
  final String? freight;

  /// La compra, si ya está en el ERP.
  final String? purchaseId;

  /// Lo dijo una persona: el ERP no lo ha visto.
  final bool byPerson;

  /// El día en que debiera llegar, y el más tarde que ha demorado ese proveedor.
  final DateTime? on;
  final DateTime? latest;
  final int lateDays;

  /// Cuántas vienen en ese pedido, y quién más espera una.
  final int units;
  final List<String> sharedWith;

  static JobPartOrder? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final askedAt = _instant(raw['asked_at']);
    if (askedAt == null) return null;
    return JobPartOrder(
      id: _text(raw['id']),
      ref: _text(raw['ref']),
      supplierId: _text(raw['supplier_id']),
      supplier: _text(raw['supplier']),
      askedAt: askedAt,
      shippedAt: _instant(raw['shipped_at']),
      arrivedAt: _instant(raw['arrived_at']),
      carrier: _text(raw['carrier']),
      freight: _text(raw['freight']),
      purchaseId: _text(raw['purchase_id']),
      byPerson: raw['by_person'] == true,
      on: _instant(raw['on']),
      latest: _instant(raw['latest']),
      lateDays: _number(raw['late_days'])?.round() ?? 0,
      units: _number(raw['units'])?.round() ?? 0,
      sharedWith: [
        if (raw['for'] case final List list)
          for (final who in list)
            if (_text(who) case final who?) who,
      ],
    );
  }
}

/// La última vez que se compró: a quién, a cuánto y cuánto demora.
@immutable
class JobPartBuy {
  const JobPartBuy({
    required this.supplierId,
    required this.supplier,
    this.cost = 0,
    this.fastest,
    this.slowest,
    this.ali,
  });

  final String supplierId;
  final String supplier;

  /// Neto.
  final double cost;

  /// Su publicación de AliExpress, como viene de la base: la lee el carro.
  final Map<Object?, Object?>? ali;

  /// En días.
  final int? fastest;
  final int? slowest;

  static JobPartBuy? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final supplierId = _text(raw['supplier_id']);
    final supplier = _text(raw['supplier']);
    if (supplierId == null || supplier == null) return null;
    return JobPartBuy(
      supplierId: supplierId,
      supplier: supplier,
      cost: _number(raw['cost']) ?? 0,
      fastest: _number(raw['fastest'])?.round(),
      slowest: _number(raw['slowest'])?.round(),
      ali: raw['ali'] is Map ? raw['ali'] as Map : null,
    );
  }
}

/// Se le compraba a [supplier], que dejó de traer esa marca.
typedef JobPartLeft = ({String supplier, String brand});

JobPartLeft? _left(Object? raw) {
  if (raw is! Map) return null;
  final supplier = _text(raw['supplier']);
  final brand = _text(raw['brand']);
  return supplier == null || brand == null
      ? null
      : (supplier: supplier, brand: brand);
}

/// El taller le contó al cliente que ya lo pidió, y nadie lo ha confirmado
/// (20261231710000). Lo leyó Claude en el chat; lo anota una persona.
@immutable
class JobPartHeard {
  const JobPartHeard({
    required this.id,
    required this.text,
    this.on,
    this.supplierId,
    this.supplier,
    this.by,
    this.at,
    this.conversationId,
  });

  /// La propuesta que lo trae: dos repuestos del mismo mensaje llevan la misma.
  final String id;

  /// Lo que se escribió, tal cual.
  final String text;

  /// El día que se dijo que llega.
  final DateTime? on;
  final String? supplierId;
  final String? supplier;

  /// Quién del taller lo escribió, y cuándo.
  final String? by;
  final DateTime? at;
  final String? conversationId;

  static JobPartHeard? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final text = _text(raw['text']);
    if (id == null || text == null) return null;
    return JobPartHeard(
      id: id,
      text: text,
      on: _instant(raw['on']),
      supplierId: _text(raw['supplier_id']),
      supplier: _text(raw['supplier']),
      by: _text(raw['by']),
      at: _instant(raw['at']),
      conversationId: _text(raw['conversation_id']),
    );
  }
}

/// Un repuesto que espera un trabajo.
@immutable
class JobPart {
  const JobPart({
    required this.id,
    required this.name,
    required this.step,
    required this.since,
    this.short,
    this.spoken,
    this.quantity = 1,
    this.productId,
    this.sku,
    this.imageUrl,
    this.instead,
    this.order,
    this.buy,
    this.left,
    this.heard,
    this.hereAt,
    this.said = false,
    this.byHand = false,
  });

  final String id;
  final String name;

  /// Cómo se le dice a la pieza, `volante`, y con su artículo, `el volante`. Nulos
  /// si el nombre es una marca o un código.
  final String? short;
  final String? spoken;
  final double quantity;
  final JobPartStep step;

  /// Desde cuándo falta.
  final DateTime since;

  /// Nulo si se anotó algo que no está en el catálogo.
  final String? productId;
  final String? sku;
  final String? imageUrl;

  /// La otra marca que viene, cuando sirve para lo mismo.
  final String? instead;
  final JobPartOrder? order;
  final JobPartBuy? buy;

  /// Por qué no hay a quién pedírselo.
  final JobPartLeft? left;

  /// Falta, pero el taller dijo por chat que ya lo pidió.
  final JobPartHeard? heard;
  final DateTime? hereAt;

  /// Que ya está aquí lo dijo una persona, no el stock.
  final bool said;

  /// Lo anotó una persona; lo demás lo ve el ERP en las líneas del trabajo.
  final bool byHand;

  bool get isWaiting => step != JobPartStep.here;

  /// Lo que cabe en la tarjeta de estado: `Volante`.
  String get label {
    final short = this.short ?? 'repuesto';
    return short[0].toUpperCase() + short.substring(1);
  }

  static JobPart? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    final since = _instant(raw['since']);
    if (id == null || name == null || since == null) return null;
    final product = raw['product'];
    return JobPart(
      id: id,
      name: name,
      short: _text(raw['short']),
      spoken: _text(raw['spoken']),
      quantity: _number(raw['quantity']) ?? 1,
      step: JobPartStep.fromCode(raw['step']),
      since: since,
      productId: product is Map ? _text(product['id']) : null,
      sku: product is Map ? _text(product['sku']) : null,
      imageUrl: product is Map ? _text(product['image']) : null,
      instead: _text(raw['instead']),
      order: JobPartOrder.fromMap(raw['order']),
      buy: JobPartBuy.fromMap(raw['buy']),
      left: _left(raw['left']),
      heard: JobPartHeard.fromMap(raw['heard']),
      hereAt: _instant(raw['here_at']),
      said: raw['said'] == true,
      byHand: raw['by_hand'] == true,
    );
  }
}

/// Un producto que lleva el trabajo, para decir cuál falta.
@immutable
class JobPartCandidate {
  const JobPartCandidate({
    required this.productId,
    required this.name,
    this.imageUrl,
    this.quantity = 1,
    this.stock = 0,
  });

  final String productId;
  final String name;
  final String? imageUrl;
  final double quantity;

  /// Cuántos cree el ERP que hay.
  final int stock;

  static JobPartCandidate? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    if (id == null || name == null) return null;
    return JobPartCandidate(
      productId: id,
      name: name,
      imageUrl: _text(raw['image']),
      quantity: _number(raw['quantity']) ?? 1,
      stock: _number(raw['stock'])?.round() ?? 0,
    );
  }
}

/// Lo último que se le dijo al cliente, si el mensaje salió.
@immutable
class JobPartsTold {
  const JobPartsTold({required this.at, required this.on});

  final DateTime at;

  /// A más tardar ese día.
  final DateTime on;

  static JobPartsTold? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final at = _instant(raw['at']);
    final on = _instant(raw['on']);
    return at == null || on == null ? null : JobPartsTold(at: at, on: on);
  }
}

/// Los repuestos de un trabajo.
@immutable
class JobParts {
  const JobParts({
    required this.jobId,
    required this.parts,
    this.number,
    this.who,
    this.customerId,
    this.bike,
    this.told,
    this.unknown = false,
    this.since,
    this.lines = const [],
  });

  final String jobId;
  final String? number;

  /// El nombre del cliente, sin apellido.
  final String? who;

  /// Nulo si no dejó un celular: no se le puede escribir.
  final String? customerId;

  /// Marca y modelo.
  final String? bike;
  final JobPartsTold? told;

  /// En orden: primero lo que está más atrás.
  final List<JobPart> parts;

  /// Está en REPUESTOS y nadie dijo cuál espera.
  final bool unknown;

  /// Desde cuándo está en REPUESTOS.
  final DateTime? since;

  /// Lo que lleva el trabajo, cuando nadie ha dicho qué espera.
  final List<JobPartCandidate> lines;

  Iterable<JobPart> get waiting => parts.where((part) => part.isWaiting);

  bool get isWaiting => unknown || waiting.isNotEmpty;

  /// La fecha que se le puede prometer al cliente: cuando todo lo que falta ya
  /// viene, la más tarde. Nulo si algo falta pedir o no se sabe cuándo llega.
  DateTime? get promise {
    DateTime? last;
    for (final part in waiting) {
      final day = part.order?.latest;
      if (day == null || part.step == JobPartStep.arrived) return null;
      if (last == null || day.isAfter(last)) last = day;
    }
    return last;
  }

  static JobParts? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final jobId = _text(raw['job_id']);
    if (jobId == null) return null;
    return JobParts(
      jobId: jobId,
      number: _text(raw['number']),
      who: _text(raw['who']),
      customerId: _text(raw['reach']),
      bike: _text(raw['bike']),
      told: JobPartsTold.fromMap(raw['told']),
      unknown: raw['unknown'] == true,
      since: _instant(raw['since']),
      lines: [
        if (raw['lines'] case final List list)
          for (final entry in list)
            if (JobPartCandidate.fromMap(entry) case final line?) line,
      ],
      parts: [
        if (raw['parts'] case final List list)
          for (final entry in list)
            if (JobPart.fromMap(entry) case final part?) part,
      ],
    );
  }
}

/// Lo que una persona dice de un repuesto (`job_part_decide_v1`).
enum JobPartDecision {
  /// Ya está en el taller.
  here('here'),

  /// Ya se pidió, por fuera del ERP.
  ordered('ordered'),

  /// No viene en ese pedido.
  notThere('not_there'),

  /// Ya no hace falta.
  drop('drop'),

  /// Deshace lo que dijo una persona.
  back('back');

  const JobPartDecision(this.code);

  final String code;
}

/// Varios nombres del catálogo traen un salto de línea adentro.
String? _text(Object? raw) {
  final text = raw?.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  return text == null || text.isEmpty ? null : text;
}

DateTime? _instant(Object? raw) => DateTime.tryParse(raw?.toString() ?? '');

double? _number(Object? raw) => switch (raw) {
      num() => raw.toDouble(),
      String() => double.tryParse(raw),
      _ => null,
    };
