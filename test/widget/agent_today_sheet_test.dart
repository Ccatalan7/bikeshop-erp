import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_sheet_view.dart';
import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_today_handoff_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// La ficha de una cosa de «Hoy» en la barra real: su nombre arriba, cuál es de
/// cuántas, su botón siempre a mano y la que sigue (dueño, 2026-12-29: «la
/// forma para seguir el flujo de forma limpia»).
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
  late AgentTodayBar bar;

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(items: [
      for (final item in FakeAgentTodayService.defaultItems())
        if (item['kind'] == 'job_pickup')
          {
            ...item,
            'pending': {
              'count': 2,
              'lines': [
                {
                  'name': 'Cadena',
                  'quantity': 1,
                  'total': 16000,
                  'told': true,
                  'reason': 'Gastada',
                },
                {'name': 'Pastillas', 'quantity': 2, 'total': 14000},
              ],
            },
          }
        else
          item,
      {
        'key': 'stock:short:2026-W51',
        'kind': 'stock_short',
        'group': 'calm',
        'count': 2,
        'needs': [
          {
            'key': 'camara:27.5:auto',
            'label': 'Cámara 27.5, válvula auto',
            'state': 'none',
            'have': 0,
            'coming': 8,
          },
          {
            'key': 'camara:29:francesa',
            'label': 'Cámara 29, válvula francesa',
            'state': 'low',
            'have': 2,
          },
        ],
      },
    ]);
    bar = AgentTodayBar(service);
  });

  final sheet = find.byType(AgentTodaySheetView);
  Finder inHeader(String text) => find.descendant(
      of: find.byType(AgentTodaySheetTitle), matching: find.text(text));

  /// La primera, sobre el color de la barra: una fila más.
  Finder leadRow(String key) => find
      .descendant(
          of: find.byKey(ValueKey('agent-today-lead-$key')),
          matching: find.byType(InkWell))
      .first;

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('las fichas de cada cosa: $screen, ${brightness.name}',
          (tester) async {
        await bar.pump(tester, size: size, brightness: brightness);
        for (final (name, title, heading) in [
          ('acordado', 'Agregar caliper', 'Agregar caliper'),
          ('responder', 'Responder a Pedro', 'Pedro Soto'),
          // La de un trabajo dice de quién es; la bici va adentro.
          ('retiro', 'Elena · Marca Tres', 'Elena Vidal'),
          ('taller', 'Marta · Marca Cuatro', 'Marta Díaz'),
          ('falta', 'Se acaban 2', 'Se acaban 2'),
        ]) {
          await bar.tap(tester, find.text(title).first);
          expect(sheet, findsOneWidget, reason: title);
          expect(inHeader(heading), findsOneWidget);
          expect(tester.takeException(), isNull, reason: title);
          await captureFrame('ficha-$name-$screen-${brightness.name}');
          bar.toolbar.closeAssistantPage();
          await tester.pumpAndSettle();
        }
      });
    }
  }

  testWidgets(
      'abierta unos segundos, los demás saben quién la tiene; de largo, no',
      (tester) async {
    await bar.pump(tester);
    await bar.tap(tester, find.text('Responder a Pedro').first);
    await bar.tap(
        tester, find.byKey(const ValueKey('agent-today-sheet-Anterior')));
    expect(inHeader('Agregar caliper'), findsOneWidget);
    expect(service.marks, isEmpty);
    await tester.pump(const Duration(seconds: 3));
    expect(service.marks, ['opened ask:a1']);
  });

  testWidgets('por peso, la portada es la primera y su ficha dice por qué',
      (tester) async {
    service.byWeight = true;
    service.items = [
      for (final item in service.items.reversed)
        if (item['key'] == 'job:job-2:reply:0')
          {
            ...item,
            'top': true,
            'weight': {
              'score': 61,
              'why': [
                {'c': 'waits', 'at': '2026-12-15T16:55:00Z'},
                {'c': 'blocks', 'n': 2},
              ],
            },
            'same': [
              {'key': 'job:job-2:reply:1', 'number': 'PG-00199'},
            ],
          }
        else
          item,
    ];
    await bar.pump(tester);
    await bar.tap(tester, leadRow('job:job-2:reply:0'));
    expect(find.textContaining('detiene 2 trabajos', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('61', findRichText: true), findsNothing);
    expect(find.text('PG-00199'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('pasar a alguien', () {
    late FakeTodayHandoffService handoffs;
    const pedro = 'job:job-2:reply:0';

    /// Ana mira; Beto está hasta más tarde.
    void withTeam({Map<String, Object?> also = const {}}) {
      final now = DateTime.now().toUtc();
      final day = shopTime(now).toIso8601String().split('T').first;
      handoffs = FakeTodayHandoffService();
      TodayHandoffService.shared = handoffs;
      service.team = {
        'day': day,
        'people': [
          {
            'employee_id': 'ana',
            'user_id': 'u-ana',
            'name': 'Ana',
            'me': true,
            'here': true,
            'day': day,
            'next': {'employee_id': 'beto', 'day': day},
          },
          {
            'employee_id': 'beto',
            'user_id': 'u-beto',
            'name': 'Beto',
            'here': true,
            'until': now.add(const Duration(hours: 4)).toIso8601String(),
            'day': day,
          },
        ],
      };
      service.items = [
        for (final item in service.items)
          if (item['key'] == pedro)
            {
              ...item,
              'thing': {'subject': 'job:job-2', 'work': 'reply', 'turn': true},
              ...also,
            }
          else
            item,
      ];
    }

    tearDown(() => TodayHandoffService.shared = TodayHandoffService());

    final handoff = find.byKey(const ValueKey('agent-today-sheet-handoff'));
    final send = find.byKey(const ValueKey('today-handoff-one-send'));

    for (final (screen, size) in [
      ('computador', AgentTodayBar.desktop),
      ('telefono', AgentTodayBar.phone),
    ]) {
      for (final brightness in Brightness.values) {
        testWidgets('en la misma ficha: $screen, ${brightness.name}',
            (tester) async {
          withTeam();
          await bar.pump(tester, size: size, brightness: brightness);
          await bar.tap(tester, find.text('Responder a Pedro').first);
          await bar.tap(tester, AgentTodayBar.more);
          expect(tester.takeException(), isNull);
          await captureFrame('ficha-opciones-$screen-${brightness.name}');
          await bar.tap(tester, handoff);
          expect(find.text('Pasar a Beto'), findsOneWidget);
          expect(AgentTodayBar.action, findsNothing,
              reason: 'un solo botón grande');
          expect(tester.takeException(), isNull);
          await captureFrame('ficha-pasar-$screen-${brightness.name}');

          await bar.tap(tester, send);
          expect(handoffs.sent.single.employeeId, 'beto');
          expect(handoffs.sent.single.items.single.key, pedro);
          expect(find.text('Para Beto'), findsOneWidget);
          expect(find.textContaining('Siguiente: '), findsOneWidget);

          await bar.tap(tester, find.text('Deshacer'));
          expect(handoffs.undone, hasLength(1));
          expect(AgentTodayBar.action, findsOneWidget);
        });
      }
    }

    testWidgets('«volver» sale del paso y no de la ficha', (tester) async {
      withTeam();
      await bar.pump(tester);
      await bar.tap(tester, find.text('Responder a Pedro').first);
      await bar.tap(tester, AgentTodayBar.more);
      await bar.tap(tester, handoff);
      final back = find.byKey(const ValueKey('right-toolbar-page-back'));
      await bar.tap(tester, back);
      expect(send, findsNothing);
      expect(AgentTodayBar.action, findsOneWidget);
      expect(handoff, findsOneWidget, reason: 'de vuelta en las opciones');
      await bar.tap(tester, back);
      expect(handoff, findsNothing);
      expect(sheet, findsOneWidget);
    });

    testWidgets('apagado, o si no es algo que se reparta, no se ofrece',
        (tester) async {
      await bar.pump(tester);
      await bar.tap(tester, find.text('Responder a Pedro').first);
      await bar.tap(tester, AgentTodayBar.more);
      expect(handoff, findsNothing);
    });

    testWidgets('dice quién más la tiene abierta y a quién se la dejaron',
        (tester) async {
      withTeam(also: {
        'doing': {
          'user_id': 'u-carla',
          'name': 'Carla',
          'since': DateTime.now()
              .toUtc()
              .subtract(const Duration(minutes: 2, seconds: 5))
              .toIso8601String(),
        },
        'assignee': {
          'id': 'a-1',
          'employee_id': 'carla',
          'user_id': 'u-carla',
          'name': 'Carla',
          'work': 'reply',
          'note': 'Quedó de mandar la foto',
        },
      });
      await bar.pump(tester);
      expect(
          find.textContaining('Carla la abrió hace 2 min · la tiene Carla',
              findRichText: true),
          findsOneWidget);
      await bar.tap(tester, find.text('Responder a Pedro').first);
      final whose = find.byKey(const ValueKey('agent-today-sheet-whose'));
      Finder said(String text) =>
          find.descendant(of: whose, matching: find.textContaining(text));
      expect(said('Carla la abrió hace 2 min'), findsOneWidget);
      expect(said('La tiene Carla'), findsOneWidget);
      expect(said('Quedó de mandar la foto'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('lo que nadie toca hace días pregunta si sigue pendiente',
      (tester) async {
    service.items = [
      {
        'key': 'price:review',
        'kind': 'price_review',
        'group': 'first',
        'count': 3,
        'doubt': {'what': 'stale', 'days': 5},
      },
      ...service.items,
    ];
    await bar.pump(tester);
    expect(find.textContaining('¿sigue pendiente?', findRichText: true),
        findsWidgets);
    // Aunque la ficha no diga nada más: aquí se contesta.
    await bar.tap(tester, find.text('3 precios de servicios').first);
    expect(sheet, findsOneWidget);
    expect(find.text('5 días sin que nadie la toque'), findsOneWidget);
    // Al abrirla la base deja de preguntarlo, y la ficha no se la quita a quien
    // la está mirando.
    service.items = [
      {...service.items.first}..remove('doubt'),
      ...service.items.skip(1),
    ];
    await bar.today.refresh();
    await tester.pumpAndSettle();
    expect(find.text('¿Sigue pendiente?'), findsOneWidget);
    expect(find.text('5 días sin que nadie la toque'), findsOneWidget);
    await captureFrame('ficha-sigue-pendiente');
    await bar.tap(
        tester, find.byKey(const ValueKey('agent-today-sheet-stands-no')));
    expect(find.text('Los precios están bien'), findsOneWidget);
    await bar.tap(tester, find.text('Los precios están bien'));
    expect(service.marks.last, 'dismissed price:review');
    expect(service.notes['price:review'], 'Los precios están bien');
  });

  testWidgets('un nombre largo se lee entero en el encabezado', (tester) async {
    service.items = [
      {
        'key': 'order:o7:enter',
        'kind': 'order_enter',
        'group': 'first',
        'order': {
          'id': 'o7',
          'supplier': 'Comercializadora del Norte Grande',
          'arrived_at': '2026-12-16T12:00:00Z',
        },
      },
      ...service.items,
    ];
    await bar.pump(tester);
    // «Ingresar» ya lleva a la caja: su ficha sólo trae lo de a veces, y se
    // abre apretando la fila largo.
    await tester.longPress(leadRow('order:o7:enter'));
    await tester.pumpAndSettle();
    expect(
        inHeader('Caja de Comercializadora del Norte Grande'), findsOneWidget);
    final title = find.descendant(
        of: find.byType(AgentTodaySheetTitle), matching: find.byType(RichText));
    final paragraph = tester.renderObject<RenderParagraph>(title);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });
}
