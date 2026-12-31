import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_version.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_jobs_service.dart';
import 'package:vinabike_erp/modules/messaging/widgets/conversation_job_strip.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/change_mark.dart';

import '../support/fake_change_history_service.dart';

// B2.2 (R-27): la franja del trabajo arriba del chat, como en el lienzo
// «El mismo chat, con el trabajo arriba».

ConversationJob _job({
  String jobId = 'job-1',
  String number = 'PG-00743',
  String stage = 'para_retirar',
  String statusName = 'Terminado',
  String? invoiceId,
  bool withApproval = true,
  bool isOpen = true,
}) =>
    ConversationJob.fromMap({
      'job_id': jobId,
      'job_number': number,
      'is_open': isOpen,
      'status_id': 'status-$jobId',
      'status_code': 'FINALIZADO',
      'status_name': statusName,
      'status_color': '#84CC16',
      'stage': stage,
      'bike_label': 'Scott Aspect 960',
      'bike_count': 1,
      'workflow_kind': 'quotation',
      'quotation_status': withApproval ? 'approved' : 'pending',
      'job_total': 43000,
      'invoice_id': invoiceId,
      'total': 43000,
      'paid': 0,
      'balance': 43000,
      'approval_id': withApproval ? 'approval-$jobId' : null,
      'approval_scope': 'quote',
      'approval_channel': 'whatsapp_text',
      'approved_total': 43000,
      'approved_at': '2026-12-04T15:36:00Z',
      'customer_name': 'Cliente',
    })!;

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 1100,
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: Scaffold(body: Column(children: [child])),
  ));
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
        'el trabajo del lienzo: número, bici, estado, '
        'aprobado y saldo (${brightness.name})', (tester) async {
      final job = _job(invoiceId: 'invoice-1');
      ConversationJobAction? ran;
      await _pump(
        tester,
        ConversationJobStrip(
          job: job,
          jobs: [job],
          onAction: (action) => ran = action,
          onStatusTap: (_) {},
          onOpenJob: () {},
        ),
        brightness: brightness,
      );
      expect(find.textContaining('PG-00743'), findsOneWidget);
      expect(find.textContaining('Scott Aspect 960'), findsOneWidget);
      expect(find.text('TERMINADO'), findsOneWidget);
      final money = tester.widget<Text>(
        find.byKey(const ValueKey('conversation-job-money')),
      );
      expect(
        money.textSpan!.toPlainText(),
        r'Aprobado $43.000 · Saldo $43.000',
      );
      await tester.tap(find.text('Cobrar'));
      expect(ran, ConversationJobAction.collect);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dice si el estado lo puso Claude, y no si lo puso una persona',
      (tester) async {
    final job = _job();
    final at = DateTime(2026, 12, 31, 14, 32);
    Future<void> pump(Map<String, dynamic> actor) => _pump(
          tester,
          ChangeMarksScope(
            key: ValueKey(actor['kind']),
            kind: ChangeKind.job,
            ids: [job.jobId],
            slots: const ['status'],
            clock: () => at.add(const Duration(hours: 1)),
            service: FakeChangeHistoryService(changes: {
              job.jobId: changesFrom([
                changeMap('status', at,
                    before: 'En curso',
                    after: 'Terminado',
                    quote: 'ya está lista tu bici',
                    actor: actor),
              ]),
            }),
            child: ConversationJobStrip(job: job, jobs: [job]),
          ),
          width: 390,
        );

    await pump(claudeReadTheChat);
    await tester.pumpAndSettle();
    expect(find.text('IA'), findsOneWidget);
    // Se toca y dice con qué frase.
    await tester.tap(find.text('IA'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ya está lista tu bici'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());

    await pump(personActor('Vera Ejemplo'));
    await tester.pumpAndSettle();
    expect(find.byType(ChangeSign), findsNothing);
  });

  testWidgets('el recuadro del estado mide lo que dice, no más',
      (tester) async {
    final job = _job(statusName: 'Listo');
    await _pump(tester, ConversationJobStrip(job: job, jobs: [job]),
        width: 390);
    final chip =
        tester.getSize(find.byKey(const ValueKey('conversation-job-status')));
    expect(chip.width, lessThan(130),
        reason: 'el sobrante se lo quitaba al nombre de la bici');
  });

  testWidgets('el estado abre el menú anclado a él', (tester) async {
    final job = _job();
    BuildContext? anchor;
    await _pump(
      tester,
      ConversationJobStrip(
        job: job,
        jobs: [job],
        onStatusTap: (context) => anchor = context,
      ),
    );
    await tester.tap(find.text('TERMINADO'));
    expect(anchor, isNotNull);
  });

  testWidgets('con dos trabajos el número abre la lista para elegir',
      (tester) async {
    final first = _job();
    final second = _job(
      jobId: 'job-2',
      number: 'PG-00750',
      stage: 'recepcion',
      statusName: 'Pendiente',
      withApproval: false,
    );
    ConversationJob? picked;
    await _pump(
      tester,
      ConversationJobStrip(
        job: first,
        jobs: [first, second],
        onPickJob: (job) => picked = job,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('conversation-job-picker')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('conversation-job-pick-job-2')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('conversation-job-pick-job-2')));
    await tester.pumpAndSettle();
    expect(picked?.jobId, 'job-2');
  });

  testWidgets('un presupuesto sin sí ofrece enviarlo, sólo por WhatsApp',
      (tester) async {
    final job = _job(stage: 'con_cliente', withApproval: false);
    await _pump(
      tester,
      ConversationJobStrip(job: job, jobs: [job], onAction: (_) {}),
    );
    expect(find.text('Enviar presupuesto'), findsOneWidget);
    await _pump(
      tester,
      ConversationJobStrip(
        job: job,
        jobs: [job],
        canSendQuote: false,
        onAction: (_) {},
      ),
    );
    expect(find.text('Enviar presupuesto'), findsNothing);
  });

  testWidgets('enviado y sin respuesta, se ajusta al lado del monto',
      (tester) async {
    final sent = JobQuoteHistory.fromMap({
      'job_id': 'job-1',
      'versions': [
        {
          'id': 'v1',
          'version': 1,
          'total': 43000,
          'first_sent_at': '2026-12-09T20:15:00Z',
          'last_sent_at': '2026-12-09T20:15:00Z',
          'sends': 1,
          'source': 'envio',
          'has_lines': true,
          'approved': false,
        },
      ],
    });
    final adjust = find.byKey(const ValueKey('conversation-job-adjust-quote'));
    var opened = 0;
    Future<void> pump(
      ConversationJob job, {
      JobQuoteHistory? quote,
      double width = 1100,
      bool compact = false,
    }) =>
        _pump(
          tester,
          ConversationJobStrip(
            job: job,
            jobs: [job],
            compact: compact,
            quote: quote,
            phases: const SizedBox(width: 288, height: 42),
            onAdjustQuote: () => opened++,
          ),
          width: width,
        );

    final waiting = _job(stage: 'con_cliente', withApproval: false);
    await pump(waiting, quote: sent);
    await tester.tap(adjust);
    expect(opened, 1);
    // En el teléfono el toque alcanza 48 de alto.
    await pump(waiting, quote: sent, width: 390, compact: true);
    final button = tester.getRect(adjust);
    await tester.tapAt(button.topCenter - const Offset(0, 6));
    expect(opened, 2);
    expect(tester.takeException(), isNull);

    // Sin enviar se cambia en sus líneas, y aprobado ya no se ajusta.
    await pump(waiting);
    expect(adjust, findsNothing);
    await pump(_job(stage: 'con_cliente'), quote: sent);
    expect(adjust, findsNothing);
  });

  testWidgets('las fases van en su fila si la franja es angosta',
      (tester) async {
    final job = _job(invoiceId: 'invoice-1');
    const phases = SizedBox(key: ValueKey('fases'), width: 288, height: 42);
    Future<void> at(double width, {bool compact = false}) => _pump(
          tester,
          ConversationJobStrip(
            job: job,
            jobs: [job],
            compact: compact,
            phases: phases,
            onStatusTap: (_) {},
            onOpenJob: () {},
          ),
          width: width,
        );
    Rect rect(Finder finder) => tester.getRect(finder);
    final line = find.byKey(const ValueKey('fases'));
    final number = find.textContaining('PG-00743');

    await at(1300);
    expect(tester.takeException(), isNull);
    expect(rect(line).top, lessThan(rect(number).bottom));

    await at(900);
    expect(tester.takeException(), isNull);
    expect(rect(line).top, greaterThan(rect(number).bottom - 1));

    await at(390, compact: true);
    expect(tester.takeException(), isNull);
    expect(rect(line).top, greaterThan(rect(number).bottom - 1));
    // Sin acción propia: todo se hace desde las fases.
    expect(find.text('Cobrar'), findsNothing);
  });

  testWidgets('en el teléfono: dos filas y toques de 48', (tester) async {
    final job = _job(invoiceId: 'invoice-1');
    await _pump(
      tester,
      ConversationJobStrip(
        job: job,
        jobs: [job],
        compact: true,
        onAction: (_) {},
        onStatusTap: (_) {},
        onOpenJob: () {},
      ),
      width: 390,
    );
    expect(tester.takeException(), isNull);
    final open =
        tester.getSize(find.byKey(const ValueKey('conversation-job-open')));
    expect(open.height, greaterThanOrEqualTo(48));
    final action = tester.getSize(
      find.byKey(const ValueKey('conversation-job-action-collect')),
    );
    expect(action.height, greaterThanOrEqualTo(48));
    final strip = tester.getRect(
      find.byKey(const ValueKey('conversation-job-strip')),
    );
    final number = tester.getRect(find.textContaining('PG-00743'));
    final cobrar = tester.getRect(find.text('Cobrar'));
    expect(cobrar.top, greaterThan(number.bottom - 1),
        reason: 'la acción va en la segunda fila');
    expect(strip.width, lessThanOrEqualTo(390));
  });
}
