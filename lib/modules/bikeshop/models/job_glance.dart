import 'package:flutter/foundation.dart';

import '../../purchases/models/stock_need_copy.dart' show stockProductName;
import '../services/bike_identity_draft.dart';
import 'bikeshop_models.dart';

// Un trabajo de un vistazo: qué bici es, con qué encargo la dejó su dueño y qué
// lleva. Lo lee `JobGlanceService` de las mismas tablas que el formulario; aquí
// queda como se lee en una ficha.

/// Algo que se le hace o se le pone a la bici.
@immutable
class JobGlanceLine {
  const JobGlanceLine({
    required this.id,
    required this.name,
    this.productId,
    this.quantity = 1,
    this.amount = 0,
    this.isService = false,
    this.side,
    this.note,
    this.answers = const [],
    this.options,
  });

  final String id;

  /// Nulo si se escribió a mano. Con él se sabe en qué va su repuesto.
  final String? productId;

  /// Con cuántas, si es más de una: `Pastillas ×2`.
  final String name;
  final double quantity;
  final double amount;

  /// Mano de obra. Lo demás es un repuesto.
  final bool isService;

  /// `adelante`, `atrás`. Nulo si no se sabe o si el nombre ya lo dice.
  final String? side;

  /// Lo que alguien escribió para este trabajo: `Ambos frenos`.
  final String? note;

  /// Lo que se contestó al configurar el servicio, una respuesta por renglón.
  final List<String> answers;

  /// Lo que se eligió en cada pregunta, por su clave.
  final Map<String, dynamic>? options;

  /// Dónde y con qué indicación, debajo del nombre.
  String? get detail {
    final parts = [side, note].nonNulls;
    if (parts.isEmpty) return null;
    final text = parts.join(' · ');
    return '${text[0].toUpperCase()}${text.substring(1)}';
  }

  static JobGlanceLine? fromMap(Object? raw) => raw is Map
      ? fromItem(MechanicJobItem.fromJson(Map<String, dynamic>.from(raw)))
      : null;

  static JobGlanceLine? fromItem(MechanicJobItem item) {
    final id = _text(item.id);
    final name = _text(item.productName);
    if (id == null || name == null) return null;
    final answers = item.serviceConfigurationData;
    final (:note, :given) = jobLineNote(item.notes, answers: answers);
    final readable = jobLineName(name);
    return JobGlanceLine(
      id: id,
      productId: _text(item.productId),
      name: item.quantity == 1
          ? readable
          : '$readable ×${_amount(item.quantity)}',
      quantity: item.quantity,
      amount: item.lineTotal,
      isService: item.isService || _text(item.serviceProductId) != null,
      side: _side(item.location, answers, readable),
      note: note,
      answers: given,
      options: answers,
    );
  }

  static String? _side(BikeMemoryLocation location, Map? answers, String name) {
    final side = switch (location) {
      BikeMemoryLocation.front => 'adelante',
      BikeMemoryLocation.rear => 'atrás',
      BikeMemoryLocation.left => 'izquierda',
      BikeMemoryLocation.right => 'derecha',
      BikeMemoryLocation.center || BikeMemoryLocation.none => null,
    };
    final wheel = side ??
        switch (answers?['which_wheel']) {
          'front' => 'adelante',
          'rear' => 'atrás',
          'both' => 'adelante y atrás',
          _ => null,
        };
    return wheel != null && jobLineNameSaysSide(name) ? null : wheel;
  }
}

/// `Pastillas traseras`: el nombre ya dice de qué lado es.
bool jobLineNameSaysSide(String name) =>
    RegExp('delanter|traser').hasMatch(name.toLowerCase());

/// Una bici del trabajo, con lo suyo.
@immutable
class JobGlanceBike {
  const JobGlanceBike({
    this.id,
    this.bike,
    this.request = const [],
    this.notes = const [],
    this.photo,
    this.lines = const [],
    this.reviewedAt,
  });

  /// Su vínculo con el trabajo, que es el de su diagnóstico.
  final String? id;

  /// Nula si el trabajo no es de una bici: una rueda suelta, una cotización.
  final Bike? bike;

  /// Lo que pidió su dueño al dejarla, un renglón por cosa.
  final List<String> request;

  /// Lo que anotó el taller, y no es para el cliente.
  final List<String> notes;
  final String? photo;
  final List<JobGlanceLine> lines;

  /// La última vez que alguien anotó algo en su diagnóstico.
  final DateTime? reviewedAt;

  String? get name => switch (bike) {
        final bike? when bike.displayName.trim().isNotEmpty =>
          bike.displayName.trim(),
        _ => null,
      };

  String? get color => _text(bike?.color);

  Iterable<JobGlanceLine> get services => lines.where((line) => line.isService);
  Iterable<JobGlanceLine> get parts => lines.where((line) => !line.isService);

  JobGlanceBike _with(List<JobGlanceLine> lines) => JobGlanceBike(
        id: id,
        bike: bike,
        request: request,
        notes: notes,
        photo: photo,
        lines: lines,
        reviewedAt: reviewedAt,
      );
}

