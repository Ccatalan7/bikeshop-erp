import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../models/assistant_drawing.dart';
import '../models/assistant_figures.dart';
import '../models/business_cut.dart';
import 'business_cut_service.dart';

/// Un dibujo mientras se mira: qué corte muestra ahora, qué fila está abierta y
/// qué hay adentro.
///
/// Parte en lo que eligió el asistente y siempre se puede volver ahí. Cada cosa
/// que se abre o se cambia se lee en vivo; mientras llega se sigue viendo lo
/// anterior.
class AssistantDrawingController extends ChangeNotifier {
  AssistantDrawingController(
    this.drawing, {
    BusinessCutService service = const BusinessCutService(),
  })  : _service = service,
        _cut = drawing.cut,
        _cumulative = drawing.cumulative;

  /// Las filas que se ven al abrir algo, y las que agrega «N más».
  static const int _firstRows = 6;
  static const int _moreRows = 10;

  final AssistantDrawing drawing;
  final BusinessCutService _service;

  BusinessCut _cut;
  bool _cumulative;
  bool _changed = false;
  bool _reading = false;
  Object? _failure;
  Map<String, Object?>? _lastAsk;
  int _turn = 0;
  bool _disposed = false;

  final List<BusinessCutLevel> _levels = <BusinessCutLevel>[];

  BusinessCut get cut => _cut;
  bool get cumulative => _cumulative;

  /// La persona lo miró de otra forma: ya no es lo que dijo el asistente.
  bool get isChanged => _changed;

  /// Algo se está leyendo para el dibujo entero.
  bool get isReading => _reading;
  String? get failure => _failure == null ? null : _says(_failure!);

  String get title => _changed
      ? '${_cut.measureLabel} ${_cut.byLabel}${_cumulative ? ', acumulado' : ''}'
      : drawing.title;

  /// Las series que se dibujan. Al cambiar el corte, las que sigan estando.
  List<int> get series {
    final wanted = drawing.series;
    final chosen = wanted == null
        ? const <int>[]
        : <int>[
            for (final key in wanted)
              for (final (index, one) in _cut.series.indexed)
                if (one.key == key) index,
          ];
    return chosen.isNotEmpty
        ? chosen
        : <int>[for (var index = 0; index < _cut.series.length; index++) index];
  }

  AssistantDrawingKind get kind {
    if (!_changed) return drawing.kind;
    if (drawing.kind == AssistantDrawingKind.map && _cut.split != null) {
      return AssistantDrawingKind.map;
    }
    if (_cut.isOrdered) {
      return _cumulative ||
              _cut.series.isNotEmpty &&
                  drawing.kind == AssistantDrawingKind.lines
          ? AssistantDrawingKind.lines
          : AssistantDrawingKind.bars;
    }
    return drawing.kind == AssistantDrawingKind.parts &&
            _cut.rows.every((row) => row.value >= 0)
        ? AssistantDrawingKind.parts
        : AssistantDrawingKind.ranking;
  }

  // -------------------------------------------------------------------------
  // Mirarlo de otra forma
  // -------------------------------------------------------------------------

  Future<void> measure(String key) => _change(_cut.ask(measure: key));

  Future<void> cutBy(String by) {
    if (by != 'day' && by != 'week' && by != 'month') _cumulative = false;
    return _change(_cut.ask(by: by, split: () => null));
  }

  Future<void> during(BusinessCutPeriod period) =>
      _change(_cut.ask(start: period.start, end: period.end));

  /// Contra lo anterior no se dibuja además una segunda división: serían dos
  /// comparaciones a la vez.
  Future<void> compare(bool on) {
    if (!on) _cumulative = false;
    return _change(_cut.ask(
      compare: on ? 'previous' : 'none',
      split: on ? () => null : null,
    ));
  }

  /// Sumar cada punto con los anteriores no necesita leer nada.
  void accumulate(bool on) {
    _cumulative = on;
    _changed = true;
    _closeAll();
    notifyListeners();
  }

  /// Más grupos del mismo dibujo.
  Future<void> moreRows() =>
      _read(_cut.ask(limit: _cut.rows.length + _moreRows), changes: false);

  void reset() {
    _turn += 1;
    _cut = drawing.cut;
    _cumulative = drawing.cumulative;
    _changed = false;
    _reading = false;
    _failure = null;
    _closeAll();
    notifyListeners();
  }

  Future<void> retry() async {
    final ask = _lastAsk;
    if (ask != null) await _read(ask, changes: _changed);
  }

  Future<void> _change(Map<String, Object?> ask) => _read(ask, changes: true);

