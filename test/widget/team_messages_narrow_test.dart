import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';
import 'package:vinabike_erp/shared/widgets/quick_team_messages_panel.dart';

import '../support/cut_text.dart';
import '../support/fake_team_chat.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';
import '../support/silent_realtime.dart';

/// Los mensajes del equipo en un teléfono angosto y con letra grande: lo que dice
/// la app se lee entero. Todo inventado.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });
  tearDown(TeamStage.reset);

  const narrow = Size(360, 780);
  String ago(Duration time) =>
      DateTime.now().toUtc().subtract(time).toIso8601String();

  /// A esa hora del taller, tantos días después.
  String shopAt(int days, int hour, int minute) {
    final today = shopTime(DateTime.now());
    return shopClockToUtc(
            today.year, today.month, today.day + days, hour, minute)
        .toIso8601String();
  }

  final team = [
    {
      'user_id': 'aurora',
      'name': 'Aurora',
      'rings': 'now',
      'phone': 'S23 Ultra',
    },
    {
      'user_id': 'benito',
      'name': 'Benito',
      'here': true,
      'rings': 'now',
      'phone': 'iPhone',
    },
    {
      'user_id': 'camila',
      'name': 'Camila',
      'out': true,
      'rings': 'opening',
      'rings_at': shopAt(1, 10, 30),
      'phone': 'Honor',
    },
  ];

  void large(WidgetTester tester) {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  for (final brightness in Brightness.values) {
    testWidgets('la lista del equipo, en ${brightness.name}', (tester) async {
      large(tester);
      final stage = TeamStage(people: team, rows: {
        'benito': {
          'chat_id': 'chat',
          'asks_me': [
            {
              'id': 'm1',
              'chat_id': 'chat',
              'at': shopAt(-1, 17, 43),
              'on_it_at': ago(const Duration(minutes: 5)),
              'words': '¿Quedó lista la verde?',
            }
          ],
        },
      });
      tester.view
        ..physicalSize = narrow * 2
        ..devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await TeamPeople.shared.refresh();
      await tester.pumpWidget(
          stage.app(const QuickTeamMessagesPanel(), brightness: brightness));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.text('Lo estás viendo · espera desde ayer 17:43'),
          findsOneWidget);
      expect(find.text('Fuera del taller · le suena mañana a las 10:30'),
          findsOneWidget);
      expect(cutTexts(), isEmpty);
      expect(tester.takeException(), isNull);
      await captureFrame('equipo-angosto-lista-${brightness.name}');
    });

    testWidgets('el chat con un compañero, en ${brightness.name}',
        (tester) async {
      large(tester);
      final stage = TeamStage(me: 'benito', people: team);
      stage
        ..messages = [
          stageMessage(
            'm1',
            'aurora',
            '¿Quedó lista? Hay que pedirle dos cámaras.',
            stage: stage,
            ago: const Duration(minutes: 9),
            metadata: const {
              'about': {
                'kind': 'workshopJob',
                'id': TeamStage.crown,
                'label': 'Crown verde',
              }
            },
          ),
          stageMessage('m2', 'benito', 'La veo al tiro',
              stage: stage, ago: const Duration(minutes: 2)),
        ]
        ..sent = [
          {'id': 'm2', 'waits': true},
        ]
        ..questions = [
          {
            'id': 'm1',
            'chat_id': 'chat',
            'at': ago(const Duration(minutes: 9)),
            'words': '¿Quedó lista? Hay que pedirle dos cámaras.',
          }
        ]
        ..needs = [
          {
            'id': 'n1',
            'message_id': 'm1',
            'job_id': TeamStage.crown,
            'name': 'CAMARA ARO 20 X 1.95 INVENTADA',
            'quantity': 2,
            'step': 'coming',
            'on': shopAt(-3, 12, 0).substring(0, 10),
            'by': 'benito',
          }
        ];
      await stage.pumpChat(tester, size: narrow, brightness: brightness);
      expect(find.text('Lo reviso'), findsOneWidget);
      expect(find.text('Estoy atendiendo'), findsOneWidget);
      expect(find.textContaining('En camino · debía llegar'), findsOneWidget);
      await tester.enterText(
          find.byKey(const ValueKey('chat-message-composer')), '¿Cuál?');
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byKey(const ValueKey('team-waits-switch')), findsOneWidget);
      expect(cutTexts(), isEmpty);
      expect(tester.takeException(), isNull);
      await captureFrame('equipo-angosto-chat-${brightness.name}');
    });
  }
}
