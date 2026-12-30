import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/services/team_chats.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/modules/messaging/utils/chat_inbox.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/messaging/widgets/team_chat_parts.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/widgets/compact_messages_host.dart';
import 'package:vinabike_erp/shared/widgets/quick_team_messages_panel.dart';
import 'package:vinabike_erp/shared/widgets/toolbar_tool_presentation.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/fake_team_chat.dart';
import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// La bandeja del equipo: una fila por persona, y arriba quien espera.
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
  tearDown(() {
    TeamStage.reset();
    CompactMessagesHost.resetForTest();
  });

  /// Ayer en el reloj del taller, corra a la hora que corra.
  String yesterday() {
    final today = shopTime(DateTime.now());
    return shopClockToUtc(today.year, today.month, today.day - 1, 17, 43)
        .toIso8601String();
  }

  String ago(Duration time) =>
      DateTime.now().toUtc().subtract(time).toIso8601String();

  TeamStage stage({bool on = true}) => TeamStage(on: on, rows: {
        'benito': {
          'chat_id': 'chat',
          'unread': 2,
          'last': {
            'at': ago(const Duration(minutes: 8)),
            'words': 'Ya la dejé en la vitrina',
          },
          'i_ask': [
            {
              'id': 'm1',
              'chat_id': 'chat',
              'mine': true,
              'at': ago(const Duration(minutes: 20)),
              'words': '¿Cuánto le falta a la roja?',
            }
          ],
          'unseen': {'count': 1, 'from': 'Aurora', 'at': ago(Duration.zero)},
        },
        'camila': {
          'chat_id': 'chat-camila',
          'last': {
            'at': yesterday(),
            'words': '¿Cómo dejo el almuerzo que anota Benito?',
          },
          'asks_me': [
            {
              'id': 'c1',
              'chat_id': 'chat-camila',
              'at': yesterday(),
              'words': '¿Cómo dejo el almuerzo que anota Benito?',
            }
          ],
        },
      })
        ..others = [
          Conversation(
            id: 'chat-camila',
            type: 'internal',
            channel: 'internal',
            status: 'active',
            title: 'Camila Inventada',
            updatedAt: DateTime.now(),
            participantIds: const ['aurora', 'camila'],
          ),
          Conversation(
            id: 'grupo',
            type: 'internal',
            channel: 'internal',
            status: 'active',
            title: 'Todo el taller',
            isGroup: true,
            updatedAt: DateTime.now(),
            unreadCount: 1,
            participantIds: const ['aurora', 'benito', 'camila'],
          ),
          Conversation(
            id: 'cliente',
            type: 'support',
            channel: 'whatsapp',
            status: 'active',
            title: 'Una clienta',
            updatedAt: DateTime.now(),
            unreadCount: 3,
            participantIds: const [],
          ),
        ];

  Future<void> pump(
    WidgetTester tester,
    TeamStage team,
    Widget home, {
    Size size = const Size(394, 800),
    Brightness brightness = Brightness.light,
    double letters = 1,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    team.desk = size.width != 394;
    await TeamPeople.shared.refresh();
    await tester.pumpWidget(team.app(home, brightness: brightness));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  testWidgets('quien espera va primero, con su pregunta y su botón',
      (tester) async {
    final team = stage();
    await pump(tester, team, const QuickTeamMessagesPanel());
    final asking = find.byKey(const ValueKey('team-asking-camila'));
    final row = find.byKey(const ValueKey('team-row-benito'));
    expect(asking, findsOneWidget);
    expect(find.textContaining('Te espera desde ayer'), findsOneWidget);
    expect(
        find.text('¿Cómo dejo el almuerzo que anota Benito?'), findsOneWidget);
    expect(tester.getTopLeft(asking).dy, lessThan(tester.getTopLeft(row).dy));
    expect(find.text('Ya la dejé en la vitrina'), findsOneWidget);
    expect(find.text('Sin contestar'), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('2')), findsOneWidget);
    // Uno mismo no sale.
    expect(find.text('Aurora'), findsNothing);
    // El grupo va aparte, y el cliente no es de aquí.
    expect(find.text('Todo el taller'), findsOneWidget);
    expect(find.text('Una clienta'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('team-answer-camila')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<ChatWindow>(find.byType(ChatWindow)).conversation.id,
        'chat-camila');
    await tester.tap(find.byKey(const ValueKey('team-back-to-inbox')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(asking, findsOneWidget);
  });

  testWidgets('si la lista no llega, se pide de nuevo', (tester) async {
    final team = stage()..lost = StateError('sin red');
    await pump(tester, team, const QuickTeamMessagesPanel(),
        size: const Size(360, 700), letters: 1.3);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('No se pudo cargar el equipo'), findsOneWidget);
    expect(tester.takeException(), isNull);
    team.lost = null;
    await tester.tap(find.byKey(const ValueKey('team-inbox-retry')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('No se pudo cargar el equipo'), findsNothing);
    expect(find.byKey(const ValueKey('team-row-benito')), findsOneWidget);
    // Con una lista a la vista, una lectura perdida no la borra.
    team.lost = StateError('sin red');
    await TeamChats.shared.lookAtTeam();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('team-row-benito')), findsOneWidget);
  });

  testWidgets('a quien no se le ha escrito, su chat nace al tocarlo',
      (tester) async {
    final team = TeamStage();
    await pump(tester, team, const QuickTeamMessagesPanel());
    expect(find.text('En el taller · le suena'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('team-row-camila')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(team.chats.created, ['camila']);
    expect(tester.widget<ChatWindow>(find.byType(ChatWindow)).conversation.id,
        'nuevo');
  });

  testWidgets('con la cuenta de quien ya salió: a quién, nunca qué',
      (tester) async {
    final team = TeamStage(
      me: 'camila',
      away: true,
      rows: {
        'benito': {
          'chat_id': 'chat',
          'unread': 2,
          'last': {'at': ago(Duration.zero), 'words': 'Un secreto'},
          'unseen': {'count': 1, 'from': 'Aurora', 'at': ago(Duration.zero)},
        },
      },
    );
    await pump(tester, team, const QuickTeamMessagesPanel(),
        size: const Size(430, 760));
    expect(find.byType(TeamCover), findsOneWidget);
    expect(find.text('Aurora le escribió'), findsOneWidget);
    expect(find.text('En su iPhone'), findsOneWidget);
    expect(find.text('Fuera del taller'), findsOneWidget);
    expect(find.text('Un secreto'), findsNothing);
    await captureFrame('equipo-lista-tapada-pc-light');
  });

  testWidgets('tres pestañas en el teléfono, y cada chat en la suya',
      (tester) async {
    final team = stage();
    CompactMessagesHost.lastTool = ToolbarTool.team;
    await pump(tester, team, const CompactMessagesSurface());
    for (final name in ['team', 'customers', 'suppliers']) {
      expect(
          find.byKey(ValueKey('compact-messages-tab-$name')), findsOneWidget);
    }
    expect(find.byType(QuickTeamMessagesPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
    await captureFrame('equipo-lista-cel-light');
    expect(chatInboxCount(team.chats.conversations, ToolbarTool.team), 1);
    expect(chatInboxCount(team.chats.conversations, ToolbarTool.messages), 3);
    await tester
        .tap(find.byKey(const ValueKey('compact-messages-tab-customers')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Todo el taller'), findsNothing);
  });

  testWidgets('una pregunta leída sigue contando', (tester) async {
    final team = stage()..others = [];
    await TeamPeople.shared.refresh();
    await TeamChats.shared.lookAtTeam();
    expect(chatInboxCount(team.chats.conversations, ToolbarTool.team), 1);
  });

  testWidgets('apagado, las dos pestañas de siempre', (tester) async {
    final team = stage(on: false);
    CompactMessagesHost.lastTool = ToolbarTool.team;
    await pump(tester, team, const CompactMessagesSurface());
    expect(
        find.byKey(const ValueKey('compact-messages-tab-team')), findsNothing);
    expect(find.text('Todo el taller'), findsOneWidget);
    expect(chatInboxCount(team.chats.conversations, ToolbarTool.messages), 4);
    expect(
      resolveVisibleToolbarTools(
        canManageHr: true,
        performanceEnabled: true,
        performancePinned: true,
      ),
      isNot(contains(ToolbarTool.team)),
    );
  });

  test('un enlace a un chat del equipo se abre en su bandeja', () {
    final toolbar = RightToolbarService();
    addTearDown(toolbar.dispose);
    toolbar.isTeamChat = (id, {required said}) => id == 'chat' || said;
    toolbar.openChat('chat');
    expect(toolbar.activeTool, ToolbarTool.team);
    // Sin la lista, manda lo que dice el aviso.
    toolbar.openChatLink('/chat?conversation=otro&counterparty=internal');
    expect(toolbar.activeTool, ToolbarTool.team);
    toolbar.openChatLink('/chat?conversation=otro');
    expect(toolbar.activeTool, ToolbarTool.messages);
  });

  testWidgets('se ve bien en oscuro y en el computador', (tester) async {
    CompactMessagesHost.lastTool = ToolbarTool.team;
    await pump(tester, stage(), const CompactMessagesSurface(),
        brightness: Brightness.dark);
    await captureFrame('equipo-lista-cel-dark');
    for (final (name, brightness) in [
      ('equipo-lista-pc-light', Brightness.light),
      ('equipo-lista-pc-dark', Brightness.dark),
    ]) {
      await pump(tester, stage(), const QuickTeamMessagesPanel(),
          size: const Size(430, 760), brightness: brightness);
      expect(tester.takeException(), isNull);
      await captureFrame(name);
    }
  });
}
