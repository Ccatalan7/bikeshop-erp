import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../bikeshop/models/job_parts_copy.dart' show jobPartDay, jobPartDays;
import 'team_people.dart';

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

List<Map<String, dynamic>> _maps(Object? value) => [
      if (value is List)
        for (final one in value)
          if (one is Map) Map<String, dynamic>.from(one)
    ];

/// Qué pasó con lo que escribí: si se le avisó y cuándo lo vio.
@immutable
class TeamReceipt {
  const TeamReceipt({this.rangAt, this.seenAt, this.waits = false});

  factory TeamReceipt.fromJson(Map<String, dynamic> json) => TeamReceipt(
        rangAt: _time(json['rang_at']),
        seenAt: _time(json['seen_at']),
        waits: json['waits'] == true,
      );

  final DateTime? rangAt;
  final DateTime? seenAt;

  /// Suena después: cuando abra el taller o llegue.
  final bool waits;
}

/// Un mensaje que espera respuesta de un compañero (`team_questions`,
/// 20261231046000).
@immutable
class TeamQuestion {
  const TeamQuestion({
    required this.id,
    required this.chatId,
    required this.at,
    this.words = '',
    this.mine = false,
    this.onItAt,
    this.answeredAt,
    this.answerId,
  });

  factory TeamQuestion.fromJson(Map<String, dynamic> json) => TeamQuestion(
        id: json['id'] as String,
        chatId: json['chat_id'] as String,
        at: _time(json['at']) ?? DateTime.now(),
        words: (json['words'] as String?) ?? '',
        mine: json['mine'] == true,
        onItAt: _time(json['on_it_at']),
        answeredAt: _time(json['answered_at']),
        answerId: json['answer_id'] as String?,
      );

  /// El mensaje.
  final String id;
  final String chatId;
  final DateTime at;
  final String words;

  /// La hice yo; si no, me la hicieron.
  final bool mine;

  /// Contestó «Lo reviso» o «Estoy atendiendo»: la vio y viene.
  final DateTime? onItAt;
  final DateTime? answeredAt;
  final String? answerId;

  bool get open => answeredAt == null;
}

/// En qué va un repuesto anotado desde un mensaje.
enum TeamNeedStep { missing, ordered, coming, arrived, here, placed }

/// Un repuesto que quedó por pedir desde un mensaje (`team_message_needs`,
/// 20261231048000). Es el del trabajo: avanza con él.
@immutable
class TeamNeed {
  const TeamNeed({
    required this.id,
    required this.messageId,
    required this.jobId,
    required this.name,
    this.quantity = 1,
    this.step = TeamNeedStep.missing,
    this.on,
    this.heard = false,
    this.photo,
    this.by,
    this.mine = false,
  });

  factory TeamNeed.fromJson(Map<String, dynamic> json) => TeamNeed(
        id: json['id'] as String,
        messageId: json['message_id'] as String,
        jobId: json['job_id'] as String,
        name: (json['name'] as String?) ?? '',
        quantity: (json['quantity'] as num?)?.round() ?? 1,
        step: TeamNeedStep.values.asNameMap()[json['step']] ??
            TeamNeedStep.missing,
        on: _time(json['on']),
        heard: json['heard'] == true,
        photo: json['photo'] as String?,
        by: json['by'] as String?,
        mine: json['mine'] == true,
      );

  final String id;
  final String messageId;
  final String jobId;
  final String name;
  final int quantity;
  final TeamNeedStep step;

  /// El día en que debiera llegar.
  final DateTime? on;

  /// El taller le dijo al cliente que ya lo pidió: falta confirmarlo.
  final bool heard;
  final String? photo;

  /// Quién lo anotó.
  final String? by;
  final bool mine;

