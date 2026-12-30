import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/shared/services/change_history_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/fake_change_history_service.dart';

void main() {
  final now = DateTime.utc(2026, 12, 29, 20);
  DateTime ago({int days = 0, int minutes = 0}) =>
      now.subtract(Duration(days: days, minutes: minutes));

  late FakeChangeHistoryService service;
  late RightToolbarService toolbar;
  final undone = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    undone.clear();
    toolbar = RightToolbarService();
    service = FakeChangeHistoryService(changes: {
      'job-1': changesFrom([
        changeMap(
          'deadline',
          ago(minutes: 18),
          before: '2026-12-28T20:00:00+00:00',
          after: '2026-12-30T20:00:00+00:00',
          quote: '¿me la puede tener para el miércoles?',
          chat: 'chat-1',
          undoId: 'chat_action:1',
          actor: claudeReadTheChat,
        ),
        changeMap(
          'priority',
          ago(days: 1),
          before: 'ALTA',
          after: 'NORMAL',
          actor: personActor('Vera Ejemplo', there: ['Beto']),
        ),
        changeMap(
          'approval',
          ago(days: 20),
          what: 'quote',
          amount: 60000,
          actor: customerButton,
          then: [
            {
              'aspect': 'status',
              'what': 'approve',
              'before': 'Esperando aprobación',
              'after': 'En curso',
            },
          ],
        ),
        changeMap(
          'deadline',
          ago(days: 22),
          after: '2026-12-28T20:00:00+00:00',
          actor: personActor('Vera Ejemplo'),
        ),
        changeMap('created', ago(days: 25), actor: personActor('Vera Ejemplo')),
      ]),
      'job-2': changesFrom([
        changeMap('notes', ago(minutes: 30),
            after: 'Avisar antes', actor: personActor('Beto', mine: true)),
        changeMap('created', ago(minutes: 60)),
      ]),
    });
  });

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1200, 900),
    Brightness brightness = Brightness.light,
    Widget? body,
    Object? version,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<RightToolbarService>.value(
        value: toolbar,
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: Scaffold(
            body: ChangeMarksScope(
              kind: ChangeKind.job,
              ids: const ['job-1', 'job-2'],
              version: version,
              service: service,
              clock: () => now,
              onUndone: undone.add,
              child: body ??
                  const Padding(
                    padding: EdgeInsets.all(40),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ChangeMark(recordId: 'job-1', slot: 'deadline'),
                        SizedBox(height: 60),
                        ChangeMark(recordId: 'job-1', slot: 'priority'),
                        SizedBox(height: 60),
                        ChangeMark(recordId: 'job-1', slot: 'status'),
                        SizedBox(height: 60),
                        ChangeMark(
                          recordId: 'job-1',
                          slot: 'last',
                          showWhat: true,
                        ),
                        SizedBox(height: 60),
                        ChangeMark(
                          recordId: 'job-2',
                          slot: 'priority',
                          fallback: Text('sin cambios'),
                        ),
                        ChangeMark(recordId: 'job-2', slot: 'created'),
                        ChangeMark(recordId: 'job-2', slot: 'notes'),
                      ],
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('una consulta para toda la lista, y cada dato con su firma',
      (tester) async {
    await show(tester);
    expect(service.asked, [
      {'job-1', 'job-2'},
    ]);
    expect(find.text('16:42'), findsOneWidget);
    expect(find.text('IA'), findsNWidgets(2));
    expect(find.byIcon(Icons.desktop_windows_outlined), findsOneWidget,
        reason: 'la cuenta de alguien que no estaba: ninguna letra');
    expect(find.text('ayer 17:00'), findsOneWidget);
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget,
        reason: 'el estado se movió solo');
    expect(find.text('16:42 · Plazo'), findsOneWidget);
    expect(find.text('sin cambios'), findsOneWidget,
        reason: 'lo que nunca cambió no lleva marca');
    // Lo que no se sabe quién hizo, y lo que hizo quien mira, no se marcan.
    expect(find.text('16:00'), findsNothing);
    expect(find.text('16:30'), findsNothing);
    expect(find.byType(ChangeSign), findsNWidgets(4));
    expect(
      find.bySemanticsLabel('Plazo de entrega, Claude, hoy 16:42'),
      findsNWidgets(2),
    );
  });

  testWidgets('se toca y dice qué era, qué quedó, la frase y lo anterior',
      (tester) async {
    await show(tester);
    await tester.tap(find.text('16:42'));
    await tester.pumpAndSettle();

    expect(find.text('Claude'), findsOneWidget);
    expect(find.text('Leyó el chat'), findsOneWidget);
    expect(find.text('Plazo de entrega'), findsOneWidget);
    expect(
        find.textContaining('mié 30 dic', findRichText: true), findsOneWidget);
    expect(
        find.text('«¿me la puede tener para el miércoles?»'), findsOneWidget);
    expect(find.text('Plazo de entrega: lun 28 dic'), findsNothing,
        reason: 'lo de antes está en la historia');
    expect(find.textContaining('→', findRichText: true), findsNothing);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    expect(find.textContaining('Prioridad'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing,
        reason: 'en el computador va pegada a la marca');

    await tester.tap(find.text('Toda la historia'));
    await tester.pumpAndSettle();
    expect(find.text('Historia'), findsOneWidget);
    expect(find.text('Hoy'), findsOneWidget);
    expect(find.text('Ayer'), findsOneWidget);
    expect(find.text('mié 9 dic'), findsOneWidget);
    expect(
      find.text('Cuenta de Vera · en el taller estaba Beto'),
      findsOneWidget,
    );
    expect(find.text('Con el botón · pasó a En curso'), findsOneWidget);
  });

  testWidgets('de un texto dice también lo que decía antes', (tester) async {
    const was = 'Cadena estirada, pastillas gastadas y el cambio desregulado';
    const text = 'Cadena, piñón y platos gastados: conviene cambiar los tres';
    service = FakeChangeHistoryService(changes: {
      'job-1': changesFrom([
        changeMap('diagnosis', ago(minutes: 18),
            before: was, after: '$text juntos', actor: personActor('Beto')),
      ]),
    });
    await show(
      tester,
      body: const Align(
        alignment: Alignment.topLeft,
        child: ChangeMark(recordId: 'job-1', slot: 'diagnosis'),
      ),
    );
    await tester.tap(find.byType(ChangeMark));
    await tester.pumpAndSettle();
    expect(find.text('$text juntos'), findsOneWidget);
    expect(find.text('Antes: $was'), findsOneWidget);
  });

  testWidgets('en el teléfono sube desde abajo', (tester) async {
    await show(tester, size: const Size(412, 892));
    await tester.tap(find.text('ayer 17:00'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Cuenta de Vera'), findsOneWidget);
    expect(find.text('En el taller estaba Beto'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
    expect(find.text('Ver chat'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('«Deshacer» vuelve y relee; si alguien lo cambió, lo dice',
      (tester) async {
    await show(tester);
    service.undoEnds = ChangeUndo.changedLater;
    await tester.tap(find.text('16:42'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('Alguien lo cambió después'), findsOneWidget);
    expect(undone, isEmpty);

    service.undoEnds = ChangeUndo.done;
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(service.undone, ['chat_action:1', 'chat_action:1']);
    expect(undone, ['job-1']);
    expect(find.text('Toda la historia'), findsNothing);
    expect(service.asked, hasLength(2), reason: 'las marcas se leen de nuevo');
  });

  testWidgets('sin conexión, «Deshacer» no cierra la ficha', (tester) async {
    await show(tester);
    await tester.tap(find.text('16:42'));
    await tester.pumpAndSettle();
    service.fails = true;
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo deshacer'), findsOneWidget);
    expect(undone, isEmpty);
  });

  testWidgets('«Ver chat» lo abre al lado', (tester) async {
    await show(tester);
    await tester.tap(find.text('16:42'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver chat'));
    await tester.pumpAndSettle();
    expect(toolbar.activeTool, ToolbarTool.messages);
    expect(
      toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
      'chat-1',
    );
  });

  group('una marca chica se toca igual', () {
    final rows = <String>[];

    Widget row() => Align(
          alignment: Alignment.topLeft,
          child: InkWell(
            onTap: () => rows.add('fila'),
            child: SizedBox(
              width: 400,
              height: 120,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 50),
                  Row(
                    children: [
                      const ChangeMark(recordId: 'job-1', slot: 'deadline'),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: () => rows.add('botón'),
                        child: const Text('Botón'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );

    setUp(rows.clear);

    testWidgets('con el dedo, en 48 aunque su fila mida menos', (tester) async {
      await show(tester, body: row());
      final mark = tester.getRect(find.byType(ChangeMark));
      expect(mark.height, lessThan(24));
      await tester.tapAt(mark.center + const Offset(0, 22));
      await tester.pumpAndSettle();
      expect(find.text('Toda la historia'), findsOneWidget);
      expect(rows, isEmpty);
    });

    testWidgets('más lejos es la fila, y encima del botón es el botón',
        (tester) async {
      await show(tester, body: row());
      final mark = tester.getRect(find.byType(ChangeMark));
      await tester.tapAt(mark.center + const Offset(0, 40));
      await tester.tapAt(
        tester.getRect(find.text('Botón')).centerLeft + const Offset(1, 0),
      );
      await tester.pumpAndSettle();
      expect(rows, ['fila', 'botón']);
      expect(find.text('Toda la historia'), findsNothing);
    });

    testWidgets('con mouse se toca justo donde está', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await show(tester, body: row());
      final mark = tester.getRect(find.byType(ChangeMark));
      await tester.tapAt(mark.center + const Offset(0, 22));
      await tester.pumpAndSettle();
      expect(rows, ['fila']);
      await tester.tapAt(mark.center);
      await tester.pumpAndSettle();
      expect(find.text('Toda la historia'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  testWidgets('si no se puede leer, la pantalla sigue igual', (tester) async {
    service.fails = true;
    await show(tester);
    expect(find.text('sin cambios'), findsOneWidget);
    expect(find.text('IA'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se vuelve a leer cuando la cosa cambia', (tester) async {
    await show(tester, version: 1);
    await show(tester, version: 1);
    expect(service.asked, hasLength(1));
    await show(tester, version: 2);
    expect(service.asked, hasLength(2));
  });

  testWidgets('la historia por partes, sin perder nada en el corte',
      (tester) async {
    // Dos cosas de un mismo guardado, y la página corta entre ellas.
    service = FakeChangeHistoryService(changes: {
      'job-1': changesFrom([
        changeMap('notes', ago(minutes: 18), after: 'Avisar antes'),
        changeMap('request', ago(minutes: 40), after: 'Revisar frenos'),
        changeMap('priority', ago(days: 1), after: 'ALTA'),
        changeMap('diagnosis', ago(days: 1), after: 'Cadena estirada'),
        changeMap('work', ago(days: 3), after: 'Cambio de cadena'),
        changeMap('created', ago(days: 25)),
      ]),
    })
      ..pageSize = 3;
    await show(
      tester,
      body: Align(
        alignment: Alignment.topLeft,
        child: ChangeHistoryButton(
          kind: ChangeKind.job,
          recordId: 'job-1',
          title: 'PG-00101',
          service: service,
          clock: () => now,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Historia'));
    await tester.pumpAndSettle();
    expect(find.text('PG-00101'), findsOneWidget);
    expect(find.textContaining('Cadena estirada'), findsNothing);
    await tester.tap(find.text('Anteriores'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cadena estirada'), findsOneWidget);
    expect(find.text('Recibida'), findsNothing);
    await tester.ensureVisible(find.text('Anteriores'));
    await tester.tap(find.text('Anteriores'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cambio de cadena'), findsOneWidget);
    expect(find.text('Recibida'), findsOneWidget);
    expect(find.text('Anteriores'), findsNothing);
  });

  testWidgets('quién estaba en el taller se dice una vez por día',
      (tester) async {
    final handle = tester.ensureSemantics();
    final vera = personActor('Vera Ejemplo', there: ['Beto']);
    service = FakeChangeHistoryService(changes: {
      'job-1': changesFrom([
        changeMap('payment', ago(minutes: 5), what: 'paid', actor: vera),
        changeMap('notice', ago(minutes: 8),
            what: 'ready',
            note: 'whatsapp',
            actor: {'kind': 'system', 'source': 'rule'}),
        changeMap('priority', ago(minutes: 10), after: 'ALTA', actor: vera),
        changeMap('notes', ago(minutes: 20),
            after: 'Avisar antes',
            actor: personActor('Vera Ejemplo', there: ['Beto', 'Rosa'])),
        changeMap('work', ago(minutes: 30), after: 'Cadena', actor: vera),
        changeMap('created', ago(days: 1), actor: vera),
      ]),
    });
    await show(
      tester,
      body: Align(
        alignment: Alignment.topLeft,
        child: ChangeHistoryButton(
          kind: ChangeKind.job,
          recordId: 'job-1',
          service: service,
          clock: () => now,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Historia'));
    await tester.pumpAndSettle();
    // Arriba de hoy, cuando cambia, cuando vuelve a cambiar, y ayer.
    expect(find.text('Cuenta de Vera · en el taller estaba Beto'),
        findsNWidgets(3));
    expect(find.text('Cuenta de Vera · en el taller estaban Beto y Rosa'),
        findsOneWidget);
    // En voz alta cada fila se entiende sola.
    expect(
      find.bySemanticsLabel(RegExp(
          'Cuenta de Vera, Prioridad: Alta, .*en el taller estaba Beto')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('por dónde avisó el proveedor, una vez mientras no cambie',
      (tester) async {
    Map<String, dynamic> supplier(String source) =>
        {'kind': 'supplier', 'source': source};
    service = FakeChangeHistoryService(changes: {
      'job-1': changesFrom([
        changeMap('shipment', ago(days: 1),
            what: 'delivered', actor: supplier('mail')),
        changeMap('shipment', ago(days: 2),
            what: 'shipped', actor: supplier('mail')),
        changeMap('ordered', ago(days: 4),
            what: 'ordered', actor: supplier('portal')),
      ]),
    });
    await show(
      tester,
      body: Align(
        alignment: Alignment.topLeft,
        child: ChangeHistoryButton(
          kind: ChangeKind.order,
          recordId: 'job-1',
          service: service,
          clock: () => now,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Historia'));
    await tester.pumpAndSettle();
    expect(find.text('Avisó por correo'), findsOneWidget);
    expect(find.text('Según su portal'), findsOneWidget);
  });
}
