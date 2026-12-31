import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/utils/shop_time.dart';
import '../models/conversation.dart';

/// Cuándo le suena un mensaje a alguien del equipo.
enum TeamRings { now, opening, no }

/// Por qué no le suena: en qué está su teléfono con los avisos.
enum TeamSilence {
  /// Un iPhone que entra por Safari: falta agregar la página a Inicio.
  needsIcon('needs_icon'),
  off('off'),
  blocked('blocked'),
  noPhone('');

  const TeamSilence(this.wire);
  final String wire;
}

/// Alguien del equipo, como lo dice `team_people_v1` (20261231043000).
@immutable
class TeamPerson {
  const TeamPerson({
    required this.userId,
    required this.name,
    this.fullName = '',
    this.photo,
    this.me = false,
    this.here = false,
    this.out = false,
    this.rings = TeamRings.no,
    this.ringsAt,
    this.phone,
    this.silence = TeamSilence.noPhone,
  });

  factory TeamPerson.fromJson(Map<String, dynamic> json) => TeamPerson(
        userId: json['user_id'] as String,
        name: (json['name'] as String?) ?? '',
        fullName: (json['full_name'] as String?) ?? '',
        photo: json['photo'] as String?,
        me: json['me'] == true,
        here: json['here'] == true,
        out: json['out'] == true,
        rings: switch (json['rings']) {
          'now' => TeamRings.now,
          'opening' => TeamRings.opening,
          _ => TeamRings.no,
        },
        ringsAt: DateTime.tryParse((json['rings_at'] as String?) ?? ''),
        phone: _phoneOnly(json['phone'] as String?),
        silence: TeamSilence.values.firstWhere(
          (one) => one.wire == json['why'],
          orElse: () => TeamSilence.noPhone,
        ),
      );

  final String userId;
  final String name;
  final String fullName;
  final String? photo;
  final bool me;

  /// Marcó su entrada y no ha salido.
  final bool here;

  /// Marca asistencia y ahora no está. De quien trabaja a distancia no se dice.
  final bool out;
  final TeamRings rings;

  /// A qué hora le suena, si ahora no.
  final DateTime? ringsAt;
  final String? phone;
  final TeamSilence silence;

  String? get place => here
      ? 'En el taller'
      : out
          ? 'Fuera del taller'
          : null;

  /// «le suena en su iPhone», «aviso mañana a las 10:30», «no le suena». Antes de
  /// abrir no le llega nada, ni con sonido ni sin él: por eso ahí dice «aviso».
  /// La hora es la del taller, también para quien escribe desde otro país.
  String ringWords({required DateTime now, bool short = false}) {
    switch (rings) {
      case TeamRings.now:
        return short || phone == null ? 'le suena' : 'le suena en su $phone';
      case TeamRings.no:
        return 'no le suena';
      case TeamRings.opening:
        final at = ringsAt;
        if (at == null) return 'aviso al abrir';
        final there = shopTime(at), here = shopTime(now);
        final days = DateTime.utc(there.year, there.month, there.day)
            .difference(DateTime.utc(here.year, here.month, here.day))
            .inDays;
        String two(int value) => value.toString().padLeft(2, '0');
        final hour = 'a las ${two(there.hour)}:${two(there.minute)}';
        return switch (days) {
          0 => 'aviso $hour',
          1 => 'aviso mañana $hour',
          _ => 'aviso el ${_weekdays[there.weekday - 1]} $hour',
        };
    }
  }

  /// Android le pone al teléfono el nombre de su dueño («Ana's S23 Ultra»): aquí
  /// va «su S23 Ultra».
  static String? _phoneOnly(String? name) {
    final only = name
        ?.replaceFirst(RegExp(r"^.+?['’]s\s+"), '')
        .replaceFirst(RegExp(r'\s+de\s+.+$'), '')
        .trim();
    if (only == null || only.isEmpty) return null;
    return const {'Celular', 'Teléfono', 'Tablet'}.contains(only)
        ? only.toLowerCase()
        : only;
  }

  static const _weekdays = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];

  /// Lo que le falta a su teléfono para sonar.
  String get silenceWords {
    final where = phone == null ? '' : ' en su $phone';
    return switch (silence) {
      TeamSilence.needsIcon => 'Falta el ícono$where',
      TeamSilence.off => 'Sin activar$where',
      TeamSilence.blocked => 'Bloqueados$where',
      TeamSilence.noPhone => 'Ningún teléfono con avisos',
    };
  }
}

/// El equipo: quién está en el taller y a quién le suena un mensaje.
class TeamPeople extends ChangeNotifier {
  TeamPeople({
    Future<Object?> Function()? read,
    String? Function()? me,
    DateTime Function()? clock,
  })  : _read = read ??
            (() async => Supabase.instance.client.rpc('team_people_v1')),
        _me = me ?? (() => Supabase.instance.client.auth.currentUser?.id),
        _clock = clock ?? DateTime.now;

  static TeamPeople shared = TeamPeople();

  final Future<Object?> Function() _read;
  final String? Function() _me;
  final DateTime Function() _clock;

  List<TeamPerson> _people = const [];
  bool _chats = false;
  String? _owner;
  DateTime? _at;
  Future<void>? _reading;

  /// En el orden en que se muestran: primero quien está en el taller.
  List<TeamPerson> get people => _owner == _me() ? _people : const [];

  /// Si el equipo tiene su bandeja y sus preguntas (`team_chat_mode`).
  bool get chats => _chats && _owner == _me();

  String? get me => _me();

  TeamPerson? of(String? userId) {
    if (userId == null) return null;
    for (final person in people) {
      if (person.userId == userId) return person;
    }
    return null;
  }

  /// La otra persona de un chat directo del equipo. En uno de grupo, de tareas o
  /// con un cliente no hay una sola.
  String? mateOf(Conversation chat) {
    final me = _me();
    if (me == null ||
        !chat.isInternal ||
        chat.isGroup ||
        chat.isTaskThread ||
        chat.isTaskChannel) {
      return null;
    }
    final others = {
      for (final id in chat.participantIds)
        if (id != me) id
    };
    return others.length == 1 ? others.single : null;
  }

  /// Lo lee, salvo que lo haya leído hace menos de [freshFor]. Si no se pudo,
  /// queda lo último: no saberlo no impide escribir.
  Future<void> refresh({Duration freshFor = Duration.zero}) {
    final me = _me();
    if (me == null) return Future.value();
    final at = _at;
    if (_owner == me &&
        at != null &&
        _clock().difference(at).abs() < freshFor) {
      return Future.value();
    }
    return _reading ??= _load(me).whenComplete(() => _reading = null);
  }

  Future<void> _load(String me) async {
    try {
      final answer = await _read();
      if (_me() == me && answer is Map) take(answer);
    } catch (error) {
      debugPrint('ℹ️ Team people unavailable: ${error.runtimeType}');
    }
  }

  /// Lo que contestó la base, aquí o en `team_inbox_v1`, que trae las mismas
  /// personas.
  void take(Map<dynamic, dynamic> answer) {
    final rows = answer['people'];
    _people = [
      if (rows is List)
        for (final row in rows)
          if (row is Map) TeamPerson.fromJson(Map<String, dynamic>.from(row))
    ];
    _chats = answer['chat'] == true;
    _owner = _me();
    _at = _clock();
    notifyListeners();
  }
}