  Future<void> _read(Map<String, Object?> ask, {required bool changes}) async {
    final turn = ++_turn;
    _lastAsk = ask;
    _reading = true;
    _failure = null;
    notifyListeners();
    try {
      final cut = await _service.read(ask);
      if (_disposed || turn != _turn) return;
      _cut = cut;
      _changed = _changed || changes;
      if (!cut.isByTime) _cumulative = false;
      if (changes) _closeAll();
    } catch (error) {
      if (_disposed || turn != _turn) return;
      _failure = error;
    }
    _reading = false;
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Lo que hay detrás de una fila
  // -------------------------------------------------------------------------

  /// De afuera hacia adentro; vacío cuando no hay nada abierto.
  List<BusinessCutLevel> get levels =>
      List<BusinessCutLevel>.unmodifiable(_levels);
  BusinessCutLevel? get level => _levels.isEmpty ? null : _levels.last;

  /// La fila del dibujo que está abierta.
  bool isOpen(BusinessCutRow row, {BusinessCutChoice? part}) =>
      _levels.isNotEmpty &&
      _levels.first.row.key == row.key &&
      _levels.first.part?.key == part?.key;

  /// Abre una fila del dibujo; tocarla de nuevo la cierra.
  void toggle(BusinessCutRow row, {BusinessCutChoice? part}) {
    if (!_cut.isLive || !row.opens) return;
    if (isOpen(row, part: part)) {
      close();
      return;
    }
    _closeAll();
    _enter(BusinessCutLevel._(from: _cut, row: row, part: part));
  }

  /// Abre una fila de lo que ya está abierto.
  void openInside(BusinessCutRow row) {
    final cut = level?.cut;
    if (cut == null || !row.opens) return;
    _enter(BusinessCutLevel._(from: cut, row: row));
  }

  void back() {
    if (_levels.isEmpty) return;
    _levels.removeLast()._turn += 1;
    notifyListeners();
  }

  void close() {
    _closeAll();
    notifyListeners();
  }

  /// Mirar lo que está abierto por otro lado.
  void look(String by) {
    final level = this.level;
    final cut = level?.cut;
    if (level == null || cut == null || by == level.by) return;
    level._by = by;
    _load(level, cut.ask(by: by, limit: _firstRows));
  }

  void moreInside() {
    final level = this.level;
    final cut = level?.cut;
    if (level == null || cut == null) return;
    final shown = cut.rows.length + cut.records.length;
    _load(level, cut.ask(limit: shown + _moreRows));
  }

  void retryInside() {
    final level = this.level;
    if (level != null) _load(level, level._ask);
  }

  void _enter(BusinessCutLevel level) {
    _levels.add(level);
    _load(
      level,
      level.from.askInside(level.row, part: level.part, limit: _firstRows),
    );
  }

  Future<void> _load(BusinessCutLevel level, Map<String, Object?> ask) async {
    final turn = ++level._turn;
    level
      .._ask = ask
      .._reading = true
      .._failure = null;
    notifyListeners();
    try {
      final cut = await _service.read(ask);
      if (_disposed || turn != level._turn) return;
      // Las pestañas vienen al abrir; al cambiar entre ellas son las mismas.
      if (level._cut == null) level._tabs = cut.tabs;
      level
        .._cut = cut
        .._by = cut.by;
    } catch (error) {
      if (_disposed || turn != level._turn) return;
      level
        .._failure = error
        .._by = level._cut?.by;
    }
    level._reading = false;
    notifyListeners();
  }

  void _closeAll() {
    for (final level in _levels) {
      level._turn += 1;
    }
    _levels.clear();
  }

  static String _says(Object error) =>
      error is PostgrestException && error.code == '42501'
          ? 'Sin permiso para verlo'
          : 'No cargó';

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Algo que se abrió: la fila que se tocó y lo que trae adentro.
class BusinessCutLevel {
  BusinessCutLevel._({required this.from, required this.row, this.part});

  /// Donde se tocó.
  final BusinessCut from;
  final BusinessCutRow row;

  /// La columna, si lo que se tocó fue un cuadro del mapa.
  final BusinessCutChoice? part;

  BusinessCut? _cut;
  List<BusinessCutChoice> _tabs = const <BusinessCutChoice>[];
  String? _by;
  Map<String, Object?> _ask = const <String, Object?>{};
  bool _reading = false;
  Object? _failure;
  int _turn = 0;

  /// Nulo hasta que llega la primera vez.
  BusinessCut? get cut => _cut;
  List<BusinessCutChoice> get tabs => _tabs;

  /// La pestaña pedida, aunque todavía no llegue.
  String? get by => _by;
  bool get isReading => _reading;
  String? get failure =>
      _failure == null ? null : AssistantDrawingController._says(_failure!);

  /// «Noviembre», «Sábado, 12:00», «Repuestos de ruedas».
  String get title => capitalized(
        part == null ? from.longLabel(row) : '${part!.label}, ${row.label}',
      );

  /// Qué se mide y cuándo, menos lo que ya dice el título.
  String get context {
    final cut = _cut;
    final measure = cut?.measure ?? from.measure;
    final inResult = measure == 'result';
    return <String>[
      for (final filter in from.filters)
        if (filter.by != 'part' || inResult) filter.label,
      if (!inResult || from.isByTime) cut?.measureLabel ?? from.measureLabel,
      if (!from.isByTime) cut?.period ?? from.period,
    ].where((one) => one.isNotEmpty).join(' · ');
  }

  String get amount {
    final cut = _cut;
    if (cut != null) return cut.counted(cut.total);
    final column = part == null
        ? -1
        : from.series.indexWhere((one) => one.key == part!.key);
    final value = column < 0 ? row.value : row.parts[column] ?? 0;
    // Lo que se resta de lo vendido se mira adentro en positivo.
    return from.counted(from.isResultInParts ? value.abs() : value);
  }

  /// Cómo se nombra en una pregunta: «Repuestos de ruedas, 17 sept – 16 dic».
  String get reference {
    final when = from.isByTime ? '' : _cut?.period ?? from.period;
    return '$title${when.isEmpty ? '' : ', $when'} ($amount): ';
  }
}
