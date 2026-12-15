import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_next_step_bar.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';

// El siguiente paso de un trabajo (flujo del trabajo, bloque 1,
// 20261215003000): la forma en que la app lee el plan de la base y lo que
// muestra el botón. Qué paso sigue lo decide la base
// (`mechanic_job_next_step_codes`, probada en supabase/tests/job_next_step.sql).

Map<String, dynamic> _plan({
  String code = 'DIAGNOSTICO',
  List<Map<String, dynamic>>? steps,
  Object? total = 55000,
  Object? approvedTotal,
}) =>
    {
      'job_id': 'job-1',
      'status_id': 'status-diagnostico',
      'status_code': code,
      'stage': 'recepcion',
      'steps': steps ??
          [
            {
              'code': 'send_quote',
              'target_status_id': 'status-espera',
              'target_code': 'ESPERANDO_APROBACION',
              'target_name': 'Esperando Aprobación',
            },
            {
              'code': 'approve',
              'target_status_id': 'status-comenzar',
              'target_code': 'COMENZAR',
              'target_name': 'COMENZAR',
            },
            {
              'code': 'finish',
              'target_status_id': 'status-terminado',
              'target_code': 'FINALIZADO',
              'target_name': 'Terminado',
            },
          ],
      'needs_approval': true,
      'total': total,
      if (approvedTotal != null) 'approved_total': approvedTotal,
      'balance': 55000,
      'can_message': true,
    };

void main() {
  group('el plan de la base', () {
    test('el primero es el botón y los otros, las salidas', () {
      final plan = JobNextPlan.fromMap(_plan())!;
      expect(plan.primary!.step, JobStepCode.sendQuote);
      expect(plan.exits.map((option) => option.step),
          [JobStepCode.approve, JobStepCode.finish]);
      expect(plan.primary!.targetStatusId, 'status-espera');
      expect(plan.statusId, 'status-diagnostico');
      expect(plan.needsApproval, isTrue);
      expect(plan.canMessage, isTrue);
      expect(plan.total, 55000);
    });

    test('un paso que esta app no conoce no se muestra', () {
      final plan = JobNextPlan.fromMap(_plan(steps: [
        {'code': 'teleport'},
        {'code': 'finish', 'target_status_id': 'status-terminado'},
      ]))!;
      expect(plan.steps.map((option) => option.step), [JobStepCode.finish]);
    });

    test('el monto llega como número o como texto', () {
      final plan = JobNextPlan.fromMap(
          _plan(total: '161000.00', approvedTotal: '149000.00'))!;
      expect(plan.total, 161000);
      expect(plan.changeAmount, 12000);
    });

    test('sin trabajos ni modo conocido, queda en sombra', () {
      final read = JobNextStepsRead.fromMap({'mode': 'raro'})!;
      expect(read.mode, JobNextStepMode.shadow);
      expect(read.plans, isEmpty);
      expect(
        JobNextStepsRead.fromMap({
          'mode': 'on',
          'jobs': [_plan()],
        })!
            .plans
            .keys,
        ['job-1'],
      );
    });

    test('cada código de la base tiene su paso en la app', () {
      const codes = [
        'diagnose', 'prepare_quote', 'send_quote', 'resend_quote', //
        'approve', 'approve_phone', 'decline', 'release', 'picked_up',
        'start', 'missing_part', 'pause', 'finish', 'part_arrived',
        'continue_without', 'contacted', 'resume', 'ask_change',
        'notify_change', 'approve_change', 'back_to_workshop', 'deliver',
        'collect_deliver', 'collect',
      ];
      for (final code in codes) {
        expect(JobStepCode.fromCode(code), isNotNull, reason: code);
      }
      expect(JobStepCode.values.length, codes.length);
    });
  });

  group('lo que dice el botón', () {
    test('el que le escribe al cliente lo dice con el avión', () {
      expect(JobStepCode.sendQuote.messagesCustomer, isTrue);
      expect(JobStepCode.resendQuote.messagesCustomer, isTrue);
      expect(JobStepCode.askChange.messagesCustomer, isTrue);
      expect(JobStepCode.approve.messagesCustomer, isFalse);
      expect(JobStepCode.finish.messagesCustomer, isFalse);
    });

    test('pedir la aprobación de un cambio lleva la diferencia', () {
      final plan = JobNextPlan.fromMap(_plan(
        code: 'EN_CURSO',
        total: 161000,
        approvedTotal: 149000,
        steps: [
          {'code': 'ask_change'},
          {'code': 'notify_change'},
          {'code': 'approve_change'},
        ],
      ))!;
      expect(jobStepButtonLabel(plan.primary!, plan),
          'Pedir aprobación +\$12.000');
      expect(jobStepButtonLabel(plan.exits.last, plan, asExit: true), 'Aprobó');
    });

    test('al lado de «Aprobó en persona», «Por teléfono»', () {
      final plan = JobNextPlan.fromMap(_plan(steps: [
        {'code': 'approve', 'target_status_id': 'status-comenzar'},
        {'code': 'approve_phone', 'target_status_id': 'status-comenzar'},
      ]))!;
      expect(jobStepButtonLabel(plan.primary!, plan), 'Aprobó en persona');
      expect(jobStepButtonLabel(plan.exits.single, plan, asExit: true),
          'Por teléfono');
    });

    test('el monto va con punto de miles y sin decimales', () {
      expect(jobStepMoney(1234567.4), '\$1.234.567');
      expect(jobStepMoney(900), '\$900');
    });
  });

  group('el botón en pantalla', () {
    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.resolve(
                preset: AppearancePresets.vinabike,
                brightness: Brightness.light),
            home: Scaffold(body: Center(child: child)),
          ),
        );

    testWidgets('un botón lleno y sus salidas, y el toque dice cuál fue',
        (tester) async {
      final plan = JobNextPlan.fromMap(_plan())!;
      JobStepOption? tapped;
      await pump(
        tester,
        JobNextStepBar(
          plan: plan,
          onStep: (option, _) => tapped = option,
        ),
      );
      expect(find.text('Enviar presupuesto'), findsOneWidget);
      expect(find.text('Aprobó en persona'), findsOneWidget);
      expect(find.text('Terminar'), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('job-next-step-exit-finish')));
      expect(tapped?.step, JobStepCode.finish);
    });

    testWidgets('mientras un paso corre, los demás quedan quietos',
        (tester) async {
      final plan = JobNextPlan.fromMap(_plan())!;
      var taps = 0;
      await pump(
        tester,
        JobNextStepBar(
          plan: plan,
          busyStep: JobStepCode.sendQuote,
          onStep: (_, __) => taps++,
        ),
      );
      await tester.tap(find.byKey(const ValueKey('job-next-step-exit-finish')));
      expect(taps, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('sin pasos no muestra nada', (tester) async {
      final plan = JobNextPlan.fromMap(_plan(steps: const []))!;
      await pump(
        tester,
        JobNextStepBar(plan: plan, onStep: (_, __) {}),
      );
      expect(find.byType(ElevatedButton), findsNothing);
      expect(find.text('Enviar presupuesto'), findsNothing);
    });
  });
}
