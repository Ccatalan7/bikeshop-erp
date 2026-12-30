import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/tasks/models/today_handoff.dart';
import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_handoff_one.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_handoff_page.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_handoff_parts.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/fake_today_handoff_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Pasar pendientes y el traspaso de turno (dueño, 2026-12-29): «que se asigne
/// la fila viva… que el que recibe vea lo suyo primero». Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late FakeTodayHandoffService handoffs;
  late AgentTodayController today;
  late RightToolbarService toolbar;
  late DateTime now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = FakeAgentTodayService(items: _items())..team = _team();
    handoffs = FakeTodayHandoffService();
    TodayHandoffService.shared = handoffs;
    // Son las 13:45 en el taller: a Ana le quedan quince minutos.
    now = DateTime.utc(2026, 12, 16, 16, 45);
  });

  Future<void> pump(
    WidgetTester tester, {
    double width = 1440,
    double panel = 400,
    double height = 1400,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Widget Function()? child,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    today = AgentTodayController(
      service: service,
      now: () => now,
      manual: FakeShopManualService(),
    );
    toolbar = RightToolbarService();
    addTearDown(toolbar.dispose);
    addTearDown(today.dispose);
    // Otra pantalla, no la misma con otro dato.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: today),
        ChangeNotifierProvider.value(value: toolbar),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: brightness,
        ),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: width < 900 ? width : panel,
                child: child?.call() ?? AgentTodayView(clock: () => now),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  Widget page() => TodayHandoffPage(clock: () => now);
  Finder row(String key) => find.byKey(ValueKey('today-handoff-row-$key'));
  Finder send = find.byKey(const ValueKey('today-handoff-send'));
  Finder to(String id) => find.byKey(ValueKey('today-handoff-to-$id'));
  Finder change = find.byKey(const ValueKey('today-handoff-change'));
  Finder box(String key) =>
      find.descendant(of: row(key), matching: find.byType(TodayCheck));
  bool checked(WidgetTester tester, String key) =>
      tester.widget<TodayCheck>(box(key)).on;

  testWidgets('apagado, «Hoy» es la de siempre', (tester) async {
    service.team = null;
    await pump(tester);
    expect(find.text('Pasar pendientes'), findsNothing);
    expect(find.text('Para ti'), findsNothing);
    expect(find.text('Las tiene otro'), findsNothing);
  });

  testWidgets(
      'antes de su hora se ofrece en una línea, y a cualquier hora arriba',
      (tester) async {
    await pump(tester);
    expect(find.text('Turno hasta 14:00'), findsOneWidget);
    expect(find.textContaining('uedan 4 · sigue Beto'), findsOneWidget);
    expect(find.byKey(const ValueKey('today-handoff-link')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('today-handoff-open')));
    expect(toolbar.assistantTab, AssistantTab.handoff);

    now = DateTime.utc(2026, 12, 16, 15);
    await pump(tester);
    expect(find.text('Turno hasta 14:00'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('today-handoff-link')));
    expect(toolbar.assistantTab, AssistantTab.handoff);

    // Sola en el taller no hay a quién: las pasa de a una, desde su ficha.
    // Quien manda, a distancia, sí puede.
    service.team = _team(betoHere: false);
    await pump(tester);
    expect(find.byTooltip('Pasar pendientes'), findsNothing);
    service.team = _team(viewer: 'carla', betoHere: false);
    await pump(tester);
    expect(find.byTooltip('Pasar pendientes'), findsOneWidget);
  });

  testWidgets('se queda un rato más y se sigue ofreciendo', (tester) async {
    now = DateTime.utc(2026, 12, 16, 17, 40);
    service.team = _team(anaUntil: '2026-12-16T22:00:00Z');
    await pump(tester);
    expect(find.text('Turno hasta 14:00'), findsOneWidget);
  });

  testWidgets('si vuelve ella primero, no se ofrece', (tester) async {
    service.team = _team(next: false);
    await pump(tester);
    expect(find.text('Turno hasta 14:00'), findsNothing);
  });

  testWidgets('un toque le pasa lo de este turno a quien sigue',
      (tester) async {
    await pump(tester, child: page);
    expect(find.text('A medias'), findsOneWidget);
    expect(find.text('Pasar 4 a Beto'), findsOneWidget);
    expect(checked(tester, 'job:j1:job_workshop'), isTrue);
    // El pedido a un proveedor: Beto no compra.
    expect(checked(tester, 'stock:buy:s1:W51'), isFalse);
    expect(find.text('Beto no puede abrirla'), findsOneWidget);
    // Lo que está a medias trae la nota abierta.
    await tester.enterText(
        find.byType(TextField), 'El adaptador llega a las 16');
    await tester.tap(send);
    await tester.pump();
    await tester.pump();

    final sent = handoffs.sent.single;
    expect(sent.employeeId, 'beto');
    expect(sent.fromId, 'ana');
    expect(sent.day, DateTime(2026, 12, 16));
    expect(sent.source, TodayHandoffSource.sheet);
    expect(sent.openedAt, now);
    expect(sent.items.map((item) => item.key), [
      'chat:c4:9',
      'job:j2:job_quote',
      'job:j1:job_workshop',
      'job:j3:job_diagnose',
      // La tarea de esa bici va con ella.
      'task:t3',
    ]);
    expect(sent.items[2].toMap(), {
      'key': 'job:j1:job_workshop',
      'thing': {'subject': 'job:j1', 'work': 'fix'},
      'note': 'El adaptador llega a las 16',
    });
    expect(find.text('4 a Beto'), findsOneWidget);
    expect(find.text('hoy hasta las 19:00'), findsOneWidget);
    expect(row('job:j1:job_workshop'), findsNothing);
    // Ya no queda nada marcado: el botón sale, y no hay a quién elegir.
    expect(find.text('Volver a «Hoy»'), findsOneWidget);
    expect(change, findsNothing);

    await tester.tap(find.text('Deshacer'));
    await tester.pump();
    await tester.pump();
    expect(handoffs.undone, [sent.handoffId]);
    expect(row('job:j1:job_workshop'), findsOneWidget);
    expect(find.text('Pasar 4 a Beto'), findsOneWidget);
  });

  testWidgets('lo que otro ya tomó se dice y no se pisa', (tester) async {
    handoffs.skips['job:j2:job_quote'] = const TodaySkipped(
      key: 'job:j2:job_quote',
      reason: TodaySkipReason.taken,
      name: 'Carla',
    );
    await pump(tester, child: page);
    await tester.tap(send);
    await tester.pump();
    await tester.pump();
    expect(find.text('3 a Beto'), findsOneWidget);
    expect(find.text('Presupuesto para Pedro: la tiene Carla'), findsOneWidget);
    // La que no quedó sigue ahí para verla.
    expect(row('job:j2:job_quote'), findsOneWidget);
  });

  testWidgets('se marca y se desmarca, y se elige otra persona y otro día',
      (tester) async {
    service.team = _team(dora: true);
    await pump(tester, child: page);
    await tester.tap(box('job:j2:job_quote'));
    await tester.pump();
    expect(find.text('Pasar 3 a Beto'), findsOneWidget);
    // Quien sigue ya viene elegido: los demás salen al tocarlo.
    expect(to('dora'), findsNothing);
    await tester.tap(change);
    await tester.pump();
    // Quien manda a distancia no va en la lista.
    expect(to('carla'), findsNothing);
    await tester.tap(to('dora'));
    await tester.pump();
    // Ella sí compra: el pedido, que ya venía marcado, entra.
    expect(find.text('Pasar 4 a Dora'), findsOneWidget);
    // Dora viene un solo día: no hay otro que elegir.
    expect(find.text('Hoy'), findsNothing);
    await tester.tap(to('beto'));
    await tester.pump();
    expect(find.text('Hoy'), findsOneWidget);
    await tester.tap(find.text('Viernes 18'));
    await tester.pump();
    expect(find.text('viernes 18 10:45'), findsOneWidget);
    await tester.tap(send);
    await tester.pump();
    await tester.pump();
    expect(handoffs.sent.single.day, DateTime(2026, 12, 18));
  });

  testWidgets('la casilla marca; tocar el texto de una marcada abre su nota',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, width: 390, child: page);
    const quote = 'job:j2:job_quote';
    final note = find.byKey(const ValueKey('today-handoff-note-$quote'));
    expect(find.byTooltip('Agregar nota'), findsNothing);
    // Un lector de pantalla la oye entera, y puede pedir la nota.
    final node = tester
        .getSemantics(find
            .descendant(of: row(quote), matching: find.byType(InkWell))
            .first)
        .getSemanticsData();
    expect(node.label, contains('Presupuesto para Pedro, Falta enviarlo'));
    expect(node.customSemanticsActionIds, isNotEmpty);

    await tester.tap(box(quote));
    await tester.pump();
    expect(checked(tester, quote), isFalse);
    expect(note, findsNothing);
    // Sin marcar, tocar el texto la marca y nada más.
    await tester.tap(find.text('Presupuesto para Pedro'));
    await tester.pump();
    expect(checked(tester, quote), isTrue);
    expect(note, findsNothing);
    await tester.tap(find.text('Presupuesto para Pedro'));
    await tester.pump();
    expect(checked(tester, quote), isTrue);
    expect(note, findsOneWidget);
    // Lista para escribir, sin otro toque.
    await tester.pump();
    tester.testTextInput.enterText('Pidió pagar en dos veces');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    await tester.pump();
    expect(
        handoffs.sent.single.items.firstWhere((item) => item.key == quote).note,
        'Pidió pagar en dos veces');
    semantics.dispose();
  });

  testWidgets('en el computador, un lápiz lo dice bajo el mouse',
      (tester) async {
    await pump(tester, child: page);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(row('job:j3:job_diagnose')));
    await tester.pump();
    expect(
        find.descendant(
            of: row('job:j3:job_diagnose'),
            matching: find.byTooltip('Agregar nota')),
        findsOneWidget);
    expect(find.byTooltip('Agregar nota'), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(find.byTooltip('Agregar nota'), findsNothing);
  });

  testWidgets('cada fila dice qué falta, y nombra lo que va con ella',
      (tester) async {
    await pump(tester, child: page);
    expect(
        find.text('Falta enviarlo · \$121.000 · Marca Dos', findRichText: true),
        findsOneWidget);
    expect(find.text('+ Buscar la llave'), findsOneWidget);
    // La plata de un arreglo no ayuda a decidir a quién se le pasa.
    expect(find.textContaining('22.000', findRichText: true), findsNothing);
  });

  testWidgets('lo que llega mientras se elige aparece sin marcar y al final',
      (tester) async {
    await pump(tester, child: page);
    service.items = [
      {
        'key': 'chat:c9:1',
        'kind': 'chat_reply',
        'group': 'first',
        'customer': {'id': 'c9', 'name': 'Rosa León'},
        'conversation_id': 'conv-9',
        'chat': {'text': '¿Abren hoy?', 'at': '2026-12-16T16:44:00Z'},
        'thing': {'subject': 'chat:c9', 'work': 'reply', 'turn': true},
      },
      ...service.items,
    ];
    await today.refresh();
    await tester.pump();
    expect(find.text('Pasar 4 a Beto'), findsOneWidget);
    expect(
      tester.getTopLeft(row('chat:c9:1')).dy,
      greaterThan(tester.getTopLeft(row('job:j2:job_quote')).dy),
    );
  });

  testWidgets('si falla, lo escrito y lo marcado siguen ahí', (tester) async {
    handoffs.error = StateError('sin red');
    await pump(tester, child: page);
    await tester.enterText(find.byType(TextField), 'Falta la piola');
    await tester.tap(send);
    await tester.pump();
    await tester.pump();
    expect(find.text('No se pudo pasar'), findsOneWidget);
    expect(find.text('Falta la piola'), findsOneWidget);
    expect(find.text('Pasar 4 a Beto'), findsOneWidget);
  });

  testWidgets('quien recibe ve lo suyo primero, con la nota y de quién',
      (tester) async {
    service.items = _items(holder: 'beto', note: 'Está en la caja azul');
    service.team = _team(viewer: 'beto');
    await pump(tester);
    expect(find.text('Para ti'), findsOneWidget);
    expect(find.text('De Ana, 13:40'), findsOneWidget);
    expect(find.text('Está en la caja azul'), findsOneWidget);
    // Lo suyo no dice de quién es, y va antes que lo de todos.
    expect(find.textContaining('la tiene'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Para ti')).dy,
      lessThan(tester
          .getTopLeft(
              find.byKey(const ValueKey('agent-today-stock:buy:s1:W51')))
          .dy),
    );
    // Arriba va el equipo y la lista al tiro: sin saludo ni fecha.
    expect(find.textContaining('Buenas tardes'), findsNothing);
    expect(today.urgentCount, 3);
    await pump(tester, width: 390, height: 844);
    await captureFrame('para-ti-telefono');
  });

  testWidgets('en el computador del taller manda quien está, no la cuenta',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    service.items = _items(holder: 'beto');
    service.team = _team(desk: 'beto');
    await pump(tester);
    expect(find.text('Para Beto'), findsOneWidget);
    // Su propio teléfono es de ella, esté quien esté en el taller.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pump(tester);
    expect(find.text('Para Beto'), findsNothing);
    expect(find.text('Las tiene otro'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a quien las pasó se le acorta la lista', (tester) async {
    service.items = _items(holder: 'beto');
    await pump(tester);
    expect(find.text('Las tiene otro'), findsOneWidget);
    expect(find.text('Marta · Marca Uno'), findsNothing);
    // Queda el pedido, que Beto no puede.
    expect(today.urgentCount, 1);
    await captureFrame('las-tiene-otro-panel');
    await tester.tap(find.byKey(const ValueKey('today-others-beto')));
    await tester.pump();
    expect(find.text('Marta · Marca Uno'), findsOneWidget);
  });

  testWidgets('lo de quien no está se queda a la vista, con su nombre',
      (tester) async {
    service.items = _items(holder: 'beto', day: '2026-12-17');
    await pump(tester);
    expect(find.text('Las tiene otro'), findsNothing);
    expect(find.textContaining('Marta'), findsOneWidget);
    expect(find.textContaining('a tiene Beto mañana'), findsNWidgets(4));
  });

  testWidgets('lo que tiene hora y ya toca queda a la vista de todos',
      (tester) async {
    Map<String, Object?> pickup(String from, String to) => {
          ..._item('job:j1:job_workshop', holder: 'beto'),
          'visit': {'from': from, 'to': to, 'purpose': 'pickup'},
        };
    // Son las 13:45. Beto marcó, pero quizás salió: a las 14:15 viene alguien.
    service.items = [pickup('2026-12-16T17:15:00Z', '2026-12-16T17:15:00Z')];
    await pump(tester);
    expect(find.text('Las tiene otro'), findsNothing);
    expect(find.textContaining('a tiene Beto', findRichText: true),
        findsOneWidget);
    expect(today.urgentCount, 0, reason: 'no es de las que no esperan');
    // Si viene a las 17:30, todavía es sólo de Beto.
    service.items = [pickup('2026-12-16T20:30:00Z', '2026-12-16T20:30:00Z')];
    await pump(tester);
    expect(find.text('Las tiene otro'), findsOneWidget);
    // Lo mismo con el plazo del trabajo, si tiene hora.
    Map<String, Object?> due(String at) {
      final item = _item('job:j1:job_workshop', holder: 'beto');
      return {
        ...item,
        'job': {...item['job']! as Map<String, Object?>, 'deadline': at},
      };
    }

    service.items = [due('2026-12-16T17:00:00Z')];
    await pump(tester);
    expect(find.text('Las tiene otro'), findsNothing);
    // Un plazo «para hoy» no tiene hora que vigilar.
    service.items = [due('2026-12-16T03:00:00Z')];
    await pump(tester);
    expect(find.text('Las tiene otro'), findsOneWidget);
  });

  testWidgets('si la bici pide otra cosa, la puede hacer cualquiera',
      (tester) async {
    service.items = [
      {
        ..._item('job:j1:job_workshop', holder: 'beto'),
        'key': 'job:j1:reply:7',
        'kind': 'job_reply',
        'group': 'first',
        'conversation_id': 'conv-1',
        'chat': {
          'text': '¿Puedo pagar en cuotas?',
          'at': '2026-12-16T16:30:00Z',
          'from_customer': true,
        },
        'thing': {
          'subject': 'job:j1',
          'work': 'reply',
          'base': 'fix',
          'turn': true
        },
      },
    ];
    await pump(tester);
    expect(find.text('Las tiene otro'), findsNothing);
    expect(find.textContaining('a tiene Beto'), findsOneWidget);
  });

  testWidgets('lo que no alcanzó dice que quedó de ayer y conserva la nota',
      (tester) async {
    service.items = [
      {
        ..._item('job:j1:job_workshop'),
        'left': {
          'id': 'a1',
          'employee_id': 'beto',
          'name': 'Beto',
          'by_name': 'Ana',
          'for_day': '2026-12-15',
          'note': 'Está en la caja azul',
          'work': 'fix',
        },
      },
    ];
    await pump(tester);
    expect(find.textContaining('uedó de ayer'), findsOneWidget);
    expect(find.text('Está en la caja azul'), findsOneWidget);
    // Y va escrita al volver a pasarla.
    await pump(tester, child: page);
    expect(
        find.widgetWithText(TextField, 'Está en la caja azul'), findsOneWidget);
  });

  testWidgets('devolver a todos', (tester) async {
    service.items = _items(holder: 'beto');
    await pump(tester, child: page);
    // Plegado: casi siempre se viene a pasar lo que falta.
    expect(row('job:j1:job_workshop'), findsNothing);
    await tester.tap(find.text('Las tiene otro'));
    await tester.pump();
    expect(find.text('Nada marcado'), findsOneWidget);
    await tester.tap(row('job:j1:job_workshop'));
    await tester.pump();
    await tester.tap(change);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('today-handoff-to-everyone')));
    await tester.pump();
    await tester.tap(find.text('Devolver 1 a la lista'));
    await tester.pump();
    await tester.pump();
    expect(handoffs.released, ['a-j1']);
  });

  testWidgets('una sola cosa, desde su ficha', (tester) async {
    TodayHandoffDone? done;
    service.team = _team(dora: true);
    Widget one() => Builder(builder: (context) {
          final list = context.watch<AgentTodayController>().today;
          if (list == null) return const SizedBox();
          final card = list.cards.firstWhere((c) => c.key.startsWith('stock'));
          expect(TodayHandoffOne.isAvailable(list, card), isTrue);
          return Align(
            alignment: Alignment.bottomCenter,
            child: TodayHandoffOne(
              card: card,
              clock: () => now,
              onDone: (value) => done = value,
            ),
          );
        });
    await pump(tester, child: one);
    await today.refresh();
    await tester.pump();
    // Beto no compra: parte en quien sí puede, y al abrir dice por qué.
    expect(find.text('Pasar a Dora'), findsOneWidget);
    expect(find.text('no puede abrirla'), findsNothing);
    await captureFrame('pasar-una-panel');
    await tester.tap(change);
    await tester.pump();
    expect(find.text('no puede abrirla'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Pide también cámaras');
    await tester.tap(find.byKey(const ValueKey('today-handoff-one-send')));
    await tester.pump();
    expect(done?.title, 'Para Dora');
    expect(done?.detail, 'mañana 10:45');
    expect(handoffs.sent.single.source, TodayHandoffSource.row);
    expect(handoffs.sent.single.items.single.note, 'Pide también cámaras');
    expect(await done!.undo!(), isTrue);
    expect(handoffs.undone, hasLength(1));
  });

  for (final (name, width, brightness, scale) in [
    ('telefono-claro', 390.0, Brightness.light, 1.0),
    ('telefono-oscuro', 390.0, Brightness.dark, 1.0),
    ('telefono-letra-grande', 360.0, Brightness.light, 1.5),
    ('panel-claro', 1440.0, Brightness.light, 1.0),
  ]) {
    testWidgets('pasar pendientes cabe: $name', (tester) async {
      await pump(tester,
          width: width,
          height: width < 900 ? 844 : 900,
          brightness: brightness,
          textScale: scale,
          child: page);
      expect(tester.takeException(), isNull);
      await captureFrame('pasar-$name');
      void fits(Finder target) {
        if (width < 900) {
          expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
        }
      }

      fits(change);
      fits(send);
      await tester.tap(change);
      await tester.pump();
      fits(to('beto'));
      fits(find.byKey(const ValueKey('today-handoff-day-18')));
      await captureFrame('pasar-a-quien-$name');
    });
  }
}

/// Lo que hay a las 13:45, en el orden en que lo trae la base: un chat, un
/// presupuesto, un pedido, un retiro, una a medias, y un diagnóstico con su
/// tarea.
List<Map<String, Object?>> _items({String? holder, String? note, String? day}) {
  Map<String, Object?> thing(String subject, String work,
          {bool turn = true, bool started = false}) =>
      {
        'thing': {
          'subject': subject,
          'work': work,
          if (turn) 'turn': true,
          if (started) 'started': true,
        },
        if (holder != null && turn && work != 'stock_buy')
          'assignee': {
            'id': 'a-${subject.split(':').last}',
            'employee_id': holder,
            'user_id': 'u-$holder',
            'name': '${holder[0].toUpperCase()}${holder.substring(1)}',
            'by': 'u-ana',
            'by_name': 'Ana',
            'at': '2026-12-16T16:40:00Z',
            'for_day': day ?? '2026-12-16',
            'work': work,
            if (started && note != null) 'note': note,
          },
      };
  return [
    {
      'key': 'chat:c4:9',
      'kind': 'chat_reply',
      'group': 'first',
      'customer': {'id': 'c4', 'name': 'Camila Rojas'},
      'conversation_id': 'conv-4',
      'chat': {'text': '¿Tienen cámaras 29?', 'at': '2026-12-16T14:00:00Z'},
      ...thing('chat:c4', 'reply'),
    },
    {
      'key': 'job:j2:job_quote',
      'kind': 'job_quote',
      'group': 'first',
      'customer': {'id': 'c2', 'name': 'Pedro Soto'},
      'job': {
        'id': 'j2',
        'number': 'PG-2',
        'bike': 'Marca Dos',
        'stage': 'recepcion',
        'step': 'send_quote',
        'total': 121000,
      },
      ...thing('job:j2', 'quote'),
    },
    {
      'key': 'stock:buy:s1:W51',
      'kind': 'stock_buy',
      'group': 'first',
      'count': 7,
      'payable': 90000,
      'turn': {'supplier_id': 's1', 'supplier': 'Distribuidora Valle'},
      ...thing('stock:buy:s1', 'stock_buy'),
    },
    {
      'key': 'job:j6:job_pickup',
      'kind': 'job_pickup',
      'group': 'pickup',
      'customer': {'id': 'c6', 'name': 'Iris Mora'},
      'job': {
        'id': 'j6',
        'number': 'PG-6',
        'bike': 'Marca Seis',
        'stage': 'para_retirar',
        'step': 'deliver',
        'balance': 52000,
      },
      ...thing('job:j6', 'deliver', turn: false),
    },
    {
      'key': 'job:j1:job_workshop',
      'kind': 'job_workshop',
      'group': 'workshop',
      'customer': {'id': 'c1', 'name': 'Marta Díaz'},
      'job': {
        'id': 'j1',
        'number': 'PG-1',
        'bike': 'Marca Uno',
        'stage': 'taller',
        'status': 'EN_CURSO',
        'step': 'finish',
        'total': 22000,
        'since': '2026-12-14T15:00:00Z',
      },
      ...thing('job:j1', 'fix', started: true),
    },
    {
      'key': 'job:j3:job_diagnose',
      'kind': 'job_diagnose',
      'group': 'workshop',
      'customer': {'id': 'c3', 'name': 'Elena Vidal'},
      'job': {
        'id': 'j3',
        'number': 'PG-3',
        'bike': 'Marca Tres',
        'stage': 'recepcion',
        'step': 'diagnose',
        'since': '2026-12-15T15:00:00Z',
      },
      'asks': [
        {'key': 'task:t3'}
      ],
      ...thing('job:j3', 'diagnose'),
    },
    {
      'key': 'task:t3',
      'kind': 'task',
      'group': 'calm',
      'task': {'id': 't3', 'title': 'Buscar la llave', 'version': 1},
      ...thing('task:t3', 'task', turn: false),
    },
  ];
}

Map<String, Object?> _item(String key, {String? holder}) =>
    _items(holder: holder).firstWhere((item) => item['key'] == key);

/// Ana hasta las 14:00, Beto hasta las 19:00 y Carla, que manda a distancia y no
/// recibe. Con [dora], alguien más, que viene mañana.
Map<String, Object?> _team({
  String viewer = 'ana',
  String? desk,
  bool next = true,
  bool betoHere = true,
  String anaUntil = '2026-12-16T17:00:00Z',
  bool dora = false,
}) =>
    {
      'day': '2026-12-16',
      if (desk != null)
        'person': {'employee_id': desk, 'sure': false, 'away': true},
      'people': [
        {
          'employee_id': 'ana',
          'user_id': 'u-ana',
          'name': 'Ana',
          if (viewer == 'ana') 'me': true,
          'here': true,
          'until': anaUntil,
          'leaves': '2026-12-16T17:00:00Z',
          'day': '2026-12-17',
          'days': [
            {
              'day': '2026-12-17',
              'from': '2026-12-17T13:45:00Z',
              'until': '2026-12-17T22:00:00Z',
            },
          ],
          if (next) 'next': {'employee_id': 'beto', 'day': '2026-12-16'},
        },
        {
          'employee_id': 'beto',
          'user_id': 'u-beto',
          'name': 'Beto',
          if (viewer == 'beto') 'me': true,
          'mechanic': true,
          'here': betoHere,
          'until': '2026-12-16T22:00:00Z',
          'leaves': '2026-12-16T22:00:00Z',
          'day': '2026-12-16',
          'days': [
            {
              'day': '2026-12-18',
              'from': '2026-12-18T13:45:00Z',
              'until': '2026-12-18T22:00:00Z',
            },
          ],
          'cannot': ['owner', 'stock_buy', 'web_transfer'],
          'next': {'employee_id': 'ana', 'day': '2026-12-17'},
          'given': {'all': 5, 'open': 4},
        },
        {
          'employee_id': 'carla',
          'user_id': 'u-carla',
          'name': 'Carla',
          if (viewer == 'carla') 'me': true,
          'here': false,
          'remote': true,
          'day': '2026-12-16',
        },
        if (dora)
          {
            'employee_id': 'dora',
            'user_id': 'u-dora',
            'name': 'Dora',
            'here': false,
            'day': '2026-12-17',
            'days': [
              {
                'day': '2026-12-17',
                'from': '2026-12-17T13:45:00Z',
                'until': '2026-12-17T22:00:00Z',
              },
            ],
          },
      ],
    };