  /// `Por pedir`, `Pedido · llega el vie 2`, `En el taller`.
  String words({required DateTime now}) {
    final day = on;
    final arrival = day == null
        ? ''
        : jobPartDays(day, now: now) > 0
            ? ' · debía llegar ${jobPartDay(day, now: now)}'
            : ' · llega ${jobPartDay(day, now: now)}';
    return switch (step) {
      TeamNeedStep.missing => heard ? 'Pedido por confirmar' : 'Por pedir',
      TeamNeedStep.ordered => 'Pedido$arrival',
      TeamNeedStep.coming => 'En camino$arrival',
      TeamNeedStep.arrived => 'Llegó la caja',
      TeamNeedStep.here => 'En el taller',
      TeamNeedStep.placed => 'Puesto',
    };
  }
}

/// Un chat directo del equipo: lo que pasó con mis mensajes y sus preguntas, y
/// lo que quedó por pedir.
@immutable
class TeamChatState {
  const TeamChatState({
    this.sent = const {},
    this.questions = const [],
    this.needs = const [],
    this.mayRingNow = false,
  });

  factory TeamChatState.fromJson(Map<String, dynamic> json) => TeamChatState(
        mayRingNow: json['ring_now'] == true,
        sent: {
          for (final one in _maps(json['sent']))
            one['id'] as String: TeamReceipt.fromJson(one)
        },
        questions: [
          for (final one in _maps(json['questions'])) TeamQuestion.fromJson(one)
        ],
        needs: [for (final one in _maps(json['needs'])) TeamNeed.fromJson(one)],
      );

  /// Quien mira puede pedir que suene con el taller cerrado (20261231870000).
  final bool mayRingNow;

  /// Por mensaje, del más antiguo al más nuevo.
  final Map<String, TeamReceipt> sent;

  /// De la más antigua a la más nueva.
  final List<TeamQuestion> questions;
  final List<TeamNeed> needs;

  /// Lo que se anotó desde ese mensaje.
  List<TeamNeed> needsOf(String messageId) => [
        for (final one in needs)
          if (one.messageId == messageId) one
      ];

  TeamQuestion? question(String messageId) {
    for (final one in questions) {
      if (one.id == messageId) return one;
    }
    return null;
  }

  /// Las que me toca contestar.
  Iterable<TeamQuestion> get asksMe =>
      questions.where((one) => one.open && !one.mine);

  /// Lo último que escribí todavía no le llega.
  bool get lastWaits {
    final last = sent.values.lastOrNull;
    return last != null &&
        last.waits &&
        last.rangAt == null &&
        last.seenAt == null;
  }

  /// Se dice bajo el último que vio y bajo el último: en cada uno sería repetir.
  bool tells(String messageId) {
    if (sent.isEmpty) return false;
    if (sent.keys.last == messageId) return true;
    String? seen;
    for (final MapEntry(:key, :value) in sent.entries) {
      if (value.seenAt != null) seen = key;
    }
    return seen == messageId;
  }
}

/// Un compañero en la lista: lo último que se escribieron y lo que se deben.
@immutable
class TeamRow {
  const TeamRow({
    required this.person,
    this.chatId,
    this.unread = 0,
    this.lastAt,
    this.lastMine = false,
    this.lastWords = '',
    this.asksMe = const [],
    this.iAsk = const [],
    this.unseen = 0,
    this.unseenFrom,
  });

  factory TeamRow.fromJson(Map<String, dynamic> json) {
    final last = json['last'], unseen = json['unseen'];
    return TeamRow(
      person: TeamPerson.fromJson(json),
      chatId: json['chat_id'] as String?,
      unread: (json['unread'] as num?)?.toInt() ?? 0,
      lastAt: last is Map ? _time(last['at']) : null,
      lastMine: last is Map && last['mine'] == true,
      lastWords: last is Map ? (last['words'] as String?) ?? '' : '',
      asksMe: [
        for (final one in _maps(json['asks_me'])) TeamQuestion.fromJson(one)
      ],
      iAsk: [
        for (final one in _maps(json['i_ask'])) TeamQuestion.fromJson(one)
      ],
      unseen: unseen is Map ? (unseen['count'] as num?)?.toInt() ?? 0 : 0,
      unseenFrom: unseen is Map ? unseen['from'] as String? : null,
    );
  }

