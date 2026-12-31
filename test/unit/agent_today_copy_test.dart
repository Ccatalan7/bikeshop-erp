import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_copy.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_sheet_copy.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';

/// Miércoles 16 de diciembre de 2026, 10:32 en Chile.
final _now = DateTime.utc(2026, 12, 16, 13, 32);

AgentTodayItem _item(Map<String, Object?> map) => AgentTodayItem.fromMap({
      'key': 'k:1',
      'group': 'first',
      ...map,
    })!;

AgentTodayLine _line(Map<String, Object?> map) =>
    agentTodayLine(_item(map), now: _now);

String _facts(AgentTodayLine line) => line.facts
    .map((fact) => fact.urgent ? '!${fact.text}' : fact.text)
    .join(' · ');

Map<String, Object?> _visit(String from, String to,
        {String purpose = 'pickup'}) =>
    {'from': from, 'to': to, 'purpose': purpose, 'said': 'paso a buscarla'};

void main() {
  group('Antes de cerrar', () {
    test('sin bloque o con una fila desconocida conserva las demás', () {
      final today = AgentToday.fromMap({
        'day': '2026-12-16',
        'now': _now.toIso8601String(),
        'items': [
          {'key': 'unknown', 'kind': 'future_kind', 'group': 'first'},
          {'key': 'regular', 'kind': 'chat_reply', 'group': 'first'},
        ],
      })!;
      expect(today.closing, isNull);
      expect(today.afterClosingCards.single.key, 'regular');
    });

    test('las tareas se reparten por clave sin mover todo el trabajo', () {
      final today = AgentToday.fromMap({
        'day': '2026-12-16',
        'now': _now.toIso8601String(),
        'closing': {
          'closes_at': '2026-12-16T14:00:00Z',
          'waiting_keys': ['answer', 'unknown'],
          'other_keys': ['task', 'answer', 'visit', 'task'],
          'extras': [
            {'key': 'visit', 'kind': 'visit', 'group': 'first'},
          ],
        },
        'items': [
          {
            'key': 'job',
            'kind': 'job_workshop',
            'group': 'workshop',
            'tasks': [
              {'key': 'task'}
            ]
          },
          {'key': 'task', 'kind': 'task', 'group': 'first'},
          {
            'key': 'answer',
            'kind': 'job_reply',
            'group': 'first',
            'conversation_id': 'chat',
            'asks': [
              {'key': 'another'}
            ]
          },
          {'key': 'another', 'kind': 'ask', 'group': 'first'},
        ],
      })!;
      expect(today.items, hasLength(4));
      expect(today.remaining, 5);
      expect(today.closing!.waiting.single.key, 'answer');
      expect(today.closing!.other.map((item) => item.key), ['task', 'visit']);
      expect(today.afterClosingCards.map((c) => c.key), ['job', 'another']);
      expect(today.afterClosingCards.first.before, isEmpty);
      expect(today.without('visit').closing!.other.single.key, 'task');
      expect(today.without('answer').closing!.waiting, isEmpty);
    });

    test('mañana, lunes o la fecha si queda más de una semana', () {
      final day = DateTime(2026, 12, 19);
      expect(agentTodayDeferLabel(day, DateTime(2026, 12, 20)),
          'Dejar para mañana');
      expect(agentTodayDeferLabel(day, DateTime(2026, 12, 21)),
          'Dejar para el lunes');
      expect(agentTodayDeferLabel(day, DateTime(2027, 1, 2)),
          startsWith('Dejar para el 2 '));
    });

    test('sin promesa de chat se ve la hora del plazo del trabajo', () {
      for (final kind in ['job_quote', 'job_lines', 'ask']) {
        final item = _item({
          'kind': kind,
          'job': {'id': 'j', 'deadline': '2026-12-16T16:00:00Z'},
        });
        expect(_facts(agentTodayLine(item, now: _now, closing: true)),
            contains('!para hoy 13:00'));
        expect(
            _facts(agentTodayLine(item, now: _now)), isNot(contains('13:00')));
      }
    });

    test('lo que rebotó nombra el motivo y elige una acción posible', () {
      AgentTodayLine failed(String what, int code, {String? phone}) => _line({
            'kind': 'not_delivered',
            'conversation_id': 'chat',
            'customer': {'name': 'Luz'},
            'delivery': {
              'what': what,
              'code': code,
              'at': '2026-12-15T13:00:00Z',
              'phone': phone
            },
          });
      final missing = failed('ready', 131026, phone: '+00 000 000 000');
      expect(missing.title, 'A Luz no le llegó el aviso');
      expect(_facts(missing),
          contains('Bici lista desde ayer · número sin WhatsApp'));
      expect(missing.primary!.label, 'Llamar');
      expect(missing.primary!.action, AgentTodayAction.call);
      expect(missing.secondary!.action, AgentTodayAction.reply);
      expect(failed('chat', 131026, phone: '*00#').primary!.action,
          AgentTodayAction.reply);
      final quote = failed('quote', 131047);
      expect(quote.title, 'A Luz no le llegó el presupuesto');
      expect(_facts(quote), contains('falta una plantilla'));
      expect(quote.primary!.label, 'Escribirle');
      expect(failed('chat', 999).title, 'A Luz no le llegó el mensaje');
    });
  });

  group('cuándo viene', () {
    String label(String from, String to, {DateTime? now}) =>
        agentTodayVisitLabel(
          AgentTodayVisit.fromMap(_visit(from, to))!,
          now: now ?? _now,
        );

    test('una hora, una franja, un día', () {
      expect(label('2026-12-16T20:00:00Z', '2026-12-16T20:00:00Z'),
          'Viene a las 17:00');
      expect(label('2026-12-16T16:00:00Z', '2026-12-16T17:00:00Z'),
          'Viene entre 13:00 y 14:00');
      expect(label('2026-12-16T13:00:00Z', '2026-12-16T16:00:00Z'),
          'Viene en la mañana');
      expect(label('2026-12-16T18:00:00Z', '2026-12-16T22:00:00Z'),
          'Viene en la tarde');
      expect(
          label('2026-12-16T13:00:00Z', '2026-12-16T22:00:00Z'), 'Viene hoy');
    });

    test('otro día dice cuál', () {
      expect(label('2026-12-17T20:00:00Z', '2026-12-17T20:00:00Z'),
          'Viene mañana a las 17:00');
      expect(label('2026-12-18T13:00:00Z', '2026-12-18T22:00:00Z'),
          'Viene el viernes');
      expect(label('2026-12-28T13:00:00Z', '2026-12-28T16:00:00Z'),
          'Viene el 28 dic en la mañana');
    });

    test('pasada la hora, quedó de venir', () {
      final late = DateTime.utc(2026, 12, 16, 20, 20);
      expect(label('2026-12-16T20:00:00Z', '2026-12-16T20:00:00Z', now: late),
          'Quedó de venir a las 17:00');
      expect(label('2026-12-16T13:00:00Z', '2026-12-16T16:00:00Z', now: late),
          'Quedó de venir en la mañana');
    });

    test('«voy en camino» no es una hora que haya dicho', () {
      String onTheWay(String saidAt, String from, String to, {DateTime? now}) =>
          agentTodayVisitLabel(
            AgentTodayVisit.fromMap({..._visit(from, to), 'said_at': saidAt})!,
            now: now ?? _now,
          );
      expect(
          onTheWay('2026-12-16T16:01:16Z', '2026-12-16T16:01:00Z',
              '2026-12-16T22:00:00Z'),
          'Viene antes de las 19:00');
      expect(
          onTheWay('2026-12-16T21:01:16Z', '2026-12-16T21:01:00Z',
              '2026-12-16T22:00:00Z',
              now: DateTime.utc(2026, 12, 16, 22, 30)),
          'Quedó de venir antes de las 19:00');
      // La dijo antes: vale la hora que dijo. Y todo el día es todo el día.
      expect(
          onTheWay('2026-12-16T13:00:00Z', '2026-12-16T16:00:00Z',
              '2026-12-16T17:00:00Z'),
          'Viene entre 13:00 y 14:00');
      expect(
          onTheWay('2026-12-16T13:05:00Z', '2026-12-16T13:05:00Z',
              '2026-12-16T22:00:00Z'),
          'Viene hoy');
    });

    test('sólo una hora exacta pasa adelante, y cuando está por llegar', () {
      AgentTodayItem at(String from, String to) => _item({
            'kind': 'job_pickup',
            'group': 'pickup',
            'job': {'id': 'j1', 'balance': 52000},
            'visit': _visit(from, to),
          });
      final exact = at('2026-12-16T20:00:00Z', '2026-12-16T20:00:00Z');
      expect(agentTodayIsDueNow(exact, now: _now), isFalse);
      expect(
        agentTodayIsDueNow(exact, now: DateTime.utc(2026, 12, 16, 19, 30)),
        isTrue,
      );
      final morning = at('2026-12-16T13:00:00Z', '2026-12-16T16:00:00Z');
      expect(agentTodayIsDueNow(morning, now: _now), isFalse,
          reason: 'taparía la lista toda la mañana');
    });
  });

  test('las horas son las del taller, no las del equipo', () {
    expect(agentTodayClock(DateTime.utc(2026, 12, 16, 13, 5)), '10:05');
    expect(agentTodayWhen(DateTime.utc(2026, 12, 16, 1, 30), now: _now),
        'ayer 22:30');
    expect(
        agentTodayWhen(DateTime.utc(2026, 12, 14, 15), now: _now), 'el lunes');
    expect(
        agentTodayWhen(DateTime.utc(2026, 11, 26, 15), now: _now), 'el 26 nov');
    expect(agentTodaySince(DateTime.utc(2026, 12, 15, 12), now: _now),
        'desde ayer');
    expect(agentTodaySince(DateTime.utc(2026, 12, 7, 12), now: _now),
        'hace 9 días');
    expect(agentTodaySince(DateTime.utc(2026, 9, 8, 12), now: _now),
        'hace 3 meses');
    expect(agentTodayDate(DateTime(2026, 12, 16)), 'miércoles 16 de diciembre');
    expect(agentTodayGreeting(_now), 'Buenos días');
  });

  test('quien espera: desde cuándo y cuánto queda para escribirle', () {
    final line = _line({
      'kind': 'job_reply',
      'customer': {'id': 'c1', 'name': 'Camila Rojas'},
      'conversation_id': 'conv',
      'job': {'id': 'j1', 'number': 'PG-00101', 'bike': 'Marca Modelo'},
      'chat': {
        'text': '¿Cómo va?',
        'at': '2026-12-15T16:55:00Z',
        'from_customer': true,
        'channel': 'whatsapp',
      },
    });
    expect(line.title, 'Responder a Camila');
    expect(_facts(line), '!ayer 13:55 · quedan 3 h · Marca Modelo');
    expect(line.label, 'Sin respuesta desde ayer 13:55');
    // Se contesta en su ficha, sin salir de la lista.
    expect(line.primary!.action, AgentTodayAction.openHere);
    expect(line.secondary!.action, AgentTodayAction.openJob);
  });

  test('un cliente que se llama como alguien del taller va con su apellido',
      () {
    AgentTodayItem row(String customer) => AgentToday.fromMap({
          'day': '2026-12-16',
          'now': '2026-12-16T15:00:00Z',
          'items': [
            {
              'key': 'job:j1:quote',
              'kind': 'job_quote',
              'group': 'workshop',
              'customer': {'name': customer},
              'job': {'id': 'j1', 'number': 'PG-00101'},
            },
          ],
          'team': {
            'day': '2026-12-16',
            'people': [
              {'employee_id': 'e1', 'name': 'Baltásar Quilodrán'},
            ],
          },
        })!
            .items
            .single;

    expect(
        row('BALTASAR Orellano Pinto').customerFirstName, 'BALTASAR Orellano');
    expect(row('Baltásar').customerFirstName, 'Baltásar (cliente)');
    expect(row('Camila Rojas').customerFirstName, 'Camila');
    expect(agentTodayLine(row('Baltásar Orellano'), now: _now).title,
        'Presupuesto para Baltásar Orellano');
  });

  test('Instagram no tiene esa ventana y dice por dónde llegó', () {
    final line = _line({
      'kind': 'chat_reply',
      'customer': {'name': 'Persona'},
      'conversation_id': 'conv',
      'chat': {
        'text': 'Hola',
        'at': '2026-12-15T20:36:00Z',
        'channel': 'instagram',
      },
    });
    expect(_facts(line), '!ayer 17:36 · Instagram');
  });

  test('lo que Claude leyó, sin repetir el número del trabajo', () {
    final line = _line({
      'kind': 'job_lines',
      'customer': {'name': 'Camila Rojas'},
      'conversation_id': 'conv',
      'job': {'id': 'j1', 'number': 'PG-00101', 'bike': 'Marca Modelo'},
      'ask': {
        'id': 'a1',
        'title': 'Agregar caliper trasero a PG-00101',
        'lines': [
          {'nombre': 'Caliper', 'cantidad': 2, 'precio': 9000},
        ],
        'quote': 'todo queda en 30',
      },
    });
    expect(line.title, 'Agregar caliper trasero');
    // Sin espacio que se corte: «+ / $9.000» quedaba en dos líneas.
    expect(_facts(line), 'Camila · Marca Modelo · \$18.000\u00A0más');
    expect(line.money, 18000);
    expect(line.primary!.action, AgentTodayAction.addLines);
  });

  group('el chat va más adelante que la tabla', () {
    Map<String, Object?> said(
      String step, {
      String kind = 'job_diagnose',
      num balance = 16000,
      Map<String, Object?>? visit,
      Map<String, Object?> more = const {},
    }) =>
        {
          'key': 'ask:a1',
          'kind': kind,
          'group': 'pickup',
          'customer': {'name': 'Camila Rojas'},
          'conversation_id': 'conv',
          'job': {
            'id': 'j1',
            'number': 'PG-00101',
            'bike': 'Marca Modelo',
            'status': 'PENDIENTE',
            'status_name': 'Pendiente',
            'total': 16000,
            'balance': balance,
          },
          'said': {
            'step': step,
            'text': 'terminé el servicio',
            'by': 'Pedro',
            'at': '2026-12-16T13:10:00Z',
            'from_customer': false,
            'ask_id': 'a1',
          },
          if (visit != null) 'visit': visit,
          ...more,
        };

    test('los dos datos juntos, y el botón que la pone al día', () {
      final line = _line(said(
        'finish',
        visit: _visit('2026-12-16T13:00:00Z', '2026-12-16T22:00:00Z'),
      ));
      expect(line.title, 'Camila · Marca Modelo');
      expect(_facts(line),
          '!viene hoy · Chat: terminada 10:10 · Tabla: Pendiente · \$16.000');
      expect(line.primary!.label, 'Terminar');
      expect(line.primary!.step, JobStepCode.finish);
      expect(line.secondary!.label, 'Ver el chat');
    });

    test('sin visita dice que falta en la tabla, y de qué día es', () {
      final map = said('approve', kind: 'ask');
      (map['said']! as Map)['at'] = '2026-12-15T16:55:00Z';
      final line = _line(map);
      expect(line.label, 'Falta en la tabla');
      expect(_facts(line),
          'Chat: aprobado ayer 13:55 · Tabla: Pendiente · \$16.000');
      expect(line.primary!.label, 'Aprobó');
    });

    // El 29-12-2026 un cliente aceptó otro arreglo y la fila seguía pidiendo
    // terminar la bici: con lo que escribió después, queda por confirmar.
    test('si el cliente escribió después, queda por confirmar', () {
      Map<String, Object?> later(String step, {Map<String, Object?>? visit}) {
        final map = said(step, kind: 'job_workshop', visit: visit);
        (map['said']! as Map)['after'] = {
          'text': 'ya, háganle eso también',
          'at': '2026-12-16T13:20:00Z',
          'from_customer': true,
        };
        return map;
      }

      final line = _line(later('finish'));
      expect(line.title, 'Camila · Marca Modelo');
      expect(line.heading, 'Camila · Marca Modelo, lista');
      expect(line.label, 'Por confirmar');
      expect(
          _facts(line),
          '!escribió hoy 10:20 · Chat: terminada 10:10 · Tabla: Pendiente · '
          '\$16.000');
      // Nada se frena: el botón es el mismo.
      expect(line.primary!.label, 'Terminar');
      expect(
          _line(later('decline')).heading, 'Camila · Marca Modelo, no acepta');
      expect(
          _line(later('approve')).heading, 'Camila · Marca Modelo, aprobado');
      expect(
          _line(later('deliver')).heading, 'Camila · Marca Modelo, retirada');
      expect(_line(said('finish')).heading, isNull);
      // Con visita la etiqueta es la hora: lo dudoso va entre los datos.
      final visit = _line(later('finish',
          visit: _visit('2026-12-16T13:00:00Z', '2026-12-16T22:00:00Z')));
      expect(visit.label, 'Viene hoy');
      expect(_facts(visit), startsWith('!viene hoy · por confirmar · !'));
    });

    test('quien no acepta no debe el presupuesto', () {
      final line = _line(said('decline', kind: 'visit'));
      expect(line.money, isNull);
      expect(_facts(line), 'Chat: no acepta 10:10 · Tabla: Pendiente');
      expect(line.primary!.label, 'No aceptó');
    });

    test('se la llevó: primero el pago que falta', () {
      expect(_line(said('deliver', kind: 'job_pickup')).primary!.step,
          JobStepCode.collect);
      expect(
          _line(said('deliver', kind: 'job_pickup', balance: 0)).primary!.step,
          JobStepCode.deliver);
    });

    Map<String, Object?> expensive({
      Map<String, Object?> ask = const {},
      Map<String, Object?> more = const {},
    }) =>
        said('adjust_quote', kind: 'job_reply', balance: 0, more: {
          'group': 'first',
          'job': {
            'id': 'j1',
            'number': 'PG-00101',
            'bike': 'Marca Modelo',
            'total': 60000,
          },
          'ask': {
            'id': 'a1',
            'type': 'ajustar',
            'title': 'Bajar el presupuesto de Camila a lo necesario',
            'total_after': 25000,
            'leaves': [
              {'id': 'l2', 'name': 'Cadena', 'amount': 15000},
              {'id': 'l4', 'name': 'Centrado de rueda', 'amount': 20000},
            ],
            ...ask,
          },
          ...more,
        });

    test('le pareció caro: en cuánto queda, sin qué, y «Ajustar»', () {
      final line = _line(expensive());
      expect(line.title, 'Bajar el presupuesto de Camila a lo necesario');
      expect(line.label, 'Le pareció caro');
      expect(_facts(line),
          '\$60.000 → \$25.000 · Chat: le pareció caro 10:10 · sin cadena y centrado de rueda');
      expect(line.change!.name, 'Sin cadena y centrado de rueda');
      expect(line.change!.amount, -35000);
      expect(line.change!.totalBefore, 60000);
      expect(line.change!.totalAfter, 25000);
      expect(line.primary!.label, 'Ajustar');
      expect(line.primary!.action, AgentTodayAction.jobStep);
      expect(line.primary!.step, JobStepCode.adjustQuote);
      expect(line.secondary!.label, 'Ver el chat');
    });

    test('ya dijo que sí a lo demás', () {
      final line = _line(expensive(ask: {'agreed': true}));
      expect(line.label, 'Aprobó una parte');
      expect(_facts(line), contains('Chat: aprobó lo demás 10:10'));
    });

    test('si no hay qué proponer, se ajusta igual', () {
      final line = _line(expensive(
        ask: {'leaves': null, 'total_after': null, 'title': null},
      ));
      expect(line.title, 'Ajustar el presupuesto de Camila');
      expect(_facts(line), '\$60.000 · Chat: le pareció caro 10:10');
      expect(line.change, isNull);
      expect(line.primary!.step, JobStepCode.adjustQuote);
    });

    test('una cotización que ya no está en la tabla también se ajusta', () {
      final line = _line(expensive(
        ask: {'leaves': null, 'total_after': null},
        more: {
          'kind': 'ask',
          'group': 'calm',
          'job': {'id': 'j1', 'number': 'PG-00101'},
          'said': null,
        },
      ));
      expect(line.title, 'Bajar el presupuesto de Camila a lo necesario');
      expect(_facts(line), '');
      expect(line.primary!.step, JobStepCode.adjustQuote);
      expect(line.secondary!.label, 'Ver el chat');
    });

    test('a quien le pareció caro no se le ofrece sumar', () {
      final map = expensive(more: {
        'missing': {
          'asks': [
            {'name': 'Patines de freno', 'reason': 'Gastados'},
          ],
        },
      });
      expect(agentTodayLack(_item(map)), isNull);
    });

    test('un paso que esta versión no conoce deja la fila de siempre', () {
      final line = _line(said('teleport'));
      expect(line.primary!.label, isNot('teleport'));
      expect(_facts(line), isNot(contains('Chat:')));
    });

    test('el precio nuevo de una línea no es otra línea', () {
      final line = _line(said(
        'finish',
        kind: 'job_lines',
        visit: _visit('2026-12-16T13:00:00Z', '2026-12-16T22:00:00Z'),
        more: {
          'ask': {
            'id': 'a2',
            'title': 'Subir a \$8.000 el centrado de PG-00101',
            'changes': [
              {
                'nombre': 'CENTRADO',
                'cantidad': 1,
                'precio': 8000,
                'antes': 5000,
                'linea': 'l1',
              },
            ],
            'quote': 'pasaría de 5 a 8',
          },
        },
      ));
      expect(line.title, 'Subir a \$8.000 el centrado');
      expect(
          _facts(line),
          '!viene hoy · Camila · Marca Modelo · \$5.000 → \$8.000 · '
          'Chat: terminada 10:10');
      expect(line.money, isNull, reason: 'no es lo que se suma');
      expect(line.primary!.label, 'Cambiar');
      expect(line.primary!.action, AgentTodayAction.addLines);
    });
  });

  test('lo que se cerró solo dice con qué dato, y de cuándo', () {
    AgentTodayDone done(Map<String, Object?> map) => AgentTodayDone.fromMap({
          'key': 'task:t1',
          'title': 'Corregir el modelo',
          'at': _now.toIso8601String(),
          ...map,
        })!;
    expect(
      agentTodayProof(
        done({
          'proof': 'La ficha dice Marca Modelo',
          'proof_at': '2026-12-16T13:20:00Z',
          'reopen_id': 'v1',
        }),
        now: _now,
      ),
      'La ficha dice Marca Modelo · hoy 10:20',
    );
    expect(agentTodayProof(done({}), now: _now), isNull);
    expect(done({'reopen_id': 'v1'}).reopenId, 'v1');
  });

  test('retirar: cuánto debe, o entregar si ya pagó', () {
    Map<String, Object?> pickup(num balance) => {
          'kind': 'job_pickup',
          'group': 'pickup',
          'customer': {'name': 'Camila Rojas'},
          'job': {
            'id': 'j1',
            'bike': 'Marca Modelo',
            'balance': balance,
            'since': '2026-12-15T21:00:00Z',
          },
        };
    final owes = _line(pickup(52000));
    expect(owes.title, 'Camila · Marca Modelo');
    expect(owes.heading, 'Camila retira su Marca Modelo');
    expect(_facts(owes), '\$52.000 · lista desde ayer');
    expect(owes.primary!.label, 'Cobrar');
    expect(_line(pickup(0)).primary!.label, 'Entregar');
  });

  group('lo que quedó sin hacer en la bicicleta que se retira', () {
    Map<String, Object?> pickup(
      List<Map<String, Object?>> lines, {
      String kind = 'job_pickup',
      Map<String, Object?>? said,
    }) =>
        {
          'kind': kind,
          'group': 'pickup',
          'customer': {'name': 'Camila Rojas'},
          'job': {
            'id': 'j1',
            'bike': 'Marca Modelo',
            'balance': 52000,
            'since': '2026-12-15T21:00:00Z',
          },
          'pending': {'count': lines.length, 'total': 41000, 'lines': lines},
          if (said != null) 'said': said,
        };
    const chain = {
      'name': 'Cadena',
      'quantity': 1,
      'total': 16000,
      'reason': 'Gastada',
      'told': true,
    };
    const wheels = {
      'name': 'Centrado de rueda',
      'quantity': 2,
      'total': 20000,
      'told': true,
    };
    const headset = {
      'name': 'Mantención de dirección',
      'quantity': 1,
      'total': 5000,
      'told': false,
    };

    test('la fila nombra lo primero y cuántas más, sin un monto', () {
      // «pendiente $41.000» al lado de lo que se cobra se lee como deuda.
      expect(
        _facts(_line(pickup([chain, wheels, headset]))),
        r'$52.000 · sin hacer: cadena y 2 más · lista desde ayer',
      );
      expect(
        _facts(_line(pickup([chain], kind: 'job_unclaimed'))),
        r'lista desde ayer · debe $52.000 · sin hacer: cadena',
      );
    });

    test('cada cosa con su motivo; lo que nadie ofreció lo dice', () {
      final pending = _item(pickup([chain, wheels, headset])).pending!;
      expect(agentTodayPendingTitle(pending), 'Quedó sin hacer');
      expect(pending.total, 41000);
      expect(
        [
          for (final line in pending.lines)
            (
              agentTodayPendingName(line),
              agentTodayPendingDetail(pending, line),
            ),
        ],
        [
          ('Cadena', 'gastada'),
          ('2 × Centrado de rueda', ''),
          ('Mantención de dirección', 'no se le ofreció'),
        ],
      );
    });

    test('si nada se le ofreció, se dice una sola vez', () {
      final item = _item(pickup([headset]));
      final pending = item.pending!;
      expect(
        agentTodayPendingTitle(pending),
        'Quedó sin hacer y no se le ofreció',
      );
      expect(agentTodayPendingDetail(pending, pending.lines.single), '');
      expect(
        _facts(_line(pickup([headset]))),
        r'$52.000 · sin ofrecer: mantención de dirección · lista desde ayer',
      );
    });

    test('quien ya se la llevó no está en el mesón para contarle', () {
      final gone = _item(pickup([
        chain
      ], said: {
        'step': 'deliver',
        'text': 'ya la retiré',
        'at': '2026-12-16T13:00:00Z',
        'from_customer': true,
      }));
      expect(gone.pending, isNotNull);
      expect(agentTodayLack(gone), isNull);
      expect(agentTodayLack(_item(pickup([chain])))?.add?.label,
          'Agregar al trabajo');
    });

    test('lo que pidió el diagnóstico y nadie puso va primero y sin precio',
        () {
      final item = _item({
        ...pickup([chain]),
        'pending': {
          'count': 1,
          'total': 16000,
          'lines': [chain],
          'asks': [
            {
              'name': 'Patines de freno',
              'detail': 'Adelante',
              'reason': 'Cambio urgente',
              'quantity': 1,
            },
          ],
        },
      });
      final pending = item.pending!;
      expect(
        [
          for (final line in pending.lines)
            (line.name, line.total, agentTodayPendingDetail(pending, line)),
        ],
        [
          (
            'Patines de freno',
            null,
            'cambio urgente adelante · no se le ofreció',
          ),
          ('Cadena', 16000, 'gastada'),
        ],
      );
      expect(pending.total, 16000);
      expect(
        _facts(agentTodayLine(item, now: _now)),
        r'$52.000 · sin hacer: patines de freno y 1 más · lista desde ayer',
      );
    });

    test('sin nada pendiente, la tarjeta es la de siempre', () {
      expect(_item(pickup(const [])).pending, isNull);
      expect(_facts(_line(pickup(const []))), r'$52.000 · lista desde ayer');
    });
  });

  // El presupuesto salió sin los patines que el diagnóstico pedía, con una
  // tarea aparte que lo decía (2026-12-16).
  group('lo que pide el diagnóstico y nadie puso', () {
    Map<String, Object?> row(
      String kind, {
      String stage = 'con_cliente',
      String step = 'wait_answer',
      String? sent,
      int count = 1,
    }) =>
        {
          'key': 'job:j1:$kind',
          'kind': kind,
          'group': kind == 'job_quote' ? 'first' : 'workshop',
          'conversation_id': 'c1',
          'customer': {'name': 'Camila Rojas'},
          'job': {
            'id': 'j1',
            'bike': 'Marca Modelo',
            'stage': stage,
            'step': step,
            'status': 'EN_CURSO',
            'total': 119000,
            'since': '2026-12-15T21:00:00Z',
          },
          'missing': {
            if (sent != null) 'sent': sent,
            'asks': [
              for (var i = 0; i < count; i++)
                {
                  'name': i == 0 ? 'Patines de freno' : 'Cadena',
                  'detail': i == 0 ? 'Adelante y atrás' : null,
                  'reason': 'Gastados',
                  'quantity': 2,
                },
            ],
          },
        };

    test('el que ya salió vuelve a la lista, para completarlo', () {
      final item = _item(row('job_quote', sent: '2026-12-15T20:41:00Z'));
      final line = agentTodayLine(item, now: _now);
      expect(line.title, 'Presupuesto para Camila');
      expect(line.label, 'Salió incompleto');
      expect(
        _facts(line),
        r'!falta: patines de freno · Marca Modelo · $119.000 · enviado ayer 17:41',
      );
      expect(line.primary?.label, 'Completar');
      expect(line.primary?.action, AgentTodayAction.addPending);
      expect(line.secondary?.action, AgentTodayAction.reply);
    });

    test('el que falta enviar se envía igual: avisa y no frena', () {
      final line = _line(row('job_quote', step: 'send_quote', count: 2));
      expect(line.label, 'Falta enviarlo');
      expect(_facts(line), startsWith('!falta: patines de freno y 1 más'));
      expect(line.primary?.step, JobStepCode.sendQuote);
      final changed = _line(row('job_quote', step: 'resend_quote'));
      expect(changed.label, 'Falta reenviarlo');
      expect(changed.primary?.step, JobStepCode.resendQuote);
    });

    test('con el trabajo en el taller también lo dice', () {
      expect(
        _facts(_line(row('job_workshop', stage: 'taller', step: 'finish'))),
        contains('!falta: patines de freno'),
      );
    });

    test('abierta: de qué lado, sin precio, y dónde se agrega', () {
      final lack = agentTodayLack(_item(row('job_quote', step: 'send_quote')))!;
      expect(lack.title, 'El diagnóstico pide, y no está');
      expect(lack.add?.label, 'Agregar al presupuesto');
      expect(lack.lines.total, 0);
      final line = lack.lines.lines.single;
      expect(agentTodayPendingName(line), 'Patines de freno');
      expect(agentTodayPendingDetail(lack.lines, line),
          'gastados adelante y atrás');
      expect(
        agentTodayLack(_item(row('job_workshop', stage: 'taller')))!.add?.label,
        'Agregar al trabajo',
      );
      // «Completar», el botón de la fila, ya lleva al mismo lugar.
      final sent = _item(row('job_quote', sent: '2026-12-15T20:41:00Z'));
      expect(agentTodayLack(sent)!.add, isNull);
    });

    test('sin nada que falte, la fila es la de siempre', () {
      final plain = row('job_quote', step: 'send_quote', count: 0);
      expect(_item(plain).missing, isNull);
      expect(agentTodayLack(_item(plain)), isNull);
      expect(_facts(_line(plain)), r'Marca Modelo · $119.000');
    });
  });

  test('el taller ofrece el paso que mueve el trabajo', () {
    AgentTodayLine job(String kind, String status, String step) => _line({
          'kind': kind,
          'group': 'workshop',
          'customer': {'name': 'Camila Rojas'},
          'job': {
            'id': 'j1',
            'bike': 'Marca Modelo',
            'status': status,
            'step': step,
            'total': 22000,
            'since': '2026-12-07T15:00:00Z',
          },
        });
    final queued = job('job_workshop', 'COMENZAR', 'approve');
    expect(queued.primary!.step, JobStepCode.approve);
    expect(_facts(queued), contains('en la cola hace 9 días'));
    expect(
        job('job_workshop', 'EN_CURSO', 'finish').primary!.label, 'Terminar');
    final quote = job('job_diagnose', 'DIAGNOSTICO', 'prepare_quote');
    expect(quote.primary!.label, 'Presupuestar');
    expect(
        _facts(quote), 'falta el presupuesto · llegó hace 9 días · \$22.000');
    expect(job('job_paused', 'EN_PAUSA', 'approve_change').primary!.step,
        JobStepCode.approveChange);
  });

  test('el paso de recepción va delante de la fecha y la visita', () {
    for (final (step, reason) in [
      (JobStepCode.diagnose, 'Por diagnosticar'),
      (JobStepCode.prepareQuote, 'Falta el presupuesto'),
      (JobStepCode.sendQuote, 'Presupuesto por enviar'),
      (JobStepCode.resendQuote, 'Presupuesto por reenviar'),
      (JobStepCode.approve, 'Aprobación pendiente'),
      (JobStepCode.approveChange, 'Cambio por aprobar'),
      (JobStepCode.toWorkshop, 'Pasar al taller'),
      (JobStepCode.start, 'Por comenzar'),
      (JobStepCode.release, 'Por retirar'),
    ]) {
      final line = _line({
        'kind': 'job_workshop',
        'job': {
          'id': 'job',
          'stage': 'recepcion',
          'status': 'PENDIENTE',
          'step': step.code,
          'since': '2026-12-07T15:00:00Z',
          'deadline': '2026-12-16T20:00:00Z',
        },
        'visit': _visit('2026-12-16T21:00:00Z', '2026-12-16T22:00:00Z'),
      });
      expect(line.label, reason);
      expect(line.facts.first.text, reason.toLowerCase());
      expect(line.facts.where((fact) => fact.urgent), hasLength(2));
      expect(_facts(line), endsWith('llegó hace 9 días'));
      expect(line.primary!.action, AgentTodayAction.jobStep);
      expect(line.primary!.step, step);
      expect(line.secondary!.action, AgentTodayAction.openJob);
    }
  });

  test('llegó ayer, y un plazo sin hora dura todo el día', () {
    String facts(String deadline) => _facts(_line({
          'kind': 'job_workshop',
          'job': {
            'id': 'job',
            'stage': 'recepcion',
            'status': 'PENDIENTE',
            'step': 'approve',
            'since': '2026-12-15T15:00:00Z',
            'deadline': deadline,
          },
        }));
    // Las 0:00 de Chile son las 3:00 UTC.
    expect(facts('2026-12-16T03:00:00Z'),
        'aprobación pendiente · !para hoy · llegó ayer');
    expect(facts('2026-12-15T03:00:00Z'), contains('era para ayer · '));
    expect(facts('2026-12-16T12:00:00Z'), contains('era para hoy 9:00'));
  });

  test('sin paso conserva la acción del estado o permite abrir una sola vez',
      () {
    AgentTodayLine legacy(String status) => _line({
          'kind': 'job_workshop',
          'job': {'id': 'job', 'status': status},
        });
    expect(legacy('EN_CURSO').primary?.step, JobStepCode.finish);
    final pending = legacy('PENDIENTE');
    expect(pending.primary?.action, AgentTodayAction.openJob);
    expect(pending.secondary, isNull);
  });

  test('un pedido por pagar dice a quién, cuánto y desde cuándo', () {
    final line = _line({
      'kind': 'order_pay',
      'audience': 'owner',
      'conversation_id': 'prov',
      'chat': {'text': 'puede transferir', 'at': '2026-12-15T13:20:00Z'},
      'order': {
        'id': 'o1',
        'supplier': 'Proveedor',
        'ref': '12',
        'total': 75552,
        'owes': 5400,
        'asked': 7,
        'lacks': 3,
      },
    });
    expect(line.title, 'Transferir a Proveedor');
    // El total que pide, sin restar nada: descontar se decide en la ficha.
    expect(line.money, 75552);
    expect(_facts(line), contains(r'$75.552'));
    expect(_facts(line), contains('!3 de 7 incompletos'));
    expect(_facts(line), contains(r'nos debe $5.400'));
    expect(_facts(line), contains('lo pidió ayer 10:20'));
    // Abre su ficha: marcarla como hecha a ciegas no dejaba el pago.
    expect(line.primary!.label, 'Transferir');
    expect(line.primary!.action, AgentTodayAction.openHere);
    expect(line.secondary, isNull);
  });

  test('contar la bodega: qué grupo toca, y de una pasada', () {
    Map<String, Object?> count(int products) => {
          'key': 'stock:count:2026-12-16',
          'kind': 'stock_count',
          'group': 'calm',
          'count': products,
          'shelf': {
            'key': 'need:camara:26',
            'label': 'Cámara 26, válvula auto'
          },
        };
    final line = _line(count(7));
    expect(line.title, 'Contar cámara 26, válvula auto');
    expect(_facts(line), '7 productos');
    expect(line.primary!.label, 'Contar');
    expect(line.primary!.action, AgentTodayAction.countStock);
    expect(_facts(_line(count(1))), '1 producto');
    expect(AgentTodayItem.fromMap(count(7))!.shelf!.key, 'need:camara:26');
  });

  group('la caja', () {
    Map<String, Object?> count({
      String group = 'calm',
      Map<String, Object?>? last = const {
        'last_at': '2026-12-09T22:05:00Z',
        'last': 52000,
      },
    }) =>
        {
          'key': 'cash:2026-12-16',
          'kind': 'cash_count',
          'group': group,
          if (last != null) 'cash': last,
        };

    test('en la mañana, lo que nadie contó; al cerrar, contarla', () {
      final morning = _line(count());
      expect(morning.title, 'Contar la caja');
      expect(morning.label, 'Sin contar');
      expect(_facts(morning), 'la última, el 9 dic · \$52.000');
      expect(morning.primary!.action, AgentTodayAction.countCash);
      expect(_line(count(group: 'first')).label, 'Al cerrar');
      // Una vez por semana: si ya tocaba, dice cuánto lleva.
      const due = {
        'last_at': '2026-12-09T22:05:00Z',
        'last': 52000,
        'days': 7,
      };
      expect(_line(count(last: due)).label, 'Van 7 días');
      expect(_facts(_line(count(last: due))),
          '!sin contar desde el 9 dic · había \$52.000');
      expect(_line(count(group: 'first', last: due)).label, 'Van 7 días');
      expect(AgentTodayItem.fromMap(count(last: due))!.group,
          AgentTodayGroup.first,
          reason: 'desde la mañana, entre lo que no espera');
      expect(_facts(_line(count(last: null))), isEmpty,
          reason: 'la primera vez no hay una anterior');
    });

    test('cerca del cierre va antes que lo que sigue esperando', () {
      AgentToday day(String group, {int? days}) => AgentToday.fromMap({
            'day': '2026-12-16',
            'now': _now.toIso8601String(),
            'items': [
              {
                'key': 'job:j1:reply:0',
                'kind': 'job_reply',
                'group': 'first',
                'customer': {'name': 'Camila Rojas'},
                'conversation_id': 'conv-1',
                'job': {'id': 'j1', 'number': 'PG-00101'},
              },
              count(group: group, last: {
                'last_at': '2026-12-09T22:05:00Z',
                'last': 52000,
                if (days != null) 'days': days,
              }),
            ],
          })!;
      expect(agentTodayLead(day('first'), now: _now)!.key, 'cash:2026-12-16');
      expect(agentTodayLead(day('calm'), now: _now)!.key, 'job:j1:reply:0');
      // El día que toca se ve desde la mañana, sin tapar a quien espera.
      final due = day('calm', days: 20);
      expect(agentTodayLead(due, now: _now)!.key, 'job:j1:reply:0');
      expect(due.cardsOf(AgentTodayGroup.first).map((card) => card.key),
          ['job:j1:reply:0', 'cash:2026-12-16']);
      expect(agentTodayLead(day('first', days: 20), now: _now)!.key,
          'cash:2026-12-16');
    });

    test('un flete sin anotar: de quién, cuánto y quién lo recibió', () {
      final line = _line({
        'kind': 'freight_pay',
        'freight': {
          'order': '990001',
          'carrier': 'Courier Prueba',
          'supplier': 'Mayorista Prueba',
          'amount': 11900,
          'received_by': 'BRUNO SINTETICO',
          'at': '2026-12-15T21:14:00Z',
        },
      });
      expect(line.title, 'Flete de Mayorista Prueba');
      expect(line.label, 'Sin anotar');
      expect(_facts(line),
          '\$11.900 · Courier Prueba · lo recibió Bruno · ayer 18:14');
      expect(line.primary!.action, AgentTodayAction.recordFreight);
    });

    test('una transferencia por confirmar: quién, cuánto y de qué venta', () {
      final raw = {
        'kind': 'transfer_in',
        'transfer': {
          'id': 'aviso',
          'amount': 45000,
          'payer': 'Ana Prueba Norte',
          'words': 'Calza con PG-90001',
          'at': '2026-12-15T21:14:00Z',
        },
      };
      final line = _line(raw);
      expect(line.title, 'Transferencia de Ana Prueba Norte');
      expect(line.label, 'Por confirmar');
      expect(_facts(line), '\$45.000 · Calza con PG-90001 · ayer 18:14');
      expect(line.primary!.action, AgentTodayAction.openTransferIn);
      // Se confirma en su página: tocar la fila lleva ahí, sin una ficha antes.
      expect(line.primary!.action.onlyOpens, isTrue);
      expect(_line({...raw, 'transfer': null}).primary, isNull);
    });
  });

  group('lo que quizás ya está hecho se pregunta', () {
    Map<String, Object?> pickup({bool paid = true, bool chat = true}) => {
          'kind': 'job_pickup',
          'group': 'pickup',
          'customer': {'name': 'Elena Vidal'},
          if (chat) 'conversation_id': 'conv-3',
          'job': {
            'id': 'j3',
            'number': 'PG-00103',
            'bike': 'Marca Tres',
            'total': 52000,
            'balance': paid ? 0 : 52000,
            'since': '2026-12-15T21:00:00Z',
          },
          if (paid)
            'doubt': {'what': 'delivered', 'at': '2026-12-15T21:20:00Z'},
        };

    test('pagó y nadie marcó la entrega: un toque, por su comando', () {
      final line = _line(pickup());
      expect(line.title, 'Elena · Marca Tres');
      expect(_facts(line), '!pagó ayer 18:20 · sin entregar');
      expect(line.primary!.label, 'Se la llevó');
      expect(line.primary!.action, AgentTodayAction.jobStep);
      expect(line.primary!.step, JobStepCode.deliver);
      expect(line.secondary!.label, 'Escribirle');
      expect(_line(pickup(chat: false)).secondary!.label, 'Abrir');
      expect(agentTodayDismissReasons(_item(pickup())).first, 'Sigue aquí');
      expect(_line({...pickup(), 'kind': 'job_unclaimed'}).primary!.label,
          'Se la llevó');
    });

    test('la que debe se cobra, y el botón grande dice cuánto', () {
      final item = _item(pickup(paid: false));
      final primary = agentTodayLine(item, now: _now).primary!;
      expect(primary.label, 'Cobrar');
      expect(agentTodaySheetActionLabel(item, primary), r'Cobrar $52.000');
      expect(
          agentTodaySheetActionLabel(_item(pickup()), _line(pickup()).primary!),
          'Se la llevó');
    });

    test('un pago vencido hace días pregunta si ya se hizo; un sueldo, no', () {
      Map<String, Object?> bill(String kind) => {
            'kind': 'bill_due',
            'group': 'calm',
            'bill': {
              'key': '$kind:1',
              'kind': kind,
              'title': 'Un pago',
              'amount': 90000,
              'on': '2026-12-10',
            },
            'doubt': {'what': 'paid', 'days': 4},
          };
      expect(_line(bill('rent')).primary!.label, 'Ya se pagó');
      expect(_line(bill('rent')).label, 'No aparece pagado');
      expect(_line(bill('wages')).primary!.label, 'Pagar');
    });
  });

  group('por lo que pesa', () {
    Map<String, Object?> row(String key, List<Map<String, Object?>> why,
            {bool top = true, String group = 'first'}) =>
        {
          'key': key,
          'kind': 'chat_reply',
          'group': group,
          'conversation_id': key,
          'customer': {'id': key, 'name': 'Camila Rojas'},
          'chat': {'at': '2026-12-16T13:00:00Z', 'text': 'hola'},
          'weight': {'score': 40, 'why': why},
          if (top) 'top': true,
        };
    AgentToday day(List<Map<String, Object?>> items, {bool byWeight = true}) =>
        AgentToday.fromMap({
          'day': '2026-12-16',
          'now': _now.toIso8601String(),
          'by_weight': byWeight,
          'items': items,
        })!;
    // La que viene a las 10:30 pasaba adelante con el orden de antes.
    final visit = {
      'key': 'visit:1',
      'kind': 'visit',
      'group': 'pickup',
      'customer': {'name': 'Pedro Soto'},
      'visit': _visit('2026-12-16T13:30:00Z', '2026-12-16T13:30:00Z'),
    };

    test('la portada es la primera de las cinco', () {
      final items = [row('a', const []), row('b', const []), visit];
      expect(agentTodayLead(day(items), now: _now)!.key, 'a');
      expect(agentTodayLead(day(items, byWeight: false), now: _now)!.key,
          'visit:1');
      expect(agentTodayLead(day([row('c', const [], top: false)]), now: _now),
          isNull,
          reason: 'nada pesa lo bastante');
    });

    test('dice por qué va ahí, sin repetir la fila ni mostrar el puntaje', () {
      List<String> reasons(List<Map<String, Object?>> why) {
        final item = _item(row('a', why));
        return agentTodayReasons(item, agentTodayLine(item, now: _now),
            now: _now);
      }

      expect(
          reasons([
            {'c': 'blocks', 'n': 2},
            {'c': 'paid'},
            {'c': 'waits', 'at': '2026-12-16T13:00:00Z'},
          ]),
          ['detiene 2 trabajos', 'ya pagó']);
      expect(
          reasons([
            {'c': 'blocks', 'n': 1},
            {'c': 'inside', 'at': '2026-12-11T15:00:00Z'},
            {'c': 'untouched', 'n': 5},
          ]),
          [
            'detiene 1 trabajo',
            'su bici está aquí hace 5 días',
            '5 días sin movimiento',
          ]);
      expect(
          reasons([
            {'c': 'late', 'at': '2026-12-16T20:00:00Z'},
            {'c': 'codigo_nuevo'},
            {'c': 'money', 'n': 50000},
          ]),
          ['ya no alcanza para hoy 17:00']);
    });

    test('desde cuándo está su bici aquí no va si la fila ya lo dice', () {
      List<String> reasons(String status, String since, String inside) {
        final item = _item({
          'kind': status == 'PENDIENTE' ? 'job_diagnose' : 'job_workshop',
          'group': 'workshop',
          'job': {
            'id': 'j',
            'status': status,
            'stage': status == 'PENDIENTE' ? 'recepcion' : 'taller',
            'since': since,
          },
          'weight': {
            'score': 30,
            'why': [
              {'c': 'inside', 'at': inside},
            ],
          },
        });
        return agentTodayReasons(item, agentTodayLine(item, now: _now),
            now: _now);
      }

      const yesterday = '2026-12-15T15:00:00Z';
      const before = '2026-12-11T15:00:00Z';
      // «En la cola desde ayer», «Llegó ayer».
      expect(reasons('COMENZAR', yesterday, yesterday), isEmpty);
      expect(reasons('PENDIENTE', yesterday, yesterday), isEmpty);
      // Está aquí desde antes de entrar a la cola: eso sí es otra cosa.
      expect(reasons('COMENZAR', yesterday, before),
          ['su bici está aquí hace 5 días']);
    });

    test('hasta qué hora empezar, si todavía alcanza y no se ha empezado', () {
      Map<String, Object?> row(String status, String by) => {
            'kind': 'job_workshop',
            'group': 'workshop',
            'job': {'id': 'j', 'status': status, 'stage': 'taller'},
            'weight': {
              'score': 60,
              'why': [
                {'c': 'due', 'on': '2026-12-16', 'by': by},
              ],
            },
          };
      const fact = '!empezar antes de las 15:30';
      expect(_facts(_line(row('COMENZAR', '2026-12-16T18:30:00Z'))),
          contains(fact));
      expect(_facts(_line(row('EN_CURSO', '2026-12-16T18:30:00Z'))),
          isNot(contains('empezar')));
      // Ya pasó, o es de otro día.
      for (final by in ['2026-12-16T13:00:00Z', '2026-12-17T18:30:00Z']) {
        expect(_facts(_line(row('COMENZAR', by))), isNot(contains('empezar')));
      }
    });

    test('dos cotizaciones de la misma persona son una fila', () {
      final line = _line({
        'kind': 'web_quote',
        'customer': {'id': 'c1', 'name': 'Camila Rojas'},
        'web': {
          'id': 'w1',
          'number': 'C-0001',
          'since': '2026-12-15T13:00:00Z'
        },
        'same': [
          {'key': 'web:w2', 'number': 'C-0002', 'id': 'w2'},
        ],
      });
      expect(_facts(line), '2 cotizaciones · !espera desde ayer');
    });
  });

  group('los pagos', () {
    AgentTodayLine bill(String on, {bool unclear = false}) => _line({
          'kind': unclear ? 'bill_unclear' : 'bill_due',
          'group': 'calm',
          'audience': 'owner',
          'bill': {
            'key': 'vat:2026-11',
            'kind': 'vat',
            'title': 'IVA de noviembre',
            'amount': 120000,
            'on': on,
            'estimated': true,
          },
        });

    test('uno que viene: cuánto y cuándo, y apura desde el día antes', () {
      final line = bill('2026-12-20');
      expect(line.title, 'IVA de noviembre');
      expect(line.label, 'Por pagar');
      expect(_facts(line), '\$120.000 · estimado · vence el domingo 20');
      expect(line.money, 120000);
      expect(line.primary!.label, 'Ver');
      // Se anota en su ficha, sin salir de la lista.
      expect(line.primary!.action, AgentTodayAction.openHere);
      expect(
          _facts(bill('2026-12-17')), '\$120.000 · estimado · !vence mañana');
      expect(_facts(bill('2026-12-16')), '\$120.000 · estimado · !vence hoy');
      expect(_facts(bill('2026-12-14')),
          '\$120.000 · estimado · venció el 14 de diciembre');
    });

    test('los sueldos de la semana se pagan en Nóminas', () {
      AgentTodayLine wages(
              {String on = '2026-12-21',
              bool estimated = false,
              String key = 'wages:2026-12-14',
              Map<String, Object?> more = const {}}) =>
          _line({
            'kind': 'bill_due',
            'group': 'calm',
            'audience': 'owner',
            'bill': {
              'key': key,
              'kind': 'wages',
              'title': 'Sueldos de la semana',
              'amount': 200000,
              'on': on,
              if (estimated) 'estimated': true,
              if (!estimated) 'ref': 'v1',
            },
            ...more,
          });
      // Dos semanas sin pagar traían el mismo nombre: ahora dice cuál es.
      expect(wages().title, 'Sueldos del 14 al 20 dic');
      expect(
          wages(key: 'wages:2026-12-28').title, 'Sueldos del 28 dic al 3 ene');
      expect(_facts(wages()), '\$200.000 · vence el lunes 21');
      expect(wages().primary!.label, 'Ver',
          reason: 'la semana sigue corriendo: Nóminas todavía no deja pagar');
      expect(wages(on: '2026-12-17').primary!.label, 'Pagar');
      expect(wages(on: '2026-12-14').primary!.label, 'Pagar');
      expect(wages().primary!.action, AgentTodayAction.openHere);
      expect(_facts(wages(estimated: true)),
          '\$200.000 · estimado · vence el lunes 21');
      expect(wages(estimated: true).primary!.action, AgentTodayAction.openBill,
          reason: 'sin nómina guardada, primero se arma');
      // Juntas en una fila, dice cuántas y lo de todas.
      expect(
          wages(more: {
            'bill': {
              'key': 'wages:2026-12-14',
              'kind': 'wages',
              'title': 'Sueldos de 2 semanas',
              'amount': 350000,
              'on': '2026-12-14',
              'ref': 'v1',
            },
            'same': [
              {
                'key': 'bill:wages:2026-12-21',
                'on': '2026-12-21',
                'amount': 150000
              },
            ],
          }).title,
          'Sueldos de 2 semanas');
    });

    test('uno que no aparece pagado se anota desde la fila', () {
      final line = bill('2026-11-20', unclear: true);
      expect(line.label, 'No aparece pagado');
      expect(_facts(line), '\$120.000 · estimado · venció el 20 de noviembre');
      expect(line.primary!.label, 'Ya se pagó');
    });
  });

  test('el mes que cerró dice cuánto quedó, y cuánto el anterior', () {
    AgentTodayLine month(int result, int? before) => _line({
          'kind': 'month_review',
          'group': 'calm',
          'audience': 'owner',
          'month': {
            'month': '2026-11',
            'title': 'Noviembre',
            'result': result,
            if (before != null) 'before': before,
          },
        });
    final line = month(170000, 236000);
    expect(line.title, 'Noviembre cerró');
    expect(_facts(line), 'quedaron \$170.000 · en octubre \$236.000');
    expect(line.primary!.action, AgentTodayAction.openMonth);
    expect(_facts(month(-45000, 236000)),
        'faltaron \$45.000 · en octubre quedaron \$236.000');
    expect(_facts(month(-45000, -245000)),
        'faltaron \$45.000 · en octubre \$245.000');
    expect(_facts(month(5000, null)), 'quedaron \$5.000');
  });

  test('una tarea vencida apura y una por vencer no', () {
    AgentTodayLine task(String due) => _line({
          'kind': 'task',
          'task': {'id': 't1', 'title': 'Llamar', 'due': due, 'version': 3},
        });
    expect(_facts(task('2026-12-15T21:00:00Z')), '!venció ayer 18:00');
    expect(_facts(task('2026-12-16T21:00:00Z')), 'vence hoy 18:00');
  });

  test('la tarea de una persona que ya se ve hecha trae el dato', () {
    AgentTodayLine task(String verdict) => _line({
          'kind': 'task',
          'group': 'calm',
          'task': {
            'id': 't1',
            'title': 'Comprar cámaras',
            'due': '2026-09-01T21:00:00Z',
            'seen': {
              'verdict': verdict,
              'proof': 'Se compraron tres',
              'at': '2026-09-12T15:20:00Z',
            },
          },
        });
    expect(
        _facts(task('done')), 'parece hecha · Se compraron tres · el 12 sep');
    expect(task('done').primary!.label, 'Listo');
    expect(_facts(task('gone')), startsWith('parece que ya no va'));
  });

  group('el título de cada parte del día', () {
    AgentToday day(
            {int? quiet = 11,
            int? busiest = 18,
            List<Object?> items = const []}) =>
        AgentToday.fromMap({
          'day': '2026-12-16',
          'now': _now.toIso8601String(),
          'hours': {
            'opens_at': '2026-12-16T13:30:00Z',
            'closes_at': '2026-12-16T22:00:00Z',
          },
          'rhythm': {'quiet_until': quiet, 'busiest': busiest},
          'items': items,
        })!;

    String title(AgentTodayGroup group, AgentToday today, [DateTime? now]) =>
        agentTodayGroupTitle(group, today, now: now ?? _now);

    test('las horas salen de la historia del taller', () {
      expect(title(AgentTodayGroup.first, day()), 'Antes de las 11');
      expect(title(AgentTodayGroup.workshop, day()),
          'En el taller, antes de las 18');
    });

    test('pasada la hora cambia', () {
      final noon = DateTime.utc(2026, 12, 16, 15, 10);
      expect(title(AgentTodayGroup.first, day(), noon), 'Ahora');
      final evening = DateTime.utc(2026, 12, 16, 21, 20);
      expect(title(AgentTodayGroup.workshop, day(), evening),
          'En el taller, antes de cerrar');
      final closed = DateTime.utc(2026, 12, 16, 22, 30);
      expect(title(AgentTodayGroup.workshop, day(), closed), 'En el taller');
    });

    test('sin historia no inventa una hora', () {
      final today = day(quiet: null, busiest: null);
      expect(title(AgentTodayGroup.first, today), 'Ahora');
    });

    test('«Vienen hoy» sólo si alguien avisó', () {
      expect(title(AgentTodayGroup.pickup, day()), 'Para retirar');
      final today = day(items: [
        {
          'key': 'job:1:job_pickup',
          'kind': 'job_pickup',
          'group': 'pickup',
          'job': {'id': 'j1'},
          'visit': _visit('2026-12-16T13:00:00Z', '2026-12-16T16:00:00Z'),
        },
      ]);
      expect(title(AgentTodayGroup.pickup, today), 'Vienen hoy');
    });

    test('con uno que viene otro día no dice «Vienen hoy»', () {
      Map<String, Object?> pickup(String id, String from, String to) => {
            'key': 'job:$id:job_pickup',
            'kind': 'job_pickup',
            'group': 'pickup',
            'job': {'id': id},
            'visit': _visit(from, to),
          };
      final today = day(items: [
        pickup('j1', '2026-12-16T13:00:00Z', '2026-12-16T16:00:00Z'),
        pickup('j2', '2026-12-18T13:00:00Z', '2026-12-18T22:00:00Z'),
      ]);
      expect(title(AgentTodayGroup.pickup, today), 'Para retirar');
    });
  });

  group('la bici que quedó sin trabajo', () {
    Map<String, Object?> loose([Map<String, Object?> extra = const {}]) => {
          'kind': 'ask',
          'customer': {'id': 'c1', 'name': 'Camila Rojas'},
          'job': {'id': 'j1', 'number': 'PG-00100'},
          'ask': {
            'id': 'jb1',
            'title': 'Marca Uno sin trabajo',
            'detail': 'Salió de PG-00100 el 14-12',
          },
          'loose': {
            'bike_id': 'b1',
            'bike': 'Marca Uno',
            'left_at': '2026-12-14T15:00:00Z',
            'asks': ['Mantención de maza', 'Regulación de frenos'],
            'total': 15000,
            ...extra,
          },
        };

    test('dice de quién es, qué quedó pendiente y de dónde salió', () {
      final line = _line(loose());
      expect(line.title, 'Camila · Marca Uno');
      expect(line.label, 'Sin trabajo');
      expect(
        _facts(line),
        '!sin trabajo · \$15.000 · mantención de maza, regulación de frenos · '
        'salió de PG-00100 el lunes',
      );
      expect(line.money, 15000);
    });

    test('«Recibir» va con su cliente y su bici', () {
      final line = _line(loose());
      expect(line.primary?.label, 'Recibir');
      expect(line.primary?.action, AgentTodayAction.receiveBike);
      expect(line.secondary?.label, 'Abrir');
      final item = _item(loose());
      expect(item.customerId, 'c1');
      expect(item.loose?.bikeId, 'b1');
    });

    test('con chat, se le puede escribir', () {
      final item = _item(loose({'conversation_id': 'conv'}));
      expect(item.conversationId, 'conv');
      expect(agentTodayLine(item, now: _now).secondary?.label, 'Escribirle');
    });

    test('sin precio ni líneas, sólo lo que pidió', () {
      final line = _line(loose({
        'asks': ['Cámara'],
        'total': null,
      }));
      expect(line.money, isNull);
      expect(
          _facts(line), '!sin trabajo · cámara · salió de PG-00100 el lunes');
    });

    test('debajo del trabajo que dejó no repite a la persona', () {
      final line = agentTodayLine(_item(loose()), now: _now, inCard: true);
      expect(line.title, 'Marca Uno');
    });

    test('una fila incompleta se dibuja como siempre', () {
      final line = _line(loose({'bike_id': null}));
      expect(line.title, 'Marca Uno sin trabajo');
      expect(line.primary?.label, 'Abrir');
    });
  });

  test('si la frase ya nombra a la persona, no se repite debajo', () {
    AgentTodayLine ask(String title) => _line({
          'kind': 'ask',
          'customer': {'name': 'Camila Rojas'},
          'conversation_id': 'conv',
          'ask': {'id': 'a1', 'title': title},
        });
    expect(_facts(ask('Preguntar a Camila por la dirección')), isEmpty);
    expect(_facts(ask('Avisar cuando llegue la cadena')), 'Camila');
  });

  group('lo que no puede faltar', () {
    const needs = [
      {
        'key': 'camara:27.5:auto',
        'label': 'Cámara 27.5, válvula auto',
        'state': 'none',
        'have': 0,
        'suggest': 8,
        'supplier': 'Distribuidora Norte',
      },
      {
        'key': 'camara:29:francesa',
        'label': 'Cámara 29, válvula francesa',
        'state': 'low',
        'have': 2,
        'suggest': 3,
        'supplier': 'Distribuidora Norte',
      },
      {
        'key': 'adaptador',
        'label': 'Adaptador de válvula',
        'state': 'none',
        'have': 0,
        'suggest': 5,
        'supplier': 'Tienda de afuera',
      },
    ];

    test('pedir: cuántas cosas, a quién y cuánto suma', () {
      final line = _line({
        'kind': 'stock_buy',
        'group': 'calm',
        'audience': 'owner',
        'count': 3,
        'net': 32180,
        'needs': needs,
      });
      expect(line.title, 'Pedir 3 cosas');
      expect(_facts(line),
          '!2 agotadas · \$32.180 neto · Distribuidora Norte, Tienda de afuera');
      expect(line.primary!.action, AgentTodayAction.openStockNeeds);
    });

    test('pedir: con lo que se paga, la misma cifra de la lista', () {
      final line = _line({
        'kind': 'stock_buy',
        'group': 'calm',
        'count': 3,
        'net': 32180,
        'payable': 38294,
        'needs': needs,
      });
      expect(_facts(line),
          '!2 agotadas · \$38.294 · Distribuidora Norte, Tienda de afuera');
      expect((line.money, line.moneyNote), (38294, null));
    });

    test('pedir: el proveedor al que le toca, y abre su carro', () {
      final line = _line({
        'kind': 'stock_buy',
        'group': 'first',
        'count': 7,
        'net': 32180,
        'payable': 38294,
        'needs': needs,
        'turn': {
          'supplier_id': 'p1',
          'supplier': 'Distribuidora Norte',
          'gone': 1,
          'units': 32,
          'days': 46,
          'every_days': 45,
          'last_on': '2026-11-13',
        },
      });
      expect(line.title, 'Pedir a Distribuidora Norte');
      expect(_facts(line),
          '7 cosas · !1 agotada · \$38.294 · última compra hace 46 días');
      expect(line.primary!.action, AgentTodayAction.openHere);
      // Con la campaña de cupones abierta, hasta cuándo sirve.
      String? coupon(Map<String, Object?> sale) => _line({
            'kind': 'stock_buy',
            'count': 7,
            'turn': {
              'supplier_id': 'p1',
              'supplier': 'Tienda de afuera',
              'sale': {
                'name': 'Inventada',
                'starts_on': '2027-01-01',
                'ends_on': '2027-01-07',
                'off': 0.1,
                ...sale,
              },
            },
          }).facts.where((fact) => fact.good).map((fact) => fact.text).join();
      expect(coupon({}), 'con cupón hasta el 7 ene');
      expect(coupon({'expected': true}), 'campaña esperada hasta el 7 ene');
      expect(coupon({'ends_on': null}), isEmpty);
      expect(line.facts.any((fact) => fact.good), isFalse);
      // Sin el costo de algo no se dice un total a medias.
      expect(
          _facts(_line({
            'kind': 'stock_buy',
            'count': 1,
            'net': 900,
            'turn': {'supplier_id': 'p1', 'supplier': 'Distribuidora Norte'},
          })),
          '1 cosa');
    });

    test('precios por aprobar: cuántos y cuánto suman al mes', () {
      final line = _line({
        'kind': 'price_review',
        'group': 'calm',
        'audience': 'owner',
        'count': 4,
        'gain': 18000,
      });
      expect(line.title, '4 precios de servicios');
      expect(_facts(line), 'por aprobar · +\$18.000 al mes');
      expect(line.primary!.action, AgentTodayAction.openServicePrices);
      // Poner la lista al día puede no sumar nada.
      expect(_facts(_line({'kind': 'price_review', 'count': 1, 'gain': 0})),
          'por aprobar');
    });

    test('lo que se acaba nombra primero lo que ya no queda', () {
      final line = _line({
        'kind': 'stock_short',
        'group': 'calm',
        'count': 3,
        'needs': needs,
      });
      expect(line.title, 'Se acaban 3');
      expect(_facts(line),
          '!no queda: cámara 27.5, válvula auto · adaptador de válvula');
      final low = _line({
        'kind': 'stock_short',
        'group': 'calm',
        'count': 1,
        'needs': [needs[1]],
      });
      expect(low.title, 'Se acaba 1 cosa');
      expect(_facts(low), 'queda poco: cámara 29, válvula francesa');
    });

    test('los insumos se miran ahí mismo', () {
      final line = _line({
        'kind': 'stock_check',
        'group': 'calm',
        'count': 7,
        'needs': const <Object>[],
      });
      expect(line.title, 'Mirar 7 insumos');
      expect(line.primary!.action, AgentTodayAction.openHere);
    });
  });

  group('un trabajo, una tarjeta', () {
    AgentToday day(List<Map<String, Object?>> items) => AgentToday.fromMap({
          'day': '2026-12-16',
          'now': _now.toIso8601String(),
          'items': items,
        })!;
    final quote = {
      'key': 'job:j1:job_quote',
      'kind': 'job_quote',
      'group': 'first',
      'customer': {'id': 'c1', 'name': 'Camila Rojas'},
      'job': {'id': 'j1', 'step': 'send_quote', 'stage': 'recepcion'},
      'tasks': [
        {'id': 't1', 'key': 'task:t1', 'title': 'Agregar los patines'},
        {'id': 't2'},
      ],
      'asks': [
        {'key': 'ask:a1', 'title': 'Preguntar por la dirección'},
      ],
    };
    final task = {
      'key': 'task:t1',
      'kind': 'task',
      'group': 'first',
      'task': {'id': 't1', 'title': 'Agregar los patines'},
    };
    final ask = {
      'key': 'ask:a1',
      'kind': 'ask',
      'group': 'calm',
      'ask': {'id': 'a1', 'title': 'Preguntar por la dirección'},
    };
    final other = {
      'key': 'chat:c2:1',
      'kind': 'chat_reply',
      'group': 'first',
      // El mismo nombre no es la misma persona.
      'customer': {'name': 'Camila Soto'},
      'chat': {'at': '2026-12-16T13:00:00Z', 'text': '¿Abren mañana?'},
    };

    test('lo de un trabajo va junto y en orden; lo demás, aparte', () {
      final today = day([task, quote, other, ask]);
      expect(today.cards.map((card) => card.key),
          ['job:j1:job_quote', 'chat:c2:1']);
      expect(today.cards.first.items.map((item) => item.key),
          ['task:t1', 'job:j1:job_quote', 'ask:a1']);
      expect(today.cardsOf(AgentTodayGroup.calm), isEmpty,
          reason: 'ya está dentro de la tarjeta');
      expect(today.urgent, 2, reason: 'cada trabajo una vez');
      expect(today.remaining, 3, reason: 'el avance cuenta cosas, no tarjetas');
    });

    test('sin la fila del trabajo, lo suyo sigue a la vista', () {
      final today = day([task, quote, ask]).without('job:j1:job_quote');
      expect(today.cards.map((card) => card.key), ['task:t1', 'ask:a1']);
    });

    test('un paso ya hecho sale de la tarjeta', () {
      final today = day([task, quote, ask]).without('task:t1');
      expect(today.cards.single.before, isEmpty);
      expect(today.cards.single.after.single.key, 'ask:a1');
    });

    test('lo que toca ahora es la tarjeta entera', () {
      final lead = agentTodayLead(day([task, quote, other]), now: _now)!;
      expect(lead.key, 'job:j1:job_quote');
      expect(lead.before.single.key, 'task:t1');
      expect(agentTodayLead(day([ask]), now: _now), isNull,
          reason: 'lo que va con calma no es lo primero');
    });
  });

  group('lo acordado con plata', () {
    AgentTodayLine agreed(
      Map<String, Object?> ask, {
      num total = 12000,
    }) =>
        _line({
          'kind': 'job_lines',
          'customer': {'name': 'Camila Rojas'},
          'job': {'id': 'j1', 'number': 'PG-00101', 'total': total},
          'ask': {'id': 'a1', ...ask},
        });

    test('lo que se agrega: cuánto más y en cuánto queda', () {
      final change = agreed({
        'lines': [
          {'nombre': 'Caliper', 'cantidad': 1, 'precio': 9000},
        ],
        'total_after': 21000,
      }).change!;
      expect(change.name, 'Caliper');
      expect(change.amount, 9000);
      expect(change.from, isNull);
      expect(change.totalBefore, 12000);
      expect(change.totalAfter, 21000);
    });

    test('lo que cambia de precio: de cuánto a cuánto', () {
      final line = agreed({
        'changes': [
          {'nombre': 'Centrado', 'cantidad': 2, 'precio': 8000, 'antes': 5000},
        ],
        'total_after': 18000,
      });
      expect(line.change!.from, 5000);
      expect(line.change!.to, 8000);
      expect(line.change!.amount, 6000, reason: 'son dos');
      expect(line.change!.name, '2 × Centrado');
      expect(
        [
          for (final fact in line.facts)
            if (fact.money) fact.text,
        ],
        ['\$5.000 → \$8.000', 'queda en \$18.000'],
        reason: 'lo que cambia y en cuánto queda, en el segundo renglón',
      );
    });

    test('sin saber cuánto costaba no se inventa la diferencia', () {
      final change = agreed({
        'changes': [
          {'nombre': 'Centrado', 'cantidad': 1, 'precio': 8000},
        ],
      }).change!;
      expect(change.amount, isNull);
      expect(change.totalBefore, isNull);
      expect(change.totalAfter, isNull);
    });

    test('varias líneas, y un trabajo que no tenía precio', () {
      final change = agreed({
        'lines': [
          {'nombre': 'Cámara 29', 'cantidad': 2, 'precio': 4000},
          {'nombre': 'Instalación', 'cantidad': 1, 'precio': 3000},
        ],
        'total_after': 11000,
      }, total: 0)
          .change!;
      expect(change.name, 'Cámara 29 y 1 más');
      expect(change.amount, 11000);
      expect(change.totalBefore, isNull, reason: 'no sube de cero');
      expect(change.totalAfter, 11000);
    });

    test('lo que no trae líneas no tiene cambio', () {
      expect(
          _line({
            'kind': 'job_lines',
            'ask': {'id': 'a1'}
          }).change,
          isNull);
      expect(
          _line({
            'kind': 'task',
            'task': {'id': 't', 'title': 'Llamar'}
          }).change,
          isNull);
    });
  });

  group('lo que se dijo en el chat', () {
    List<String> said(Map<String, Object?> map) {
      final item = _item({
        'kind': 'job_reply',
        'customer': {'name': 'Camila Rojas'},
        ...map,
      });
      return [
        for (final message in agentTodayMessages(item))
          '${agentTodayMessageLabel(message, item, now: _now)}: '
              '${message.text}',
      ];
    }

    test('la oferta y la respuesta, cada una con su firma y su hora', () {
      expect(
        said({
          'ask': {
            'id': 'a1',
            'quote': 'queda en 21',
            'messages': [
              {
                'text': 'con eso queda en 21',
                'at': '2026-12-14T21:56:08Z',
                'by': 'Ana',
                'from_customer': false,
              },
              {
                'text': 'dale',
                'at': '2026-12-14T21:57:00Z',
                'from_customer': true,
              },
              {'text': '  '},
            ],
          },
        }),
        [
          'Ana · el lunes 18:56: con eso queda en 21',
          'Camila · el lunes 18:57: dale'
        ],
      );
    });

    test('sin lectura, lo que dijo quien viene o quien espera', () {
      expect(
        said({
          'kind': 'job_pickup',
          'visit': {
            ..._visit('2026-12-16T13:00:00Z', '2026-12-16T22:00:00Z'),
            'said_at': '2026-12-15T14:05:00Z',
          },
        }),
        ['Camila · ayer 11:05: paso a buscarla'],
      );
      expect(
        said({
          'chat': {
            'at': '2026-12-16T13:20:00Z',
            'text': '¿está lista?',
            'from_customer': true,
          },
        }),
        ['Camila · hoy 10:20: ¿está lista?'],
      );
    });

    test('un aviso que salió solo lo firma el taller; una fila sin chat, nada',
        () {
      expect(
        said({
          'kind': 'job_workshop',
          'job': {'id': 'j1'},
          'said': {
            'step': 'finish',
            'text': 'quedó lista',
            'at': '2026-12-16T13:10:00Z',
          },
        }),
        ['Taller · hoy 10:10: quedó lista'],
      );
      expect(
        said({
          'kind': 'job_workshop',
          'chat': {'at': '2026-12-16T13:20:00Z', 'text': 'Aviso'},
        }),
        isEmpty,
        reason: 'el último mensaje no explica un trabajo en curso',
      );
    });
  });

  test('el encabezado de cada parte: cuántas, cuánto se cobra y el flete', () {
    final today = AgentToday.fromMap({
      'day': '2026-12-16',
      'now': _now.toIso8601String(),
      'items': [
        for (final (index, balance) in [52000, 73000, 0].indexed)
          {
            'key': 'job:$index',
            'kind': 'job_pickup',
            'group': 'pickup',
            'job': {'id': 'j$index', 'balance': balance},
          },
        {
          'key': 'order:1',
          'kind': 'order_coming',
          'group': 'coming',
          'order': {'id': 'o1', 'due': 8910, 'total': 75552},
        },
        {
          'key': 'task:1',
          'kind': 'task',
          'group': 'calm',
          'task': {'id': 't', 'title': 'Llamar'},
        },
      ],
    })!;
    String count(AgentTodayGroup group) =>
        agentTodayGroupCount(group, today.cardsOf(group), now: _now);
    expect(count(AgentTodayGroup.pickup), '3 · \$125.000');
    expect(count(AgentTodayGroup.coming), 'Flete \$8.910');
    expect(count(AgentTodayGroup.calm), '1');
    expect(
        _line({
          'kind': 'order_coming',
          'order': {'id': 'o1', 'due': 8910},
        }).moneyNote,
        'flete');
  });

  test('una caja se ingresa aunque el transporte no haya avisado', () {
    for (final (kind, label) in [
      ('order_enter', 'Ingresar'),
      ('order_coming', 'Llegó'),
    ]) {
      final button = _line({
        'kind': kind,
        'order': {'id': 'o1', 'supplier': 'Distribuidora Valle'},
      }).primary!;
      expect(button.label, label);
      expect(button.action, AgentTodayAction.enterOrder);
    }
  });

  test('el repuesto que falta pedir, y el que nadie anotó', () {
    final buy = _line({
      'kind': 'part_buy',
      'job': {'id': 'j1', 'number': 'PG-1'},
      'customer': {'name': 'Marina'},
      'part': {
        'id': 'n1',
        'name': 'VOLANTE 46D 170MM',
        'short': 'volante',
        'since': _now.subtract(const Duration(days: 6)).toIso8601String(),
        'step': 'missing',
        'buy': {
          'supplier_id': 's1',
          'supplier': 'Distribuidora Valle',
          'fastest': 1,
          'slowest': 5,
        },
      },
    });
    expect(buy.title, 'Volante · Marina');
    expect(buy.heading, 'Pedir volante, de Marina');
    expect(
      [for (final fact in buy.facts) fact.text],
      ['6 días sin pedir', 'Distribuidora Valle', 'llega en 1 a 5 días'],
    );
    expect(buy.facts.first.urgent, isTrue);
    expect(buy.primary!.action, AgentTodayAction.openParts);

    // El taller le dijo al cliente que ya lo pidió: se confirma ahí mismo.
    final heard = AgentTodayItem.fromMap({
      'key': 'part:n1:buy',
      'kind': 'part_buy',
      'group': 'first',
      'job': {'id': 'j1', 'number': 'PG-1'},
      'customer': {'name': 'Marina'},
      'part': {
        'id': 'n1',
        'name': 'NEUMÁTICO ANDINO 29X2.25',
        'short': 'neumático',
        'since': _now.subtract(const Duration(days: 6)).toIso8601String(),
        'step': 'missing',
        'heard': {
          'id': 'oido-1',
          'text': 'hola! te cuento que el pedido ya está hecho y debiese '
              'llegar la próxima semana',
          'by': 'Elena',
          'at': _now.subtract(const Duration(hours: 20)).toIso8601String(),
          'on': '2026-12-21',
        },
      },
    })!;
    final line = agentTodayLine(heard, now: _now);
    expect(line.title, 'Neumático · Marina');
    expect(
      [for (final fact in line.facts) fact.text],
      [
        'por confirmar',
        'llega el lun 21',
        '«hola! te cuento que el pedido ya está hecho y debiese…»',
      ],
    );
    expect(line.primary!.action, AgentTodayAction.confirmOrdered);
    expect(line.primary!.action.onlyOpens, isFalse,
        reason:
            'lo que anota se puede mirar antes: tocar la fila abre su ficha');
    expect(agentTodayMessages(heard).single.by, 'Elena');
    expect(agentTodayDismissReasons(heard), isNot(contains('Ya está pedido')));

    final which = _line({
      'kind': 'part_which',
      'job': {
        'id': 'j1',
        'number': 'PG-1',
        'since': _now.subtract(const Duration(days: 8)).toIso8601String(),
      },
      'customer': {'name': 'Mateo'},
    });
    expect(which.title, 'Repuesto sin anotar · Mateo');
    expect(which.facts.single.text, 'en REPUESTOS hace 8 días');
    expect(which.facts.single.urgent, isTrue);
    expect(which.primary!.label, 'Anotar');
  });

  test('el pedido que alguien espera dice quién, cuándo y si se atrasó', () {
    List<String> facts(Map<String, Object?> order) => [
          for (final fact in _line({
            'kind': 'order_coming',
            'order': {
              'id': 'o1',
              'supplier': 'Distribuidora Valle',
              'ordered_at':
                  _now.subtract(const Duration(days: 3)).toIso8601String(),
              ...order,
            },
          }).facts)
            fact.text,
        ];
    final waiting = [
      {'job_id': 'j1', 'number': 'PG-1', 'who': 'Mateo'},
      {'job_id': 'j2', 'number': 'PG-2'},
    ];
    expect(facts({'waiting': waiting, 'on': '2026-12-21'}).take(2),
        ['llega el lun 21', 'para Mateo y PG-2']);
    expect(facts({'waiting': waiting, 'on': '2026-12-13', 'late_days': 3}),
        contains('atrasado 3 días'));
    expect(facts({}).join(), isNot(contains('para')));
    expect(
      [
        for (final fact in _line({
          'kind': 'order_enter',
          'order': {'id': 'o1', 'waiting': waiting},
        }).facts)
          fact.text,
      ],
      contains('para Mateo y PG-2'),
    );
  });

  test('una base más nueva no rompe la lista', () {
    final today = AgentToday.fromMap({
      'day': '2026-12-16',
      'now': _now.toIso8601String(),
      'items': [
        {'key': 'x:1', 'kind': 'algo_nuevo', 'group': 'first'},
        {'key': 'x:2', 'kind': 'task', 'group': 'otra_parte'},
        {
          'key': 'x:3',
          'kind': 'task',
          'group': 'first',
          'task': {'id': 't', 'title': 'Llamar'},
        },
        'basura',
      ],
    })!;
    expect(today.items.single.key, 'x:3');
    expect(today.urgent, 1);
    expect(today.remaining, 1);
  });

  group('tocar una fila', () {
    bool opens(Map<String, Object?> map) {
      final item = _item(map);
      return agentTodayTapOpensSheet(item, agentTodayLine(item, now: _now));
    }

    const who = {
      'customer': {'id': 'c1', 'name': 'Camila Rojas'},
    };

    test('abre su ficha si ahí hay algo más que leer', () {
      const job = {'id': 'j1', 'number': 'PG-00001', 'step': 'start'};
      for (final kind in [
        'job_workshop',
        'job_diagnose',
        'job_paused',
        'job_quote',
        'job_pickup',
        'job_unclaimed',
        'job_no_answer',
        'job_open_quote',
      ]) {
        expect(opens({...who, 'kind': kind, 'job': job}), isTrue, reason: kind);
      }
      expect(
          opens({
            ...who,
            'kind': 'chat_reply',
            'conversation_id': 'x',
            'chat': {'at': '2026-12-16T13:00:00Z', 'text': '¿Tienen cámaras?'},
          }),
          isTrue);
      for (final kind in ['stock_check', 'stock_short']) {
        expect(opens({'kind': kind, 'count': 2}), isTrue, reason: kind);
      }
    });

    test('si no, hace lo de su botón', () {
      for (final (kind, extra) in [
        ('cash_count', <String, Object?>{}),
        ('stock_count', <String, Object?>{}),
        ('price_review', {'count': 3}),
        ('tasks_old', {'count': 4}),
        ('month_review', <String, Object?>{}),
        (
          'order_enter',
          {
            'order': {'id': 'o1', 'supplier': 'Distribuidora Valle'},
          }
        ),
        (
          'web_prepare',
          {
            'web': {'id': 'w1'},
          }
        ),
      ]) {
        expect(opens({...who, 'kind': kind, ...extra}), isFalse, reason: kind);
      }
    });

    test('pero lo que anota, manda o llama se mira antes', () {
      expect(
          opens({
            'kind': 'freight_pay',
            'freight': {'order': 'F1', 'amount': 6000},
          }),
          isTrue);
      expect(
          opens({
            'kind': 'app_behind',
            'app': {
              'user_id': 'u',
              'person': 'Ana',
              'version': '1.0.0',
              'latest': '1.1.0',
            },
          }),
          isTrue);
      expect(
          opens({
            'kind': 'task',
            'task': {'id': 't', 'title': 'Barrer'}
          }),
          isTrue);
    });
  });

  test('un paso que le escribe al cliente dice por dónde sale', () {
    final item = _item({
      'kind': 'job_quote',
      'job': {'id': 'j1', 'step': 'send_quote', 'stage': 'recepcion'},
    });
    expect(
        agentTodaySheetActionLabel(
            item, agentTodayLine(item, now: _now).primary!),
        'Enviar por WhatsApp');
  });

  test('de quién es la bici va solo en el encabezado, con el motivo arriba',
      () {
    ({String? over, String title}) heading(String kind, String step) =>
        agentTodaySheetHeading(
            _item({
              'kind': kind,
              'customer': {'id': 'c1', 'name': 'Camila Rojas'},
              'job': {'id': 'j1', 'bike': 'Marca Uno', 'step': step},
            }),
            null,
            now: _now);
    expect(heading('job_quote', 'send_quote'),
        (over: 'Presupuesto para', title: 'Camila Rojas'));
    expect(heading('job_workshop', 'start'),
        (over: 'Por comenzar', title: 'Camila Rojas'));
    expect(heading('job_pickup', 'deliver'),
        (over: 'Para retirar', title: 'Camila Rojas'));
  });
}
