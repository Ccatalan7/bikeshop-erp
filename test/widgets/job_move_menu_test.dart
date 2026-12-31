import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase_facts.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart'
    show JobStatusChange;
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_move_questions.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_manager.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_phase_list.dart';
import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_anchored_popover.dart';

import '../support/fake_change_history_service.dart';

class _Statuses extends Fake with ChangeNotifier implements JobStatusService {
  @override
  final statuses = [
    for (final (code, label, stage) in [
      ('PENDIENTE', 'Pendiente', JobStage.reception),
      ('ESPERANDO_APROBACION', 'Esperando aprobación', JobStage.withCustomer),
      ('EN_CURSO', 'En curso', JobStage.workshop),
      ('FINALIZADO', 'Terminado', JobStage.readyForPickup),
      ('ENTREGADO', 'Entregado', JobStage.closed),
      ('CANCELADO', 'Cancelado', JobStage.closed),
    ])
      JobStatusCustom(
          id: code, tenantId: 't', name: label, code: code, stage: stage),
  ];

  @override
  JobStatusCustom? getStatusById(String? id) =>
      statuses.where((s) => s.id == id).firstOrNull;

  @override
  JobStageRulesMode get stageRulesMode => JobStageRulesMode.on;
}

Future<List<String>> _open(WidgetTester tester, JobNextPlan plan,
    {bool phone = false,
    bool prompt = false,
    bool withoutRead = false,
    ValueChanged<JobStatusChange>? onUndoMove,
    RecordChange? movedAlone,
    ValueChanged<RecordChange>? onMovedAlone,
    String? jobBikeId}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = phone ? const Size(360, 720) : const Size(1280, 900);
  addTearDown(tester.view.reset);
  final service = _Statuses();
  addTearDown(service.dispose);
  JobNextStepService.shared.debugApply(JobNextStepsRead(
      mode: JobNextStepMode.on, plans: {if (!withoutRead) plan.jobId: plan}));
  addTearDown(JobNextStepService.shared.clear);
  final picked = <String>[];
  Widget menu(BuildContext context) => JobStatusManager(
        job: MechanicJob(
            id: plan.jobId,
            jobNumber: 'PG-00001',
            tenantId: 't',
            customerId: 'c',
            statusId: plan.statusId),
        jobStatusService: service,
        asPopover: !phone,
        jobSteps: const Text('Detalle de los pasos'),
        onStatusSelected: (_, __) async => fail('No usar el recorrido antiguo'),
        onPlannedStatusSelected: (s, presenter) async {
          if (prompt) {
            final answers = await presenter((finish) => JobMoveQuestions(
                plan: plan,
                targetCode: s.code,
                targetName: s.name,
                onDone: finish));
            if (answers == null) return false;
            picked.add('${answers.approval}/${answers.payment}');
          }
          picked.add(s.code);
          return true;
        },
        onPlannedAction: (o, _) async {
          picked.add(o.step.code);
          return true;
        },
        onUndoMove: onUndoMove,
        movedAlone: movedAlone,
        onMovedAlone: onMovedAlone,
        jobBikeId: jobBikeId,
      );
  await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific,
          brightness: phone ? Brightness.dark : Brightness.light),
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                    onPressed: () => phone
                        ? showDialog<void>(context: context, builder: menu)
                        : showVbAnchoredPopover<void>(
                            anchorContext: context, builder: menu),
                    child: const Text('Abrir'),
                  )))));
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
  return picked;
}

const _finish = JobStepOption(
    step: JobStepCode.finish,
    targetStatusId: 'FINALIZADO',
    targetCode: 'FINALIZADO');

const _undoRow = ValueKey('job-move-undo');

/// Recién entregado, y la base todavía acepta deshacerlo.
JobNextPlan _delivered(
        {String statusId = 'ENTREGADO',
        Map<String, String> bikes = const {},
        Duration left = const Duration(minutes: 9),
        List<JobUndoReturn> returns = const []}) =>
    JobNextPlan(
        jobId: 'j',
        statusId: statusId,
        statusCode: statusId,
        steps: const [JobStepOption(step: JobStepCode.collect)],
        hasMovePlan: true,
        total: 13200,
        balance: 13200,
        missing: const [JobMissing('balance', amount: 13200)],
        undo: JobMoveUndo(
            transitionId: 'fila-9',
            statusId: 'EN_CURSO',
            until: DateTime.now().add(left),
            bikes: bikes,
            returns: returns));

