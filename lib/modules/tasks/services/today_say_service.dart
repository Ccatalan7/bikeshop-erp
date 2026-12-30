import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../../ai_assistant/models/agent_today.dart';
import '../../ai_assistant/models/agent_today_copy.dart';
import '../models/today_handoff.dart';

/// La ficha que se nombró al decir algo nuevo: un trabajo abierto o un cliente.
@immutable
class TodaySaidLink {
  const TodaySaidLink({
    required this.isJob,
    required this.id,
    required this.label,
  });

  final bool isJob;
  final String id;
  final String label;

  static TodaySaidLink? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], label = raw['label'];
    if (id is! String || label is! String) return null;
    return TodaySaidLink(isJob: raw['kind'] == 'job', id: id, label: label);
  }
}

/// Una de las cosas que se dijeron, como quedaría. Con [key] ya está en la
/// lista y se pasa; sin ella es una tarea nueva.
@immutable
class TodaySaid {
  const TodaySaid({
    required this.title,
    this.key,
    this.personId,
    this.day,
    this.minutes,
    this.note,
    this.link,
  });

  final String title;
  final String? key;
  final String? personId;
  final DateTime? day;

  /// La hora que se dijo, en minutos desde la medianoche del taller.
  final int? minutes;
  final String? note;
  final TodaySaidLink? link;

  bool get isNew => key == null;

  TodaySaid copyWith({String? personId, DateTime? day, bool nobody = false}) =>
      TodaySaid(
        title: title,
        key: key,
        personId: nobody ? null : personId ?? this.personId,
        day: day ?? this.day,
        minutes: minutes,
        note: note,
        link: link,
      );

  static TodaySaid? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['title'];
    if (title is! String || title.trim().isEmpty) return null;
    final day = raw['day'], time = raw['time'], note = raw['note'];
    final parts = time is String ? time.split(':') : const <String>[];
    final hour = parts.length == 2 ? int.tryParse(parts[0]) : null;
    final minute = parts.length == 2 ? int.tryParse(parts[1]) : null;
    return TodaySaid(
      title: title,
      key: raw['key'] is String ? raw['key'] as String : null,
      personId: raw['person'] is String ? raw['person'] as String : null,
      day: day is String ? DateTime.tryParse('${day}T00:00:00Z') : null,
      minutes: hour == null || minute == null ? null : hour * 60 + minute,
      note: note is String && note.trim().isNotEmpty ? note.trim() : null,
      link: TodaySaidLink.fromMap(raw['link']),
    );
  }
}

/// Lo que se entendió de una frase.
@immutable
class TodaySayReading {
  const TodaySayReading({required this.items, this.isQuestion = false});

  final List<TodaySaid> items;

  /// Pregunta o pide un dato: eso lo contesta el asistente.
  final bool isQuestion;
}

/// Ordena una frase dicha en «Hoy» (`today-say`). No guarda nada.
class TodaySayService {
  TodaySayService({SupabaseClient? client}) : _client = client;

  static TodaySayService shared = TodaySayService();

  final SupabaseClient? _client;
  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Lo que la función acepta de una vez.
  static const _mostRows = 80;

  Future<TodaySayReading> read(
    String text, {
    required AgentToday today,
    required TodayTeam team,
    required DateTime now,
    String? meId,
  }) async {
    final response = await _supabase.functions.invoke('today-say', body: {
      'tenant_id': TenantService().currentTenantId,
      'text': text,
      'me': meId,
      'team': [
        // «Yo lo llamo» también es de quien manda, aunque no esté en la lista.
        for (final person in team.people)
          if (!person.isRemote || person.employeeId == meId)
            {'id': person.employeeId, 'name': person.name},
      ],
      'rows': [
        for (final card in today.cards.take(_mostRows))
          {
            'key': card.key,
            'title': agentTodayLine(card.item, now: now).title,
            'detail': _detail(card.item, now),
          },
      ],
    }).timeout(const Duration(seconds: 25));
    final data = response.data;
    if (data is! Map || data['ok'] != true) {
      throw StateError('today-say did not answer');
    }
    return TodaySayReading(
      isQuestion: data['question'] == true,
      items: [
        if (data['items'] case final List list)
          for (final raw in list)
            if (TodaySaid.fromMap(raw) case final item?) item,
      ],
    );
  }

  static String? _detail(AgentTodayItem item, DateTime now) {
    final job = item.job;
    final parts = [
      agentTodayLine(item, now: now).label,
      if (job != null) ...[job.number, job.bike],
    ].whereType<String>().where((part) => part.trim().isNotEmpty);
    final text = parts.toSet().join(' · ');
    if (text.isEmpty) return null;
    return text.length > 240 ? text.substring(0, 240) : text;
  }
}
