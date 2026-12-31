import 'dart:async';

import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';

import 'fake_shop_manual_service.dart';

/// Responde como `agent_today_v1` y `agent_today_mark_v1` (20261216150000) sin
/// una base. Todo nombre, número y cita es inventado.
class FakeAgentTodayService implements AgentTodayService {
  FakeAgentTodayService({List<Map<String, Object?>>? items, this.manual})
      : items = items ?? defaultItems();

  List<Map<String, Object?>> items;

  /// Lo que el manual pone delante hoy. Nulo: nada.
  final FakeShopManualService? manual;

  /// Las fotos que le faltan a la tienda: `{'left': 3, 'waiting': 50}`.
  Map<String, Object?>? photos;
  List<Map<String, Object?>> done = [];
  List<Map<String, Object?>> events = [];
  bool isOwner = false;
  bool transferActive = false;

  /// La base la manda ordenada por lo que pesa.
  bool byWeight = false;
  DateTime? nextTransferAt;

  /// Cuándo abre y cierra, si no es el día inventado de siempre.
  (String, String)? hours;
  Map<String, Object?>? closing;

  /// Los pagos que va a contestar la cartola, y hasta qué día llega la última.
  ({List<Map<String, Object?>> items, String through})? statement;

  /// Las que vuelven solas. Nulo: apagado, sólo se cuentan.
  List<Map<String, Object?>>? returns;

  /// Lo que se dejó esperando: sus llaves y qué espera.
  final waits = <({List<String> keys, AgentTodayWait wait})>[];

  /// Quién está y quién sigue. Nulo: repartir está apagado.
  Map<String, Object?>? team;

  /// Lo que tiene Claude (`today_claude_work`). Nulo: no se le puede pasar nada.
  List<Map<String, Object?>>? taken;
  DateTime? scheduledDay;
  final untilByKey = <String, DateTime?>{};
  int loads = 0;

  /// `decisión llave`, en orden.
  final marks = <String>[];
  Object? loadError;
  Object? markError;
  Completer<void>? holdLoad;
  List<QuickReviewTask> reviews = [];
  int reviewLoads = 0;
  Object? reviewError;
  Completer<void>? holdReviews;

  /// Lo que contesta `agent_today_marks_v1`.
  AgentTodayMarks marksNow = const AgentTodayMarks();
  Object? marksError;
  final marksAsked = <DateTime>[];

  @override
  Future<AgentTodayMarks> marksSince(DateTime since) async {
    marksAsked.add(since);
    if (marksError case final error?) throw error;
    return marksNow;
  }

  @override
  Future<List<QuickReviewTask>> quickReviews() async {
    reviewLoads++;
    final tasks = reviews;
    await holdReviews?.future;
    if (reviewError case final error?) throw error;
    return tasks;
  }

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
          'key': 'ask:a9',
          'kind': 'ask',
          'group': 'calm',
          'customer': {'id': 'c9', 'name': 'Rosa León'},
          'conversation_id': 'conv-9',
          'ask': {'id': 'a9', 'title': 'Preguntar si quiere otra bici'},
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
        'day': scheduledDay?.toIso8601String().split('T').first ?? '2026-12-16',
        'now': now.toIso8601String(),
        'is_owner': isOwner,
        'transfer_active': transferActive,
        'by_weight': byWeight,
        'next_transfer_at': nextTransferAt?.toIso8601String(),
        if (closing != null) 'closing': closing,
        if (team != null) 'team': team,
        if (taken != null) 'taken': {'works': taken},
        if (statement case final waiting?)
          'waiting': {
            'through': waiting.through,
            'items': [
              for (final item in waiting.items)
                if (!_hidden.contains(item['key'])) item,
            ],
          },
        'hours': {
          'opens_at': hours?.$1 ?? '2026-12-16T13:30:00Z',
          'closes_at':
              closing?['closes_at'] ?? hours?.$2 ?? '2026-12-16T22:00:00Z',
        },
        'rhythm': {'quiet_until': 11, 'busiest': 18},
        'items': [
          for (final item in items)
            if (!_hidden.contains(item['key'])) item,
          if (manual?.today case final today?) today,
        ],
        'later': _hidden.length,
        if (returns case final waiting?)
          'returns': [
            for (final item in waiting)
              if (!_brought.contains(item['key'])) item,
            for (final (:keys, :wait) in waits)
              for (final item in items)
                if (_hidden.contains(item['key']) &&
                    keys.contains(item['key']) &&
                    !waiting.any((other) => other['key'] == item['key']))
                  {...item, 'wait': wait.toMap()},
          ],
        'done': done,
        'claude': events,
        if (photos != null) 'photos': photos,
      };

  final _hidden = <Object?>{};
  final _brought = <Object?>{};

  @override
  Future<void> waitFor(List<AgentTodayItem> items, AgentTodayWait wait) async {
    if (markError case final error?) throw error;
    final keys = [for (final item in items) ...item.allKeys];
    waits.add((keys: keys, wait: wait));
    _hidden.addAll(keys);
  }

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
    String? note,
  }) async {
    if (markError case final error?) throw error;
    marks.add('${decision.code} ${item.key}');
    if (note != null) notes[item.key] = note;
    if (decision == AgentTodayDecision.later) untilByKey[item.key] = until;
    if (decision.hidesItem) _hidden.add(item.key);
    if (decision == AgentTodayDecision.back) {
      _hidden.remove(item.key);
      _brought.add(item.key);
    }
  }

  /// Por qué no correspondía cada una.
  final notes = <String, String>{};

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

  /// Lo que se vio de cada insumo.
  final shelf = <String, StockSeen>{};
  Object? shelfError;

  @override
  Future<void> checkShelf(String needKey, StockSeen seen) async {
    if (shelfError case final error?) throw error;
    shelf[needKey] = seen;
  }
}
