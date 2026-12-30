import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'team_desk.dart';
import 'team_people.dart';

/// Lo que pasó desde la última vez que esa persona miró «Hoy»
/// (`today_since_v1`, 20261231216000).
@immutable
class TodaySince {
  const TodaySince({
    required this.from,
    required this.to,
    this.amount = 0,
    this.sales = 0,
    this.finished = const [],
    this.boxes = const [],
    this.chats = 0,
    this.undone = const [],
  });

  static TodaySince? fromJson(Map<String, dynamic> json) {
    final from = DateTime.tryParse((json['from'] as String?) ?? '');
    final to = DateTime.tryParse((json['to'] as String?) ?? '');
    if (from == null || to == null) return null;
    Iterable<Map<String, dynamic>> rows(Object? value) => value is List
        ? value.whereType<Map>().map((one) => Map<String, dynamic>.from(one))
        : const [];
    final money = json['money'] as Map?;
    return TodaySince(
      from: from,
      to: to,
      amount: (money?['amount'] as num?)?.round() ?? 0,
      sales: (money?['sales'] as num?)?.toInt() ?? 0,
      finished: [
        for (final row in rows(json['finished']))
          (
            by: row['by'] as String?,
            bikes: (row['bikes'] as num).toInt(),
            jobs: [
              for (final job in rows(row['jobs']))
                (id: job['id'] as String, title: job['title'] as String)
            ],
          ),
      ],
      boxes: [
        for (final row in rows(json['boxes']))
          (
            id: row['id'] as String,
            supplier: (row['supplier'] as String?) ?? '',
            missing: (row['missing'] as num?)?.round() ?? 0,
          ),
      ],
      chats: (json['chats'] as num?)?.toInt() ?? 0,
      undone: [
        for (final title in (json['undone'] as List?) ?? const []) '$title'
      ],
    );
  }

  final DateTime from;

  /// Cuándo volvió a mirar: de ahí en adelante lo ve pasar.
  final DateTime to;

  /// La plata viene sólo para quien lleva la contabilidad.
  final int amount;
  final int sales;

  /// Quién las terminó, si se sabe.
  final List<
      ({
        String? by,
        int bikes,
        List<({String id, String title})> jobs,
      })> finished;

  /// La compra que se ingresó y cuántas piezas faltaron.
  final List<({String id, String supplier, int missing})> boxes;
  final int chats;

  /// Lo que quedó de hacerse y no salió.
  final List<String> undone;

  bool get isEmpty =>
      amount == 0 &&
      finished.isEmpty &&
      boxes.isEmpty &&
      chats == 0 &&
      undone.isEmpty;
}

/// Dice que alguien mira «Hoy» y trae lo que pasó mientras no.
class TodayLooks extends ChangeNotifier {
  TodayLooks({
    Future<Object?> Function(DateTime? have)? read,
    DateTime Function()? clock,
  })  : _read = read ??
            ((have) => Supabase.instance.client.rpc('today_since_v1', params: {
                  if (have != null) 'p_have': have.toUtc().toIso8601String(),
                })),
        _clock = clock ?? DateTime.now;

  static TodayLooks shared = TodayLooks();

  /// Cada cuánto se dice que sigue mirando; la base espera quince minutos.
  static const every = Duration(minutes: 3);

  final Future<Object?> Function(DateTime? have) _read;
  final DateTime Function() _clock;

  TodaySince? _since;
  String? _owner;

  /// Cuándo se preguntó por última vez, y por quién: si falla, tampoco se
  /// insiste con cada movimiento del mouse.
  DateTime? _at;
  String? _askedAs;
  Future<void>? _looking;

  /// En el computador del taller con la cuenta de quien ya salió no hay nada:
  /// no es esa persona la que mira.
  TodaySince? get since =>
      !_isHers || _owner != TeamPeople.shared.me || (_since?.isEmpty ?? true)
          ? null
          : _since;

  bool get _isHers =>
      TeamPeople.shared.chats && TeamDesk.shared.known && !TeamDesk.shared.away;

  /// Alguien está usando la pantalla.
  Future<void> look() {
    final at = _at;
    if (!TeamPeople.shared.chats ||
        (_askedAs == TeamPeople.shared.me &&
            at != null &&
            _clock().difference(at).abs() < every)) {
      return _looking ?? Future.value();
    }
    return _looking ??= _look().whenComplete(() => _looking = null);
  }

  Future<void> _look() async {
    // En el computador del taller, primero de quién es la cuenta abierta.
    await TeamDesk.shared.refresh();
    if (!_isHers) return;
    final me = TeamPeople.shared.me;
    final had = _owner == me ? _since : null;
    _at = _clock();
    _askedAs = me;
    try {
      final answer = await _read(had?.to);
      if (answer is! Map) return;
      _owner = me;
      if (answer['same'] == true) return;
      _since = answer['mode'] == 'on'
          ? TodaySince.fromJson(Map<String, dynamic>.from(answer))
          : null;
      notifyListeners();
    } catch (error) {
      // Queda lo último: es un resumen de lo que ya está en sus pantallas.
      debugPrint('ℹ️ Today since unavailable: ${error.runtimeType}');
    }
  }
}
