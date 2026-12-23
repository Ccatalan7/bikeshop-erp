// Ajustar un presupuesto cuando el cliente duda (`job_quote_adjust_v1`,
// `adjust_job_quote_v1`, 20261217180000): qué líneas quedan, qué espera, con qué
// repuesto se hace y qué mensaje le llega. El mensaje lo escribe siempre la
// base; la pantalla sólo suma.

/// Un lado de una línea que viene de a dos: los frenos, las ruedas, las
/// manillas.
enum JobQuoteSide {
  front('front', 'Sólo adelante'),
  rear('rear', 'Sólo atrás'),
  left('left', 'Sólo izquierda'),
  right('right', 'Sólo derecha');

  const JobQuoteSide(this.code, this.onlyLabel);

  final String code;

  /// Cómo se dice cuando queda sólo ese lado.
  final String onlyLabel;

  static JobQuoteSide? fromCode(Object? code) {
    for (final side in values) {
      if (side.code == code) return side;
    }
    return null;
  }
}

/// Un repuesto de la bodega con que se hace lo mismo que con el de la línea
/// (20261223120000).
class JobQuotePart {
  const JobQuotePart({
    required this.productId,
    required this.name,
    required this.price,
    this.brand,
    this.stock,
  });

  final String productId;
  final String name;
  final String? brand;

  /// Lo que costaría cada uno en esa línea: si en ella se cobra ponerlo, va
  /// incluido.
  final double price;
  final int? stock;

  /// `Shimano`; sin marca, el nombre del producto.
  String get label => brand ?? name;

  static JobQuotePart? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['product_id']);
    final name = _text(raw['name']);
    final price = _amount(raw['price']);
    if (id == null || name == null || price == null) return null;
    return JobQuotePart(
      productId: id,
      name: name,
      price: price,
      brand: _text(raw['brand']),
      stock: _amount(raw['stock'])?.toInt(),
    );
  }
}

/// Una línea del presupuesto, como se conversa: «Patines de freno», y no lo
/// que dice la caja.
class JobQuoteAdjustLine {
  const JobQuoteAdjustLine({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.amount,
    this.sides = const [],
    this.side,
    this.reason,
    this.sideReasons = const {},
    this.safety = false,
    this.cleaning = false,
    this.kind,
    this.place,
    this.partName,
    this.partBrand,
    this.others = const [],
  });

  final String id;
  final String name;
  final double quantity;
  final double unitPrice;
  final double amount;

  /// Los dos lados, si viene de a dos; vacío si es una sola cosa.
  final List<JobQuoteSide> sides;

  /// `rueda trasera`, cuando es de un solo lado.
  final String? side;

  /// Lo que marcó el diagnóstico: `Gastados`.
  final String? reason;
  final Map<JobQuoteSide, String> sideReasons;

  /// Andar sin hacerlo es peligroso.
  final bool safety;

  /// Una limpieza «× 3» es una limpieza más larga, no tres.
  final bool cleaning;

  /// Desde qué presupuesto va: `essential`, `recommended` o `complete`.
  final String? kind;

  /// En qué lugar entra cuando no alcanza para todo.
  final int? place;

  /// El repuesto que trae, y con qué otros se hace lo mismo a otro precio.
  /// Sin otros no hay nada que elegir.
  final String? partName;
  final String? partBrand;
  final List<JobQuotePart> others;

  bool get hasSides => sides.length == 2;

  /// Se puede elegir algo en ella, además de dejarla o sacarla.
  bool get hasChoices => hasSides || others.isNotEmpty;

  String get partLabel => partBrand ?? partName ?? name;

  JobQuoteSide otherSide(JobQuoteSide side) =>
      sides.firstWhere((one) => one != side, orElse: () => side);

  static JobQuoteAdjustLine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    if (id == null || name == null) return null;
    final part = raw['part'] is Map ? raw['part'] as Map : null;
    final sideReasons = <JobQuoteSide, String>{};
    if (raw['side_reasons'] case final Map<Object?, Object?> byside) {
      for (final MapEntry(:key, :value) in byside.entries) {
        final side = JobQuoteSide.fromCode(key);
        final reason = _text(value);
        if (side != null && reason != null) sideReasons[side] = reason;
      }
    }
    return JobQuoteAdjustLine(
      id: id,
      name: name,
      quantity: _amount(raw['quantity']) ?? 1,
      unitPrice: _amount(raw['unit_price']) ?? 0,
      amount: _amount(raw['amount']) ?? 0,
      sides: [
        for (final side
            in raw['sides'] is List ? raw['sides'] as List : const [])
          if (JobQuoteSide.fromCode(side) case final known?) known,
      ],
      side: _text(raw['side']),
      reason: _text(raw['reason']),
      sideReasons: sideReasons,
      safety: raw['safety'] == true,
      cleaning: raw['cleaning'] == true,
      kind: _text(raw['kind']),
      place: _amount(raw['place'])?.toInt(),
      partName: _text(part?['name']),
      partBrand: _text(part?['brand']),
      others: [
        for (final one
            in part?['others'] is List ? part!['others'] as List : const [])
          if (JobQuotePart.fromMap(one) case final other?) other,
      ],
    );
  }
}

