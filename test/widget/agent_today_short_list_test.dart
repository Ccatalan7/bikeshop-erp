import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_plan.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_sheet.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_glance_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_job_glance_gateway.dart';
import '../support/fake_job_moves.dart';
import '../support/frame_capture.dart';
import '../support/job_phase_fixtures.dart';
import '../support/real_fonts.dart';
import '../support/today_jobs_fixture.dart' show todayAt;
import '../support/today_shop_day_fixture.dart';

/// Lo que rodea la lista de «Hoy»: cinco a la vista, una línea que dice qué más
/// hay y otra con lo que ya se hizo; lo recién resuelto se queda en su lugar con
/// «Deshacer» (dueño, 2026-12-29: «que esté a la vista lo que precisamente tiene
/// que estar a la vista… pero que se entienda dónde están las cosas»).
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late FakeJobMoves moves;
  late AgentTodayBar bar;

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(items: todayShopRows())
      ..byWeight = true
      ..hours = (todayAt(0, 10, 30), todayAt(0, 19))
      ..done = todayShopDone()
      ..events = todayShopAlone();
    final glances = JobGlanceService.shared;
    JobGlanceService.shared =
        JobGlanceService(gateway: FakeJobGlanceGateway(const []));
    addTearDown(() => JobGlanceService.shared = glances);
    moves = FakeJobMoves();
    addTearDown(moves.dispose);
    final statuses = FakeJobStatuses();
    addTearDown(statuses.dispose);
    JobNextStepService.shared.debugApply(jobPhaseRead([
      for (final id in ['w2', 'w3'])
        jobPhasePlanJson(
          jobId: id,
          code: 'COMENZAR',
          stage: 'taller',
          steps: ['start'],
          total: 18000,
        ),
    ]));
    addTearDown(JobNextStepService.shared.clear);
    bar = AgentTodayBar(service, providers: [
      ChangeNotifierProvider<BikeshopService>.value(value: moves),
      ChangeNotifierProvider<JobStatusService>.value(value: statuses),
    ]);
  });

  Finder row(String key) => find.byKey(ValueKey('agent-today-$key'));
  final rest = find.byKey(const ValueKey('agent-today-rest'));
  final past = find.byKey(const ValueKey('agent-today-past'));
  final undo = find.byKey(const ValueKey('agent-today-receipt-undo'));

  /// Lo que dice una de las líneas que se abren.
  Finder says(String text) =>
      find.descendant(of: rest, matching: find.text(text, findRichText: true));

  /// Las llaves de las filas a la vista, de arriba abajo.
  List<String> order(WidgetTester tester, Iterable<String> keys) {
    final shown = [
      for (final key in keys)
        if (row(key).evaluate().isNotEmpty) key,
    ]..sort((a, b) =>
        tester.getTopLeft(row(a)).dy.compareTo(tester.getTopLeft(row(b)).dy));
    return shown;
  }

  for (final (screen, size) in [
    ('telefono', AgentTodayBar.phone),
    ('computador', AgentTodayBar.desktop),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('un día entero en una pantalla: $screen, ${brightness.name}',
          (tester) async {
        await bar.pump(tester, size: size, brightness: brightness);
        expect(tester.takeException(), isNull);
        // Lo hecho es lo último, y se ve sin bajar.
        expect(tester.getBottomLeft(past).dy, lessThanOrEqualTo(size.height));
        await captureFrame('b4-lista-ahora-$screen-${brightness.name}');
        await bar.tap(tester, rest);
        await captureFrame('b4-lista-abierta-$screen-${brightness.name}');
        expect(tester.takeException(), isNull);
      });

      testWidgets('la de siempre, para comparar: $screen, ${brightness.name}',
          (tester) async {
        NewScreens.showsNew = false;
        addTearDown(() => NewScreens.showsNew = true);
        await bar.pump(tester, size: size, brightness: brightness);
        expect(find.text('En el taller, antes de cerrar'), findsNothing,
            reason: 'queda más abajo');
        expect(rest, findsNothing);
        await captureFrame('b4-lista-antes-$screen-${brightness.name}');
      });
    }
  }

  testWidgets('con letra grande no se corta nada', (tester) async {
    await bar.pump(tester, size: const Size(360, 760), textScale: 1.3);
    final list = find.byType(Scrollable).last;
    for (final line in [rest, past]) {
      await tester.scrollUntilVisible(line, 300, scrollable: list);
      await bar.tap(tester, line);
      expect(tester.takeException(), isNull);
    }
    await tester.drag(list, const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('con la barra al mínimo el botón baja y el texto no se angosta',
      (tester) async {
    Future<(Rect, Rect)> first(double width) async {
      SharedPreferences.setMockInitialValues({
        'right_toolbar_blur_enabled': false,
        'right_toolbar_width': width,
      });
      // El ancho guardado se lee al montar la barra.
      await tester.pumpWidget(const SizedBox());
      await bar.pump(tester);
      return (
        tester.getRect(row('job:q2:job_quote')),
        tester.getRect(AgentTodayBar.run('job:q2:job_quote')),
      );
    }

    // Al lado, en el medio de su fila; al mínimo, abajo y en la misma columna.
    final (wide, beside) = await first(380);
    expect(beside.center.dy, moreOrLessEquals(wide.center.dy, epsilon: 1));
    final (narrow, below) = await first(320);
    expect(below.top, greaterThan(narrow.center.dy));
    expect(narrow.right - below.right, wide.right - beside.right);
    expect(tester.takeException(), isNull);
  });

  test('en una pantalla más alta se ven más, hasta ocho', () {
    expect(AgentTodayPlan.fitting(640, touch: true), 5);
    expect(AgentTodayPlan.fitting(892, touch: true), 6);
    expect(AgentTodayPlan.fitting(788, touch: false), 7);
    expect(AgentTodayPlan.fitting(1400, touch: false), 8);
    expect(AgentTodayPlan.fitting(892, touch: true, scale: 1.6), 5);
  });

  testWidgets('cinco a la vista, y una línea dice cuántas más y de qué',
      (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    expect(find.byKey(const ValueKey('agent-today-lead-job:q1:job_quote')),
        findsOneWidget);
    final four = [
      'job:q2:job_quote',
      'job:w1:job_workshop',
      'web:v1:quote',
      'task:t1',
    ];
    for (final key in four) {
      expect(row(key), findsOneWidget, reason: key);
    }
    expect(row('job:d1:job_diagnose'), findsNothing);
    expect(says('13 más · 1 viene hoy · 5 en el taller · 2 para retirar'),
        findsOneWidget);
    // Ni partes con su cuenta, ni la barra que las medía.
    for (final text in ['Con calma', 'Para retirar', 'Ahora']) {
      expect(find.text(text), findsNothing, reason: text);
    }
    expect(find.textContaining(' de '), findsWidgets);
    expect(find.textContaining(RegExp(r'^\\d+ de \\d+\$')), findsNothing);
    // Un solo botón en la tarjeta: lo demás está en su ficha.
    expect(find.text('Abrir'), findsNothing);

    await bar.tap(tester, rest);
    // Por lo que pesan, sin volver a empezar en cada parte.
    expect(
        order(tester, [for (final item in service.items) '${item['key']}']), [
      // La primera es una fila más, destacada.
      'job:q1:job_quote',
      ...four,
      'job:d1:job_diagnose',
      'job:w2:job_workshop',
      'job:w3:job_workshop',
      'job:d2:job_diagnose',
      'ask:a1',
      'order:o1:enter',
      'stock:count:hoy',
      'job:p1:job_pickup',
      'job:p2:job_pickup',
      'stock:check:hoy',
      'job:p3:job_pickup',
      'job:w4:job_paused',
      'price:review',
    ]);
    await bar.tap(tester, rest);
    expect(row('job:d1:job_diagnose'), findsNothing);
  });

  testWidgets('en el panel angosto nombra menos, y no corta ninguna',
      (tester) async {
    await bar.pump(tester);
    // Primero la gente: a quien viene hoy no se le descubre tarde.
    expect(says('13 más · 1 viene hoy · 5 en el taller'), findsOneWidget);
  });

  testWidgets('al resolverse una, sube la que sigue', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    service.items.removeWhere((item) => item['key'] == 'web:v1:quote');
    await bar.today.refresh(quiet: true);
    await tester.pumpAndSettle();
    expect(row('job:d1:job_diagnose'), findsOneWidget);
    expect(says('12 más · 1 viene hoy · 4 en el taller · 2 para retirar'),
        findsOneWidget);
  });

  testWidgets('una o dos de más no se esconden', (tester) async {
    service.items = service.items.take(7).toList();
    await bar.pump(tester, size: AgentTodayBar.phone);
    expect(rest, findsNothing);
    expect(row('job:p2:job_pickup'), findsOneWidget);
  });

  testWidgets('lo que falta por leer se dice siempre', (tester) async {
    service.items = [
      ...service.items,
      {
        'key': 'source:chats',
        'kind': 'source_down',
        'group': 'first',
        'source': 'chats',
      },
    ];
    await bar.pump(tester, size: AgentTodayBar.phone);
    expect(row('source:chats'), findsOneWidget);
    expect(says('13 más · 1 viene hoy · 5 en el taller · 2 para retirar'),
        findsOneWidget);
  });

  group('a quien lleva el negocio', () {
    Map<String, Object?> his(String key, int score) => {
          ...service.items.firstWhere((item) => item['key'] == key),
          'group': 'first',
          'audience': 'owner',
          'weight': {'score': score, 'why': <Object?>[]},
        };

    testWidgets('a la vista lo suyo, y el taller entero en su línea',
        (tester) async {
      service
        ..isOwner = true
        ..items = [
          for (final item in service.items)
            if (item['key'] != 'price:review' && item['key'] != 'ask:a1') item,
          his('price:review', 12),
          his('ask:a1', 8),
        ];
      await bar.pump(tester, size: AgentTodayBar.phone);
      expect(find.byKey(const ValueKey('agent-today-lead-price:review')),
          findsOneWidget);
      expect(row('ask:a1'), findsOneWidget);
      // Ni lo que más pesa del taller se le mete entre lo suyo.
      expect(row('job:q2:job_quote'), findsNothing);
      expect(find.byKey(const ValueKey('agent-today-lead-job:q1:job_quote')),
          findsNothing);
      expect(
          says('16 del taller · 1 viene hoy · 6 en el taller'), findsOneWidget);
      // El número del botón cuenta lo suyo; con la lista de siempre, como siempre.
      expect(bar.today.urgentCount, 2);
      NewScreens.showsNew = false;
      addTearDown(() => NewScreens.showsNew = true);
      expect(bar.today.urgentCount, bar.today.today!.urgent);
      expect(bar.today.urgentCount, greaterThan(2));
      NewScreens.showsNew = true;

      await tester.scrollUntilVisible(rest, 200,
          scrollable: find.byType(Scrollable).last);
      await bar.tap(tester, rest);
      expect(row('job:q1:job_quote'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin nada suyo lo dice, y el taller sigue a un toque',
        (tester) async {
      service.isOwner = true;
      await bar.pump(tester, size: AgentTodayBar.phone);
      expect(find.text('Lo tuyo, al día'), findsOneWidget);
      expect(find.text('Nada pendiente'), findsNothing);
      expect(find.textContaining('18 del taller', findRichText: true),
          findsOneWidget);
      expect(bar.today.urgentCount, 0);
    });
  });

  testWidgets('sin el orden por peso, van las primeras de siempre',
      (tester) async {
    service.byWeight = false;
    await bar.pump(tester, size: AgentTodayBar.phone);
    expect(find.byKey(const ValueKey('agent-today-lead-job:q1:job_quote')),
        findsOneWidget);
    expect(row('task:t1'), findsOneWidget);
    expect(row('job:p1:job_pickup'), findsNothing);
    await bar.tap(tester, rest);
    expect(
        order(tester, ['job:p1:job_pickup', 'job:d1:job_diagnose', 'ask:a1']),
        ['job:p1:job_pickup', 'job:d1:job_diagnose', 'ask:a1']);
  });

  group('lo recién resuelto', () {
    final receipt = find.ancestor(
        of: find.byIcon(Icons.check), matching: find.byType(ColoredBox));
    Finder told(String text) =>
        find.descendant(of: receipt.first, matching: find.text(text));

    /// La lista con el trabajo por empezar entre las de arriba.
    void startsAtSight() {
      service.items = [
        for (final key in [
          'job:q2:job_quote',
          'job:w2:job_workshop',
          'job:w3:job_workshop',
          'web:v1:quote',
        ])
          {
            ...service.items.firstWhere((item) => item['key'] == key),
            'top': true,
          },
      ];
    }

    testWidgets('se queda en su lugar, dice en qué quedó y se deshace',
        (tester) async {
      startsAtSight();
      await bar.pump(tester, size: AgentTodayBar.phone);
      final before = tester.getTopLeft(row('job:w2:job_workshop'));
      final button =
          tester.getRect(AgentTodayBar.run('job:w2:job_workshop')).right;
      await tester.tap(AgentTodayBar.run('job:w2:job_workshop'));
      await tester.pumpAndSettle();
      expect(moves.log.where((line) => line != 'lee'), ['pasa a s-cur']);
      // El trabajo sigue en la lista con su paso siguiente: no aparece bajo el
      // dedo justo donde se acaba de tocar.
      expect(row('job:w2:job_workshop'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(told('Javier · Marca Siete Costa'), findsOneWidget);
      expect(told('En Curso'), findsOneWidget);
      expect(tester.getTopLeft(receipt.first), before);
      expect(tester.getRect(undo).right, button);
      expect(tester.getTopLeft(row('job:w3:job_workshop')).dy,
          greaterThan(before.dy));
      await captureFrame('b4-lista-resuelta-telefono-light');

      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(moves.log.where((line) => line != 'lee'),
          ['pasa a s-cur', 'pasa a s-antes']);
      expect(undo, findsNothing);
      expect(tester.getTopLeft(row('job:w2:job_workshop')), before);
    });

    testWidgets('se va con la siguiente que se resuelve, y sola al minuto',
        (tester) async {
      startsAtSight();
      await bar.pump(tester, size: AgentTodayBar.phone);
      await tester.tap(AgentTodayBar.run('job:w2:job_workshop'));
      await tester.pumpAndSettle();
      await tester.tap(AgentTodayBar.run('job:w3:job_workshop'));
      await tester.pumpAndSettle();
      expect(undo, findsOneWidget);
      expect(told('Hugo · Marca Dos Lago'), findsOneWidget);
      expect(row('job:w2:job_workshop'), findsOneWidget);

      await tester.pump(AgentTodayReceipt.lasts);
      await tester.pumpAndSettle();
      expect(undo, findsNothing);
      expect(row('job:w3:job_workshop'), findsOneWidget);
    });

    testWidgets('si no se pudo deshacer, lo dice ahí y se puede de nuevo',
        (tester) async {
      startsAtSight();
      await bar.pump(tester, size: AgentTodayBar.phone);
      await tester.tap(AgentTodayBar.run('job:w2:job_workshop'));
      await tester.pumpAndSettle();
      moves.fails = true;
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(told('No se pudo deshacer'), findsOneWidget);
      moves.fails = false;
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(undo, findsNothing);
      expect(row('job:w2:job_workshop'), findsOneWidget);
    });

    testWidgets('lo que no se pudo hacer no se da por hecho', (tester) async {
      startsAtSight();
      moves.fails = true;
      await bar.pump(tester, size: AgentTodayBar.phone);
      await tester.tap(AgentTodayBar.run('job:w2:job_workshop'));
      await tester.pumpAndSettle();
      expect(undo, findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(row('job:w2:job_workshop'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('lo que se resolvió en su ficha también, al volver',
        (tester) async {
      await bar.pump(tester, size: AgentTodayBar.phone);
      final before = tester.getTopLeft(row('web:v1:quote'));
      await tester.longPress(row('web:v1:quote'));
      await tester.pumpAndSettle();
      await bar.tap(tester, find.text('No corresponde'));
      await bar.tap(tester, find.text('Es una prueba'));
      expect(service.marks.last, 'dismissed web:v1:quote');
      await bar.tap(tester, find.byTooltip('Volver'));
      expect(told('Precio para Gloria'), findsOneWidget);
      expect(told('Fuera de la lista · Es una prueba'), findsOneWidget);
      expect(tester.getTopLeft(receipt.first), before);

      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(service.marks.last, 'back web:v1:quote');
      expect(tester.getTopLeft(row('web:v1:quote')), before);
    });

    testWidgets('si era la de arriba, queda sobre la que la sigue',
        (tester) async {
      await bar.pump(tester, size: AgentTodayBar.phone);
      await tester.tap(row('job:q1:job_quote'));
      await tester.pumpAndSettle();
      await bar.tap(tester, AgentTodayBar.more);
      await bar.tap(tester, find.text('Después'));
      await bar.tap(tester, find.text('Próximo día'));
      await bar.tap(tester, find.byTooltip('Volver'));
      final lead =
          find.byKey(const ValueKey('agent-today-lead-job:q2:job_quote'));
      expect(lead, findsOneWidget);
      expect(told('Presupuesto para Carla'), findsOneWidget);
      expect(tester.getBottomLeft(receipt.first).dy,
          lessThan(tester.getTopLeft(lead).dy));
      await captureFrame('b4-lista-resuelta-arriba-telefono-light');
      // Abrir otra cosa la deja ir.
      await tester.tap(row('job:q2:job_quote'));
      await tester.pumpAndSettle();
      await bar.tap(tester, find.byTooltip('Volver'));
      expect(undo, findsNothing);
    });

    group('en la lista de una persona', () {
      const first = 'job:w2:job_workshop', second = 'job:w3:job_workshop';
      Finder person(String id) => find.byKey(ValueKey('today-team-$id'));

      /// Beto está en el taller y tiene [keys]; mira Ana.
      void betoHas(Set<String> keys) {
        final day = todayAt(0, 12).split('T').first;
        service
          ..team = {
            'day': day,
            'people': [
              for (final (id, name) in [('ana', 'Ana'), ('beto', 'Beto')])
                {
                  'employee_id': id,
                  'user_id': 'u-$id',
                  'name': name,
                  if (id == 'ana') 'me': true,
                  'here': true,
                  'day': day,
                },
            ],
          }
          ..items = [
            for (final item in service.items)
              if (keys.contains(item['key']))
                {
                  ...item,
                  'assignee': {
                    'id': 'a-${item['key']}',
                    'employee_id': 'beto',
                    'user_id': 'u-beto',
                    'name': 'Beto',
                    'work': 'fix',
                  },
                }
              else
                item,
          ];
      }

      testWidgets('también se queda en su lugar y se deshace', (tester) async {
        betoHas({first, second});
        await bar.pump(tester, size: AgentTodayBar.phone);
        await bar.tap(tester, person('beto'));
        final before = tester.getTopLeft(row(first));
        await tester.tap(AgentTodayBar.run(first));
        await tester.pumpAndSettle();
        expect(row(first), findsNothing);
        expect(told('Javier · Marca Siete Costa'), findsOneWidget);
        expect(told('En Curso'), findsOneWidget);
        expect(tester.getTopLeft(receipt.first), before);
        expect(row(second), findsOneWidget);
        await captureFrame('b4-lista-resuelta-persona-telefono-light');

        await tester.tap(undo);
        await tester.pumpAndSettle();
        expect(moves.log.where((line) => line != 'lee'),
            ['pasa a s-cur', 'pasa a s-antes']);
        expect(undo, findsNothing);
        expect(tester.getTopLeft(row(first)), before);
      });

      testWidgets('si era lo único que tenía, no lo da por al día',
          (tester) async {
        betoHas({first});
        await bar.pump(tester, size: AgentTodayBar.phone);
        await bar.tap(tester, person('beto'));
        await tester.tap(AgentTodayBar.run(first));
        await tester.pumpAndSettle();
        expect(undo, findsOneWidget);
        expect(find.text('Beto, al día'), findsNothing);
        await tester.pump(AgentTodayReceipt.lasts);
        await tester.pumpAndSettle();
        expect(undo, findsNothing);
        expect(row(first), findsOneWidget);
      });

      testWidgets('lo que resolvió otra persona no sale en la suya',
          (tester) async {
        startsAtSight();
        betoHas({second});
        await bar.pump(tester, size: AgentTodayBar.phone);
        await bar.tap(tester, AgentTodayBar.run(first));
        expect(undo, findsOneWidget);
        await bar.tap(tester, person('beto'));
        expect(row(second), findsOneWidget);
        expect(undo, findsNothing);
      });

      testWidgets('en su ficha, lo de al lado es lo suyo', (tester) async {
        betoHas({first, second});
        await bar.pump(tester, size: AgentTodayBar.phone);
        await bar.tap(tester, person('beto'));
        await tester.longPress(row(second));
        await tester.pumpAndSettle();
        final sheet = bar.today.sheet;
        expect(sheet.neighbour(bar.today.today, -1)?.key, first);
        expect(sheet.neighbour(bar.today.today, 1), isNull);
      });
    });

    testWidgets('dejar las respuestas para mañana lo dice donde estaban',
        (tester) async {
      service.items = [
        {
          'key': 'chat:c1:reply',
          'kind': 'chat_reply',
          'group': 'first',
          'customer': {'id': 'c1', 'name': 'Olga Nuñez'},
          'conversation_id': 'conv-1',
          'chat': {
            'at': todayAt(0, 9),
            'text': '¿Tienen cámaras aro 29?',
            'from_customer': true,
            'channel': 'whatsapp',
          },
        },
        ...service.items.take(3),
      ];
      service.closing = {
        'closes_at': DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 20))
            .toIso8601String(),
        'next_day': todayAt(1, 12).split('T').first,
        'next_opens_at': todayAt(1, 10, 30),
        'waiting_keys': ['chat:c1:reply'],
        'other_keys': <String>[],
        'extras': <Object?>[],
      };
      await bar.pump(tester, size: AgentTodayBar.phone);
      await bar.tap(
          tester, find.byKey(const ValueKey('agent-today-closing-later')));
      expect(service.marks, ['later chat:c1:reply']);
      expect(find.byType(SnackBar), findsNothing);
      expect(told('1 respuesta'), findsOneWidget);
      expect(told('Para el próximo día'), findsOneWidget);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(service.marks.last, 'back chat:c1:reply');
      expect(find.byKey(const ValueKey('agent-today-closing')), findsOneWidget);
    });
  });
}