/// Quién dejó la bici.
typedef JobGlanceCustomer = ({String id, String name, String? phone});

@immutable
class JobGlance {
  const JobGlance({
    required this.jobId,
    required this.bikes,
    this.number,
    this.status,
    this.customer,
    this.arrivedAt,
    this.movedAt,
    this.discount = 0,
    this.items = const [],
  });

  final String jobId;
  final String? number;

  /// En qué estado está: su id, su nombre y su color.
  final JobStatusCustom? status;
  final JobGlanceCustomer? customer;
  final DateTime? arrivedAt;

  /// Desde cuándo está en su estado.
  final DateTime? movedAt;
  final double discount;

  /// Una por bici. Un trabajo sin bici trae una sola, sin nombre; lo que no es
  /// de ninguna en uno de varias va en una más, al final.
  final List<JobGlanceBike> bikes;

  Iterable<JobGlanceLine> get lines => bikes.expand((bike) => bike.lines);

  /// Las líneas como las guarda la base, con su versión y en el orden en que se
  /// agregaron: con ellas se cambian.
  final List<MechanicJobItem> items;

  /// El mismo trabajo con [items] en vez de sus líneas: lo que se está
  /// cambiando, antes de que la base lo tome.
  JobGlance withItems(List<MechanicJobItem> items) {
    final own = bikes.where((bike) => bike.id != null).toList();
    return JobGlance(
      jobId: jobId,
      number: number,
      status: status,
      customer: customer,
      arrivedAt: arrivedAt,
      movedAt: movedAt,
      discount: discount,
      items: items,
      bikes: _place(items, own.isEmpty ? bikes.take(1).toList() : own),
    );
  }

  /// Cada línea en su bici. Con una sola, o sin ninguna, todo es de ella; con
  /// varias, lo que no es de ninguna va en una más, al final.
  static List<JobGlanceBike> _place(
      List<MechanicJobItem> items, List<JobGlanceBike> bikes) {
    List<JobGlanceLine> linesOf(bool Function(String? bikeId) isHere) => [
          for (final item in items)
            if (isHere(_text(item.jobBikeId)))
              if (JobGlanceLine.fromItem(item) case final line?) line,
        ];
    if (bikes.length == 1) return [bikes.single._with(linesOf((_) => true))];
    final known = {for (final bike in bikes) bike.id};
    final loose = linesOf((bikeId) => !known.contains(bikeId));
    return [
      for (final bike in bikes) bike._with(linesOf((id) => id == bike.id)),
      if (loose.isNotEmpty) JobGlanceBike(lines: loose),
    ];
  }

  /// Una fila de `mechanic_jobs` con sus `bikes` y sus `items`.
  static JobGlance? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    if (id == null) return null;
    List<Map<Object?, Object?>> rows(Object? list, String order) => [
          if (list is List)
            for (final row in list)
              if (row is Map) row,
        ]..sort((a, b) => _compare(a[order], b[order]));
    final items = [
      for (final row in rows(raw['items'], 'created_at'))
        if (_text(row['id']) != null)
          MechanicJobItem.fromJson(Map<String, dynamic>.from(row)),
    ];
    final jobBikes = rows(raw['bikes'], 'order_index');
    // El encargo y la nota se guardan por bici, y la primera se repite en el
    // trabajo. Uno sin bici los tiene sólo ahí.
    final request = jobTextLines(raw['client_request']?.toString());
    final notes = jobTextLines(raw['notes']?.toString());
    return JobGlance(
      jobId: id,
      number: _text(raw['job_number']),
      status: switch (raw['job_status']) {
        final Map status when _text(status['name']) != null =>
          JobStatusCustom.fromJson(Map<String, dynamic>.from(status)),
        _ => null,
      },
      customer: _customer(raw['customer']),
      arrivedAt: _instant(raw['arrival_date']),
      movedAt: _instant(raw['status_updated_at']),
      discount: _number(raw['discount_amount']) ?? 0,
      items: items,
      bikes: _place(items, [
        for (final (index, row) in jobBikes.indexed)
          _bike(
            row,
            request: index == 0 ? request : const [],
            notes: index == 0 ? notes : const [],
          ),
        if (jobBikes.isEmpty) JobGlanceBike(request: request, notes: notes),
      ]),
    );
  }

  static JobGlanceCustomer? _customer(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    return id == null || name == null
        ? null
        : (id: id, name: name, phone: _text(raw['phone']));
  }

  static JobGlanceBike _bike(
    Map<Object?, Object?> row, {
    required List<String> request,
    required List<String> notes,
  }) {
    final raw = row['bike'];
    final bike =
        raw is Map ? Bike.fromJson(Map<String, dynamic>.from(raw)) : null;
    final own = jobTextLines(row['work_requested']?.toString());
    final said = jobTextLines(row['technician_notes']?.toString());
    final photos = row['image_urls'];
    return JobGlanceBike(
      id: _text(row['id']),
      bike: bike,
      reviewedAt: _instant(row['diagnosis_sheet_updated_at']),
      request: own.isEmpty ? request : own,
      notes: said.isEmpty ? notes : said,
      photo: (bike == null
              ? null
              : BikeIdentityDraft.photosOf(bike).firstOrNull) ??
          (photos is List ? photos.map(_text).nonNulls.firstOrNull : null),
    );
  }

  static int _compare(Object? a, Object? b) => a is num && b is num
      ? a.compareTo(b)
      : '${a ?? ''}'.compareTo('${b ?? ''}');
}

