import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_next_step_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_next_step_runner.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_step_cell.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/job_phase_fixtures.dart';
import '../support/silent_realtime.dart';

class _Statuses extends Fake with ChangeNotifier implements JobStatusService {
  @override
  JobStatusCustom? getStatusById(String? id) => null;
}

class _Workshop extends Fake with ChangeNotifier implements BikeshopService {
  bool totalChanged = false;
  final totals = <num?>[];
  final commands = <({
    String to,
    String? step,
    String? channel,
    String? seen,
    String? undo
  })>[];

  @override
  Future<JobStatusChange> changeJobStatus(
    String jobId,
    String statusId, {
    required String operationKey,
    JobStatusCustom? targetStatus,
    void Function(List<String> problems)? onBikeFactProblems,
    JobStageMoveReason? reason,
    String? undoesTransitionId,
    String? step,
    String? approvalChannel,
    String? seenStatusId,
    Map<String, dynamic>? answers,
    num? seenTotal,
  }) async {
    commands.add((
      to: statusId,
      step: step,
      channel: approvalChannel,
      seen: seenStatusId,
      undo: undoesTransitionId
    ));
    totals.add(seenTotal);
    if (totalChanged) {
      totalChanged = false;
      throw StateError('job_total_changed');
    }
    return JobStatusChange(
      job: MechanicJob(
        id: jobId,
        tenantId: 'shop',
        customerId: 'account',
        arrivalDate: DateTime.utc(2026),
        statusId: statusId,
      ),
      changed: true,
      fromStatusId: seenStatusId,
      transitionId: 'transition',
      nextSteps: const {'mode': 'on', 'jobs': []},
    );
  }
}

