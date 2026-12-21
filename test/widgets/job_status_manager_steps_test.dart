import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_phase_panel.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_phase_track.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_anchored_popover.dart';

import '../support/job_phase_fixtures.dart';

class _Statuses extends Fake with ChangeNotifier implements JobStatusService {
  @override
  final statuses = [
    JobStatusCustom(
      id: 'status-DIAGNOSTICO',
      tenantId: 't',
      name: 'Diagnóstico',
      code: 'DIAGNOSTICO',
      stage: JobStage.reception,
    ),
  ];

  @override
  JobStatusCustom? getStatusById(String? id) =>
      id == statuses.single.id ? statuses.single : null;
}

Future<void> _open(
  WidgetTester tester, {
  required bool compact,
  List<JobStepCode>? actions,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = compact ? const Size(320, 430) : const Size(1200, 550);
  addTearDown(tester.view.reset);
  final service = _Statuses();
  addTearDown(service.dispose);
  final read = jobPhaseRead([waitingJson()]);
  final plan = read.plans.values.single;
  final board = JobPhaseBoard.fromPlan(plan, targets: read.targets);
  Widget menu(BuildContext context) => JobStatusManager(
        job: MechanicJob(
          id: plan.jobId,
          tenantId: 't',
          customerId: 'c',
          bikeId: 'b',
          statusId: plan.statusId,
        ),
        jobStatusService: service,
        asPopover: !compact,
        onStatusSelected: (_, __) async => fail('No se debe cambiar el estado'),
        jobSteps: actions == null
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LayoutBuilder(
                    builder: (_, size) => JobPhaseSummary(
                      board: board,
                      width: size.maxWidth,
                    ),
                  ),
                  JobPhasePanel(
                    board: board,
                    touch: compact,
                    onAction: (action, _) {
                      actions.add(action.step);
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
      );
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.pacific,
      brightness: compact ? Brightness.dark : Brightness.light,
    ),
    home: Scaffold(
      body: Center(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => compact
                ? showDialog<void>(context: context, builder: menu)
                : showVbAnchoredPopover<void>(
                    anchorContext: context, builder: menu),
            child: const Text('Abrir estado'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Abrir estado'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sin pasos aportados se conserva el menú de la ficha y el chat',
      (tester) async {
    await _open(tester, compact: false);
    expect(find.text('Pasos del trabajo'), findsNothing);
    expect(find.text('Diagnóstico'), findsOneWidget);
  });

  for (final compact in [false, true]) {
    testWidgets(
        'se entra por pulsación, se vuelve y se puede reenviar en el mismo menú '
        '(${compact ? 'teléfono oscuro' : 'escritorio'})', (tester) async {
      final actions = <JobStepCode>[];
      await _open(tester, compact: compact, actions: actions);
      final entry = find.text('Pasos del trabajo');
      final list = find.byKey(const ValueKey('workshop-status-phase-list'));
      final menuRoute = ModalRoute.of(tester.element(entry));
      if (!compact) {
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(entry));
        await tester.pump(const Duration(seconds: 1));
        await mouse.removePointer();
      }
      expect(list, findsOneWidget);
      expect(find.byType(JobPhasePanel), findsNothing);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(list, findsNothing);
      expect(find.byType(JobPhaseSummary), findsOneWidget);
      final panel = find.byType(JobPhasePanel);
      expect(ModalRoute.of(tester.element(panel)), same(menuRoute));
      expect(tester.getSize(panel).width, compact ? 304 : JobPhasePanel.width);
      final back = find.text('Volver a estados');
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(list, findsOneWidget);
      expect(actions, isEmpty);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      final resend =
          find.byKey(const ValueKey('job-phase-action-resend_quote'));
      await tester.ensureVisible(resend);
      await tester.pumpAndSettle();
      expect(back.hitTestable(), findsOneWidget);
      await tester.tap(resend);
      await tester.pumpAndSettle();
      expect(actions, [JobStepCode.resendQuote]);
      expect(find.byType(JobStatusManager), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