void main() {
  testWidgets(
      'dice que el estado lo puso Claude, con la frase, y abre su ficha',
      (tester) async {
    final change = changesFrom([
      changeMap('status', DateTime.now(),
          before: 'Esperando aprobación',
          after: 'En curso',
          quote: 'sí, dale nomás',
          actor: claudeReadTheChat),
    ]).single;
    final opened = <RecordChange>[];
    await _open(tester, _delivered(left: const Duration(minutes: -1)),
        movedAlone: change, onMovedAlone: opened.add);

    const row = ValueKey('job-moved-alone');
    expect(find.byKey(row), findsOneWidget);
    expect(find.textContaining('Claude · hoy'), findsOneWidget);
    expect(find.text('«sí, dale nomás»'), findsOneWidget);
    await tester.tap(find.byKey(row));
    await tester.pumpAndSettle();
    expect(opened, [change]);
    expect(find.byKey(row), findsNothing, reason: 'el menú se cierra');
  });

  testWidgets('si lo movió una persona, el menú no dice nada', (tester) async {
    await _open(tester, _delivered(left: const Duration(minutes: -1)));
    expect(find.byKey(const ValueKey('job-moved-alone')), findsNothing);
  });

  for (final phone in [false, true]) {
    testWidgets(
        'Deshacer va primero, con lo que vuelve, y pide lo mismo que la franja · ${phone ? 'teléfono' : 'escritorio'}',
        (tester) async {
      final undone = <JobStatusChange>[];
      final picked = await _open(
          tester,
          _delivered(returns: const [
            JobUndoReturn.invoiceToDraft,
            JobUndoReturn.approval
          ]),
          phone: phone,
          onUndoMove: undone.add);
      final row = find.byKey(_undoRow);
      Finder inRow(String text) =>
          find.descendant(of: row, matching: find.text(text));
      expect(inRow('Deshacer'), findsOneWidget);
      expect(inRow('En curso'), findsOneWidget);
      expect(inRow('Factura a borrador · Quita aprobación'), findsOneWidget);
      expect(tester.getTopLeft(row).dy,
          lessThan(tester.getTopLeft(find.text(r'$13.200 por cobrar')).dy));
      expect(tester.getSize(row).height, greaterThanOrEqualTo(phone ? 48 : 38));
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(JobStatusManager), findsNothing);
      expect(picked, isEmpty);
      final change = undone.single;
      expect(change.canUndo, isTrue);
      expect(change.transitionId, 'fila-9');
      expect(change.fromStatusId, 'EN_CURSO');
      expect(change.usedAnswers, isTrue);
    });
  }

  test('Toda pantalla que abre el menú ofrece Deshacer', () {
    final openers = <String, bool>{};
    for (final file in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      if (file.path.endsWith('job_status_manager.dart')) continue;
      final source = file.readAsStringSync();
      for (var at = source.indexOf('JobStatusManager(');
          at >= 0;
          at = source.indexOf('JobStatusManager(', at + 1)) {
        // Hasta que cierra el paréntesis de esa llamada.
        var depth = 0;
        var end = source.indexOf('(', at);
        do {
          if (source[end] == '(') depth++;
          if (source[end] == ')') depth--;
          end++;
        } while (depth > 0);
        openers['${file.path}:$at'] =
            source.substring(at, end).contains('onUndoMove:');
      }
    }
    expect(openers, hasLength(greaterThanOrEqualTo(5)));
    expect([
      for (final entry in openers.entries)
        if (!entry.value) entry.key
    ], isEmpty);
  });

  testWidgets('Deshacer no se ofrece vencido ni donde nadie lo hace',
      (tester) async {
    await _open(tester, _delivered(left: const Duration(seconds: -1)),
        onUndoMove: (_) {});
    expect(find.byType(JobStatusManager), findsOneWidget);
    expect(find.byKey(_undoRow), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, _delivered());
    expect(find.byType(JobStatusManager), findsOneWidget);
    expect(find.byKey(_undoRow), findsNothing);
  });

  testWidgets('Si se movió una sola bici, dice a qué estado vuelve ella',
      (tester) async {
    // El trabajo sigue en curso y la bici adelantada vuelve a Pendiente.
    final plan =
        _delivered(statusId: 'EN_CURSO', bikes: const {'b1': 'PENDIENTE'});
    final undone = <JobStatusChange>[];
    await _open(tester, plan, onUndoMove: undone.add);
    expect(
        find.descendant(
            of: find.byKey(_undoRow), matching: find.text('Pendiente')),
        findsOneWidget);
    await tester.tap(find.byKey(_undoRow));
    await tester.pumpAndSettle();
    expect(undone.single.fromStatusId, 'EN_CURSO');
    expect(undone.single.canUndo, isTrue);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, plan, onUndoMove: undone.add, jobBikeId: 'b1');
    expect(find.byKey(_undoRow), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, plan, onUndoMove: undone.add, jobBikeId: 'b2');
    expect(find.byKey(_undoRow), findsNothing);
  });

  testWidgets('Sin lectura el menú no antepone una pregunta al cambio directo',
      (tester) async {
    final picked = await _open(
        tester,
        const JobNextPlan(
            jobId: 'j',
            statusId: 'EN_CURSO',
            statusCode: 'EN_CURSO',
            steps: []),
        withoutRead: true);
    final cancel = find.text('Cancelado');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(picked, ['CANCELADO']);
    expect(find.byType(JobStatusManager), findsNothing);
  });
  testWidgets('En el menú del teléfono el teclado deja visible el motivo',
      (tester) async {
    final picked = await _open(
        tester,
        const JobNextPlan(
          jobId: 'j',
          statusId: 'EN_CURSO',
          statusCode: 'EN_CURSO',
          steps: [_finish],
          hasMovePlan: true,
          missing: [JobMissing('warranty')],
          warrantyEligibility: 'unknown',
        ),
        phone: true,
        prompt: true);
    final target =
        find.byKey(const ValueKey('workshop-status-option-FINALIZADO'));
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cubierta'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(TextField)).dy,
        lessThanOrEqualTo(420));
    await tester.enterText(find.byType(TextField), 'Revisión');
    await tester.pump();
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    expect(picked, isEmpty);
  });
  for (final phone in [false, true]) {
    testWidgets(
        'Dos preguntas sustituyen la lista en su misma ruta · ${phone ? 'teléfono' : 'escritorio'}',
        (tester) async {
      final picked = await _open(
          tester,
          const JobNextPlan(
              jobId: 'j',
              statusId: 'EN_CURSO',
              statusCode: 'EN_CURSO',
              steps: [_finish],
              hasMovePlan: true,
              total: 18000,
              balance: 18000,
              needsApproval: true,
              missing: [JobMissing('approval', amount: 18000)]),
          phone: phone,
          prompt: true);
      final target = find.text('Entregado');
      final route = ModalRoute.of(tester.element(target));
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.byType(JobStatusPhaseList), findsNothing);
      expect(find.text('1 de 2'), findsOneWidget);
      expect(
          ModalRoute.of(tester.element(find.text('En persona'))), same(route));
      await tester.tap(find.text('En persona'));
      await tester.pumpAndSettle();
      expect(picked, isEmpty);
      expect(ModalRoute.of(tester.element(find.text('Entregar sin cobrar'))),
          same(route));
      await tester.tap(find.text('Entregar sin cobrar'));
      await tester.pumpAndSettle();
      expect(picked, ['in_person/later', 'ENTREGADO']);
      expect(find.byType(JobStatusManager), findsNothing);
    });
    testWidgets(
        'La fase siguiente se abre y sus faltas quedan antes de Pasos · ${phone ? 'teléfono oscuro' : 'escritorio'}',
        (tester) async {
      final picked = await _open(
          tester,
          const JobNextPlan(
            jobId: 'j',
            statusId: 'EN_CURSO',
            statusCode: 'EN_CURSO',
            steps: [_finish],
            hasMovePlan: true,
            total: 18000,
            needsApproval: true,
            missing: [
              JobMissing('approval', amount: 18000),
              JobMissing('part', count: 2, id: 'a'),
              JobMissing('part', count: 2, id: 'b')
            ],
          ),
          phone: phone);
      final approval = find.text(r'Falta aprobación · $18.000');
      final parts = find.text('Faltan 2 repuestos');
      expect(parts, findsOneWidget);
      expect(tester.getTopLeft(approval).dy,
          lessThan(tester.getTopLeft(parts).dy));
      expect(tester.getTopLeft(parts).dy,
          lessThan(tester.getTopLeft(find.text('Pasos del trabajo')).dy));
      expect(find.text('Terminado'), findsOneWidget);
      expect(find.text('En curso'), findsNothing);
      expect(
          find.descendant(
              of: find
                  .byKey(const ValueKey('workshop-status-option-FINALIZADO')),
              matching: find.byIcon(Icons.arrow_forward_rounded)),
          findsOneWidget);
      expect(
          find.descendant(
              of: find
                  .byKey(const ValueKey('workshop-status-option-FINALIZADO')),
              matching: find.text('Falta aprobación')),
          findsOneWidget);
      if (phone) {
        expect(
            tester
                .getSize(find.byKey(const ValueKey('job-plan-approve')))
                .height,
            greaterThanOrEqualTo(48));
      }
      await tester.tap(find.text('Registrar'));
      await tester.pumpAndSettle();
      expect(picked, ['approve']);
      expect(find.byType(JobStatusManager), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'Los efectos se anticipan y el menú no pregunta el motivo por segunda vez',
      (tester) async {
    final picked = await _open(
        tester,
        const JobNextPlan(
          jobId: 'j',
          statusId: 'FINALIZADO',
          statusCode: 'FINALIZADO',
          steps: [
            JobStepOption(
                step: JobStepCode.deliver, targetStatusId: 'ENTREGADO')
          ],
          hasMovePlan: true,
          total: 21000,
          balance: 21000,
          missing: [JobMissing('balance', amount: 21000)],
          facts: JobPhaseFacts(
              invoice: JobPhaseInvoice(status: 'confirmed', total: 21000)),
        ));
    expect(find.text(r'Cobra $21.000'), findsOneWidget);
    expect(find.text('Anula factura'), findsOneWidget);
    await tester.tap(find.text('Taller'));
    await tester.pumpAndSettle();
    expect(find.text('Factura a borrador'), findsOneWidget);
    await tester.tap(find.text('En curso'));
    await tester.pumpAndSettle();
    expect(picked, ['EN_CURSO']);
  });

  testWidgets(
      'Sólo cotiza ofrece las salidas de la oferta y conserva sus documentos',
      (tester) async {
    final picked = await _open(
        tester,
        const JobNextPlan(
            jobId: 'j',
            hasMovePlan: true,
            steps: [
              JobStepOption(step: JobStepCode.receive),
              JobStepOption(step: JobStepCode.toSale)
            ],
            facts: JobPhaseFacts(
                workflowKind: 'quotation',
                intakeKind: 'none',
                quotationStatus: 'approved')));
    expect(find.byType(JobStatusPhaseList), findsNothing);
    expect(find.text('Pasos del trabajo'), findsOneWidget);
    expect(find.text('Pasar a venta'), findsOneWidget);
    await tester.tap(find.text('Recibir'));
    await tester.pumpAndSettle();
    expect(picked, ['receive']);
  });

  testWidgets(
      'Una entrega pendiente conserva el cobro y no promete aviso sin canal',
      (tester) async {
    final picked = await _open(
        tester,
        const JobNextPlan(
          jobId: 'j',
          statusId: 'ENTREGADO',
          statusCode: 'ENTREGADO',
          notices: true,
          canMessage: false,
          hasMovePlan: true,
          total: 13000,
          balance: 13000,
          steps: [JobStepOption(step: JobStepCode.collect)],
          missing: [JobMissing('balance', amount: 13000)],
        ));
    expect(find.text(r'$13.000 por cobrar'), findsOneWidget);
    expect(find.text('Avisa al cliente'), findsNothing);
    await tester.tap(find.text('Cobrar'));
    await tester.pumpAndSettle();
    expect(picked, ['collect']);
  });
}
