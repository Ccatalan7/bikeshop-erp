import 'dart:async';

import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';

/// Responde como `agent_today_v1` y `agent_today_mark_v1` (20261216150000) sin
/// una base. Todo nombre, número y cita es inventado.
class FakeAgentTodayService implements AgentTodayService {
  FakeAgentTodayService({List<Map<String, Object?>>? items})
      : items = items ?? defaultItems();

  List<Map<String, Object?>> items;
  List<Map<String, Object?>> done = [];
  List<Map<String, Object?>> events = [];
  bool isOwner = false;
  int loads = 0;

  /// `decisión llave`, en orden.
  final marks = <String>[];
  final answers = <String, String?>{};
  List<Map<String, Object?>> questions = [
    {
      'id': 'q1',
      'question': '¿Cuándo se pide abono?',
      'context': 'Hay dos casos.'
    },
    {'id': 'q2', 'question': '¿Quién abre el sábado?'},
  ];

  Object? loadError;
  Object? markError;
  Object? answerError;
  Completer<void>? holdLoad;

  /// Miércoles 16 de diciembre de 2026, 10:32 en Chile.
  static final now = DateTime.utc(2026, 12, 16, 13, 32);

  static List<Map<String, Object?>> defaultItems() => [
        {
          'key': 'ask:a1',
          'kind': 'job_lines',
          'group': 'first',
          'customer': {'id': 'c1', 'name': 'Camila Rojas'},
          'conversation_id': 'conv-1',
          'job': {
            'id': 'job-1',
            'number': 'PG-00101',
            'bike': 'Marca Uno',
            'total': 21000,
          },
          'ask': {
            'id': 'a1',
            'title': 'Agregar caliper a PG-00101',
            'lines': [
              {'nombre': 'Caliper', 'cantidad': 1, 'precio': 9000},
            ],
            'total_after': 30000,
            'messages': [
              {
                'text': 'con el caliper queda en 30',
                'at': '2026-12-15T21:56:00Z',
                'by': 'Ana',
              },
              {
                'text': 'dale',
                'at': '2026-12-15T21:58:00Z',
                'from_customer': true,
              },
            ],
          },
        },
        {
          'key': 'job:job-2:reply:0',
          'kind': 'job_reply',
          'group': 'first',
          'customer': {'id': 'c2', 'name': 'Pedro Soto'},
          'conversation_id': 'conv-2',
          'job': {'id': 'job-2', 'number': 'PG-00102', 'bike': 'Marca Dos'},
          'chat': {
            'text': '¿Cómo va mi bici?',
            'at': '2026-12-15T16:55:00Z',
            'from_customer': true,
            'channel': 'whatsapp',
          },
        },
        {
          'key': 'job:job-3:job_pickup',
          'kind': 'job_pickup',
          'group': 'pickup',
          'customer': {'id': 'c3', 'name': 'Elena Vidal'},
          'conversation_id': 'conv-3',
          'job': {
            'id': 'job-3',
            'number': 'PG-00103',
            'bike': 'Marca Tres',
            'balance': 52000,
            'since': '2026-12-15T21:00:00Z',
          },
          'visit': {
            'from': '2026-12-16T20:00:00Z',
            'to': '2026-12-16T20:00:00Z',
            'purpose': 'pickup',
            'said': 'paso como a las 5',
          },
        },
        {
          'key': 'job:job-4:job_workshop',
          'kind': 'job_workshop',
          'group': 'workshop',
          'customer': {'id': 'c4', 'name': 'Marta Díaz'},
          'job': {
            'id': 'job-4',
            'number': 'PG-00104',
            'bike': 'Marca Cuatro',
            'status': 'EN_CURSO',
            'step': 'finish',
            'total': 22000,
            'since': '2026-12-14T15:00:00Z',
          },
        },
        {
          'key': 'questions:2026-12-16',
          'kind': 'questions',
          'group': 'calm',
          'count': 2,
        },
        {
          'key': 'order:o1:coming',
          'kind': 'order_coming',
          'group': 'coming',
          'order': {
            'id': 'o1',
            'supplier': 'Distribuidora Valle',
            'carrier': 'Transporte',
            'shipped_at': '2026-12-15T13:40:00Z',
            'due': 13150,
            'lines': 11,
          },
        },
      ];

  Map<String, Object?> get json => {
        'day': '2026-12-16',
        'now': now.toIso8601String(),
        'is_owner': isOwner,
        'hours': {
          'opens_at': '2026-12-16T13:30:00Z',
          'closes_at': '2026-12-16T22:00:00Z',
        },
        'rhythm': {'quiet_until': 11, 'busiest': 18},
        'items': [
          for (final item in items)
            if (!_hidden.contains(item['key'])) item,
        ],
        'later': _hidden.length,
        'done': done,
        'claude': events,
      };

  final _hidden = <Object?>{};

  @override
  Future<AgentToday> load() async {
    loads++;
    final answer = json;
    final error = loadError;
    await holdLoad?.future;
    if (error != null) throw error;
    return AgentToday.fromMap(answer)!;
  }

  @override
  Future<void> mark(
    AgentTodayItem item,
    AgentTodayDecision decision, {
    DateTime? until,
  }) async {
    if (markError case final error?) throw error;
    marks.add('${decision.code} ${item.key}');
    if (decision.hidesItem) _hidden.add(item.key);
    if (decision == AgentTodayDecision.back) _hidden.remove(item.key);
  }

  /// Lo que alguien volvió a abrir.
  final reopened = <String>[];
  Object? reopenError;

  @override
  Future<void> reopen(String reopenId) async {
    if (reopenError case final error?) throw error;
    reopened.add(reopenId);
    done = [
      for (final item in done)
        if (item['reopen_id'] != reopenId) item,
    ];
  }

  @override
  Future<List<AgentTodayQuestion>> loadQuestions() async => [
        for (final question in questions)
          if (!answers.containsKey(question['id']))
            AgentTodayQuestion.fromMap(question)!,
      ];

  @override
  Future<void> answerQuestion(String id, String? answer) async {
    if (answerError case final error?) throw error;
    answers[id] = answer;
  }

  /// Lo que se vio de cada insumo.
  final shelf = <String, StockSeen>{};
  Object? shelfError;

  @override
  Future<void> checkShelf(String needKey, StockSeen seen) async {
    if (shelfError case final error?) throw error;
    shelf[needKey] = seen;
  }
}
