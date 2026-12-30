import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../ai_assistant/models/ai_assistant_reference.dart';
import '../../ai_assistant/services/ai_assistant_reference_picker.dart';
import '../models/message.dart';
import 'team_people.dart';

/// Lo que se cita en un mensaje, como se nombra en el taller: «Crown verde», de
/// quién es y en qué está (`team_cards_v1`, 20261231047000).
@immutable
class TeamCard {
  const TeamCard({required this.title, this.sub, this.photo});

  factory TeamCard.fromJson(Map<String, dynamic> json) => TeamCard(
        title: (json['title'] as String?) ?? '',
        sub: json['sub'] as String?,
        photo: json['photo'] as String?,
      );

  final String title;
  final String? sub;
  final String? photo;
}

/// De qué cosa sin ficha se habla: lo que se preguntó desde una fila de «Hoy»
/// como «Contar la caja». Nulo si tiene ficha: ésa la dice su tarjeta.
String? teamLooseAboutOf(Message message) {
  final raw = message.metadata['about'];
  final label = raw is Map ? raw['label'] : null;
  return label is String &&
          label.trim().isNotEmpty &&
          teamAboutOf(message) == null
      ? label.trim()
      : null;
}

/// De qué habla [message], si cita algo.
AIAssistantReference? teamAboutOf(Message message) {
  final raw = message.metadata['about'];
  if (raw is! Map) return null;
  final kind = AIAssistantReferenceKind.fromWire(raw['kind']);
  final id = raw['id'], label = raw['label'];
  if (kind == null || id is! String) return null;
  try {
    return AIAssistantReference(
        kind: kind, id: id, label: label is String ? label : '');
  } on ArgumentError {
    return null;
  }
}

/// Las tarjetas de lo citado. Las de una pantalla se piden juntas, y cada una se
/// vuelve a leer a los dos minutos: el trabajo avanza mientras se conversa.
class TeamCards extends ChangeNotifier {
  TeamCards({
    Future<Object?> Function(List<Map<String, Object?>> references)? read,
    AIAssistantReferenceSearch search = searchAIAssistantReferences,
    DateTime Function()? clock,
  })  : _read = read ??
            ((references) => Supabase.instance.client
                .rpc('team_cards_v1', params: {'p_refs': references})),
        _search = search,
        _clock = clock ?? DateTime.now;

  static TeamCards shared = TeamCards();

  static const _freshFor = Duration(minutes: 2);
  static const _most = 40;

  final Future<Object?> Function(List<Map<String, Object?>> references) _read;
  final AIAssistantReferenceSearch _search;
  final DateTime Function() _clock;

  final Map<String, (TeamCard?, DateTime)> _known = {};
  final Map<String, AIAssistantReference> _wanted = {};
  String? _owner;
  Timer? _soon;

  static String _key(String kind, String id) => '$kind $id';

  /// Lo último que se supo, sin esperar. Si falta o está viejo, lo pide.
  TeamCard? of(AIAssistantReference about) {
    final me = TeamPeople.shared.me;
    if (_owner != me) {
      _owner = me;
      _known.clear();
    }
    final key = _key(about.kind.wireValue, about.id);
    final known = _known[key];
    if (known == null || _clock().difference(known.$2) > _freshFor) {
      _wanted[key] = about;
      _soon ??= Timer(const Duration(milliseconds: 40), () {
        _soon = null;
        unawaited(_load());
      });
    }
    return known?.$1;
  }

  /// Lo que se puede citar en el chat del equipo. Sin buscar todavía, los
  /// trabajos van primero: casi siempre se habla de una bici.
  Future<List<AIAssistantReferenceOption>> findAny(
    String query,
    List<AIAssistantReference> open,
    String before,
  ) async {
    final found =
        await _search(query, open, before.trim().isEmpty ? 'trabajo ' : before);
    bool first(AIAssistantReferenceOption option) =>
        option.group == AIAssistantReferenceGroup.match ||
        option.group == AIAssistantReferenceGroup.open ||
        option.reference.kind == AIAssistantReferenceKind.workshopJob;
    return [...found.where(first), ...found.where((one) => !first(one))];
  }

  /// Sólo trabajos, para decir de cuál es un repuesto.
  Future<List<AIAssistantReferenceOption>> findJobs(
    String query,
    List<AIAssistantReference> open,
    String before,
  ) async =>
      [
        for (final option in await _search(query, open, 'trabajo '))
          if (option.reference.kind == AIAssistantReferenceKind.workshopJob)
            option
      ];

  Future<void> _load() async {
    final asked = Map.fromEntries(_wanted.entries.take(_most));
    _wanted.removeWhere((key, _) => asked.containsKey(key));
    if (asked.isEmpty) return;
    final owner = _owner, now = _clock();
    // Aunque falle no se pregunta en cada cuadro.
    for (final key in asked.keys) {
      _known[key] = (_known[key]?.$1, now);
    }
    try {
      final answer = await _read([
        for (final about in asked.values)
          {'kind': about.kind.wireValue, 'id': about.id}
      ]);
      if (_owner != owner || answer is! List) return;
      for (final one in answer) {
        if (one is! Map) continue;
        _known[_key('${one['kind']}', '${one['id']}')] =
            (TeamCard.fromJson(Map<String, dynamic>.from(one)), now);
      }
      notifyListeners();
    } catch (error) {
      debugPrint('ℹ️ Team cards unavailable: ${error.runtimeType}');
    }
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }
}
