import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/deadline_cell.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_step_cell.dart';
import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/fake_change_history_service.dart';
import '../support/frame_capture.dart';

/// Una fila como la de Trabajos, con datos inventados.
typedef _Row = ({
  String id,
  String name,
  String state,
  Color accent,
  int hoursAgo,
  String meta,
  int? dueInDays,
});

void main() {
  setUpAll(prepareFrameCapture);

  final now = DateTime.now();
  DateTime ago(int hours) => now.subtract(Duration(hours: hours));
  const byRule = {'kind': 'system', 'source': 'rule'};

  const rows = <_Row>[
    (
      id: 'a',
      name: 'Ana Ejemplo',
      state: 'Comenzar',
      accent: Color(0xFFEF4B6C),
      hoursAgo: 2,
      meta: 'Aprobado por WhatsApp',
      dueInDays: null
    ),
    (
      id: 'b',
      name: 'Beto Ejemplo',
      state: 'Terminado',
      accent: Color(0xFF7CC61E),
      hoursAgo: 1,
      meta: 'Aprobado en persona',
      dueInDays: null
    ),
    (
      id: 'c',
      name: 'Carla Ejemplo',
      state: 'En curso',
      accent: Color(0xFF3B82F6),
      hoursAgo: 5,
      meta: 'Aprobado en persona',
      dueInDays: 1
    ),
    (
      id: 'd',
      name: 'Dani Ejemplo',
      state: 'Esperando aprobación',
      accent: Color(0xFFF59E0B),
      hoursAgo: 26,
      meta: 'Enviado v1',
      dueInDays: null
    ),
    (
      id: 'e',
      name: 'Elsa Ejemplo',
      state: 'Comenzar',
      accent: Color(0xFFEF4B6C),
      hoursAgo: 3,
      meta: 'Aprobado con el botón',
      dueInDays: 2
    ),
  ];

  final service = FakeChangeHistoryService(changes: {
    // Claude leyó el sí en el chat.
    'a': changesFrom([
      changeMap('status', ago(2),
          before: 'Esperando aprobación',
          after: 'Comenzar',
          quote: 'sí, dale nomás',
          actor: claudeReadTheChat),
    ]),
    // El taller escribió que estaba lista.
    'b': changesFrom([
      changeMap('status', ago(1),
          before: 'En curso',
          after: 'Terminado',
          quote: 'ya está lista tu bici',
          actor: claudeReadTheChat),
    ]),
    // El estado lo movió una persona; el plazo lo tomó Claude del chat.
    'c': changesFrom([
      changeMap('status', ago(5),
          after: 'En curso', actor: personActor('Vera Ejemplo')),
      changeMap('deadline', ago(4),
          after: '2026-12-31T20:00:00Z',
          quote: 'mañana en la tarde',
          actor: claudeReadTheChat),
    ]),
    // Se movió con el presupuesto que mandó una persona.
    'd': changesFrom([
      changeMap('status', ago(26),
          what: 'send_quote',
          after: 'Esperando aprobación',
          actor: {
            ...byRule,
            'cause': personActor('Vera Ejemplo'),
          }),
    ]),
    // El cliente apretó su botón y el estado cambió con eso.
    'e': changesFrom([
      changeMap('status', ago(3),
          what: 'approve',
          after: 'Comenzar',
          actor: {...byRule, 'cause': customerButton}),
      changeMap('deadline', ago(9),
          after: '2027-01-02T20:00:00Z', actor: personActor('Vera Ejemplo')),
    ]),
  });

  Widget table(ThemeData theme, {bool phone = false}) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          body: ChangeMarksScope(
            kind: ChangeKind.job,
            ids: [for (final row in rows) row.id],
            service: service,
            child: Builder(builder: (context) {
              final line = Theme.of(context).colorScheme.outlineVariant;
              return ListView(children: [
                for (final row in rows)
                  Container(
                    height: phone ? 84 : 62,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: line))),
                    child: Row(children: [
                      if (!phone) ...[
                        SizedBox(
                          width: 150,
                          child: Text(row.name,
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w600)),
                        ),
                        SizedBox(
                          width: 110,
                          child: row.dueInDays == null
                              ? const SizedBox.shrink()
                              : DeadlineCell(
                                  job: MechanicJob(
                                    id: row.id,
                                    tenantId: 't',
                                    customerId: 'x',
                                    bikeId: 'y',
                                    arrivalDate: now,
                                    createdAt: now,
                                    updatedAt: now,
                                    deliveryDeadline:
                                        now.add(Duration(days: row.dueInDays!)),
                                  ),
                                  onTap: () {},
                                ),
                        ),
                      ],
                      Expanded(
                        child: JobStatusStepCell(
                          recordId: row.id,
                          guard: JobStepPressGuard(),
                          mobile: phone,
                          label: row.state,
                          accent: row.accent,
                          timestamp: ago(row.hoursAgo),
                          metaText: row.meta,
                          onStatus: (_) {},
                        ),
                      ),
                    ]),
                  ),
              ]);
            }),
          ),
        ),
      );

  Finder cell(int index) => find.byType(JobStatusStepCell).at(index);
  Finder signIn(Finder where) =>
      find.descendant(of: where, matching: find.byType(ChangeSign));

  testWidgets('sólo lo que nadie del taller movió lleva su signo',
      (tester) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(1160, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(table(AppTheme.resolve(
        preset: AppearancePresets.all.first, brightness: Brightness.light)));
    await tester.pumpAndSettle();

    expect(find.descendant(of: cell(0), matching: find.text('IA')),
        findsOneWidget);
    expect(find.descendant(of: cell(1), matching: find.text('IA')),
        findsOneWidget);
    expect(signIn(cell(2)), findsNothing, reason: 'lo movió una persona');
    expect(signIn(cell(3)), findsNothing,
        reason: 'cambió con el presupuesto que mandó una persona');
    expect(
        find.descendant(of: cell(4), matching: find.byIcon(Icons.bolt_rounded)),
        findsOneWidget,
        reason: 'el botón del cliente');
    // El plazo que Claude tomó del chat, y el que puso una persona.
    expect(
        find.descendant(
            of: find.byType(DeadlineCell).at(0), matching: find.text('IA')),
        findsOneWidget);
    expect(signIn(find.byType(DeadlineCell).at(1)), findsNothing);
    // Quien escucha la pantalla también lo sabe.
    expect(find.bySemanticsLabel(RegExp('Estado: Comenzar')), findsNWidgets(2));
    final said = tester
        .getSemantics(find.bySemanticsLabel(RegExp('Estado: Comenzar')).first);
    expect(said.hint, contains('Claude'));
    await captureFrame('marca-en-la-tabla-claro');

    await tester.pumpWidget(table(AppTheme.resolve(
        preset: AppearancePresets.all.first, brightness: Brightness.dark)));
    await tester.pumpAndSettle();
    await captureFrame('marca-en-la-tabla-oscuro');
  });

  testWidgets('en el teléfono sale igual', (tester) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(768, 860);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(table(
        AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: Brightness.light),
        phone: true));
    await tester.pumpAndSettle();
    expect(find.descendant(of: cell(0), matching: find.text('IA')),
        findsOneWidget);
    expect(signIn(cell(2)), findsNothing);
    expect(tester.takeException(), isNull);
    await captureFrame('marca-en-la-tabla-telefono');
  });

  test('sin firma, o con una persona detrás, no se movió solo', () {
    RecordChange change(Map<String, dynamic>? actor) =>
        changesFrom([changeMap('status', now, actor: actor)]).single;
    expect(change(null).alone, isFalse);
    expect(change(personActor('Vera Ejemplo')).alone, isFalse);
    expect(change(customerButton).alone, isFalse);
    expect(change(claudeReadTheChat).alone, isTrue);
    expect(change(byRule).alone, isTrue);
    expect(change({...byRule, 'cause': personActor('Vera Ejemplo')}).alone,
        isFalse);
  });
}
