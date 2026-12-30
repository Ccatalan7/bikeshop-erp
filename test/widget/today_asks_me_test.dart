import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/services/team_chats.dart';
import 'package:vinabike_erp/modules/messaging/services/team_desk.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/modules/messaging/widgets/today_asks_me.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/fake_team_chat.dart';
import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// En «Hoy», lo que un compañero preguntó y sigue esperando.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });
  tearDown(TeamStage.reset);

  final list = find.byKey(const ValueKey('today-asks-me'));

  /// A las 17:43 de ayer, en el reloj del taller.
  String yesterday([int minute = 43]) {
    final today = shopTime(DateTime.now());
    return shopClockToUtc(today.year, today.month, today.day - 1, 17, minute)
        .toIso8601String();
  }

  Map<String, dynamic> asked(String id, String chat, String words, String at) =>
      {'id': id, 'chat_id': chat, 'at': at, 'words': words};

  TeamStage stage({bool on = true, bool away = false}) => TeamStage(
        on: on,
        away: away,
        rows: {
          'benito': {
            'chat_id': 'chat',
            'asks_me': [
              asked('b1', 'chat', '¿Cuál de las dos verdes?', yesterday(50)),
            ],
          },
          'camila': {
            'chat_id': 'chat-camila',
            'asks_me': [
              asked('c1', 'chat-camila', '¿Cómo dejo el almuerzo que anota?',
                  yesterday()),
              asked('c2', 'chat-camila', '¿Abro mañana?', yesterday(55)),
            ],
          },
        },
      );

  Future<void> pump(WidgetTester tester, TeamStage team,
      {double width = 394, Brightness brightness = Brightness.light}) async {
    tester.view
      ..physicalSize = Size(width, 420) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await TeamPeople.shared.refresh();
    await TeamChats.shared.lookAtTeam();
    await tester.pumpWidget(team.app(
      ListView(
        padding: const EdgeInsets.all(12),
        children: [TodayAsksMe(touch: width < 600)],
      ),
      brightness: brightness,
    ));
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('una fila por persona, la que más espera primero',
      (tester) async {
    await pump(tester, stage());
    expect(find.text('Camila · 2 por contestar'), findsOneWidget);
    expect(find.text('Benito'), findsOneWidget);
    expect(
        tester.getTopLeft(find.text('Camila · 2 por contestar')).dy <
            tester.getTopLeft(find.text('Benito')).dy,
        isTrue);
    expect(find.text('Espera desde ayer 17:43'), findsOneWidget);
    expect(find.text('¿Cómo dejo el almuerzo que anota?'), findsOneWidget);
    await captureFrame('hoy-por-contestar-cel');

    final toolbar = tester
        .element(find.byType(TodayAsksMe))
        .read<RightToolbarService>()
      ..isTeamChat = (_, {required said}) => said;
    await tester.tap(find.byKey(const ValueKey('today-answer-camila')));
    expect(toolbar.takePendingConversation(ToolbarTool.team)?.conversationId,
        'chat-camila');
    await pump(tester, stage(), brightness: Brightness.dark);
    await captureFrame('hoy-por-contestar-cel-dark');
  });

  testWidgets('sin nada que contestar, o apagado, no ocupa lugar',
      (tester) async {
    await pump(tester, TeamStage());
    expect(list, findsNothing);
    await pump(tester, stage(on: false));
    expect(list, findsNothing);
  });

  testWidgets('con la cuenta de alguien que ya salió, nada de lo suyo',
      (tester) async {
    await pump(tester, stage(away: true), width: 900);
    await tester.pump(const Duration(milliseconds: 200));
    expect(list, findsNothing);
    expect(find.textContaining('almuerzo'), findsNothing);
  });

  testWidgets('mientras no se sabe quién está, tampoco', (tester) async {
    final answer = Completer<Object?>();
    final team = stage();
    TeamDesk.shared = TeamDesk(read: () => answer.future, onPhone: () => false);
    await pump(tester, team, width: 900);
    expect(list, findsNothing);
    answer.complete({'away': false});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('¿Cómo dejo el almuerzo que anota?'), findsOneWidget);
  });
}