/// El nombre de una línea como se lee: el catálogo los trae en mayúsculas, con
/// saltos de línea y con «C/U» al final.
String jobLineName(String raw) => stockProductName(raw
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceFirst(RegExp(r'[ ,]+c/u\.?$', caseSensitive: false), '')
            .trim())
        .replaceAllMapped(
      // De tres letras, y no son una sigla.
      RegExp(r'\b(ARO|EJE|KIT|LUZ|PAR|PIE|SET|VEL)\b'),
      (match) => match.start == 0
          ? '${match[0]![0]}${match[0]!.substring(1).toLowerCase()}'
          : match[0]!.toLowerCase(),
    );

/// Separa lo que alguien escribió de lo que se contestó al configurar el
/// servicio: en la base van en el mismo campo, primero las respuestas
/// (`Tamaño de rueda: 26" · Perforaciones: 32H`) y abajo la indicación.
({String? note, List<String> given}) jobLineNote(String? notes,
    {Map? answers}) {
  final (:answered, :written) = _splitNotes(notes, answers);
  final said = [
    for (final line in written)
      if (_text(line) case final text?) text,
  ];
  final note = said.isEmpty
      ? _text(answers?['_notes'])
      // Un renglón puede traer su punto: `Cambio de herradura., +instalación`.
      : said.join('\n').replaceAll(RegExp(r'\s*[.,;]*\n'), ', ');
  return (
    note: note == null ? null : jobPlainText(note),
    given: answered?.split(' · ') ?? const [],
  );
}

/// Lo que alguien escribió en una línea, tal cual lo escribió: lo que se edita.
String jobLineWritten(String? notes, {Map? answers}) {
  final written = _splitNotes(notes, answers).written.join('\n').trim();
  return written.isEmpty ? _text(answers?['_notes']) ?? '' : written;
}

/// [notes] con otra indicación. Lo contestado al configurar el servicio queda en
/// su renglón. Nulo si no queda nada.
String? jobLineNotesWith(String written, {String? notes, Map? answers}) =>
    _text([
      _splitNotes(notes, answers).answered,
      _text(written),
    ].nonNulls.join('\n'));

({String? answered, List<String> written}) _splitNotes(
    String? notes, Map? answers) {
  // La rueda y la indicación se guardan con las respuestas y no se escriben
  // entre ellas.
  final asked = answers != null &&
      answers.keys.any((key) =>
          key != '_notes' && key != 'part_change' && key != 'which_wheel');
  String? answered;
  final written = <String>[];
  for (final line in (notes ?? '').split('\n')) {
    final text = line.trim();
    // Una indicación también puede llevar dos puntos: es respuesta si todas sus
    // partes lo son.
    if (asked &&
        answered == null &&
        text.isNotEmpty &&
        text.split(' · ').every(_answer.hasMatch)) {
      answered = text;
    } else {
      written.add(line);
    }
  }
  return (answered: answered, written: written);
}

final _answer = RegExp(r'^\S.{1,60}?: \S');

/// Un texto escrito en el mesón, un renglón por cosa y sin gritar.
List<String> jobTextLines(String? raw) => [
      for (final line in (raw ?? '').split('\n'))
        if (line.trim().isNotEmpty) jobPlainText(line.trim()),
    ];

/// Lo escrito todo en mayúsculas se baja a minúsculas, con la primera letra
/// grande y sin tocar medidas ni modelos: `Instalación de maza trasera 36H`.
String jobPlainText(String text) {
  final letters = text.replaceAll(RegExp('[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]'), '');
  final upper = letters.replaceAll(RegExp('[^A-ZÁÉÍÓÚÜÑ]'), '').length;
  if (letters.length < 4 || upper / letters.length < 0.8) return text;
  final lower = text.split(' ').map((word) {
    final bare = word.replaceAll(RegExp('[^A-ZÁÉÍÓÚÜÑ0-9]'), '');
    return bare.contains(RegExp('[0-9]')) || _codes.contains(bare)
        ? word
        : word.toLowerCase();
  }).join(' ');
  final first = lower.indexOf(RegExp('[A-Za-záéíóúüñ]'));
  return first < 0
      ? lower
      : lower.replaceRange(first, first + 1, lower[first].toUpperCase());
}

/// Siglas que en minúsculas dejan de entenderse.
const _codes = {
  'BMX', 'CST', 'GT', 'HG', 'KMC', 'LTX', 'MTB', 'QR', 'SLX', 'XT', 'XTR', //
};

String? _text(Object? raw) {
  final text = raw?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

DateTime? _instant(Object? raw) => DateTime.tryParse(raw?.toString() ?? '');

double? _number(Object? raw) => switch (raw) {
      num() => raw.toDouble(),
      String() => double.tryParse(raw),
      _ => null,
    };

String _amount(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString().replaceAll('.', ',');