void main() {
  // Sólo peticiones en memoria. El cobro devuelve el plan que haya dejado
  // la pantalla de pago y el envío exige una elección explícita.
  final sent = <String>[];
  final approvals = <String>[];
  final routes = <String>[];
  late _Workshop workshop;
  late Map<String, dynamic> afterPayment;
  late BuildContext anchor;
  late BuildContext host;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-key',
      realtimeClientOptions: silentRealtimeOptions,
      httpClient: MockClient((request) async {
        final params = jsonDecode(request.body) as Map<String, dynamic>;
        final Object response;
        switch (request.url.pathSegments.last) {
          case 'send_job_quote_v1':
            sent.add(params['p_job_id'] as String);
            response = {'ok': true, 'accepted': true, 'message_id': 'sent'};
          case 'register_mechanic_job_approval_v1':
            approvals.add(params['p_channel'] as String);
            response = {
              'approval_id': 'yes',
              'job_id': params['p_job_id'],
              'channel': params['p_channel'],
              'approved_at': '2026-01-01T10:00:00Z',
            };
          case 'mechanic_job_next_steps_v1':
            response = {
              'mode': 'on',
              'jobs': [afterPayment]
            };
          case 'mechanic_job_quote_versions_v1':
            response = [];
          default:
            throw StateError('Lectura inesperada: ${request.url.path}');
        }
        return http.Response(jsonEncode(response), 200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
            request: request);
      }),
    );
  });

  setUp(() {
    workshop = _Workshop();
    approvals.clear();
    sent.clear();
    routes.clear();
    afterPayment = readyJson();
  });

  tearDown(JobNextStepService.shared.clear);

  Future<void> mount(WidgetTester tester,
      {bool phone = false, JobNextPlan? row}) async {
    final guard = JobStepPressGuard();
    addTearDown(guard.dispose);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = phone ? const Size(320, 568) : const Size(1200, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BikeshopService>.value(value: workshop),
          ChangeNotifierProvider<JobStatusService>(create: (_) => _Statuses()),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.pacific,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: Builder(builder: (context) {
              host = context;
              if (row != null) {
                return Center(
                  child: JobStatusStepCell(
                    label: 'En curso',
                    accent: Theme.of(context).colorScheme.primary,
                    guard: guard,
                    next: JobTableNext.fromPlan(row),
                    onNext: (button) => runJobNextStep(
                      context,
                      anchorContext: button,
                      jobId: row.jobId,
                      jobNumber: 'PG-00001',
                      plan: row,
                      option: row.primary!,
                      fromTableNext: true,
                      navigate: (route) async {
                        routes.add(route);
                        return null;
                      },
                    ),
                  ),
                );
              }
              return Center(
                child: Builder(builder: (context) {
                  anchor = context;
                  return const SizedBox(
                      key: ValueKey('anchor'), width: 150, height: 54);
                }),
              );
            }),
          ),
        ),
      ),
    );
  }

  Future<bool> run(Map<String, dynamic> data,
      {bool table = true,
      JobStepOption? option,
      Future<List<QuickReviewTask>> Function(String)? reviews}) {
    final plan = JobNextPlan.fromMap(data)!;
    return runJobNextStep(
      host,
      anchorContext: anchor,
      jobId: plan.jobId,
      jobNumber: 'PG-00001',
      plan: plan,
      option: option ?? plan.primary!,
      fromTableNext: table,
      pendingReviews: reviews ?? (_) async => const [],
      navigate: (route) async {
        routes.add(route);
        return null;
      },
    );
  }

  QuickReviewTask review(String jobBikeId) => QuickReviewTask(
        jobId: 'job-1',
        jobBikeId: jobBikeId,
        bikeName: 'Bianchi',
        missing: 4,
        total: 4,
        arrivedAt: DateTime.utc(2026),
      );

  Future<void> choose(WidgetTester tester, String label) async {
    final item = find.text(label);
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('Diagnosticar desde la tabla mueve y abre la revisión que falta',
      (tester) async {
    await mount(tester);
    final result = run(
      jobPhasePlanJson(
          code: 'PENDIENTE', stage: 'recepcion', steps: ['diagnose']),
      reviews: (_) async => [review('bici 1'), review('bici 2')],
    );
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(workshop.commands.single.step, 'diagnose');
    expect(routes, ['/taller/pegas/revision/bici%201']);
  });

  testWidgets('Armar el presupuesto desde la tabla abre la revisión pendiente',
      (tester) async {
    await mount(tester);
    final plan = jobPhasePlanJson(
        code: 'DIAGNOSTICO', stage: 'recepcion', steps: ['prepare_quote']);
    expect(await run(plan, reviews: (_) async => [review('jb')]), isTrue);
    expect(routes, ['/taller/pegas/revision/jb']);
    expect(workshop.commands, isEmpty);

    routes.clear();
    expect(await run(plan), isFalse);
    expect(routes, ['/taller/pegas/job-1?tab=products'],
        reason: 'sin nada que mirar, las líneas de siempre');

    routes.clear();
    expect(await run(plan, reviews: (_) async => throw StateError('sin red')),
        isFalse);
    expect(routes, ['/taller/pegas/job-1?tab=products']);
  });

  testWidgets('Fuera de «Sigue», cargar líneas abre las líneas',
      (tester) async {
    await mount(tester);
    var asked = 0;
    await run(
      jobPhasePlanJson(
          code: 'DIAGNOSTICO', stage: 'recepcion', steps: ['prepare_quote']),
      table: false,
      reviews: (_) async {
        asked++;
        return [review('jb')];
      },
    );
    expect(asked, 0);
    expect(routes, ['/taller/pegas/job-1?tab=products']);
  });

  testWidgets('El cobro directo se detiene si cambió el monto', (tester) async {
    await mount(tester);
    workshop.totalChanged = true;
    afterPayment = {
      ...readyJson(),
      'total': 82000,
      'balance': 80000,
      'missing': []
    };
    final result = run({...readyJson(), 'missing': []});
    await tester.pumpAndSettle();
    expect(workshop.totals, [73000]);
    expect(find.text(r'Cobro · $80.000'), findsOneWidget);
    await choose(tester, 'Cancelar');
    expect(await result, isFalse);
    expect(workshop.totals, [73000]);
    expect(routes, isEmpty);
  });

  testWidgets('Una aprobación se vuelve a pedir al cambiar el monto',
      (tester) async {
    await mount(tester);
    workshop.totalChanged = true;
    afterPayment = {
      ...finishedWithoutApprovalJson(),
      'total': 21000,
      'missing': []
    };
    final result = run({...finishedWithoutApprovalJson(), 'missing': []});
    await tester.pumpAndSettle();
    expect(workshop.commands, isEmpty);
    await choose(tester, 'En persona');
    expect(workshop.totals, [14000]);
    expect(find.text(r'Aprobación · $21.000'), findsOneWidget);
    await choose(tester, 'Por teléfono');
    expect(await result, isTrue);
    expect(workshop.totals, [14000, 21000]);
  });

  // Lo que aceptó por el chat y nadie agregó (20261231219000).
  const accepted = {
    'id': 'a-1',
    'names': ['Pastillas de freno', 'Disco 160'],
    'amount': 22000,
  };

  testWidgets('antes de terminar ofrece agregar lo que aceptó, sin detener',
      (tester) async {
    await mount(tester);
    final result =
        run({...inProgressJson(), 'missing': [], 'accepted': accepted});
    await tester.pumpAndSettle();
    expect(workshop.commands, isEmpty);
    expect(find.text(r'Aceptó y falta agregar · $22.000'), findsOneWidget);
    expect(find.text('Pastillas de freno + Disco 160'), findsOneWidget);
    await choose(tester, 'Terminar sin agregarlo');
    expect(await result, isTrue);
    expect(workshop.commands.single.step, 'finish');
    expect(routes, isEmpty);
  });

  testWidgets('agregarlo abre sus líneas y, ya agregado, termina solo',
      (tester) async {
    await mount(tester);
    afterPayment = {...inProgressJson(), 'missing': [], 'total': 31000};
    final result =
        run({...inProgressJson(), 'missing': [], 'accepted': accepted});
    await tester.pumpAndSettle();
    await choose(tester, 'Agregarlo');
    expect(routes, ['/taller/pegas/job-1?tab=products&claude=a-1']);
    expect(await result, isTrue);
    expect(workshop.commands.single.step, 'finish');
  });

  testWidgets('si vuelve sin agregarlo, el trabajo no se termina solo',
      (tester) async {
    await mount(tester);
    afterPayment = {
      ...inProgressJson(),
      'missing': [],
      'accepted': accepted,
    };
    final result =
        run({...inProgressJson(), 'missing': [], 'accepted': accepted});
    await tester.pumpAndSettle();
    await choose(tester, 'Agregarlo');
    expect(await result, isFalse);
    expect(workshop.commands, isEmpty);
  });

  testWidgets('empezar una bici no pregunta por lo que aceptó', (tester) async {
    await mount(tester);
    final result = run({
      ...jobPhasePlanJson(code: 'COMENZAR', stage: 'taller', steps: ['start']),
      'missing': [],
      'accepted': accepted,
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('job-accepted-question')), findsNothing);
    expect(await result, isTrue);
  });

  testWidgets('Sin plan, el menú aún puede mover por la bandeja anterior',
      (tester) async {
    await mount(tester);
    final change = await runJobMove(host,
        jobId: 'job-1',
        target: null,
        option: const JobStepOption(
            step: JobStepCode.start,
            targetStatusId: 's-cur',
            targetCode: 'EN_CURSO'),
        navigate: (_) async => null);
    expect(change?.job.statusId, 's-cur');
    expect(workshop.commands.single.seen, isNull);
    expect(workshop.totals, [null]);
  });

  testWidgets('doble clic en Sigue ejecuta un solo cambio y permite deshacerlo',
      (tester) async {
    await mount(tester, row: JobNextPlan.fromMap(inProgressJson())!);
    final next = find.byKey(const ValueKey('job-next-face'));
    await tester.tapAt(tester.getRect(next).centerRight - const Offset(14, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(tester.getRect(next).centerRight - const Offset(14, 0));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(workshop.commands, hasLength(1));
    expect(workshop.commands.single.step, 'finish');
    expect(workshop.commands.single.to, 's-ter');
    expect(routes, isEmpty);
    await choose(tester, 'Deshacer');
    expect(workshop.commands, hasLength(2));
    expect(workshop.commands.last.undo, 'transition');
    expect(workshop.commands.last.to, 'status-EN_CURSO');
  });

  testWidgets('Sigue descarta el destino si el plan cambió antes del clic',
      (tester) async {
    await mount(tester);
    final data = inProgressJson();
    final before = JobNextPlan.fromMap(data)!.primary!;
    (data['steps'] as List).first['target_status_id'] = 'otro-destino';
    expect(await run(data, option: before), isFalse);
    await tester.pumpAndSettle();
    expect(find.textContaining('ya cambió'), findsOneWidget);
    expect(workshop.commands, isEmpty);
    expect(routes, isEmpty);
  });

  testWidgets(
      'la aprobación queda anclada y viaja en el mismo cambio de estado',
      (tester) async {
    await mount(tester);
    final result = run(jobPhasePlanJson(
      code: 'COMENZAR',
      stage: 'taller',
      needsApproval: true,
      total: 31000,
      steps: ['start'],
    ));
    await tester.pumpAndSettle();
    final title = find.text(r'APROBACIÓN · $31.000');
    final button = tester.getRect(find.byKey(const ValueKey('anchor')));
    final heading = tester.getTopLeft(title);
    expect(heading.dy, inInclusiveRange(button.bottom, button.bottom + 30));
    expect(heading.dx, inInclusiveRange(button.left, button.left + 24));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Sin aprobación'), findsOneWidget);
    expect(workshop.commands, isEmpty);
    await choose(tester, 'Por teléfono');
    expect(await result, isTrue);
    expect(workshop.commands, [
      (
        to: 's-cur',
        step: 'start',
        channel: 'phone',
        seen: 'status-COMENZAR',
        undo: null
      ),
    ]);
    expect(approvals, isEmpty);
    expect(sent, isEmpty);

    await choose(tester, 'Deshacer');
    expect(workshop.commands, hasLength(2));
    expect(workshop.commands.last.undo, 'transition');
    expect(workshop.commands.last.to, 'status-COMENZAR');
  });

  testWidgets('la aprobación sola de un trabajo ya terminado no lo mueve',
      (tester) async {
    await mount(tester);
    final result = run(finishedWithoutApprovalJson());
    await tester.pumpAndSettle();
    expect(find.text('Sin aprobación'), findsNothing);
    expect(find.textContaining('enviar presupuesto'), findsNothing);
    await choose(tester, 'En persona');
    expect(await result, isTrue);
    expect(approvals, ['in_person']);
    expect(sent, isEmpty);
    expect(workshop.commands, isEmpty);
    expect(routes, isEmpty);
  });

  testWidgets('el teléfono permite reenviar sin registrar una aprobación',
      (tester) async {
    await mount(tester, phone: true);
    final result = run(waitingJson());
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Por WhatsApp'), findsOneWidget);
    expect(sent, isEmpty);
    await choose(tester, 'Reenviar presupuesto por WhatsApp');
    expect(await result, isTrue);
    expect(sent, ['job-1']);
    expect(approvals, isEmpty);
    expect(workshop.commands, isEmpty);
  });

  testWidgets('el envío como paso principal se puede cancelar sin escribir',
      (tester) async {
    await mount(tester);
    final result = run(jobPhasePlanJson(
      code: 'DIAGNOSTICO',
      stage: 'recepcion',
      needsApproval: true,
      total: 31000,
      steps: ['send_quote', 'approve'],
    ));
    await tester.pumpAndSettle();
    expect(find.text('Enviar por WhatsApp'), findsOneWidget);
    expect(sent, isEmpty);
    await choose(tester, 'Cancelar');
    expect(await result, isFalse);
    expect(workshop.commands, isEmpty);
    expect(sent, isEmpty);
    expect(approvals, isEmpty);
  });

  testWidgets('el pago usa el saldo y al volver ofrece entregar por separado',
      (tester) async {
    await mount(tester);
    afterPayment = readyJson(paid: 73000);
    final result = run(readyJson(paid: 26000)..['invoice_id'] = 'invoice');
    await tester.pumpAndSettle();
    expect(find.text('Entregar sin cobrar'), findsOneWidget);
    expect(routes, isEmpty);
    await choose(tester, r'Cobrar $47.000');
    expect(await result, isTrue);
    expect(routes, ['/sales/invoices/invoice/payment']);
    expect(workshop.commands, isEmpty);
    await choose(tester, 'Entregar');
    expect(workshop.commands.single.step, 'deliver');
    expect(workshop.commands.single.to, 's-ent');
  });

  testWidgets('entregar sin cobrar usa el destino ofrecido y deja el saldo',
      (tester) async {
    await mount(tester);
    final result = run(readyJson());
    await tester.pumpAndSettle();
    await choose(tester, 'Entregar sin cobrar');
    expect(await result, isTrue);
    expect(routes, isEmpty);
    expect(workshop.commands, [
      (
        to: 's-ent',
        step: 'deliver',
        channel: null,
        seen: 'status-FINALIZADO',
        undo: null
      ),
    ]);
  });

  testWidgets('cerrar la pregunta de cobro no entrega ni factura',
      (tester) async {
    await mount(tester);
    final result = run(readyJson());
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(workshop.commands, isEmpty);
    expect(routes, isEmpty);
  });

  testWidgets('pagada se entrega directamente y entregada con saldo sólo cobra',
      (tester) async {
    await mount(tester);
    expect(await run(readyJson(paid: 73000)), isTrue);
    await tester.pumpAndSettle();
    expect(workshop.commands.single.step, 'deliver');
    final result = run(jobPhasePlanJson(
      code: 'ENTREGADO',
      stage: 'cerrado',
      steps: ['collect'],
      total: 16000,
      balance: 6000,
    )..['invoice_id'] = 'old');
    await tester.pumpAndSettle();
    expect(routes, ['/sales/invoices/old/payment']);
    expect(find.text('Entregar sin cobrar'), findsNothing);
    expect(workshop.commands, hasLength(1));
    expect(await result, isFalse);
  });

  testWidgets('desde las fases la entrega directa no pregunta por el cobro',
      (tester) async {
    await mount(tester);
    final data = readyJson();
    final delivery = JobNextPlan.fromMap(data)!.optionFor(JobStepCode.deliver)!;
    expect(await run(data, option: delivery, table: false), isTrue);
    await tester.pumpAndSettle();
    expect(workshop.commands.single.step, 'deliver');
    expect(routes, isEmpty);
  });
}
