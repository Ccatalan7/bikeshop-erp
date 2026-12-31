import 'package:flutter/foundation.dart';

/// De qué se lee la historia (`change_history_v1`).
enum ChangeKind {
  job('job'),
  invoice('invoice'),
  order('order'),
  task('task'),
  expense('expense'),
  attendance('attendance'),
  product('product'),
  setting('setting');

  const ChangeKind(this.code);

  final String code;
}

/// Quién hizo un cambio, como lo dejó escrito la base.
enum ChangeActorKind {
  person('person'),
  claude('claude'),
  customer('customer'),
  supplier('supplier'),

  /// Una regla, un reloj, el banco: nadie con su mano.
  system('system');

  const ChangeActorKind(this.code);

  final String code;

  static ChangeActorKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// La firma de un cambio. Sin firma no hay objeto: lo que no se sabe no se
/// inventa.
@immutable
class ChangeActor {
  const ChangeActor({
    required this.kind,
    this.source,
    this.name,
    this.userId,
    this.there,
    this.also = const [],
    this.mine = false,
    this.cause,
  });

  final ChangeActorKind kind;

  /// Por dónde: `app`, `proposal`, `chat`, `whatsapp`, `mail`, `rule`…
  final String? source;
  final String? name;
  final String? userId;

  /// La cuenta es de alguien que no estaba en el taller a esa hora, y quiénes
  /// estaban. Vacía si quien mira no puede verlo. `null`: no hay duda.
  final List<String>? there;

  /// Sí estaba, con otros que también usan el computador del taller.
  final List<String> also;

  /// Lo hizo la misma persona que mira. Lo decide la base: no basta la cuenta,
  /// porque la del computador del taller la usan varios.
  final bool mine;

  /// Lo que se movió solo: quién lo causó.
  final ChangeActor? cause;

  /// La cuenta no alcanza para decir quién fue.
  bool get uncertain => there != null;

  String? get firstName {
    final text = name?.trim() ?? '';
    return text.isEmpty ? null : text.split(RegExp(r'\s+')).first;
  }

  static ChangeActor? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final kind = ChangeActorKind.fromCode(raw['kind']);
    if (kind == null) return null;
    final there = raw['there'];
    final also = raw['also'];
    return ChangeActor(
      kind: kind,
      source: _text(raw['source']),
      name: _text(raw['name']),
      userId: _text(raw['user_id']),
      there: there is List
          ? [
              for (final name in there)
                if (_text(name) case final text?) text,
            ]
          : null,
      also: [
        if (also is List)
          for (final name in also)
            if (_text(name) case final text?) text,
      ],
      mine: raw['mine'] == true,
      cause: ChangeActor.fromMap(raw['cause']),
    );
  }
}

/// Un dato que cambió: de qué a qué, cuándo y quién.
@immutable
class RecordChange {
  const RecordChange({
    required this.id,
    required this.at,
    required this.aspect,
    this.what,
    this.before,
    this.after,
    this.amount,
    this.label,
    this.note,
    this.count,
    this.times = 1,
    this.quote,
    this.chatId,
    this.undoId,
    this.actor,
    this.then = const [],
  });

  final String id;
  final DateTime at;

  /// Qué dato: `status`, `deadline`, `line`, `payment`…
  final String aspect;
  final String? what;
  final String? before;
  final String? after;
  final num? amount;
  final String? label;
  final String? note;
  final int? count;

  /// De la marca de un dato que se junta (los pagos): cuántos son.
  final int times;

  /// La frase del chat con la que se decidió, y ese chat.
  final String? quote;
  final String? chatId;

  /// Sólo si sigue siendo lo último de ese dato y la base sabe volver.
  final String? undoId;
  final ChangeActor? actor;

  /// Lo que se movió solo por este cambio.
  final List<RecordChange> then;

  /// Vale una marca: se sabe quién fue, y no es quien mira. Lo propio y lo que
  /// no se sabe quedan sólo en la historia (dueño, 2026-12-29: a la vista, lo
  /// que tiene que estar).
  bool get byAnother =>
      switch (actor) { null => false, final who => !who.mine };

  /// Nadie del taller lo hizo con su mano: lo hizo Claude, o se movió solo por
  /// el cliente, por una regla o por la hora. Si detrás hay una persona del
  /// taller (mandó el presupuesto y el estado cambió con eso), no.
  bool get alone => switch (actor) {
        ChangeActor(kind: ChangeActorKind.claude) => true,
        ChangeActor(kind: ChangeActorKind.system, :final cause) =>
          cause?.kind != ChangeActorKind.person,
        _ => false,
      };

  static RecordChange? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final aspect = _text(raw['aspect']);
    final at = DateTime.tryParse('${raw['at']}');
    if (aspect == null || at == null) return null;
    final then = raw['then'];
    return RecordChange(
      id: _text(raw['id']) ?? '$aspect:${at.toIso8601String()}',
      at: at,
      aspect: aspect,
      what: _text(raw['what']),
      before: _text(raw['before']),
      after: _text(raw['after']),
      amount: raw['amount'] is num ? raw['amount'] as num : null,
      label: _text(raw['label']),
      note: _text(raw['note']),
      count: raw['count'] is num ? (raw['count'] as num).toInt() : null,
      times: raw['times'] is num ? (raw['times'] as num).toInt() : 1,
      quote: _text(raw['quote']),
      chatId: _text(raw['chat']),
      undoId: _text(raw['undo_id']),
      actor: ChangeActor.fromMap(raw['actor']),
      then: then is List
          ? [
              for (final change in then)
                if (change is Map)
                  if (RecordChange.fromMap({...change, 'at': raw['at']})
                      case final parsed?)
                    parsed,
            ]
          : const [],
    );
  }
}

/// Lo último de cada dato de una cosa. `last` es lo último de todo.
@immutable
class RecordMarks {
  const RecordMarks(this._byAspect);

  static const empty = RecordMarks({});

  final Map<String, RecordChange> _byAspect;

  bool get isEmpty => _byAspect.isEmpty;

  RecordChange? operator [](String slot) => _byAspect[slot];

  RecordChange? get last => _byAspect['last'];

  static RecordMarks fromMap(Object? raw) {
    if (raw is! Map) return empty;
    return RecordMarks({
      for (final entry in raw.entries)
        if (RecordChange.fromMap(entry.value) case final change?)
          '${entry.key}': change,
    });
  }
}

/// Una parte de la historia de una cosa, lo último primero.
@immutable
class RecordHistory {
  const RecordHistory({required this.changes, required this.more});

  static const empty = RecordHistory(changes: [], more: false);

  final List<RecordChange> changes;

  /// Quedan cambios anteriores por leer.
  final bool more;

  static RecordHistory fromMap(Object? raw) {
    if (raw is! Map) return empty;
    final changes = raw['changes'];
    return RecordHistory(
      changes: [
        if (changes is List)
          for (final change in changes)
            if (RecordChange.fromMap(change) case final parsed?) parsed,
      ],
      more: raw['more'] == true,
    );
  }
}

String? _text(Object? value) {
  final text = value == null ? '' : '$value'.trim();
  return text.isEmpty ? null : text;
}