/// Lo que cambia del presupuesto: cada línea que queda para después, entera o
/// de un lado, y cada una que se hace con otro repuesto.
class JobQuoteOut {
  const JobQuoteOut([this._out = const {}, this.parts = const {}]);

  /// Esas líneas, enteras.
  JobQuoteOut.lines(Iterable<String> ids, {this.parts = const {}})
      : _out = {for (final id in ids) id: null};

  /// Por línea, el lado que sale; nulo si sale entera.
  final Map<String, JobQuoteSide?> _out;

  /// Por línea, el repuesto que entra en vez del que trae.
  final Map<String, JobQuotePart> parts;

  bool get isEmpty => _out.isEmpty && parts.isEmpty;
  bool get isNotEmpty => !isEmpty;

  /// Salió entera.
  bool isOff(JobQuoteAdjustLine line) =>
      _out.containsKey(line.id) && _out[line.id] == null;

  /// El lado que salió, si quedó el otro.
  JobQuoteSide? sideOut(JobQuoteAdjustLine line) => _out[line.id];

  /// El lado que quedó, si salió el otro.
  JobQuoteSide? onlySide(JobQuoteAdjustLine line) => switch (_out[line.id]) {
        final side? => line.otherSide(side),
        null => null,
      };

  JobQuoteOut withAll(JobQuoteAdjustLine line) =>
      JobQuoteOut({..._out}..remove(line.id), parts);

  JobQuoteOut without(JobQuoteAdjustLine line) =>
      JobQuoteOut({..._out, line.id: null}, parts);

  JobQuoteOut withOnly(JobQuoteAdjustLine line, JobQuoteSide side) =>
      line.hasSides && line.sides.contains(side)
          ? JobQuoteOut({..._out, line.id: line.otherSide(side)}, parts)
          : this;

  /// Con otro repuesto; nulo, el que trae.
  JobQuoteOut withPart(JobQuoteAdjustLine line, JobQuotePart? part) =>
      withParts({
        for (final MapEntry(:key, :value) in parts.entries)
          if (key != line.id) key: value,
        if (part != null) line.id: part,
      });

  /// Lo mismo para después, hecho con [parts].
  JobQuoteOut withParts(Map<String, JobQuotePart> parts) =>
      JobQuoteOut(_out, parts);

  /// Deja lo mismo para después, se haga con el repuesto que se haga.
  bool leavesSame(JobQuoteOut other) =>
      withParts(const {}) == other.withParts(const {});

  /// Lo que sigue valiendo cuando las líneas se vuelven a leer.
  JobQuoteOut keeping(Iterable<JobQuoteAdjustLine> lines) {
    final known = {for (final line in lines) line.id: line};
    return JobQuoteOut({
      for (final MapEntry(:key, :value) in _out.entries)
        if (known[key] case final line?)
          if (value == null || line.sides.contains(value)) key: value,
    }, {
      for (final MapEntry(:key, :value) in parts.entries)
        for (final other in known[key]?.others ?? const <JobQuotePart>[])
          if (other.productId == value.productId) key: other,
    });
  }

  double priceOf(JobQuoteAdjustLine line) =>
      parts[line.id]?.price ?? line.unitPrice;

  /// La línea entera, con el repuesto que lleva.
  double amountOf(JobQuoteAdjustLine line) => switch (parts[line.id]) {
        final part? => (part.price * line.quantity).roundToDouble(),
        null => line.amount,
      };

  double goneOf(JobQuoteAdjustLine line) => !_out.containsKey(line.id)
      ? 0
      : _out[line.id] == null
          ? amountOf(line)
          : priceOf(line);

  double leftOf(JobQuoteAdjustLine line) => amountOf(line) - goneOf(line);

  bool _isOffId(String id) => _out.containsKey(id) && _out[id] == null;

  /// Como lo pide la base: `[{"id": …, "side": "front"}, {"id": …, "to": …}]`,
  /// siempre en el mismo orden. A lo que sale entero no se le cambia el
  /// repuesto.
  List<Map<String, String>> toJson() => [
        for (final id in _out.keys.toList()..sort())
          {
            'id': id,
            if (_out[id] case final side?) 'side': side.code,
          },
        for (final id in parts.keys.toList()..sort())
          if (!_isOffId(id)) {'id': id, 'to': parts[id]!.productId},
      ];

  @override
  bool operator ==(Object other) =>
      other is JobQuoteOut && other.toJson().toString() == toJson().toString();

