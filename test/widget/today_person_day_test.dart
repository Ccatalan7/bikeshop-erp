import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_sheet.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/tasks/models/today_day_fit.dart';
import 'package:vinabike_erp/modules/tasks/services/today_day_fit_service.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/agent_today_bar.dart' show RecordingChats, RecordingToolbar;
import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Al tocar a quien está: cuántas bicis alcanzan hoy y las que no, con
/// «Mañana» y el aviso al cliente escrito sin enviar. Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late _DayFit fit;
  late RecordingChats chats;
  late RecordingToolbar toolbar;
  final now = FakeAgentTodayService.now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NewScreens.showsNew = true;
    service = FakeAgentTodayService(items: _items())..team = _team();
    fit = _DayFit();
    TodayDayFitService.shared = fit;
  });

  Finder person(String id) => find.byKey(ValueKey('today-team-$id'));
  Finder wait(String job) =>
      find.byKey(ValueKey('today-day-wait-job:$job:job_workshop'));
  Finder done(String name, String job) =>
      find.byKey(ValueKey('today-day-$name-job:$job:job_workshop'));
  Finder inside(String part, String text) => find.descendant(
      of: find.byKey(ValueKey('today-day-$part')),
      matching: find.textContaining(text));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// «Hoy», con lo de [who] a la vista.
  Future<void> open(
    WidgetTester tester,
    String who, {
    double width = 412,
    double height = 1000,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final today = AgentTodayController(
      service: service,
      now: () => now,
      manual: FakeShopManualService(),
    );
    toolbar = RecordingToolbar();
    chats = RecordingChats();
    for (final dispose in [today.dispose, toolbar.dispose, chats.dispose]) {
      addTearDown(dispose);
    }
    // Otra pantalla, no la misma con otro dato.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: today),
        ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
        ChangeNotifierProvider<ChatProvider>.value(value: chats),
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
                width: width < 900 ? width : 400,
                child: AgentTodayView(clock: () => now),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tap(tester, person(who));
  }

  testWidgets('apagado, tocar a alguien muestra lo de siempre', (tester) async {
    fit.answer = null;
    await open(tester, 'beto');
    expect(find.textContaining('alcanza'), findsNothing);
    expect(find.byKey(const ValueKey('today-day-waits')), findsNothing);
    expect(find.byKey(const ValueKey('agent-today-whose')), findsOneWidget);
  });

  testWidgets('sin poder leerlo, también', (tester) async {
    fit.error = StateError('sin red');
    await open(tester, 'beto');
    expect(find.textContaining('alcanza'), findsNothing);
    expect(find.byKey(const ValueKey('agent-today-whose')), findsOneWidget);
  });

  testWidgets('las que alcanzan, las que no, y lo demás que tiene',
      (tester) async {
    await open(tester, 'beto');
    expect(find.text('Hoy alcanzan 1 o 2 bicis'), findsOneWidget);
    // Desde las 10:32 hasta las 19:00.
    expect(find.text('quedan 8 h 28'), findsOneWidget);
    expect(inside('fits', 'Marta'), findsOneWidget);
    expect(inside('fits', 'Diego'), findsOneWidget);
    expect(inside('waits', 'Elena'), findsOneWidget);
    expect(inside('waits', 'Raúl'), findsOneWidget);
    // Ninguna sale dos veces, y lo que no es una bici va aparte.
    expect(find.textContaining('Marta'), findsOneWidget);
    expect(find.text('Lo demás'), findsOneWidget);
    expect(find.textContaining('Iris'), findsOneWidget);
    // Es su lista: no dice en cada fila que la tiene él.
    expect(find.textContaining('la tiene'), findsNothing);
    // Un botón por fila, y ninguno en las que alcanzan.
    expect(wait('j1'), findsNothing);
    expect(wait('j3'), findsOneWidget);
    await captureFrame('hoy-dia-telefono');
  });

  testWidgets('en el computador, claro y oscuro', (tester) async {
    await open(tester, 'beto', width: 1280);
    await captureFrame('hoy-dia-computador');
    await open(tester, 'beto', width: 1280, brightness: Brightness.dark);
    await tap(tester, wait('j3'));
    await captureFrame('hoy-dia-computador-oscuro');
    await open(tester, 'beto', brightness: Brightness.dark);
    await captureFrame('hoy-dia-telefono-oscuro');
  });

  testWidgets('con letra grande no se corta nada', (tester) async {
    await open(tester, 'beto', textScale: 1.5);
    await tap(tester, wait('j3'));
    expect(tester.takeException(), isNull);
    await captureFrame('hoy-dia-letra-grande');
  });

  testWidgets('a quien no repara no se le muestran las de nadie',
      (tester) async {
    await open(tester, 'ana');
    expect(find.textContaining('alcanza'), findsNothing);
    expect(find.textContaining('Marta'), findsNothing);
  });

  testWidgets('si no ha marcado nadie, la ve quien tiene su turno ahora',
      (tester) async {
    service.team = _unmarked();
    await open(tester, 'beto');
    expect(find.text('Hoy alcanzan 1 o 2 bicis'), findsOneWidget);
    expect(wait('j3'), findsOneWidget);
    Finder says(String who, String text) =>
        find.descendant(of: person(who), matching: find.textContaining(text));
    expect(says('beto', 'sin marcar'), findsOneWidget);
    await captureFrame('hoy-dia-sin-marcar-telefono');
    // Ana todavía no llega: su hora, y su lista de siempre.
    expect(says('ana', '14:00'), findsOneWidget);
    await tap(tester, person('ana'));
    expect(find.textContaining('alcanza'), findsNothing);
  });

  testWidgets('sin marcar, en el computador y en oscuro', (tester) async {
    service.team = _unmarked();
    await open(tester, 'beto', width: 1280);
    await captureFrame('hoy-dia-sin-marcar-computador');
    await open(tester, 'beto', width: 1280, brightness: Brightness.dark);
    await captureFrame('hoy-dia-sin-marcar-computador-oscuro');
    await open(tester, 'beto', brightness: Brightness.dark);
    await captureFrame('hoy-dia-sin-marcar-telefono-oscuro');
  });

  testWidgets('«Mañana» la deja para el próximo día, y se deshace',
      (tester) async {
    await open(tester, 'beto');
    await tap(tester, wait('j3'));
    expect(service.marks, ['later job:j3:job_workshop']);
    expect(find.text('Para mañana'), findsOneWidget);
    // Sigue en su lugar, antes de la que tenía debajo.
    expect(tester.getTopLeft(inside('waits', 'Elena')).dy,
        lessThan(tester.getTopLeft(inside('waits', 'Raúl')).dy));
    expect(wait('j3'), findsNothing);
    await captureFrame('hoy-dia-manana-telefono');
    await tap(tester, done('undo', 'j3'));
    expect(service.marks.last, 'back job:j3:job_workshop');
    expect(wait('j3'), findsOneWidget);
    expect(find.text('Para mañana'), findsNothing);
  });

  testWidgets('las dos, y cada una sigue en su lugar', (tester) async {
    await open(tester, 'beto');
    await tap(tester, wait('j3'));
    await tap(tester, wait('j4'));
    double top(String name) => tester.getTopLeft(inside('waits', name)).dy;
    expect(top('Elena'), lessThan(top('Raúl')));
    expect(find.text('Para mañana'), findsNWidgets(2));
    await tap(tester, done('undo', 'j3'));
    expect(top('Elena'), lessThan(top('Raúl')));
    expect(wait('j3'), findsOneWidget);
    expect(wait('j4'), findsNothing);
  });

  testWidgets('si no se guarda, la bici vuelve y se dice', (tester) async {
    await open(tester, 'beto');
    service.markError = StateError('sin red');
    await tap(tester, wait('j3'));
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(wait('j3'), findsOneWidget);
  });

  testWidgets('«Avisarle» deja el mensaje escrito en su chat, sin enviar',
      (tester) async {
    await open(tester, 'beto');
    await tap(tester, wait('j3'));
    chats.setConversationDraft('conv-j3', 'Elena, una consulta');
    await tap(tester, done('tell', 'j3'));
    final draft = chats.getConversationDraft('conv-j3')!;
    expect(
      draft.body,
      'Elena, una consulta\n\n'
      'Hola Elenita, hoy no alcanzamos a terminar su Marca Tres. '
      'Apenas esté lista le avisamos por aquí.',
    );
    expect(draft.subtitle, 'Sin enviar');
    expect(toolbar.chats, ['conv-j3']);
    // Tocarlo otra vez no lo escribe dos veces.
    await tap(tester, done('tell', 'j3'));
    expect(chats.getConversationDraft('conv-j3')!.body, draft.body);
  });

  testWidgets('sin chat ni teléfono, lo dice', (tester) async {
    fit.customers.clear();
    await open(tester, 'beto');
    await tap(tester, wait('j4'));
    await tap(tester, done('tell', 'j4'));
    expect(find.text('No se le puede escribir'), findsOneWidget);
    expect(toolbar.chats, isEmpty);
  });

  testWidgets('la que se resuelve se queda en su lugar, y las demás en el suyo',
      (tester) async {
    await open(tester, 'beto');
    final today = tester
        .element(find.byType(AgentTodayView))
        .read<AgentTodayController>();
    Finder row(String key) => find.byKey(ValueKey('agent-today-$key'));
    final undo = find.byKey(const ValueKey('agent-today-receipt-undo'));

    /// Quedó hecha y ya no viene en la lista releída.
    Future<void> settle(String key, List<String> among) async {
      final item = today.today!.items.firstWhere((item) => item.key == key);
      service.items = [
        for (final item in service.items)
          if (item['key'] != key) item,
      ];
      today
        ..settle(item)
        ..sheet.settle(
          item,
          AgentTodayOutcome('Terminada', undo: () async => null),
          among: among,
        );
      await tester.pumpAndSettle();
    }

    const j1 = 'job:j1:job_workshop', j2 = 'job:j2:job_workshop';
    const j6 = 'job:j6:job_pickup';
    final before = tester.getTopLeft(row(j1));
    await settle(j1, [j1, j2]);
    expect(undo, findsOneWidget);
    expect(inside('fits', 'Terminada'), findsOneWidget);
    expect(tester.getTopLeft(inside('fits', 'Marta')).dy,
        greaterThanOrEqualTo(before.dy));
    // La que no alcanzaba no sube mientras tanto.
    expect(inside('fits', 'Diego'), findsOneWidget);
    expect(inside('waits', 'Elena'), findsOneWidget);
    expect(find.text('Hoy alcanzan 1 o 2 bicis'), findsOneWidget);

    // Lo que no es una bici, en su parte.
    await settle(j6, [j2, j6]);
    expect(undo, findsOneWidget);
    expect(find.text('Lo demás'), findsOneWidget);
    expect(tester.getTopLeft(undo).dy,
        greaterThan(tester.getTopLeft(find.text('Lo demás')).dy));
  });

  testWidgets('la que se dejó para mañana sale una vez cuando vuelve',
      (tester) async {
    await open(tester, 'beto');
    await tap(tester, wait('j3'));
    expect(find.text('Para mañana'), findsOneWidget);
    // Pasó la noche con la lista abierta, u otra persona la trajo de vuelta.
    final today = tester
        .element(find.byType(AgentTodayView))
        .read<AgentTodayController>();
    await service.mark(
        AgentToday.fromMap(FakeAgentTodayService(items: _items()).json)!
            .items
            .firstWhere((item) => item.key == 'job:j3:job_workshop'),
        AgentTodayDecision.back);
    await today.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('Elena'), findsOneWidget);
    expect(wait('j3'), findsOneWidget);
    expect(find.text('Para mañana'), findsNothing);
  });

  testWidgets('sin bicis por terminar no se pregunta qué cabe', (tester) async {
    service.items = [
      for (final item in _items())
        if (item['kind'] != 'job_workshop') item,
    ];
    await open(tester, 'beto');
    expect(fit.loads, 0);
    expect(find.textContaining('Iris'), findsOneWidget);
  });
}

