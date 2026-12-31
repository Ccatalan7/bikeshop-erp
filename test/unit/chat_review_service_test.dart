import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_service.dart';

/// Una acción como la devuelve `chat_review_action_json_internal`
/// (20261203010000). Los nombres y los números son inventados.
Map<String, dynamic> _action({
  String id = 'a1',
  String kind = 'quote_approval',
  String state = 'applied',
  String confidence = 'alta',
  Map<String, dynamic> payload = const {},
  Map<String, dynamic> result = const {},
  Map<String, dynamic>? job,
  Map<String, dynamic>? task,
  String from = 'cliente',
}) =>
    {
      'id': id,
      'kind': kind,
      'state': state,
      'confidence': confidence,
      'quote': 'dale, hágale nomás',
      'reason': 'Aprueba sin condiciones.',
      'payload': payload,
      'result': result,
      'conversation_id': 'conv-1',
      'created_at': '2026-12-02T19:30:00Z',
      'job': job ??
          {
            'id': 'job-1',
            'number': 'TR-0101',
            'status': 'COMENZAR',
            'bike': 'Trek Marlin 5',
            'quotation_status': 'pending',
            'total': 140000,
          },
      'customer': {'id': 'c1', 'name': 'Camila Rojas Soto'},
      'evidence': {
        'message_id': 'm1',
        'at': '2026-12-02T19:16:00Z',
        'from': from,
      },
      if (task != null) 'task': task,
    };