  @override
  int get hashCode => toJson().toString().hashCode;
}

/// Lo que escribió el cliente después de recibir el presupuesto.
class JobQuoteSaid {
  const JobQuoteSaid({required this.text, this.at});

  final String text;
  final DateTime? at;
}

/// Por dónde sale: escrito en el chat con sus botones, si el cliente escribió
/// en las últimas 24 horas; si no, el PDF.
enum JobQuoteVia { chat, pdf }

/// El mensaje que le llegaría, como lo escribe la base.
class JobQuoteAdjustMessage {
  const JobQuoteAdjustMessage({
    required this.seen,
    required this.text,
    required this.total,
  });

  /// La huella de las líneas con que se escribió.
  final String seen;
  final String text;
  final double total;

  static JobQuoteAdjustMessage? fromMap(Object? raw) {
    if (raw is! Map || raw['ok'] != true) return null;
    final seen = _text(raw['seen']);
    final text = _text(raw['text']);
    if (seen == null || text == null) return null;
    return JobQuoteAdjustMessage(
      seen: seen,
      text: text,
      total: _amount(raw['total']) ?? 0,
    );
  }
}

/// Lo que Claude propone dejar para después, porque leyó en el chat que el
/// presupuesto le pareció caro al cliente (20261217200000).
class JobQuoteProposal {
  const JobQuoteProposal({
    required this.id,
    this.out = const JobQuoteOut(),
    this.message,
    this.agreed = false,
  });

  final String id;
  final JobQuoteOut out;

  /// El mensaje que iría con eso.
  final JobQuoteAdjustMessage? message;

  /// Ya dijo que sí a lo demás: «dale, pero sin la cadena».
  final bool agreed;

  static JobQuoteProposal? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    if (id == null) return null;
    return JobQuoteProposal(
      id: id,
      out: JobQuoteOut.lines([
        for (final one
            in raw['leaves'] is List ? raw['leaves'] as List : const [])
          if (one is Map && _text(one['id']) != null) _text(one['id'])!,
      ]),
      message: JobQuoteAdjustMessage.fromMap(raw['message']),
      agreed: raw['agreed'] == true,
    );
  }
}

/// `sin cadena, centrado de rueda y puños`: lo que quedaría para después, igual
/// en «Hoy» y en la hoja. Nulo si no queda nada.
String? jobQuoteWithout(Iterable<String> names) {
  String said(String name) =>
      // `KMC X9` se queda como está.
      name.length > 1 && name[1] != name[1].toLowerCase()
          ? name
          : name[0].toLowerCase() + name.substring(1);
  final list = {
    for (final name in names)
      if (name.isNotEmpty) said(name),
  }.toList();
  if (list.isEmpty) return null;
  final last = list.removeLast();
  if (list.isEmpty) return 'sin $last';
  final and = RegExp(r'^h?i[^ae]').hasMatch(last) ? 'e' : 'y';
  return 'sin ${list.join(', ')} $and $last';
}

/// El presupuesto abierto en la hoja.
class JobQuoteAdjustment {
  JobQuoteAdjustment({
    required this.jobId,
    required this.lines,
    required this.message,
    this.jobNumber,
    this.customer,
    this.item,
    this.discount = 0,
    this.version,
    this.sentAt,
    this.via,
    this.refusal,
    this.said = const [],
    this.proposal,
  });

  final String jobId;
  final String? jobNumber;
  final String? customer;

  /// `Apollo Slant`, o `bicicleta` si no se sabe.
  final String? item;
  final double discount;
  final int? version;
  final DateTime? sentAt;

  /// Nulo si no se puede enviar: [refusal] dice por qué.
  final JobQuoteVia? via;
  final String? refusal;
  final List<JobQuoteSaid> said;
  final List<JobQuoteAdjustLine> lines;
  final JobQuoteAdjustMessage message;
  final JobQuoteProposal? proposal;

  /// Lo mismo que cobra la base: las líneas que quedan, menos el descuento.
  double totalWith(JobQuoteOut out) {
    final sum = lines.fold<double>(0, (sum, line) => sum + out.leftOf(line));
    final total = sum - discount;
    return total > 0 ? total : 0;
  }

  /// Lo que quedaría para después en cada presupuesto, del menor al entero. Uno
  /// solo si todo va en el mismo y sirve escribir un tope; vacío si no hay nada
  /// que elegir o nadie dijo en cuál va cada línea.
  late final List<(String kind, JobQuoteOut out)> kinds = () {
    const order = ['essential', 'recommended', 'complete'];
    if (lines.any((line) => !order.contains(line.kind))) {
      return const <(String, JobQuoteOut)>[];
    }
    final all = [
      for (final (index, kind) in order.indexed)
        (
          kind,
          JobQuoteOut.lines([
            for (final line in lines)
              if (order.indexOf(line.kind!) > index) line.id,
          ])
        ),
    ];
    // Dos que dejan lo mismo son uno, y uno sin nada no se ofrece.
    final shown = [
      for (final (index, one) in all.indexed)
        if (canAgree(one.$2) &&
            (index == all.length - 1 || one.$2 != all[index + 1].$2))
          one,
    ];
    if (shown.length > 1) return shown;
    // Todo va en el mismo: queda el entero, con el tope al lado.
    return takesCap && lines.length > 2
        ? [all.last]
        : const <(String, JobQuoteOut)>[];
  }();

