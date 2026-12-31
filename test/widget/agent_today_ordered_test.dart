import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_sheet_view.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_parts.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_parts_service.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_job_parts_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';
import '../support/today_jobs_fixture.dart' show todayAt;

/// El taller le dijo al cliente que ya pidió el repuesto (20261231710000): en
/// «Hoy» se confirma en un toque, con el mensaje a la vista (R-376).
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  const key = 'part:n1:buy';
  late FakeAgentTodayService service;
  late _Parts parts;
  late AgentTodayBar bar;

  Map<String, Object?> partRow({required bool heard}) => {
        'key': key,
        'kind': 'part_buy',
        'group': 'first',
        'top': true,
        'job': {'id': 'j1', 'number': 'PG-00101'},
        'customer': {'name': 'Marina'},
        'part': jobPart(
          'n1',
          'NEUMÁTICO ANDINO 29X2.25',
          since: todayAt(-3, 11),
          buy: partBuy(),
          heard: heard
              ? partHeard(
                  on: todayAt(0, 12).split('T').first, at: todayAt(-1, 18, 30))
              : null,
        ),
      };

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(items: [
      partRow(heard: true),
      ...FakeAgentTodayService.defaultItems().take(2),
    ])
      ..byWeight = true
      ..hours = (todayAt(0, 10, 30), todayAt(0, 19));
    parts = _Parts(service, partRow);
    final shared = JobPartsService.shared;
    JobPartsService.shared = JobPartsService(gateway: parts);
    addTearDown(() => JobPartsService.shared = shared);
    bar = AgentTodayBar(service);
  });

  final undo = find.byKey(const ValueKey('agent-today-receipt-undo'));
  Finder says(String text) => find.textContaining(text, findRichText: true);

  for (final (screen, size) in [
    ('telefono', AgentTodayBar.phone),
    ('computador', AgentTodayBar.desktop),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('la fila y su ficha: $screen, ${brightness.name}',
          (tester) async {
        await bar.pump(tester, size: size, brightness: brightness);
        expect(says('Neumático · Marina'), findsWidgets);
        expect(says('por confirmar'), findsWidgets);
        expect(says('sin pedir'), findsNothing);
        expect(says('«Ya hicimos el pedido, llega la próxima semana»'),
            findsOneWidget);
        await captureFrame('pedido-hoy-$screen-${brightness.name}');
        await bar.tap(tester, says('Neumático · Marina').first);
        expect(find.byType(AgentTodaySheetView), findsOneWidget);
        expect(says('Ya hicimos el pedido, llega la próxima semana'),
            findsOneWidget);
        expect(says('Elena'), findsWidgets);
        expect(tester.takeException(), isNull);
        await captureFrame('pedido-ficha-$screen-${brightness.name}');
      });
    }
  }

  testWidgets('desde la fila: un toque lo anota, y se deshace', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await tester.tap(AgentTodayBar.run(key));
    await tester.pumpAndSettle();
    expect(parts.commands, ['apply oido-1']);
    expect(find.byType(SnackBar), findsNothing);
    expect(undo, findsOneWidget);
    await captureFrame('pedido-hoy-confirmado-telefono-light');
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(parts.commands.last, 'undo oido-1');
    expect(says('por confirmar'), findsWidgets);
  });

  testWidgets('desde la ficha: «Todavía no se pide» lo deja por pedir',
      (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await bar.tap(tester, says('Neumático · Marina').first);
    await bar.tap(tester, AgentTodayBar.more);
    await captureFrame('pedido-ficha-opciones-telefono-light');
    await bar.tap(tester, find.text('Todavía no se pide'));
    expect(parts.commands, ['dismiss oido-1']);
    expect(find.text('Todavía no se pide'), findsOneWidget);
    await bar.tap(tester, find.byTooltip('Volver'));
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(parts.commands.last, 'undo oido-1');
    expect(says('por confirmar'), findsWidgets);
  });

  testWidgets('si no se guardó, lo dice y la fila sigue', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    parts.error = StateError('sin conexión');
    await tester.tap(AgentTodayBar.run(key));
    await tester.pumpAndSettle();
    expect(undo, findsNothing);
    expect(find.text('No se guardó'), findsOneWidget);
    expect(says('por confirmar'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('con letra grande no se corta nada', (tester) async {
    await bar.pump(tester, size: const Size(360, 760), textScale: 1.3);
    expect(tester.takeException(), isNull);
    await bar.tap(tester, says('Neumático · Marina').first);
    expect(tester.takeException(), isNull);
    await captureFrame('pedido-ficha-letra-grande');
  });
}

/// Contesta como la base: confirmado, la fila se va; con «todavía no», vuelve a
/// estar por pedir.
class _Parts extends FakeJobPartsGateway {
  _Parts(this.today, this.row);

  final FakeAgentTodayService today;
  final Map<String, Object?> Function({required bool heard}) row;

  @override
  Future<JobPartsRead?> answerHeard(
    String jobId,
    String heardId,
    ChatReviewCommand answer,
  ) async {
    final read = await super.answerHeard(jobId, heardId, answer);
    final others = today.items.where((item) => item['kind'] != 'part_buy');
    today.items = [
      if (answer != ChatReviewCommand.apply)
        row(heard: answer == ChatReviewCommand.undo),
      ...others,
    ];
    return read;
  }

  @override
  Future<JobPartsRead?> decide(
    String partId,
    JobPartDecision decision,
    Map<String, Object?> details,
  ) =>
      throw UnimplementedError();
}
