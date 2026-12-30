import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'team_chats.dart';
import 'team_people.dart';

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// Lo que alguien preguntó desde una fila de «Hoy», y lo que le contestaron
/// (`today_asks_v1`, 20261231215000). Es un mensaje del chat de los dos: aquí se
/// lee junto a la cosa de la que habla.
@immutable
class TodayAsk {
  const TodayAsk({
    required this.id,
    required this.subject,
    required this.chatId,
    required this.at,
    required this.words,
    required this.to,
    this.byName = '',
    this.toName = '',
    this.mine = false,
    this.forMe = false,
    this.answer,
    this.answerAt,
    this.answered = false,
    this.dropped = false,
    this.rangAt,
    this.seenAt,
    this.waits = false,
    this.readAt,
  });

  factory TodayAsk.fromJson(Map<String, dynamic> json) => TodayAsk(
        id: json['id'] as String,
        subject: json['subject'] as String,
        chatId: json['chat_id'] as String,
        at: _time(json['at']) ?? DateTime.now(),
        words: (json['words'] as String?) ?? '',
        to: json['to'] as String,
        byName: (json['by_name'] as String?) ?? '',
        toName: (json['to_name'] as String?) ?? '',
        mine: json['mine'] == true,
        forMe: json['for_me'] == true,
        answer: json['answer'] as String?,
        answerAt: _time(json['answer_at']),
        answered: json['answered'] == true,
        dropped: json['dropped'] == true,
        rangAt: _time(json['rang_at']),
        seenAt: _time(json['seen_at']),
        waits: json['waits'] == true,
        readAt: _time(json['read_at']),
      );

  /// El mensaje.
  final String id;

  /// Qué cosa de «Hoy» es: la misma aunque cambie lo que pide.
  final String subject;
  final String chatId;
  final DateTime at;
  final String words;
  final String to;
  final String byName;
  final String toName;

  /// La hice yo.
  final bool mine;

  /// Me la hicieron.
  final bool forMe;

  /// Lo último que dijo de esto: la respuesta o, mientras no la hay, «Lo reviso»
  /// o una pregunta de vuelta.
  final String? answer;
  final DateTime? answerAt;
  final bool answered;
  final bool dropped;

  /// Sólo en las mías: si se le avisó, si la vio y si espera para sonar.
  final DateTime? rangAt;
  final DateTime? seenAt;
  final bool waits;

  /// Quien preguntó ya leyó la respuesta.
  final DateTime? readAt;

  bool get waitsForMe => forMe && !answered && !dropped;
}

/// Las preguntas de «Hoy» de estos días. Se leen una vez para toda la lista, y de
/// nuevo cuando algo se mueve en los chats del equipo.
class TodayAsks extends ChangeNotifier {
  TodayAsks({
    Future<Object?> Function(String name, Map<String, dynamic> params)? call,
    DateTime Function()? clock,
  })  : _call = call ??
            ((name, params) =>
                Supabase.instance.client.rpc(name, params: params)),
        _clock = clock ?? DateTime.now;

  static TodayAsks shared = TodayAsks();

  final Future<Object?> Function(String name, Map<String, dynamic> params)
      _call;
  final DateTime Function() _clock;

  List<TodayAsk> _asks = const [];
  String? _owner;
  DateTime? _at;
  Future<void>? _reading;
  int _watching = 0;
  TeamChats? _signals;
  TeamPeople? _people;

  bool get on => TeamPeople.shared.chats;

  /// De esa cosa, de la más nueva a la más antigua.
  List<TodayAsk> of(String? subject) =>
      subject == null || !on || _owner != TeamPeople.shared.me
          ? const []
          : [
              for (final ask in _asks)
                if (ask.subject == subject && !ask.dropped) ask
            ];

  /// Las cosas de las que me contestaron algo que no he leído: su fila sube a
  /// la vista aunque la tenga otro.
  Set<String> get answered => !on || _owner != TeamPeople.shared.me
      ? const {}
      : {
          for (final ask in _asks)
            if (ask.mine && ask.answered && ask.readAt == null) ask.subject
        };

  /// Se lee mientras alguien la mira; devuelve cómo dejar de mirarla.
  VoidCallback watch() {
    if (_watching++ == 0) {
      _signals = TeamChats.shared..moved.addListener(_moved);
      _people = TeamPeople.shared..addListener(_known);
      final at = _at;
      if (at == null ||
          _clock().difference(at).abs() > const Duration(seconds: 20)) {
        _moved();
      }
    }
    var watching = true;
    return () {
      if (!watching) return;
      watching = false;
      if (--_watching > 0) return;
      _signals?.moved.removeListener(_moved);
      _people?.removeListener(_known);
      _signals = null;
      _people = null;
    };
  }

  void _moved() => unawaited(look());

  /// Recién se supo quién mira y si esto está encendido.
  void _known() {
    if (on && (_at == null || _owner != TeamPeople.shared.me)) _moved();
  }

  Future<void> look() =>
      _reading ??= _look().whenComplete(() => _reading = null);

  Future<void> _look() async {
    if (!on) return;
    try {
      _take(await _call('today_asks_v1', const {}));
    } catch (error) {
      // Quedan las últimas: no saberlo no impide preguntar.
      debugPrint('ℹ️ Today asks unavailable: ${error.runtimeType}');
    }
  }

  /// Le pregunta a [to] por la fila [key]. [id] es del mensaje: repetir el mismo
  /// envío no pregunta dos veces. Lanza si no salió.
  Future<void> ask({
    required String id,
    required String key,
    required String to,
    required String text,
  }) async {
    final answer = await _call('today_ask_v1', {
      'p_id': id,
      'p_key': key,
      'p_to': to,
      'p_text': text,
    });
    if (!_take(answer)) throw StateError('today_ask_v1');
    unawaited(TeamChats.shared.lookAtTeam());
  }

  /// «Entendido»: la fila vuelve a su tamaño. `false` si no se pudo.
  Future<bool> read(String id) async {
    try {
      return _take(await _call('today_ask_read_v1', {'p_id': id}));
    } catch (error) {
      debugPrint('⚠️ Today ask not marked: ${error.runtimeType}');
      return false;
    }
  }

  bool _take(Object? answer) {
    if (answer is! Map || answer['mode'] != 'on') return false;
    final rows = answer['asks'];
    _asks = [
      if (rows is List)
        for (final row in rows)
          if (row is Map) TodayAsk.fromJson(Map<String, dynamic>.from(row))
    ];
    _owner = TeamPeople.shared.me;
    _at = _clock();
    notifyListeners();
    return true;
  }
}
