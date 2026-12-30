import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/today_claude_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/team_chats.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/modules/messaging/services/today_asks.dart';
import 'package:vinabike_erp/modules/messaging/services/today_since.dart';
import 'package:vinabike_erp/modules/tasks/models/today_day_fit.dart';
import 'package:vinabike_erp/modules/tasks/services/today_day_fit_service.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_faces.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_team_chat.dart';
import '../support/fake_today_claude_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';
import '../support/silent_realtime.dart';
import '../support/today_jobs_fixture.dart' show todayAt;
import '../support/today_shop_day_fixture.dart';

/// «Hoy» con todo encendido a la vez: el equipo, Claude, lo que vuelve solo, las
/// preguntas, lo que pasó y qué cabe hoy. Cada parte tiene su prueba; aquí se
/// mira que juntas quepan, también en un teléfono angosto con letra grande. Todo
/// inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'k',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  late AgentTodayBar bar;
  late TeamStage team;

  final day = todayAt(0, 12).split('T').first;
  final minutesAgo = DateTime.now().toUtc().subtract(const Duration(hours: 1));

  Map<String, Object?> person(String id, String name, {bool here = true}) => {
        'employee_id': id,
        'user_id': id,
        'name': name,
        if (id == 'aurora') 'me': true,
        if (id == 'benito') 'mechanic': true,
        'here': here,
        if (here) 'until': todayAt(0, 23, 50),
        'day': day,
      };

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    NewScreens.showsNew = true;
    const benitos = {'job:w1:job_workshop', 'job:w3:job_workshop'};
    final service = FakeAgentTodayService(items: [
      for (final row in todayShopRows())
        {
          ...row,
          'thing': {
            'subject': '${row['key']}'.split(':').take(2).join(':'),
            'work': 'work',
            'turn': true,
          },
          if (row['key'] == 'job:q1:job_quote') 'conversation_id': 'conv-q1',
          if (benitos.contains(row['key']))
            'assignee': {
              'id': 'a-${row['key']}',
              'employee_id': 'benito',
              'user_id': 'benito',
              'name': 'Benito',
              'work': 'work',
            },
          if (row['key'] == 'web:v1:quote')
            'returned': {
              'for': 'reply',
              'who': 'Gloria',
              'came': 'reply',
              'at': minutesAgo.toIso8601String(),
            },
        },
    ])
      ..byWeight = true
      ..hours = (todayAt(0, 0, 5), todayAt(0, 23, 55))
      ..done = todayShopDone()
      ..events = todayShopAlone()
      ..team = {
        'day': day,
        'people': [
          person('aurora', 'Aurora'),
          person('benito', 'Benito'),
          person('camila', 'Camila', here: false),
        ],
      }
      ..taken = [
        {
          'id': 'k1',
          'key': 'job:q1:job_quote',
          'kind': 'quote',
          'state': 'ready',
          'job_id': 'q1',
          'conversation_id': 'conv-q1',
          'lines': [
            {
              'product_id': 'p1',
              'name': 'Cadena 9 velocidades',
              'service': false,
              'quantity': 1,
              'unit': 14900,
              'total': 14900,
            },
          ],
        },
      ]
      ..returns = [
        {
          'key': 'task:r1',
          'kind': 'task',
          'group': 'calm',
          'task': {
            'id': 'r1',
            'title': 'Confirmar el precio de los rayos',
            'version': 1,
          },
          'wait': {
            'for': 'reply',
            'conversation': 'conv-9',
            'who': 'Rodados del Sur',
            'supplier': true,
            'until': todayAt(1, 10),
          },
        },
      ];
    team = TeamStage(rows: {
      'camila': {
        'chat_id': 'chat-camila',
        'asks_me': [
          {
            'id': 'c1',
            'chat_id': 'chat-camila',
            'at': todayAt(-1, 17),
            'words': '¿Cómo dejo el almuerzo que anota la hoja de la caja?',
          },
        ],
      },
    });
    TodayAsks.shared = TodayAsks(
      call: (name, params) async => {
        'mode': 'on',
        'asks': [
          {
            'id': 'q1',
            'subject': 'job:w1',
            'chat_id': 'chat-benito',
            'at': todayAt(-1, 15),
            'words': '¿La puedes dejar para hoy?',
            'by': 'aurora',
            'by_name': 'Aurora',
            'to': 'benito',
            'to_name': 'Benito',
            'mine': true,
            'answer': 'Sí, le falta la cinta',
            'answer_at': todayAt(-1, 16),
            'answered': true,
          },
        ],
      },
    );
    TodayLooks.shared = TodayLooks(
      read: (_) async => {
        'mode': 'on',
        'from': todayAt(-1, 14, 10),
        'to': todayAt(0, 0, 10),
        'money': {'amount': 72000, 'sales': 3},
        'finished': [
          {
            'by': 'Benito',
            'bikes': 1,
            'jobs': [
              {'id': TeamStage.trek, 'title': 'Marta · Marca Dos'},
            ],
          },
        ],
        'chats': 4,
      },
    );
    TodayClaudeService.shared = FakeTodayClaudeService();
    TodayDayFitService.shared = _DayFit();
    bar = AgentTodayBar(service, providers: [
      ChangeNotifierProvider<ChatProvider>.value(value: team.chats),
    ]);
  });

  tearDown(() {
    TeamStage.reset();
    TodayAsks.shared = TodayAsks();
    TodayLooks.shared = TodayLooks();
    TodayClaudeService.shared = TodayClaudeService();
    TodayDayFitService.shared = TodayDayFitService();
  });

  final list = find.byKey(const PageStorageKey('agent-today'));

  /// Nada se sale, y lo que dice un botón se lee entero.
  void check(WidgetTester tester, String name) {
    expect(tester.takeException(), isNull, reason: name);
    final labels = find.descendant(
        of: find.byType(AIButtonBody), matching: find.byType(RichText));
    for (final text in tester.renderObjectList<RenderParagraph>(labels)) {
      expect(text.size.width,
          greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity) - .5),
          reason: '$name: «${text.text.toPlainText()}» sale cortado');
    }
  }

  /// Baja la lista entera, y con ella se dibuja todo.
  Future<void> look(WidgetTester tester, String name) async {
    check(tester, name);
    await captureFrame('todo-$name');
    final position = tester
        .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first)
        .position;
    for (var page = 1; position.pixels < position.maxScrollExtent; page++) {
      position.jumpTo((position.pixels + position.viewportDimension * .8)
          .clamp(0, position.maxScrollExtent));
      await tester.pumpAndSettle();
      check(tester, '$name, más abajo');
      await captureFrame('todo-$name-$page');
    }
    position.jumpTo(0);
    await tester.pumpAndSettle();
  }

  for (final (screen, size, scale) in [
    ('telefono', AgentTodayBar.phone, 1.0),
    ('angosto-letra-grande', const Size(360, 760), 1.3),
    ('angosto-letra-enorme', const Size(360, 760), 2.0),
    ('computador', AgentTodayBar.desktop, 1.0),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('cabe todo: $screen, ${brightness.name}', (tester) async {
        final name = '$screen-${brightness.name}';
        team.desk = size.width >= 600;
        await TeamPeople.shared.refresh();
        await TeamChats.shared.lookAtTeam();
        await bar.pump(tester,
            size: size, brightness: brightness, textScale: scale);
        await look(tester, 'lista-$name');
        if (team.desk) {
          // Con el mouse no se corre de lado: están todos a la vista.
          expect(
              tester
                  .getRect(find.byKey(const ValueKey('today-team-aurora')))
                  .right,
              lessThanOrEqualTo(tester.getRect(list).right));
        }

        // Lo que no está a la vista, abierto.
        for (final line in const [
          'agent-today-rest',
          'agent-today-past',
          'agent-today-returns',
        ]) {
          final finder = find.byKey(ValueKey(line));
          await tester.scrollUntilVisible(finder, 120,
              scrollable: find
                  .descendant(of: list, matching: find.byType(Scrollable))
                  .first);
          await bar.tap(tester, finder);
        }
        await look(tester, 'abierta-$name');

        for (final id in const ['benito', 'claude', 'aurora']) {
          await bar.tap(tester, find.byKey(ValueKey('today-team-$id')));
          await look(tester, '$id-$name');
        }
        await bar.tap(tester, find.byKey(const ValueKey('today-team-aurora')));

        // A quién pasársela, y varias elegidas.
        await bar.tap(tester, find.byType(TodayHolderButton).first);
        await look(tester, 'pasar-$name');
        await bar.tap(tester, find.byType(TodayHolderButton).first);
        await tester.longPress(find
            .descendant(of: list, matching: find.byType(TodayHolderButton))
            .first);
        await tester.pumpAndSettle();
        await look(tester, 'elegidas-$name');
      });
    }
  }
}

class _DayFit extends TodayDayFitService {
  @override
  Future<WorkshopDayFit?> load() async => WorkshopDayFit.fromMap({
        'closes_at': todayAt(0, 23, 55),
        'chances': [85, 15, 5],
        'next_day': todayAt(1, 12).split('T').first,
      });
}
