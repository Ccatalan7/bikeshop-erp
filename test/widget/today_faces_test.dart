import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_sheet.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_card.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';

import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_faces.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/fake_today_handoff_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Quién tiene cada cosa de «Hoy», a la vista, y pasársela ahí mismo (dueño,
/// 2026-12-29: «¿qué pasó con poder asignarlos como tareas a otros usuarios?»).
/// Todo inventado.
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
    NewScreens.showsNew = true;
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

  Finder give(String id) => find.byKey(ValueKey('today-assign-$id'));
  Finder person(String id) => find.byKey(ValueKey('today-team-$id'));

  testWidgets('apagado no hay caras ni equipo', (tester) async {
    service.team = null;
    await pump(tester, width: 412, height: 1600);
    expect(find.byType(TodayHolderButton), findsNothing);
    expect(find.byType(TodayTeamStrip), findsNothing);
  });

  testWidgets('el equipo va arriba, y cada fila dice quién la tiene',
      (tester) async {
    await pump(tester, width: 412, height: 1600);
    expect(person('ana'), findsOneWidget);
    expect(person('beto'), findsOneWidget);
    // Quien manda a distancia mira y reparte: no va en la lista.
    expect(person('carla'), findsNothing);
    expect(find.byType(TodayHolderButton), findsWidgets);
    await captureFrame('hoy-caras-telefono');
  });

  testWidgets('la nota para varias se escribe con el teclado abierto',
      (tester) async {
    const height = 760.0 - 136, keyboard = 300.0;
    await pump(tester, width: 360, height: height, textScale: 1.3);
    await tester.longPress(find.byType(TodayHolderButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('today-assign-note-open')));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final note = find.byKey(const ValueKey('today-assign-note'));
    await tester.ensureVisible(note);
    await tester.pumpAndSettle();
    expect(tester.getRect(note).bottom, lessThanOrEqualTo(height - keyboard));
    await captureFrame('hoy-elegidas-teclado');
  });

  testWidgets('la primera dice una vez desde cuándo espera', (tester) async {
    await pump(tester, width: 412, height: 1600);
    final lead = find.byKey(const ValueKey('agent-today-lead-chat:c4:9'));
    expect(
        find.descendant(
            of: lead,
            matching:
                find.text('Sin respuesta desde hoy 11:00', findRichText: true)),
        findsOneWidget);
  });

  testWidgets('desde la cara se llega a «Después» y «No corresponde»',
      (tester) async {
    // Tocarla lleva directo a la caja, y mantenerla apretada elige varias.
    const box = 'order:o7:enter';
    service.items = [
      ..._items(),
      {
        'key': box,
        'thing': {'subject': 'order:o7', 'work': 'enter'},
        'kind': 'order_enter',
        'group': 'calm',
        'order': {
          'id': 'o7',
          'supplier': 'Importadora Quillay',
          'arrived_at': '2026-12-16T12:00:00Z',
        },
      },
    ];
    await pump(tester, width: 412, height: 1600);
    await tester.tap(find.byWidgetPredicate((widget) =>
        widget is TodayHolderButton && widget.about.contains('Quillay')));
    await tester.pump();
    await captureFrame('hoy-cara-mas-opciones');
    await tester.tap(find.byKey(const ValueKey('today-assign-more-$box')));
    await tester.pump();
    expect(today.sheet.item?.key, box);
    expect(today.sheet.step, AgentTodaySheetStep.more);
    // Al volver, la fila está como estaba.
    expect(find.byKey(const ValueKey('today-assign-more-$box')), findsNothing);
  });

  testWidgets('el texto de «N más» parte donde parte el de las filas',
      (tester) async {
    service.items = [
      ..._items(),
      for (var i = 0; i < 12; i++)
        {
          'key': 'task:extra-$i',
          'thing': {'subject': 'task:extra-$i', 'work': 'task'},
          'kind': 'task',
          'group': 'calm',
          'task': {'id': 'extra-$i', 'title': 'Pendiente $i', 'version': 1},
        },
    ];
    await pump(tester, width: 412, height: 1600);
    double left(Finder finder) => tester.getTopLeft(finder).dx;
    final rest = find.byKey(const ValueKey('agent-today-rest'));
    final faces = find.byType(TodayHolderButton);
    // La última cara es de una fila; la primera puede ser la de arriba.
    final row = find.ancestor(of: faces.last, matching: find.byType(Row)).first;
    final title = find.descendant(of: row, matching: find.byType(Column)).last;
    expect(
      left(find.descendant(of: rest, matching: find.byType(AgentTodayWhole))),
      moreOrLessEquals(left(title)),
    );
  });

  testWidgets('tocar la cara y a la persona ya se la deja, y se deshace',
      (tester) async {
    await pump(tester, width: 412, height: 1600);
    final button = find.byType(TodayHolderButton).first;
    await tester.tap(button);
    await tester.pump();
    expect(give('beto'), findsOneWidget);
    expect(give('carla'), findsNothing);
    await captureFrame('hoy-asignar-telefono');
    await tester.tap(give('beto'));
    await tester.pump();
    await tester.pump();
    expect(handoffs.sent.single.employeeId, 'beto');
    expect(handoffs.sent.single.source, TodayHandoffSource.row);
    expect(find.textContaining('Beto la tiene'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Deshacer'));
    await tester.pump();
    expect(handoffs.undone, [handoffs.sent.single.handoffId]);
    await tester.pumpAndSettle();
  });

  testWidgets('tocar de nuevo tras un corte es el mismo traspaso',
      (tester) async {
    await pump(tester, width: 412, height: 1600);
    await tester.tap(find.byType(TodayHolderButton).first);
    await tester.pump();
    handoffs.lost = StateError('se cortó');
    await tester.tap(give('beto'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No se pudo pasar'), findsOneWidget);
    handoffs.lost = null;
    await tester.tap(give('beto'));
    await tester.pump();
    // Se va el aviso de antes y recién ahí entra el nuevo.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final [first, second] = handoffs.sent;
    expect(second.handoffId, first.handoffId);
    await tester.tap(find.text('Deshacer'));
    await tester.pump();
    expect(handoffs.undone, [first.handoffId]);
    // Dejársela otra vez ya es otro.
    await tester.tap(give('beto'));
    await tester.pump();
    expect(handoffs.sent.last.handoffId, isNot(first.handoffId));
    await tester.pumpAndSettle();
  });

  testWidgets('si no se pudo deshacer, lo dice', (tester) async {
    await pump(tester, width: 412, height: 1600);
    await tester.tap(find.byType(TodayHolderButton).first);
    await tester.pump();
    await tester.tap(give('beto'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    handoffs.error = StateError('sin red');
    await tester.tap(find.text('Deshacer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No se pudo deshacer'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('apretar largo elige varias y se pasan juntas', (tester) async {
    await pump(tester, width: 412, height: 1600);
    final rows = find.byType(TodayHolderButton);
    final titles = [
      for (final widget in tester.widgetList<TodayHolderButton>(rows))
        widget.about,
    ];
    await tester.longPress(find.text(titles[1]).first);
    await tester.pump();
    expect(find.text('1 elegida'), findsOneWidget);
    await tester.tap(find.text(titles[2]).first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('2 elegidas'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    // A Beto le toca una de las dos: la otra no la puede abrir.
    expect(find.text('puede 1 de 2'), findsOneWidget);
    await captureFrame('hoy-varias-telefono');
    await tester.tap(give('beto'));
    await tester.pump();
    await tester.pump();
    expect(handoffs.sent.single.items, hasLength(1));
    expect(handoffs.sent.single.source, TodayHandoffSource.sheet);
    expect(find.text('2 elegidas'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('tocar a alguien del equipo deja sólo lo suyo', (tester) async {
    service.items = _items(holder: 'beto');
    await pump(tester, width: 412, height: 1600);
    final before = tester.widgetList(find.byType(TodayHolderButton)).length;
    await tester.tap(person('beto'));
    await tester.pump();
    final after =
        tester.widgetList<TodayHolderButton>(find.byType(TodayHolderButton));
    expect(after, isNotEmpty);
    expect(after.every((one) => one.holder?.name == 'Beto'), isTrue);
    await tester.tap(person('beto'));
    await tester.pump();
    expect(tester.widgetList(find.byType(TodayHolderButton)).length, before);
  });
}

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

/// Ana hasta las 14:00, Beto hasta las 19:00 y Carla, que nunca marca.
Map<String, Object?> _team({
  String viewer = 'ana',
  String? desk,
  bool next = true,
  bool betoHere = true,
  String anaUntil = '2026-12-16T17:00:00Z',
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
      ],
    };
