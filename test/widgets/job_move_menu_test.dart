import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase_facts.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_move_questions.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_manager.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_phase_list.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_anchored_popover.dart';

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
    {bool phone = false, bool prompt = false, bool withoutRead = false}) async {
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

void main() {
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
