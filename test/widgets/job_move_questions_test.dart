import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_move.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_move_questions.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_step_cell.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_anchored_popover.dart';

const _job = JobNextPlan(
    jobId: 'job',
    hasMovePlan: true,
    statusCode: 'PENDIENTE',
    total: 15000,
    balance: 15000,
    needsApproval: true,
    steps: [
      JobStepOption(
          step: JobStepCode.deliver,
          targetCode: 'ENTREGADO',
          targetName: 'Entregado',
          targetStatusId: 'x')
    ],
    missing: [
      JobMissing('approval', amount: 15000)
    ]);

void main() {
  test('El chip anuncia el destino y la falta más importante', () {
    final chip = JobTableNext.fromPlan(_job)!;
    expect(chip.label, 'Entregado');
    expect(chip.note, 'Falta aprobación');
    expect(chip.semantics, 'Pasar a Entregado');
  });
  for (final phone in [false, true]) {
    testWidgets(
        'Desde Sigue · ${phone ? "hoja táctil" : "anclado sin modal"} · hasta la última respuesta',
        (tester) async {
      final results = await _mount(tester, phone);
      Future<void> choose(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await choose('Sigue');
      expect(find.byType(Dialog), findsNothing);
      expect(
          find.byType(phone ? BottomSheet : VbPopoverSurface), findsOneWidget);
      final panel = find.byKey(const ValueKey('job-move-questions'));
      final pos = tester.getTopLeft(panel);
      if (phone) {
        expect(tester.getBottomLeft(panel).dy, closeTo(915, 1));
      } else {
        expect(
            pos.dy,
            closeTo(
                tester.getBottomLeft(find.text('Sigue').ancestorButton).dy + 4,
                1));
      }
      expect(
          tester
              .getSize(find.byKey(const ValueKey('job-move-approval-phone')))
              .height,
          phone ? 48 : 38);
      await choose('Por teléfono');
      expect(results, isEmpty);
      expect(tester.getTopLeft(panel), pos);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(results, [null]);
      await choose('Sigue');
      await choose('En persona');
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      await choose('Por WhatsApp');
      await choose('Sólo cobrar');
      expect(results.last?.toJson(),
          {'approval': 'whatsapp_text', 'payment': 'only'});
    });
    final surface = phone ? 'hoja táctil' : 'anclado';
    testWidgets(
        'Garantía fuera de plazo · $surface · motivo en el mismo recuadro',
        (tester) async {
      final results = await _mount(tester, phone,
          plan: _claim('outside_window'),
          target: 'GARANTA',
          action: JobStepCode.evaluate);
      await tester.tap(find.text('Sigue'));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('job-move-questions'));
      final pos = tester.getTopLeft(panel);
      await tester.tap(find.text('Cubierta'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(panel), pos);
      expect(find.text('Motivo'), findsOneWidget);
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).maxLines, 1);
      final next = find.widgetWithIcon(IconButton, Icons.arrow_forward_rounded);
      await tester.enterText(field, '  ');
      await tester.pump();
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      expect(results, isEmpty);
      await tester.enterText(field, '  Revisión acordada  ');
      await tester.pump();
      if (phone) {
        await tester.tap(next);
      } else {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }
      await tester.pumpAndSettle();
      expect(results.single?.toJson(), {
        'warranty': 'covered',
        'warranty_reason': 'Revisión acordada',
      });
    });
  }
  testWidgets('El rechazo pide motivo antes del sí. Volver descarta ambos',
      (tester) async {
    final results = await _mount(tester, false,
        plan: _claim('within_window'), target: 'COMENZAR');
    Future<void> press(Finder item) async {
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await press(find.text('Sigue'));
    await press(find.text('No cubierta'));
    await tester.enterText(find.byType(TextField), 'Golpe');
    await tester.pump();
    await press(find.byTooltip('Continuar'));
    expect(find.text('En persona'), findsOneWidget);
    expect(results, isEmpty);
    await press(find.byTooltip('Volver'));
    await press(find.byTooltip('Volver'));
    await press(find.text('Cubierta'));
    expect(results.single?.toJson(), {'warranty': 'covered'});

    await press(find.text('Sigue'));
    await press(find.text('No cubierta'));
    await tester.enterText(find.byType(TextField), 'Desgaste');
    await tester.pump();
    await press(find.byTooltip('Continuar'));
    await press(find.text('En persona'));
    expect(results.last?.toJson(), {
      'warranty': 'not_covered',
      'warranty_reason': 'Desgaste',
      'approval': 'in_person',
    });
  });
}

JobNextPlan _claim(String eligibility) => JobNextPlan(
      jobId: 'warranty',
      statusCode: 'GARANTA',
      steps: const [],
      missing: const [JobMissing('warranty')],
      hasMovePlan: true,
      total: 15000,
      warrantyEligibility: eligibility,
    );

Future<List<JobMoveAnswers?>> _mount(WidgetTester tester, bool phone,
    {JobNextPlan plan = _job,
    String target = 'ENTREGADO',
    JobStepCode? action}) async {
  final results = <JobMoveAnswers?>[];
  tester.view
    ..physicalSize = phone ? const Size(412, 915) : const Size(1320, 840)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific,
          brightness: phone ? Brightness.dark : Brightness.light),
      home: Scaffold(
          body: Padding(
              padding: const EdgeInsets.only(left: 32, top: 112),
              child: SizedBox(
                  width: 115,
                  height: 48,
                  child: Builder(
                      builder: (anchor) => TextButton(
                          child: const Text('Sigue'),
                          onPressed: () async {
                            results.add(await presentJobMove(
                                anchor,
                                (finish) => JobMoveQuestions(
                                    onDone: finish,
                                    plan: plan,
                                    action: action,
                                    targetCode: target,
                                    targetName: target),
                                anchorContext: anchor));
                          })))))));
  return results;
}

extension on Finder {
  Finder get ancestorButton =>
      find.ancestor(of: this, matching: find.byType(TextButton));
}