  /// La base dijo en qué orden entra cada línea.
  bool get takesCap => lines.length > 1 && lines.every((l) => l.place != null);

  /// Lo que quedaría para después si el cliente puede gastar [cap]: entra
  /// primero lo que pidió y lo que no espera, y sigue lo que todavía quepa, con
  /// los repuestos ya elegidos.
  JobQuoteOut upTo(double cap, {Map<String, JobQuotePart> parts = const {}}) {
    final whole = JobQuoteOut(const {}, parts);
    var left = cap + discount;
    final out = <String>[];
    for (final line in [...lines]
      ..sort((a, b) => a.place!.compareTo(b.place!))) {
      final amount = whole.amountOf(line);
      if (amount <= left) {
        left -= amount;
      } else {
        out.add(line.id);
      }
    }
    return JobQuoteOut.lines(out, parts: parts);
  }

  double laterWith(JobQuoteOut out) =>
      lines.fold(0, (sum, line) => sum + out.goneOf(line));

  /// Queda algo que cobrar.
  bool canAgree(JobQuoteOut out) =>
      totalWith(out) > 0 && lines.any((line) => !out.isOff(line));

  static JobQuoteAdjustment? fromMap(Object? raw) {
    final message = JobQuoteAdjustMessage.fromMap(raw);
    if (raw is! Map || message == null) return null;
    final jobId = _text(raw['job_id']);
    if (jobId == null) return null;
    final refusal = raw['refusal'];
    return JobQuoteAdjustment(
      jobId: jobId,
      message: message,
      jobNumber: _text(raw['job_number']),
      customer: _text(raw['customer']),
      item: _text(raw['item']),
      discount: _amount(raw['discount']) ?? 0,
      version: _amount(raw['version'])?.toInt(),
      sentAt: _time(raw['sent_at']),
      via: switch (raw['via']) {
        'chat' => JobQuoteVia.chat,
        'pdf' => JobQuoteVia.pdf,
        _ => null,
      },
      refusal: refusal is Map ? _text(refusal['message']) : null,
      said: [
        for (final one in raw['said'] is List ? raw['said'] as List : const [])
          if (one is Map && _text(one['text']) != null)
            JobQuoteSaid(text: _text(one['text'])!, at: _time(one['at'])),
      ],
      proposal: JobQuoteProposal.fromMap(raw['proposal']),
      lines: [
        for (final one
            in raw['lines'] is List ? raw['lines'] as List : const [])
          if (JobQuoteAdjustLine.fromMap(one) case final line?) line,
      ],
    );
  }
}

/// Qué hacer con lo ajustado.
enum JobQuoteThen {
  send('send'),
  approve('approve'),
  save('save');

  const JobQuoteThen(this.code);

  final String code;
}

/// Lo que respondió la base.
class JobQuoteAdjustResult {
  const JobQuoteAdjustResult({
    required this.ok,
    this.then = JobQuoteThen.save,
    this.total = 0,
    this.laterTotal = 0,
    this.reason,
    this.message,
  });

  /// No se sabe si llegó: la misma orden otra vez no sale dos veces.
  const JobQuoteAdjustResult.unknown()
      : this(
          ok: false,
          reason: 'outcome_unknown',
          message: 'Sin conexión. No se sabe si llegó; al intentarlo de nuevo '
              'no sale dos veces.',
        );

  final bool ok;
  final JobQuoteThen then;
  final double total;
  final double laterTotal;
  final String? reason;
  final String? message;

  /// Otra persona lo cambió mientras se miraba.
  bool get changedMeanwhile => reason == 'quote_changed';

  static const fallbackMessage =
      'No se pudo guardar. El presupuesto sigue como estaba.';

  static JobQuoteAdjustResult fromMap(Object? raw, JobQuoteThen then) {
    if (raw is! Map) return const JobQuoteAdjustResult.unknown();
    return JobQuoteAdjustResult(
      ok: raw['ok'] == true,
      then: then,
      total: _amount(raw['total']) ?? 0,
      laterTotal: _amount(raw['later_total']) ?? 0,
      reason: _text(raw['reason']),
      message:
          _text(raw['message']) ?? (raw['ok'] == true ? null : fallbackMessage),
    );
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double? _amount(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

DateTime? _time(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toUtc();