void main() {
  test('an approval says the total, and where the job went if it moved', () {
    final plain = ChatReviewItem.fromMap(
      _action(result: {'total': 140000, 'job_status': 'COMENZAR'}),
    )!;
    expect(plain.headline, r'Aprobación del presupuesto · $140.000');
    expect(
      plain.noteText,
      r'registró la aprobación del presupuesto · $140.000',
    );
    expect(plain.stateLabel, 'Registrada');
    expect(plain.customerFirstName, 'Camila');
    expect(plain.metaLine, 'Camila Rojas Soto · Trek Marlin 5 · TR-0101');
    expect(plain.canUndo, isTrue);

    final moved = ChatReviewItem.fromMap(
      _action(result: {
        'total': 140000,
        'moved_to': 'COMENZAR',
        'moved_to_name': 'COMENZAR',
      }),
    )!;
    expect(
      moved.noteText,
      r'registró la aprobación del presupuesto · $140.000 y pasó el trabajo a COMENZAR',
    );
    expect(moved.stateLabel, 'Registrada · pasó a COMENZAR');

    // El cliente ya había aprobado: Claude sólo sacó el trabajo de la espera.
    final button = ChatReviewItem.fromMap(
      _action(result: {
        'total': 140000,
        'moved_to_name': 'COMENZAR',
        'by_button': true,
      }),
    )!;
    expect(button.headline, plain.headline);
    expect(button.stateLabel, 'Aprobada con el botón · pasó a COMENZAR');
    final inPerson = ChatReviewItem.fromMap(
      _action(result: {
        'total': 140000,
        'moved_to_name': 'COMENZAR',
        'already_channel': 'in_person',
      }),
    )!;
    expect(inPerson.stateLabel, 'Aprobada · En persona · pasó a COMENZAR');
  });

  test('an old message Claude picked up today says its date', () {
    final map = _action(kind: 'task', payload: {'tarea_titulo': 'Llamar'});
    final today = ChatReviewItem.fromMap(map)!;
    expect(
      today.messageMoment,
      'Camila ${chatReviewClock(today.happenedAt)}',
      reason: 'the same day, the hour is enough',
    );

    map['created_at'] = '2026-12-03T13:00:00Z';
    (map['evidence'] as Map)['at'] = '2026-11-24T19:46:00Z';
    (map['evidence'] as Map)['from'] = 'taller';
    final item = ChatReviewItem.fromMap(map)!;
    final said = DateTime.parse('2026-11-24T19:46:00Z').toLocal();
    expect(item.noticedAt, DateTime.parse('2026-12-03T13:00:00Z').toLocal(),
        reason: 'the list groups it under the day Claude registered it');
    expect(item.happenedAt, said);
    expect(item.messageMoment, 'Taller ${chatReviewStamp(said)}');
  });

  test('what waits reads the same as what is done: its state tells it', () {
    final item = ChatReviewItem.fromMap(
      _action(state: 'proposed', confidence: 'media'),
    )!;
    expect(item.needsReview, isTrue);
    expect(item.headline, r'Aprobación del presupuesto · $140.000');
    expect(
      item.noteText,
      r'propone la aprobación del presupuesto · $140.000',
    );
    expect(item.stateLabel, 'Por revisar');
    expect(item.canUndo, isFalse);
  });

  test('a delivery keeps the agreed wall time while proposed', () {
    final proposed = ChatReviewItem.fromMap(
      _action(
        kind: 'deadline',
        state: 'proposed',
        payload: {'plazo': '2026-12-05 11:00', 'plazo_acordado': 'el sábado'},
      ),
    )!;
    expect(proposed.deadline, DateTime(2026, 12, 5, 11));
    expect(proposed.headline, 'Entrega · sábado 05-12, 11:00');
    expect(proposed.noteText, 'propone la entrega: sáb 05-12, 11:00');

    final applied = ChatReviewItem.fromMap(
      _action(
        kind: 'deadline',
        payload: {'plazo': '2026-12-05 11:00'},
        result: {'deadline': '2026-12-05T14:00:00+00:00'},
      ),
    )!;
    expect(
      applied.deadline,
      DateTime.parse('2026-12-05T14:00:00Z').toLocal(),
    );
    expect(applied.noteText, startsWith('puso la entrega: '));
    expect(applied.undoMessage, 'Deshecho.');
  });

  test('an extra keeps its lines until the mechanic saved them', () {
    Map<String, dynamic> task({
      Map<String, dynamic> result = const {'task_id': 't1'},
      String status = 'pending',
      String quotation = 'pending',
    }) =>
        _action(
          kind: 'task',
          payload: {
            'tarea_titulo': 'Agregar caliper a TR-0101',
            'tarea_tipo': 'adicional',
            'erp': r'Las líneas suman $16.000 y no hay caliper.',
            'lineas': [
              {
                'nombre': 'Caliper',
                'sku': ' CAL-1 ',
                'cantidad': 1,
                'precio': 10000,
              },
              {'nombre': '', 'cantidad': 1, 'precio': 5},
            ],
          },
          result: result,
          task: {'id': 't1', 'status': status},
          job: {
            'id': 'job-1',
            'number': 'TR-0101',
            'status': 'COMENZAR',
            'quotation_status': quotation,
          },
        );

    final open = ChatReviewItem.fromMap(task())!;
    expect(open.lines, hasLength(1));
    expect(open.lines.single.unitPrice, 10000);
    expect(open.lines.single.sku, 'CAL-1',
        reason: 'the catalog code Claude found travels with the line');
    expect(open.taskType, 'adicional');
    expect(open.erpCheck, r'Las líneas suman $16.000 y no hay caliper.');
    expect(open.canAddLines, isTrue);
    expect(open.needsReopenForLines, isFalse);
    expect(open.headline, 'Agregar caliper a TR-0101');
    expect(open.stateLabel, 'Tarea abierta');

    expect(
      ChatReviewItem.fromMap(task(quotation: 'approved'))!.needsReopenForLines,
      isTrue,
    );

    final added = ChatReviewItem.fromMap(task(
      result: {'task_id': 't1', 'lines_added_at': '2026-12-02T20:00:00Z'},
      status: 'completed',
    ))!;
    expect(added.canAddLines, isFalse);
    expect(added.stateLabel, 'Agregado al trabajo');
    expect(added.canUndo, isFalse, reason: 'a done task has nothing to undo');
  });

  test('what the chat says and the table does not has its own button', () {
    ChatReviewItem read(
      Map<String, dynamic> payload, {
      String state = 'proposed',
      Map<String, dynamic> result = const {},
    }) =>
        ChatReviewItem.fromMap(_action(
          kind: 'task',
          state: state,
          payload: payload,
          result: result,
          job: {'id': 'job-1', 'number': 'TR-0101', 'status': 'PENDIENTE'},
        ))!;

    final finish = read({
      'tarea_titulo': 'Marcar terminada la rueda de TR-0101',
      'tarea_tipo': 'estado',
      'paso': 'finish',
    });
    expect(finish.canRunStep, isTrue);
    expect(finish.step!.label, 'Terminar');
    expect(finish.canAddLines, isFalse);
    expect(finish.noteText, 'propone marcar terminada la rueda de TR-0101');
    expect(
        read({'tarea_tipo': 'estado', 'paso': 'teleport'}).canRunStep, isFalse);

    // Le pareció caro: la hoja, y nunca «agregar» lo que propone dejar.
    final adjust = read({
      'tarea_titulo': 'Bajar el presupuesto de TR-0101 a lo necesario',
      'tarea_tipo': 'ajustar',
      'paso': 'adjust_quote',
      'dejar': [
        {'linea': 'l2', 'nombre': 'Cadena'},
      ],
    });
    expect(adjust.canRunStep, isTrue);
    expect(adjust.step!.label, 'Ajustar');
    expect(adjust.lines, isEmpty);
    expect(adjust.canAddLines, isFalse);
    expect(adjust.noteText,
        'propone bajar el presupuesto de TR-0101 a lo necesario');
    expect(
      {
        for (final reason in [
          'quote_closed',
          'quote_adjusted',
          'quote_sent',
          'superseded',
        ])
          read({'tarea_tipo': 'ajustar', 'paso': 'adjust_quote'},
              state: 'skipped', result: {'skip_reason': reason}).noOpMessage,
      },
      hasLength(4),
      reason: 'cada motivo se dice',
    );

    final price = read({
      'tarea_titulo': r'Subir a $8.000 el centrado',
      'tarea_tipo': 'cambio',
      'cambios': [
        {
          'nombre': 'CENTRADO',
          'cantidad': 1,
          'precio': 8000,
          'linea': 'l1',
          'antes': 5000,
        },
      ],
    });
    expect(price.lines, isEmpty, reason: 'adding it would charge twice');
    expect(price.canAddLines, isTrue);
    expect(price.changesPrice, isTrue);
    expect(price.linesActionLabel, 'Cambiar el precio');
    expect(price.changes.single.lineId, 'l1');
    expect(price.changes.single.previousPrice, 5000);
    expect(price.noteText, r'propone subir a $8.000 el centrado');

    final done = read(
      {
        'tarea_tipo': 'cambio',
        'cambios': [
          {'nombre': 'CENTRADO', 'cantidad': 1, 'precio': 8000},
        ],
      },
      state: 'applied',
      result: {'lines_added_at': '2026-12-02T20:00:00Z'},
    );
    expect(done.stateLabel, 'Precio cambiado');
    expect(
      read({'tarea_tipo': 'estado', 'paso': 'finish'},
          state: 'skipped',
          result: {'skip_reason': 'already_moved'}).noOpMessage,
      'La tabla ya muestra ese estado.',
    );
  });

  test('what Claude did alone says it was automatic and where the job is', () {
    ChatReviewItem alone(
      String kind, {
      Map<String, dynamic> payload = const {},
      Map<String, dynamic> result = const {},
    }) =>
        ChatReviewItem.fromMap({
          ..._action(kind: kind, payload: payload, result: result),
          'applied_auto': true,
        })!;

    final finished = alone('task', payload: {
      'tarea_titulo': 'Marcar terminada la Trek de Camila',
      'tarea_tipo': 'estado',
      'paso': 'finish',
    }, result: {
      'moved_to_name': 'Terminado',
      'closed_reason': 'already_moved',
      'would': 'act',
    });
    expect(finished.actType, ClaudeActType.finish);
    expect(finished.headline, 'Ya está lista');
    expect(finished.stateLabel, 'Automático · a Terminado');
    expect(finished.noteText, 'pasó el trabajo a Terminado');
    expect(finished.canUndo, isTrue);
    expect(finished.canRunStep, isFalse);

    expect(
        alone('quote_approval', result: {'moved_to_name': 'COMENZAR'})
            .stateLabel,
        'Automático · a COMENZAR');
    expect(alone('deadline', payload: {'plazo': '2026-12-05 11:00'}).stateLabel,
        'Automático');
    // Aprobó con el botón: Claude sólo lo sacó de la espera.
    expect(
        alone('quote_approval',
                result: {'moved_to_name': 'COMENZAR', 'by_button': true})
            .stateLabel,
        'Aprobada con el botón · pasó a COMENZAR');
  });

  test('what Claude was sure of and did not do says why', () {
    String state(String? would) => ChatReviewItem.fromMap(_action(
          kind: 'task',
          state: 'proposed',
          payload: {'tarea_tipo': 'estado', 'paso': 'deliver'},
          result: {if (would != null) 'would': would},
        ))!
            .stateLabel;
    expect(state('debe'), 'Por revisar · Con saldo');
    expect(state('otra_bici'), 'Por revisar · Dos bicis en el taller');
    expect(state('cambio_despues'), 'Por revisar · La cambiaron después');
    expect(state('ya_se_deshizo'), 'Por revisar · Ya se deshizo una vez');
    // Lo dudoso, o un tipo apagado, sólo espera a una persona.
    expect(state('no_es_seguro'), 'Por revisar');
    expect(state('act'), 'Por revisar');
    expect(state('un_codigo_nuevo'), 'Por revisar');
    expect(state(null), 'Por revisar');
  });

  test('each act says how it has gone lately', () {
    final overview = ChatReviewOverview.fromMap({
      'mode': 'act',
      'acts': [
        {
          'type': 'finish',
          'on': false,
          'recent': '110110',
          'rested': true,
          'rested_at': '2026-12-02T12:00:00Z',
        },
        {'type': 'deliver', 'on': false, 'would': 4, 'would_right': 3},
        {'type': 'algo_nuevo', 'on': true},
      ],
    });
    expect(overview.acts, hasLength(2), reason: 'un tipo que no conoce no va');
    expect(overview.acts.first.recent, [true, true, false, true, true, false]);
    expect(overview.acts.first.undone, 2);
    expect(overview.acts.first.rested, isTrue);
    // Es novedad tres días.
    DateTime at(String said) => DateTime.parse(said);
    expect(overview.acts.first.justRested(at('2026-12-04T12:00:00Z')), isTrue);
    expect(overview.acts.first.justRested(at('2026-12-05T13:00:00Z')), isFalse);
    expect(overview.acts.last.justRested(at('2026-12-02T13:00:00Z')), isFalse);
    expect(overview.acts.last.would, 4);
    expect(ChatReviewOverview.fromMap({'mode': 'act'}).acts, isEmpty);
  });

  test('what the shop said it already ordered is confirmed, not a task', () {
    ChatReviewItem read(String state, {Map<String, dynamic>? payload}) =>
        ChatReviewItem.fromMap({
          if (state == 'applied') 'applied_by_name': 'Elena Prueba',
          ..._action(
            kind: 'task',
            state: state,
            payload: {
              'paso': 'part_ordered',
              'tarea_titulo': 'Anotar que ya se pidió el neumático',
              'repuestos': [
                {'need': 'n1', 'nombre': 'Neumático Andino 29'},
              ],
              'llega': '2027-01-08',
              ...?payload,
            },
            result: {
              if (state == 'applied') 'needs': ['n1'],
            },
          ),
        })!;
    final waits = read('proposed');
    expect(waits.saysOrdered, isTrue);
    expect(waits.canRunStep, isFalse, reason: 'no mueve la tabla');
    expect(waits.canAddLines, isFalse);
    expect(waits.applyLabel, 'Ya se pidió');
    expect(waits.headline,
        'Ya se pidió: Neumático Andino 29 · llega el vie 08-01');
    expect(waits.noteText,
        'propone anotar que ya se pidió: Neumático Andino 29 · llega el vie 08-01');
    final done = read('applied', payload: {
      'repuestos': [
        {'need': 'n1', 'nombre': 'Neumático Andino 29'},
        {'need': 'n2', 'nombre': 'Cámara 29'},
      ],
      'llega': null,
      'proveedor': {'id': 's1', 'nombre': 'Distribuidora Norte'},
    });
    expect(
        done.noteText,
        'lo leyó y Elena lo confirmó: ya se pidió Neumático Andino 29 y '
        'Cámara 29 · a Distribuidora Norte');
    expect(done.stateLabel, 'Confirmado por Elena');
    expect(done.canUndo, isTrue);
    expect(done.explains, isEmpty, reason: 'no quedó una tarea abierta');
    expect(ChatReviewItem.fromMap(_action())!.saysOrdered, isFalse);
  });

  test('what the ERP already shows done is said in plain words', () {
    // La base cerró sola una tarea de Claude: el pago quedó registrado.
    final paid = ChatReviewItem.fromMap(_action(
      kind: 'task',
      payload: {
        'tarea_titulo': 'Confirmar transferencia de TR-0101',
        'tarea_tipo': 'pago',
        'monto': 64000,
      },
      result: {
        'task_id': 't1',
        'closed_reason': 'already_paid',
        'closed_at': '2026-12-02T20:00:00Z',
      },
      task: {'id': 't1', 'status': 'completed'},
    ))!;
    expect(paid.stateLabel, 'Pago registrado');
    expect(paid.closedReason, 'already_paid');
    expect(paid.canUndo, isFalse);

    // Y descartó lo que alguien ya había hecho antes de que se aplicara.
    String message(String reason) => ChatReviewItem.fromMap(_action(
          state: 'skipped',
          result: {'skip_reason': reason, 'settled': true},
        ))!
            .noOpMessage;
    expect(
        message('already_paid'), 'El pago ya está registrado en el trabajo.');
    expect(message('already_added'), 'Esas líneas ya están en el trabajo.');
    expect(
      message('already_started'),
      'El trabajo ya está en marcha: no falta nada.',
    );
    expect(message('expired'), 'Esa fecha ya pasó.');
    expect(message('something_new'), 'Ya estaba hecho.');
    expect(
      ChatReviewItem.fromMap(_action(
        state: 'skipped',
        result: {'skip_reason': 'already_paid'},
      ))!
          .isNoOp,
      isTrue,
    );
  });

  test('the overview hides what needed nothing and reads why Claude stopped',
      () {
    final overview = ChatReviewOverview.fromMap({
      'mode': 'act',
      'can_edit': true,
      'enabled': true,
      'month_cost_usd': 0.42,
      'month_cap_usd': 60,
      'last_review_at': '2026-12-02T22:58:00Z',
      'failure': {'code': 'sin_saldo', 'since': '2026-12-02T17:20:00Z'},
      'items': [
        _action(),
        _action(
          id: 'a2',
          state: 'skipped',
          result: {'skip_reason': 'already_approved'},
        ),
        _action(id: 'a3', state: 'skipped'),
        {'id': '', 'kind': 'task'},
      ],
    });
    expect(overview.mode, ChatReviewMode.act);
    expect(overview.items.map((item) => item.id), ['a1', 'a3']);
    expect(overview.items.last.wasReverted, isTrue,
        reason: 'dismissed by a person');
    expect(overview.failure!.needsPerson, isTrue);
    expect(overview.failure!.cause, 'Crédito de Claude agotado');
    expect(overview.failure!.detail, contains('en espera'));
    expect(overview.failure!.consoleUrl, contains('billing'));
    expect(chatReviewUsd(overview.monthCostUsd), r'US$0,42');
    expect(chatReviewUsd(overview.monthCapUsd), r'US$60');

    // El tope del mes: una persona puede subirlo; vuelve solo el día 1.
    final capped =
        ChatReviewFailure(code: 'tope_mensual', since: DateTime(2026, 12, 20));
    expect(capped.needsPerson, isTrue);
    expect(capped.cause, 'Tope mensual de Claude alcanzado');
    expect(capped.detail, contains('el día 1'));
    expect(
        capped.consoleUrl, 'https://platform.claude.com/spending/spend-limits');
    // Desde el 2026-12-05 el mes cuenta todo el ERP, y los chats van aparte.
    final wholeErp = ChatReviewOverview.fromMap(const {
      'month_cost_usd': 9.8,
      'month_chats_cost_usd': 1.67,
      'month_cap_usd': 60,
    });
    expect(wholeErp.monthCostUsd, 9.8);
    expect(wholeErp.monthChatsCostUsd, 1.67);
    expect(overview.monthChatsCostUsd, isNull,
        reason: 'an older server sends only the chats as the month');

    expect(ChatReviewOverview.fromMap(const {}).mode, ChatReviewMode.off);
    expect(
      ChatReviewFailure(code: 'proveedor_caido', since: DateTime(2026, 12, 2))
          .needsPerson,
      isFalse,
    );
  });

  test('days read as the shop says them', () {
    final today = DateTime(2026, 12, 2, 20);
    expect(chatReviewDayHeading(DateTime(2026, 12, 2, 9), today: today),
        'Hoy, miércoles 2 de diciembre');
    expect(chatReviewDayHeading(DateTime(2026, 12, 1, 23), today: today),
        'Ayer, martes 1 de diciembre');
    expect(chatReviewDayHeading(DateTime(2026, 11, 30), today: today),
        'Lunes 30 de noviembre');
    expect(chatReviewDayHeading(DateTime(2025, 12, 31), today: today),
        'Miércoles 31 de diciembre de 2025');
    expect(chatReviewMoney(1204900), r'$1.204.900');
    expect(chatReviewMoney(900), r'$900');
    expect(chatReviewWhen(DateTime(2026, 12, 5, 11)), 'sáb 05-12, 11:00');
    expect(chatReviewStamp(DateTime(2026, 12, 2, 16, 16)), '02-12 16:16');
  });

  test('errors from the database are said to the team', () {
    expect(
      ChatReviewService.describeError(const PostgrestException(
        message: 'La tarea ya está completada: no hay nada que deshacer.',
        code: 'P0001',
      )),
      'La tarea ya está completada: no hay nada que deshacer.',
    );
    expect(
      ChatReviewService.describeError(const PostgrestException(
        message: 'chat_review_not_allowed',
        code: '42501',
      )),
      'Sin permiso: lo hace administración.',
    );
    expect(
      ChatReviewService.describeError(const PostgrestException(
        message: 'chat_review_action_has_no_lines',
        code: 'P0001',
      )),
      ChatReviewService.genericError,
      reason: 'an internal code is never shown as a sentence',
    );
  });
}
