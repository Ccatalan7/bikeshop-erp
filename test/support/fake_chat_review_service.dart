import 'dart:async';
import 'dart:convert';

import 'package:vinabike_erp/modules/bikeshop/services/chat_review_service.dart';

/// Answers like `chat_review_overview_v1`, `chat_review_set_mode_v1` and
/// `chat_review_action_command_v1` (20261203010000) without a database.
/// Every name, number and quote is invented.
class FakeChatReviewService implements ChatReviewService {
  FakeChatReviewService({
    this.mode = 'act',
    this.canEdit = true,
    this.failure,
    this.chatsCostUsd,
    this.acts = const [],
    List<Map<String, dynamic>>? items,
  }) : items = items ?? defaultItems();

  String mode;
  final bool canEdit;
  final double? chatsCostUsd;
  final Map<String, dynamic>? failure;
  final List<Map<String, dynamic>> items;

  /// Lo que hace solo, como `claude_acts_json_internal` (20261231123000).
  /// Vacío: un servidor de antes.
  final List<Map<String, dynamic>> acts;
  final commands = <String>[];
  Object? actError;
  Completer<void>? holdAct;
  int loads = 0;

  /// Retiene la próxima lectura o el próximo comando, para probar lo que
  /// pasa mientras van en camino.
  Completer<void>? holdLoad;
  Completer<void>? holdCommand;

  /// Con qué falla el servidor, si falla.
  Object? loadError;
  Object? commandError;
  Object? modeError;
  final modes = <ChatReviewMode>[];

  /// Lo que el ERP ya muestra hecho cuando alguien toca «Aplicar»: la base
  /// descarta la acción con su motivo en vez de aplicarla.
  final alreadyDone = <String, String>{};

  static List<Map<String, dynamic>> defaultActs() => [
        {
          'type': 'approval',
          'on': true,
          'done': 31,
          'recent': '11111111101111111111',
        },
        {'type': 'deadline', 'on': true, 'done': 8, 'recent': '11110111'},
        {'type': 'start', 'on': true, 'done': 0},
        {
          'type': 'finish',
          'on': false,
          'done': 6,
          'recent': '110110',
          'rested': true,
        },
        {'type': 'ready_button', 'on': true, 'done': 4, 'recent': '1111'},
        {'type': 'paid_gone', 'on': true, 'done': 1, 'recent': '1'},
        {
          'type': 'deliver',
          'on': false,
          'done': 0,
          'would': 4,
          'would_right': 3,
        },
        {'type': 'algo_nuevo', 'on': true},
      ];

  static Map<String, dynamic> item(
    String id,
    String kind,
    String state, {
    Map<String, dynamic> payload = const {},
    Map<String, dynamic> result = const {},
    String number = 'TR-0101',
    String quotation = 'pending',
    String at = '2026-12-02T19:16:00Z',
    String reason = 'Quedó claro en el chat.',
    String quote = 'dale, hágale nomás',
    String from = 'cliente',
    Map<String, dynamic>? task,
  }) =>
      {
        'id': id,
        'kind': kind,
        'state': state,
        'confidence': state == 'proposed' ? 'media' : 'alta',
        'quote': quote,
        'reason': reason,
        'payload': payload,
        'result': result,
        'conversation_id': 'conv-$number',
        'created_at': at,
        'job': {
          'id': 'job-$number',
          'number': number,
          'status': 'COMENZAR',
          'bike': 'Trek Marlin 5',
          'quotation_status': quotation,
          'total': 140000,
        },
        'customer': {'id': 'c-$number', 'name': 'Camila Rojas'},
        'evidence': {'message_id': 'm-$id', 'at': at, 'from': from},
        if (task != null) 'task': task,
      };

