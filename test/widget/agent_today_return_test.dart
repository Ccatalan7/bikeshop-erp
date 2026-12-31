import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_card.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_faces.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';
import '../support/today_jobs_fixture.dart' show todayAt;
import '../support/today_shop_day_fixture.dart';

/// «Después» espera a que pase algo, y la fila vuelve sola (dueño, 2026-12-29:
/// quería funciones, no más orden). Todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  String iso(int days, [int hour = 10, int minute = 30]) =>
      todayAt(days, hour, minute);

  /// Cómo se llama el día que cae en tres. Un día fijo («el sábado») queda a más
  /// de una semana los viernes, y ahí la fila dice la fecha.
  String inThreeDays() => const [
        'lunes',
        'martes',
        'miércoles',
        'jueves',
        'viernes',
        'sábado',
        'domingo',
      ][(shopTime(DateTime.now().toUtc()).weekday + 2) % 7];

  late FakeAgentTodayService service;
  late AgentTodayBar bar;

  Map<String, Object?> task(
          String id, String title, Map<String, Object?> wait) =>
      {
        'key': 'task:$id',
        'kind': 'task',
        'group': 'calm',
        'task': {'id': id, 'title': title, 'version': 1},
        'wait': wait,
      };

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    NewScreens.showsNew = true;
    service = FakeAgentTodayService(items: [
      for (final row in todayShopRows())
        {
          ...row,
          'ways': [
            if (row['key'] == 'job:w1:job_workshop')
              {
                'for': 'part',
                'needs': ['n1'],
                'what': 'la cadena',
                'on': iso(2).split('T').first,
                'until': iso(5),
              },
            if (row['customer'] case {'name': final String name})
              {
                'for': 'reply',
                'conversation': row['conversation_id'] ?? 'conv',
                'who': name.split(' ').first,
                'until': iso(2),
              },
            {'for': 'day', 'until': iso(1)},
          ],
          if (row['key'] == 'job:q1:job_quote')
            'returned': {
              'for': 'reply',
              'who': 'Carla',
              'came': 'reply',
              'at': DateTime.now()
                  .toUtc()
                  .subtract(const Duration(minutes: 5, seconds: 5))
                  .toIso8601String(),
            },
          if (row['key'] == 'job:q2:job_quote')
            'returned': {
              'for': 'reply',
              'who': 'Rodados del Sur',
              'supplier': true,
              'came': 'late',
              'at': iso(0, 0, 5),
            },
        },
    ])
      ..byWeight = true
      ..hours = (iso(0), iso(0, 19, 0))
      ..done = todayShopDone()
      ..events = todayShopAlone()
      ..returns = [
        task('r1', 'Confirmar el precio de los rayos', {
          'for': 'reply',
          'conversation': 'conv-9',
          'who': 'Rodados del Sur',
          'supplier': true,
          'until': iso(1),
        }),
        task('r2', 'Patente del local', {'for': 'bank', 'until': iso(20)}),
        task('r3', 'Bici de Hugo Leal',
            {'for': 'visit', 'who': 'Hugo', 'until': iso(3)}),
      ];
    bar = AgentTodayBar(service);
  });
  tearDown(() => NewScreens.showsNew = true);

  Finder at(String key) => find.byKey(ValueKey(key));
  final list = find
      .descendant(
          of: find.byType(AgentTodayView), matching: find.byType(Scrollable))
      .first;

  Future<void> openLater(WidgetTester tester, String key) async {
    await bar.tap(tester, at('agent-today-$key'));
    await bar.tap(tester, at('agent-today-sheet-more'));
    await bar.tap(tester, find.text('Después'));
  }

  testWidgets('en su ficha se elige qué espera, y la fila sale y se deshace',
      (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await openLater(tester, 'job:w1:job_workshop');
    expect(find.text('Que vuelva'), findsOneWidget);
    expect(find.text('Cuando llegue la cadena'), findsOneWidget);
    expect(find.textContaining('viene '), findsOneWidget);
    expect(find.text('Cuando conteste Diego'), findsOneWidget);
    expect(find.text('Mañana'), findsOneWidget);
    expect(find.text('Otro día'), findsOneWidget);
    await captureFrame('vuelve-1-elegir-telefono');

    await bar.tap(tester, find.text('Cuando llegue la cadena'));
    final (:keys, :wait) = service.waits.single;
    expect(keys, contains('job:w1:job_workshop'));
    expect(wait.what, AgentTodayWaitFor.part);
    expect(wait.needs, ['n1']);
    expect(service.marks.where((mark) => mark.startsWith('later')), isEmpty,
        reason: 'no queda anotada dos veces');
    expect(find.text('Vuelve cuando llegue la cadena'), findsOneWidget);
    await captureFrame('vuelve-2-queda-telefono');

    await bar.tap(tester, find.text('Deshacer'));
    expect(service.marks, contains('back job:w1:job_workshop'));
  });

  testWidgets('las que esperan van en una línea, y se traen de vuelta',
      (tester) async {
    await bar.pump(tester, size: const Size(412, 2600));
    final line = at('agent-today-returns');
    await tester.scrollUntilVisible(line, 300, scrollable: list);
    expect(find.descendant(of: line, matching: find.text('Vuelven solas · 3')),
        findsOneWidget);
    expect(find.textContaining('para el próximo día'), findsNothing);
    expect(find.text('Patente del local'), findsNothing);
    await bar.tap(tester, line);
    expect(find.text('Patente del local'), findsOneWidget);
    expect(
        find.textContaining('Cuando conteste Rodados del Sur · o\u00A0mañana'),
        findsOneWidget);
    expect(find.textContaining('Cuando aparezca en el banco · o\u00A0el\u00A0'),
        findsOneWidget);
    expect(find.text('El ${inThreeDays()}, si no ha venido').hitTestable(),
        findsOneWidget);
    await captureFrame('vuelve-3-esperan-telefono');
    // Si no se pudo, lo dice y sigue ahí.
    service.markError = StateError('sin red');
    await bar.tap(tester, at('agent-today-bring-task:r2'));
    expect(find.text('No se pudo traer'), findsOneWidget);
    expect(find.text('Patente del local'), findsOneWidget);
    service.markError = null;
    // Su ficha dice qué espera.
    await bar.tap(tester, find.text('Confirmar el precio de los rayos'));
    expect(find.text('Vuelve cuando conteste Rodados del Sur · o mañana'),
        findsOneWidget);
    expect(find.textContaining('Siguiente: '), findsNothing);
    bar.toolbar.closeAssistantPage();
    await tester.pumpAndSettle();
    await bar.tap(tester, at('agent-today-bring-task:r2'));
    expect(service.marks, contains('back task:r2'));
    expect(find.descendant(of: line, matching: find.text('Vuelven solas · 2')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la que volvió dice por qué, primero', (tester) async {
    await bar.pump(tester, size: const Size(412, 1400));
    expect(find.textContaining('Contestó hace 5 min'), findsOneWidget);
    expect(find.textContaining('Rodados del Sur todavía no contesta'),
        findsOneWidget);
    await captureFrame('vuelve-4-volvieron-telefono');
    // La de arriba se abre tocando su nombre.
    await bar.tap(
        tester,
        find
            .descendant(
                of: find.byType(AgentTodayLeadCard),
                matching: find.textContaining('Carla'))
            .first);
    expect(find.textContaining('Contestó hace 5 min'), findsWidgets);
  });

  /// Ana y Beto están en el taller, y mira Ana.
  Map<String, Object?> team() => {
        'day': iso(0).split('T').first,
        'people': [
          for (final (id, name) in const [('ana', 'Ana'), ('beto', 'Beto')])
            {
              'employee_id': id,
              'user_id': 'u-$id',
              'name': name,
              if (id == 'ana') 'me': true,
              'here': true,
              'until': iso(0, 19, 0),
              'leaves': iso(0, 19, 0),
              'day': iso(0).split('T').first,
              'days': const [],
            },
        ],
      };

  testWidgets('en el computador se elige en su ficha', (tester) async {
    await bar.pump(tester);
    await openLater(tester, 'job:w1:job_workshop');
    expect(find.text('Cuando llegue la cadena'), findsOneWidget);
    await captureFrame('vuelve-5-elegir-computador');
  });

  testWidgets('al elegir a quién no se pregunta además cuándo vuelve',
      (tester) async {
    service.team = team();
    service.items = [
      for (final item in service.items)
        {
          ...item,
          'thing': {'subject': item['key'], 'work': 'x'},
        },
    ];
    await bar.pump(tester, size: const Size(412, 1300));
    await bar.tap(
        tester,
        find.descendant(
            of: at('agent-today-job:w1:job_workshop'),
            matching: find.byType(TodayHolderButton)));
    expect(find.byType(TodayAssignPanel), findsOneWidget);
    expect(find.text('Que vuelva'), findsNothing);
  });

  testWidgets('si no se pudo guardar, la fila vuelve', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await openLater(tester, 'job:w1:job_workshop');
    service.markError = StateError('sin red');
    await bar.tap(tester, find.text('Mañana'));
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(service.waits, isEmpty);
    final today = tester
        .element(find.byType(Scaffold).first)
        .read<AgentTodayController>();
    expect(today.today!.items.any((item) => item.key == 'job:w1:job_workshop'),
        isTrue);
  });

  testWidgets('apagado, «Después» sigue preguntando para cuándo',
      (tester) async {
    service
      ..items = todayShopRows()
      ..returns = null;
    await bar.pump(tester, size: AgentTodayBar.phone);
    await openLater(tester, 'job:w1:job_workshop');
    expect(find.text('Para cuándo'), findsOneWidget);
    expect(find.text('Que vuelva'), findsNothing);
    expect(find.byType(TodayAssignPanel), findsNothing);
    await bar.tap(tester, find.text('Próximo día'));
    expect(service.marks, contains('later job:w1:job_workshop'));
    expect(service.waits, isEmpty);
  });
}
