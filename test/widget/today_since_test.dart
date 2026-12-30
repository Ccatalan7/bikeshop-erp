import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/services/team_desk.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/modules/messaging/services/today_since.dart';
import 'package:vinabike_erp/modules/messaging/widgets/today_since.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_team_chat.dart';
import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// «Desde las 14:10»: lo que pasó mientras esa persona no miraba «Hoy». Todo
/// inventado.
const _box = '5c5c0000-0000-4000-8000-000000000012';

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

  late DateTime now;
  late List<DateTime?> asked;
  late Object? answer;
  late RecordingWorkspaces workspaces;

  final line = find.byKey(const ValueKey('today-since'));

  Map<String, dynamic> happened({Map<String, dynamic> also = const {}}) => {
        'mode': 'on',
        'from': '2026-12-29T17:10:00Z',
        'to': '2026-12-29T21:00:00Z',
        'money': {'amount': 72000, 'sales': 3},
        'finished': [
          {
            'by': 'Benito',
            'bikes': 2,
            'jobs': [
              {'id': TeamStage.crown, 'title': 'Elena · Crown Verde'},
              {'id': TeamStage.trek, 'title': 'Marta · Trek Roja'},
            ],
          },
        ],
        'boxes': [
          {
            'id': '5c5c0000-0000-4000-8000-000000000011',
            'supplier': 'Distribuidora Valle'
          },
          {'id': _box, 'supplier': 'Repuestos Sur', 'missing': 2},
        ],
        'chats': 4,
        'undone': ['Contar la caja'],
        ...also,
      };

  setUp(() {
    // Las 18:00 en el taller.
    now = DateTime.utc(2026, 12, 29, 21);
    asked = [];
    answer = happened();
    TodayLooks.shared = TodayLooks(
      read: (have) async {
        asked.add(have);
        return answer;
      },
      clock: () => now,
    );
  });
  tearDown(() {
    TeamStage.reset();
    TodayLooks.shared = TodayLooks();
  });

  Future<void> pump(
    WidgetTester tester, {
    double width = 394,
    Brightness brightness = Brightness.light,
    TeamStage? team,
  }) async {
    tester.view
      ..physicalSize = Size(width, 460) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final stage = team ?? TeamStage();
    await TeamPeople.shared.refresh();
    workspaces = RecordingWorkspaces();
    addTearDown(workspaces.dispose);
    await tester.pumpWidget(stage.app(
      ChangeNotifierProvider<WorkspaceManager>.value(
        value: workspaces,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [TodaySinceBlock(touch: width < 600, clock: () => now)],
        ),
      ),
      brightness: brightness,
    ));
    await tester.pumpAndSettle();
  }

  for (final (screen, width) in [('computador', 420.0), ('telefono', 394.0)]) {
    for (final brightness in Brightness.values) {
      testWidgets('una línea que se abre: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await pump(tester, width: width, brightness: brightness);
        expect(find.text('Desde las 14:10'), findsOneWidget);
        expect(
            find.text(
                r'$72.000 · 2 bicis listas · 2 cajas · 4 chats · 1 sin hacer'),
            findsOneWidget);
        expect(find.text('Entraron'), findsNothing);
        await captureFrame('desde-cerrado-$name');

        await tester.tap(line);
        await tester.pumpAndSettle();
        for (final text in [
          'Entraron',
          'Benito terminó',
          '2 bicis',
          'Elena · Crown Verde',
          'Marta · Trek Roja',
          'Claude contestó',
          '4 chats',
          'No salió',
          'Contar la caja',
        ]) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        for (final text in [
          r'$72.000 · 3 ventas',
          'Distribuidora Valle · completa',
          'Repuestos Sur · faltan 2',
        ]) {
          expect(find.text(text, findRichText: true), findsOneWidget,
              reason: text);
        }
        expect(tester.takeException(), isNull);
        await captureFrame('desde-abierto-$name');
      });
    }
  }

  testWidgets('tocar una caja, o la única bici, la abre', (tester) async {
    answer = happened(also: {
      'finished': [
        {
          'bikes': 1,
          'jobs': [
            {'id': TeamStage.crown, 'title': 'Elena · Crown Verde'},
          ],
        },
      ],
    });
    await pump(tester);
    await tester.tap(line);
    await tester.pumpAndSettle();
    // No se sabe quién fue: el computador es de todos.
    expect(find.text('Terminadas'), findsOneWidget);
    await tester.tap(find.text('Elena · Crown Verde', findRichText: true));
    await tester.tap(find.text('Repuestos Sur · faltan 2', findRichText: true));
    expect(workspaces.opened,
        ['/taller/pegas/${TeamStage.crown}', '/purchases/$_box']);
  });

  testWidgets('si no pasó nada, si está apagado o si no es su cuenta, no está',
      (tester) async {
    answer = {
      'mode': 'on',
      'from': '2026-12-29T17:10:00Z',
      'to': '2026-12-29T21:00:00Z',
    };
    await pump(tester);
    expect(asked, [null]);
    expect(line, findsNothing);

    TodayLooks.shared = TodayLooks(
        read: (have) async {
          asked.add(have);
          return happened();
        },
        clock: () => now);
    asked.clear();
    await pump(tester, team: TeamStage(on: false));
    expect(line, findsNothing);
    expect(asked, isEmpty, reason: 'apagado no se anota que miró');

    final away = TeamStage(away: true);
    await TeamDesk.shared.refresh();
    await pump(tester, team: away);
    expect(line, findsNothing);
    expect(asked, isEmpty, reason: 'la que mira es otra persona');
  });

  testWidgets('mirar es usar la pantalla, y se dice cada tres minutos',
      (tester) async {
    await pump(tester);
    expect(asked, [null]);
    // Con «Hoy» abierto y nadie delante no se dice nada.
    now = now.add(const Duration(hours: 1));
    await tester.pump(const Duration(hours: 1));
    expect(asked, hasLength(1));
    // Vuelve y mueve el mouse: es otra mirada.
    answer = {
      'mode': 'on',
      'from': '2026-12-29T21:00:00Z',
      'to': '2026-12-29T22:00:00Z',
      'chats': 1,
    };
    await tester.tapAt(const Offset(10, 400));
    await tester.pumpAndSettle();
    expect(asked, [null, DateTime.utc(2026, 12, 29, 21)]);
    expect(find.text('Desde las 18:00'), findsOneWidget);
    expect(find.text('1 chat'), findsOneWidget);
    await tester.tapAt(const Offset(10, 400));
    await tester.pumpAndSettle();
    expect(asked, hasLength(2), reason: 'recién lo dijo');
    // Si la base dice que es lo mismo, queda lo que se veía.
    now = now.add(const Duration(minutes: 4));
    answer = {'mode': 'on', 'same': true};
    await tester.tapAt(const Offset(10, 400));
    await tester.pumpAndSettle();
    expect(asked.last, DateTime.utc(2026, 12, 29, 22));
    expect(find.text('Desde las 18:00'), findsOneWidget);
  });

  testWidgets('si no contesta, no se insiste con cada movimiento',
      (tester) async {
    var tries = 0;
    TodayLooks.shared = TodayLooks(
        read: (have) async {
          tries++;
          throw StateError('sin conexión');
        },
        clock: () => now);
    await pump(tester);
    for (var i = 0; i < 5; i++) {
      await tester.tapAt(const Offset(10, 400));
      await tester.pump();
    }
    expect(tries, 1);
    expect(line, findsNothing);
    now = now.add(const Duration(minutes: 4));
    await tester.tapAt(const Offset(10, 400));
    await tester.pump();
    expect(tries, 2);
  });

  test('desde ayer, y desde el lunes', () {
    final at = shopClockToUtc(2026, 12, 29, 10, 0);
    expect(todaySinceTitle(shopClockToUtc(2026, 12, 28, 18, 40), now: at),
        'Desde ayer 18:40');
    expect(todaySinceTitle(shopClockToUtc(2026, 12, 26, 18, 40), now: at),
        'Desde el sáb 18:40');
  });
}
