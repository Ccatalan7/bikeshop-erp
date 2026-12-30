import 'package:flutter/foundation.dart';

// Lo que se le pasa a Claude desde «Hoy» (`today_claude_take_v1`,
// 20261231218000). En «Pasar a…» es uno más del equipo, sólo en lo que de verdad
// puede armar: un presupuesto o una respuesta. Nada sale ni queda en el trabajo
// hasta que una persona lo aprueba.

/// Qué arma.
enum TodayClaudeKind {
  quote('quote'),
  reply('reply');

  const TodayClaudeKind(this.code);
  final String code;

  static TodayClaudeKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

enum TodayClaudeState { working, ready, failed }

/// Una línea del presupuesto. El precio es el del ERP: Claude elige cuál va.
@immutable
class TodayClaudeLine {
  const TodayClaudeLine({
    required this.name,
    required this.total,
    this.isService = false,
    this.quantity = 1,
    this.side,
    this.stock,
    this.why,
  });

  final String name;
  final int total;
  final bool isService;
  final int quantity;

  /// `front`, `rear` o `both`.
  final String? side;

  /// Cuántas quedan. Nulo en un servicio.
  final int? stock;
  final String? why;

  static TodayClaudeLine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = _text(raw['name']);
    final total = _whole(raw['total']);
    if (name == null || total == null) return null;
    return TodayClaudeLine(
      name: name,
      total: total,
      isService: raw['service'] == true,
      quantity: _whole(raw['quantity']) ?? 1,
      side: _text(raw['side']),
      stock: _whole(raw['stock']),
      why: _text(raw['why']),
    );
  }
}

/// Lo que le faltó saber: lo dice el cliente, o hay que mirarlo en el taller.
@immutable
class TodayClaudeUnknown {
  const TodayClaudeUnknown(this.what, {this.ask});

  final String what;

  /// La pregunta para el cliente, escrita. Nula si lo sabe el taller.
  final String? ask;

  static TodayClaudeUnknown? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final what = _text(raw['what']);
    return what == null
        ? null
        : TodayClaudeUnknown(what, ask: _text(raw['ask']));
  }
}

/// Lo que tiene de una cosa, y en qué va.
@immutable
class TodayClaudeWork {
  const TodayClaudeWork({
    required this.id,
    required this.key,
    required this.kind,
    required this.state,
    this.at,
    this.why,
    this.seconds,
    this.text,
    this.lines = const [],
    this.unknown = const [],
    this.jobId,
    this.conversationId,
  });

  final String id;

  /// La de la fila de «Hoy».
  final String key;
  final TodayClaudeKind kind;
  final TodayClaudeState state;
  final DateTime? at;

  /// Por qué no pudo, en tres palabras.
  final String? why;

  /// Cuánto se demoró.
  final int? seconds;

  /// La respuesta que dejó escrita.
  final String? text;
  final List<TodayClaudeLine> lines;
  final List<TodayClaudeUnknown> unknown;
  final String? jobId;
  final String? conversationId;

  bool get isWorking => state == TodayClaudeState.working;
  bool get isReady => state == TodayClaudeState.ready;

  /// La está armando o la dejó lista. Si no pudo, vuelve a ser de todos.
  bool get isHis => state != TodayClaudeState.failed;

  bool get isQuote => kind == TodayClaudeKind.quote;

  /// En cuánto queda sin las líneas de [without], contadas desde 1.
  int totalWithout([Set<int> without = const {}]) {
    var total = 0;
    for (final (index, line) in lines.indexed) {
      if (!without.contains(index + 1)) total += line.total;
    }
    return total;
  }

  static TodayClaudeWork? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final key = _text(raw['key']);
    final kind = TodayClaudeKind.fromCode(raw['kind']);
    final state = TodayClaudeState.values.asNameMap()[raw['state']];
    if (id == null || key == null || kind == null || state == null) return null;
    return TodayClaudeWork(
      id: id,
      key: key,
      kind: kind,
      state: state,
      at: DateTime.tryParse(_text(raw['at']) ?? '')?.toUtc(),
      why: _text(raw['why']),
      seconds: _whole(raw['seconds']),
      text: _text(raw['text']),
      lines: _list(raw['lines'], TodayClaudeLine.fromMap),
      unknown: _list(raw['unknown'], TodayClaudeUnknown.fromMap),
      jobId: _text(raw['job_id']),
      conversationId: _text(raw['conversation_id']),
    );
  }

  /// Lo que trae la lista, por la llave de su fila. Nulo con Claude apagado.
  static Map<String, TodayClaudeWork>? byKey(Object? taken) => taken is! Map
      ? null
      : {
          for (final work in _list(taken['works'], fromMap)) work.key: work,
        };
}

/// Una cosa que se le pasa.
@immutable
class TodayClaudeAsk {
  const TodayClaudeAsk.quote(this.key, {required String job})
      : kind = TodayClaudeKind.quote,
        id = job;
  const TodayClaudeAsk.reply(this.key, {required String chat})
      : kind = TodayClaudeKind.reply,
        id = chat;

  /// La de la fila.
  final String key;
  final TodayClaudeKind kind;

  /// El trabajo o el chat.
  final String id;

  Map<String, dynamic> toMap({String? note}) => {
        'key': key,
        'kind': kind.code,
        kind == TodayClaudeKind.quote ? 'job' : 'chat': id,
        if (note != null && note.isNotEmpty) 'note': note,
      };
}

/// Lo que tomó, y lo que no con su porqué.
@immutable
class TodayClaudeTaken {
  const TodayClaudeTaken({this.works = const [], this.refused = const []});

  /// La base contesta con todo lo que Claude tiene: aquí queda sólo lo de
  /// [asks]. Con lo demás, «Deshacer» le quitaba lo que ya estaba armando.
  factory TodayClaudeTaken.fromMap(Map raw, List<TodayClaudeAsk> asks) {
    final keys = {for (final ask in asks) ask.key};
    final works = [
      for (final work in _list(raw['works'], TodayClaudeWork.fromMap))
        if (keys.contains(work.key)) work,
    ];
    return TodayClaudeTaken(
      works: [
        for (final work in works)
          if (work.isHis) work,
      ],
      refused: [
        ..._list(raw['refused'],
            (entry) => entry is Map ? _text(entry['why']) : null),
        // La tomó y no alcanzó a partir.
        for (final work in works)
          if (!work.isHis) work.why ?? 'no pudo',
      ],
    );
  }

  final List<TodayClaudeWork> works;

  /// Por qué no tomó cada una: «falta revisarla».
  final List<String> refused;
}

List<T> _list<T extends Object>(Object? raw, T? Function(Object?) parse) => [
      if (raw is List)
        for (final entry in raw)
          if (parse(entry) case final parsed?) parsed,
    ];

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int? _whole(Object? value) =>
    (value is num ? value : num.tryParse(value?.toString() ?? ''))?.round();