  final TeamPerson person;
  final String? chatId;
  final int unread;
  final DateTime? lastAt;
  final bool lastMine;
  final String lastWords;
  final List<TeamQuestion> asksMe;
  final List<TeamQuestion> iAsk;

  /// Lo que otros le escribieron y no ha visto, si está en el taller: de quién,
  /// nunca qué dice.
  final int unseen;
  final String? unseenFrom;
}

/// Los chats del equipo: vistos, preguntas y la lista. Vive mientras
/// `team_chat_mode` está encendido; apagado contesta vacío y no pregunta nada.
class TeamChats extends ChangeNotifier {
  TeamChats({
    Future<Object?> Function(String name, Map<String, dynamic> params)? call,
  }) : _call = call ??
            ((name, params) =>
                Supabase.instance.client.rpc(name, params: params));

  static TeamChats shared = TeamChats();

  final Future<Object?> Function(String name, Map<String, dynamic> params)
      _call;

  final Map<String, TeamChatState> _chats = {};
  List<TeamRow> _rows = const [];
  bool _listed = false;
  bool _failed = false;
  String? _owner;

  /// Los chats a la vista, y cuántas veces.
  final Map<String, int> _watched = {};
  final Set<String> _changed = {};

  /// Cambió algo más que un aviso: también la lista.
  bool _listChanged = false;
  Timer? _soon;
  bool _disposed = false;

  TeamPeople get _people => TeamPeople.shared;

  bool get on => _people.chats;

  /// Cambia cuando se movió algo en un chat del equipo: un mensaje, una
  /// respuesta, algo que se anotó. Lo que se lee aparte espera esta señal.
  final ValueNotifier<int> moved = ValueNotifier(0);

  /// Otra cuenta en este equipo no hereda lo de la anterior.
  void _keepOwner() {
    final me = _people.me;
    if (_owner == me) return;
    _owner = me;
    _chats.clear();
    _rows = const [];
    _listed = false;
    _failed = false;
  }

  /// [chatId] si es un chat directo y ya se leyó.
  TeamChatState? of(String chatId) =>
      on && _owner == _people.me ? _chats[chatId] : null;

  List<TeamRow> get rows => on && _owner == _people.me ? _rows : const [];

  /// La lista ya llegó, aunque venga vacía.
  bool get listed => _listed && _owner == _people.me;

  /// Se pidió, no llegó y no hay una anterior que mostrar.
  bool get failed => _failed && !listed;

  /// Las preguntas que me toca contestar.
  int get asksMe => rows.fold(0, (sum, row) => sum + row.asksMe.length);

  /// Se lee mientras alguien lo mira; devuelve cómo dejar de mirarlo.
  VoidCallback watch(String chatId) {
    _watched.update(chatId, (count) => count + 1, ifAbsent: () => 1);
    unawaited(lookAtChat(chatId));
    var watching = true;
    return () {
      if (!watching) return;
      watching = false;
      final left = (_watched[chatId] ?? 1) - 1;
      left <= 0 ? _watched.remove(chatId) : _watched[chatId] = left;
    };
  }

  /// Algo cambió en ese chat del equipo. Varios avisos juntos son una lectura.
  /// [receipt]: sólo salió el aviso de un mensaje, y eso va bajo él.
  void changed(String chatId, {bool receipt = false}) {
    if (!on || _disposed) return;
    _changed.add(chatId);
    if (!receipt) _listChanged = true;
    _soon ??= Timer(const Duration(milliseconds: 250), () {
      _soon = null;
      final ids = _changed.where(_watched.containsKey).toList();
      final listChanged = _listChanged;
      _changed.clear();
      _listChanged = false;
      for (final id in ids) {
        unawaited(lookAtChat(id));
      }
      if (!listChanged) return;
      unawaited(lookAtTeam());
      moved.value++;
    });
  }