  static List<Map<String, dynamic>> defaultItems() => [
        item('yes', 'quote_approval', 'applied', result: {
          'total': 140000,
          'moved_to_name': 'COMENZAR',
        }),
        item('date', 'deadline', 'applied',
            payload: {'plazo': '2026-12-05 11:00'},
            result: {'deadline': '2026-12-05T14:00:00Z'},
            quote: 'la paso a buscar el sábado en la mañana'),
        item('extra', 'task', 'applied',
            number: 'TR-0102',
            payload: {
              'tarea_titulo': 'Agregar caliper y disco a TR-0102',
              'tarea_tipo': 'adicional',
              'erp': r'Las líneas suman $16.000 y no hay caliper ni disco.',
              'lineas': [
                {
                  'nombre': 'Caliper mecánico',
                  'sku': 'CAL-1',
                  'cantidad': 1,
                  'precio': 10000,
                },
                {'nombre': 'Disco 160 mm', 'cantidad': 1, 'precio': 15000},
              ],
            },
            result: {'task_id': 'task-1'},
            task: {'id': 'task-1', 'status': 'pending'},
            quote: 'el caliper a 10 y el disco a 15'),
        item('doubt', 'quote_approval', 'proposed',
            number: 'TR-0099',
            at: '2026-12-01T18:06:00Z',
            payload: {
              'erp': 'Sigue en ESPERANDO_APROBACION desde ayer a las 15:58.',
            },
            reason: 'Aceptó un monto distinto al de las líneas del trabajo.',
            quote: 'ese sí lo puedo pagar'),
        item('gone', 'deadline', 'undone',
            number: 'TR-0098',
            at: '2026-11-30T19:08:00Z',
            payload: {'plazo': '2026-12-01 18:00'}),
        item('noop', 'quote_approval', 'skipped',
            number: 'TR-0097', result: {'skip_reason': 'already_approved'}),
      ];

  Map<String, dynamic> _data() => {
        'mode': mode,
        'can_edit': canEdit,
        'enabled': true,
        'quiet_minutes': 10,
        'last_review_at': '2026-12-02T22:58:00Z',
        'month_cost_usd': chatsCostUsd == null ? 0.42 : 9.8,
        if (chatsCostUsd != null) 'month_chats_cost_usd': chatsCostUsd,
        'month_cap_usd': 60,
        if (failure != null) 'failure': failure,
        if (acts.isNotEmpty) 'acts': acts,
        'items': items,
      };

  @override
  Future<ChatReviewOverview> load() async {
    loads++;
    // Lo que el servidor sabía cuando le preguntaron, aunque tarde en llegar.
    final answer = jsonDecode(jsonEncode(_data())) as Map<String, dynamic>;
    await holdLoad?.future;
    if (loadError case final error?) throw error;
    return ChatReviewOverview.fromMap(answer);
  }

  @override
  Future<ChatReviewOverview> setMode(ChatReviewMode next) async {
    modes.add(next);
    if (modeError case final error?) throw error;
    mode = next.code;
    return ChatReviewOverview.fromMap(_data());
  }

  @override
  Future<ChatReviewOverview> setAct(
    ClaudeActType type, {
    required bool on,
  }) async {
    commands.add('${on ? 'on' : 'off'}:${type.code}');
    await holdAct?.future;
    if (actError case final error?) throw error;
    acts.firstWhere((act) => act['type'] == type.code)
      ..['on'] = on
      ..remove('rested');
    return ChatReviewOverview.fromMap(_data());
  }

  @override
  Future<ChatReviewItem> command(
    String actionId,
    ChatReviewCommand command,
  ) async {
    commands.add('${command.code}:$actionId');
    await holdCommand?.future;
    if (commandError case final error?) throw error;
    final item = items.firstWhere((item) => item['id'] == actionId);
    final done = alreadyDone[actionId];
    if (command == ChatReviewCommand.apply && done != null) {
      item['state'] = 'skipped';
      item['result'] = {'skip_reason': done};
      return ChatReviewItem.fromMap(item)!;
    }
    item['state'] = switch (command) {
      ChatReviewCommand.apply => 'applied',
      ChatReviewCommand.dismiss => 'skipped',
      ChatReviewCommand.undo => 'undone',
      _ => item['state'],
    };
    return ChatReviewItem.fromMap(item)!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