class _DayFit extends TodayDayFitService {
  Map<String, Object?>? answer = {
    'closes_at': '2026-12-16T22:00:00Z',
    'minutes': 508,
    'people': 2,
    'days': 40,
    'chances': [85, 45, 15, 5, 0, 0],
    'next_day': '2026-12-17',
  };
  Object? error;
  int loads = 0;
  final customers = {
    'c3': (name: 'Elena Vidal', greeting: 'Elenita', phone: '+56900000003'),
  };

  @override
  Future<WorkshopDayFit?> load() async {
    loads++;
    if (error case final error?) throw error;
    return WorkshopDayFit.fromMap(answer);
  }

  @override
  Future<({String name, String greeting, String phone})?> customer(
          String id) async =>
      customers[id];
}

List<Map<String, Object?>> _items() {
  Map<String, Object?> bike(String id, String customer, String brand,
          {String? holder, int total = 30000, bool chat = false}) =>
      {
        'key': 'job:$id:job_workshop',
        'kind': 'job_workshop',
        'group': 'workshop',
        'thing': {'subject': 'job:$id', 'work': 'fix', 'turn': true},
        'customer': {'id': id.replaceFirst('j', 'c'), 'name': customer},
        if (chat) 'conversation_id': 'conv-$id',
        'job': {
          'id': id,
          'number': 'PG-$id',
          'bike': brand,
          'stage': 'taller',
          'status': 'EN_CURSO',
          'step': 'finish',
          'total': total,
          'since': '2026-12-14T15:00:00Z',
        },
        if (holder != null)
          'assignee': {
            'id': 'a-$id',
            'employee_id': holder,
            'user_id': 'u-$holder',
            'name': 'Beto',
            'at': '2026-12-16T13:00:00Z',
            'for_day': '2026-12-16',
            'work': 'fix',
          },
      };
  return [
    bike('j1', 'Marta Díaz', 'Marca Uno', holder: 'beto', total: 22000),
    bike('j2', 'Diego Lara', 'Marca Dos'),
    bike('j3', 'Elena Vidal', 'Marca Tres', total: 58000, chat: true),
    bike('j4', 'Raúl Pino', 'Marca Cuatro', total: 18000),
    {
      'key': 'job:j6:job_pickup',
      'kind': 'job_pickup',
      'group': 'pickup',
      'thing': {'subject': 'job:j6', 'work': 'deliver'},
      'customer': {'id': 'c6', 'name': 'Iris Mora'},
      'job': {
        'id': 'j6',
        'number': 'PG-6',
        'bike': 'Marca Seis',
        'stage': 'para_retirar',
        'step': 'deliver',
        'balance': 52000,
      },
      'assignee': {
        'id': 'a-j6',
        'employee_id': 'beto',
        'user_id': 'u-beto',
        'name': 'Beto',
        'for_day': '2026-12-16',
        'work': 'deliver',
      },
    },
  ];
}