  /// Al abrir la app, y cuando vuelve la señal: si está puesto, la lista y lo
  /// que esté a la vista.
  Future<void> start({Duration freshFor = Duration.zero}) async {
    await _people.refresh(freshFor: freshFor);
    if (_disposed) return;
    moved.value++;
    await Future.wait([
      lookAtTeam(),
      for (final id in _watched.keys.toList()) lookAtChat(id),
    ]);
  }

  Future<void> lookAtChat(String chatId) async {
    final me = _people.me;
    if (!on || me == null) return;
    try {
      final answer = await _call('team_chat_v1', {'p_conversation_id': chatId});
      if (_people.me != me || _disposed || answer is! Map) return;
      _keepOwner();
      answer['mode'] == 'on'
          ? _chats[chatId] =
              TeamChatState.fromJson(Map<String, dynamic>.from(answer))
          : _chats.remove(chatId);
      notifyListeners();
    } catch (error) {
      // Queda lo último: no saberlo no impide leer ni escribir.
      debugPrint('ℹ️ Team chat unavailable: ${error.runtimeType}');
    }
  }

  Future<void> lookAtTeam() async {
    final me = _people.me;
    if (!on || me == null) return;
    try {
      final answer = await _call('team_inbox_v1', const {});
      if (_people.me != me || _disposed || answer is! Map) return;
      _keepOwner();
      _failed = answer['mode'] != 'on';
      if (!_failed) {
        _rows = [
          for (final one in _maps(answer['people'])) TeamRow.fromJson(one)
        ];
        _listed = true;
        _people.take({...answer, 'chat': true});
      } else {
        // Lo apagaron con la bandeja abierta: no viene ninguna lista.
        unawaited(_people.refresh());
      }
      notifyListeners();
    } catch (error) {
      debugPrint('ℹ️ Team inbox unavailable: ${error.runtimeType}');
      if (_people.me != me || _disposed) return;
      _failed = true;
      notifyListeners();
    }
  }

  /// `ask`: que espere respuesta. `drop`: ya no. `again`: lo que contestó no
  /// alcanza. `false` si no se pudo.
  Future<bool> act(String chatId, String messageId, String action) async {
    try {
      await _call(
          'team_question_v1', {'p_message_id': messageId, 'p_action': action});
      await Future.wait([lookAtChat(chatId), lookAtTeam()]);
      return true;
    } catch (error) {
      debugPrint('⚠️ Team question not changed: ${error.runtimeType}');
      return false;
    }
  }

  /// Que lo mío que espera en ese chat le llegue ya. `false` si no salió. Que
  /// llegó lo dice después su aviso, con la señal en vivo.
  Future<bool> ringNow(String messageId) async {
    try {
      final answer =
          await _call('team_ring_now_v1', {'p_message_id': messageId});
      return answer is Map && ((answer['told'] as num?) ?? 0) > 0;
    } catch (error) {
      debugPrint('⚠️ Team message not rung: ${error.runtimeType}');
      return false;
    }
  }

  /// Anota en [jobId] lo que ese mensaje dice que hay que pedir. Lanza si no
  /// quedó anotado.
  Future<void> note(
    String chatId,
    String messageId, {
    required String jobId,
    required String name,
    String? productId,
    double quantity = 1,
  }) async {
    final answer = await _call('team_need_v1', {
      'p_message_id': messageId,
      'p_job_id': jobId,
      'p_name': name,
      'p_product_id': productId,
      'p_quantity': quantity,
    });
    if (answer is! Map || answer['mode'] != 'on') {
      throw StateError(
          'team_need_v1: ${answer is Map ? answer['mode'] : null}');
    }
    await lookAtChat(chatId);
  }

  /// De qué habla una foto o una nota de voz, que se envían sin esa parte.
  Future<void> tellAbout(String messageId, Map<String, Object?> about) async {
    try {
      await _call(
          'team_about_v1', {'p_message_id': messageId, 'p_about': about});
    } catch (error) {
      // El mensaje ya salió: queda sin su tarjeta.
      debugPrint('⚠️ Team message about not saved: ${error.runtimeType}');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _soon?.cancel();
    moved.dispose();
    super.dispose();
  }
}
