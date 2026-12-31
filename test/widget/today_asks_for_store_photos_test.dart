import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// «Hoy» dice cuántas fotos faltan en la tienda, en una línea al final que lleva a
/// sacarlas (20261231610000). Todo inventado.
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
    final manual = FakeShopManualService(entries: [], questions: [
      {
        'id': 'planta',
        'area': 'local',
        'title': 'Regar la planta',
        'question': '¿Cada cuánto se riega la planta de la entrada?',
      },
    ]);
    service = FakeAgentTodayService(manual: manual)
      ..isOwner = false
      ..photos = {'left': 3, 'waiting': 50};
    bar = AgentTodayBar(service, manual: manual);
  });

  final line = find.byKey(const ValueKey('agent-today-photos'));
  final manualLine = find.byKey(const ValueKey('agent-today-manual'));

  testWidgets('va al final, sobre lo del manual, y abre la página',
      (tester) async {
    await bar.pump(tester);
    expect(
        find.descendant(
            of: line,
            matching: find.textContaining('Sacar 3 fotos para la tienda',
                findRichText: true)),
        findsOneWidget);
    expect(find.text('50 productos con stock, sin foto'), findsOneWidget);
    expect(
        tester.getTopLeft(line).dy, lessThan(tester.getTopLeft(manualLine).dy));
    await bar.tap(tester, line);
    expect(bar.workspaces.opened, ['/inventory/photos']);
  });

  testWidgets('sin fotos por sacar no dice nada', (tester) async {
    service.photos = null;
    await bar.pump(tester);
    expect(line, findsNothing);
    expect(manualLine, findsOneWidget);
  });

  test('se lee aparte de las filas, y sigue al sacar una', () {
    AgentToday? read(Object? photos) =>
        AgentToday.fromMap({...service.json, 'photos': photos});
    expect(read({'left': 1, 'waiting': 1})!.photos, (left: 1, waiting: 1));
    expect(read({'left': 0, 'waiting': 9})!.photos, isNull);
    expect(read('tres')!.photos, isNull);
    final today = read({'left': 2, 'waiting': 9})!;
    expect(today.without(today.items.first.key).photos, isNotNull);
    expect(today.items.map((item) => item.key),
        read(null)!.items.map((item) => item.key));
  });

  testWidgets('con letra grande en un teléfono nada se corta', (tester) async {
    await bar.pump(tester, size: const Size(360, 780), textScale: 1.3);
    await tester.scrollUntilVisible(line, 200,
        scrollable: find
            .descendant(
                of: find.byKey(const PageStorageKey('agent-today')),
                matching: find.byType(Scrollable))
            .first);
    expect(tester.getSize(line).height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });

  for (final (name, size) in [
    ('telefono', const Size(384, 832)),
    ('computador', const Size(1280, 940)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('captura $name ${brightness.name}', (tester) async {
        await bar.pump(tester, size: size, brightness: brightness);
        await tester.ensureVisible(manualLine);
        await tester.pumpAndSettle();
        await captureFrame('fotos-0-hoy-$name'
            '${brightness == Brightness.dark ? '-oscuro' : ''}');
      });
    }
  }
}