/// Ana atiende y Beto repara: los dos están.
Map<String, Object?> _team() => {
      'day': '2026-12-16',
      'people': [
        {
          'employee_id': 'ana',
          'user_id': 'u-ana',
          'name': 'Ana',
          'me': true,
          'here': true,
          'until': '2026-12-16T17:00:00Z',
          'day': '2026-12-17',
        },
        {
          'employee_id': 'beto',
          'user_id': 'u-beto',
          'name': 'Beto',
          'mechanic': true,
          'here': true,
          'until': '2026-12-16T22:00:00Z',
          'day': '2026-12-16',
        },
      ],
    };

/// El mismo día, sin ninguna marca: Beto tenía que llegar a las 10:15 y Ana viene
/// a las 14:00.
Map<String, Object?> _unmarked() {
  Map<String, Object?> person(String id, String name, String from) => {
        'employee_id': id,
        'user_id': 'u-$id',
        'name': name,
        'here': false,
        'day': '2026-12-16',
        'days': [
          {
            'day': '2026-12-16',
            'from': '2026-12-16T$from:00Z',
            'until': '2026-12-16T22:00:00Z',
          },
        ],
      };
  return {
    'day': '2026-12-16',
    'people': [
      {...person('ana', 'Ana', '17:00'), 'me': true},
      {...person('beto', 'Beto', '13:15'), 'mechanic': true},
    ],
  };
}
