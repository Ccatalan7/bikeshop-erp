import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_version.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_approval_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_approval_block.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

MechanicJob _proposal({
  String status = 'pending',
  double total = 50000,
  DateTime? validUntil,
}) =>
    MechanicJob.fromJson({
      'id': 'job-1',
      'tenant_id': 'tenant-1',
      'customer_id': 'customer-1',
      'job_number': 'PG-00735',
      'job_type': 'quotation',
      'workflow_kind': 'quotation',
      'intake_kind': 'bike',
      'bike_id': 'bike-1',
      'quotation_status': status,
      'quotation_valid_until': validUntil?.toUtc().toIso8601String(),
      'total_cost': total,
      'arrival_date': '2026-12-02T12:00:00Z',
      'created_at': '2026-12-02T12:00:00Z',
      'updated_at': '2026-12-02T12:00:00Z',
    });

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child)),
  ));
}

void main() {
  testWidgets('waiting: the amount, «Enviar presupuesto» and the channels',
      (tester) async {
    JobApprovalChannel? chosen;
    await _pump(
      tester,
      JobApprovalBlock(
        job: _proposal(),
        approval: null,
        onRegister: (channel) => chosen = channel,
        onSendQuote: () {},
        onReject: () {},
      ),
    );
    expect(find.text('Sin aprobación'), findsOneWidget);
    expect(find.text('Presupuesto \$50.000'), findsOneWidget);
    expect(find.text('Enviar presupuesto'), findsOneWidget);
    await tester.tap(find.text('Registrar aprobación'));
    await tester.pumpAndSettle();
    expect(find.text('En persona'), findsOneWidget);
    expect(find.text('Por teléfono'), findsOneWidget);
    expect(find.text('Autorización del taller'), findsOneWidget);
    expect(find.text('No aceptó…'), findsOneWidget);
    await tester.tap(find.text('Por teléfono'));
    await tester.pumpAndSettle();
    expect(chosen, JobApprovalChannel.phone);
  });

  testWidgets(
      'approved: channel, date, amount, what is not approved yet, and its sí',
      (tester) async {
    final approval = JobApproval.fromMap({
      'id': 'a1',
      'job_id': 'job-1',
      'channel': 'whatsapp_text',
      'approved_total': 38000,
      'approved_at': '2026-12-04T15:36:00Z',
      'note': '«aceptado»',
    })!;
    JobApproval? undone;
    await _pump(
      tester,
      JobApprovalBlock(
        job: _proposal(status: 'approved', total: 50000),
        approval: approval,
        onRegister: (_) {},
        onUndo: (value) => undone = value,
        onSendQuote: () {},
      ),
      brightness: Brightness.dark,
    );
    expect(find.text('Aprobado · WhatsApp escrito'), findsOneWidget);
    expect(find.textContaining('\$38.000'), findsOneWidget);
    expect(find.text('«aceptado»'), findsOneWidget);
    expect(find.text('+\$12.000 sin aprobar'), findsOneWidget);
    expect(find.text('Enviar presupuesto'), findsNothing);
    await tester.tap(find.text('Deshacer'));
    expect(undone, approval);
    // Lo que subió después del sí se registra con el mismo menú (B3.2); no
    // ofrece «No aceptó…», que rechaza el presupuesto entero.
    await tester.tap(find.text('Registrar aprobación'));
    await tester.pumpAndSettle();
    expect(find.text('En persona'), findsOneWidget);
    expect(find.text('No aceptó…'), findsNothing);
  });

  testWidgets('approved with nothing new: only «Deshacer»', (tester) async {
    final approval = JobApproval.fromMap({
      'id': 'a2',
      'job_id': 'job-1',
      'channel': 'in_person',
      'approved_total': 50000,
      'approved_at': '2026-12-04T15:36:00Z',
    })!;
    await _pump(
      tester,
      JobApprovalBlock(
        job: _proposal(status: 'approved', total: 50000),
        approval: approval,
        onRegister: (_) {},
        onUndo: (_) {},
      ),
    );
    expect(find.text('Aprobado · En persona'), findsOneWidget);
    expect(find.text('Registrar aprobación'), findsNothing);
  });

  testWidgets('rejected: «No aceptó» and «Reabrir», nothing to register',
      (tester) async {
    var reopened = false;
    await _pump(
      tester,
      JobApprovalBlock(
        job: _proposal(status: 'rejected'),
        approval: null,
        onRegister: (_) {},
        onReopen: () => reopened = true,
      ),
    );
    expect(find.text('No aceptó'), findsOneWidget);
    expect(find.text('Registrar aprobación'), findsNothing);
    await tester.tap(find.text('Reabrir'));
    expect(reopened, isTrue);
  });

  // La base ya no lo deja enviar, y su estado guardado sigue en «pending».
  testWidgets('past its date: says so, and does not offer what is refused',
      (tester) async {
    Future<void> pump(Duration left) => _pump(
          tester,
          JobApprovalBlock(
            job: _proposal(validUntil: DateTime.now().add(left)),
            approval: null,
            onRegister: (_) {},
            onSendQuote: () {},
            onReject: () {},
            onReopen: () {},
          ),
        );
    await pump(const Duration(days: -1));
    expect(find.text('Presupuesto vencido'), findsOneWidget);
    expect(find.text('Enviar presupuesto'), findsNothing);
    // Reabrirlo no cambiaría nada: sigue pendiente, con la fecha pasada.
    expect(find.text('Reabrir'), findsNothing);
    // El cliente puede decir que sí igual.
    expect(find.text('Registrar aprobación'), findsOneWidget);
    await pump(const Duration(days: 1));
    expect(find.text('Presupuesto vencido'), findsNothing);
    expect(find.text('Enviar presupuesto'), findsOneWidget);
  });

  testWidgets('no lines yet: «Sin presupuesto», nothing to send',
      (tester) async {
    await _pump(
      tester,
      JobApprovalBlock(
        job: _proposal(total: 0),
        approval: null,
        onRegister: (_) {},
        onSendQuote: () {},
      ),
    );
    expect(find.text('Sin presupuesto'), findsOneWidget);
    expect(find.text('Enviar presupuesto'), findsNothing);
  });

  // Flujo del trabajo, bloque 2: la versión que le llegó al cliente y lo que
  // cambió desde entonces (lienzo «Lo que vio el cliente, al lado del sí»).
  JobQuoteHistory history({Map<String, Object?>? pending}) =>
      JobQuoteHistory.fromMap({
        'job_id': 'job-1',
        'versions': [
          {
            'id': 'v1',
            'version': 1,
            'total': 67000,
            'first_sent_at': '2026-12-09T20:15:00Z',
            'last_sent_at': '2026-12-09T20:15:00Z',
            'sends': 1,
            'source': 'envio',
            'has_lines': true,
            'approved': false,
          },
        ],
        'pending': pending,
      })!;

  testWidgets('sent and unchanged: the version, no second «Enviar»',
      (tester) async {
    await _pump(
      tester,
      JobApprovalBlock(
        job: _proposal(total: 67000),
        approval: null,
        quoteHistory: history(),
        onRegister: (_) {},
        onSendQuote: () {},
        onReject: () {},
      ),
    );
    expect(find.text('Enviado v1'), findsOneWidget);
    expect(find.textContaining('\$67.000'), findsOneWidget);
    expect(find.text('Enviar presupuesto'), findsNothing);
    expect(find.text('Reenviar presupuesto'), findsNothing);
    expect(find.text('Registrar aprobación'), findsOneWidget);
  });

  testWidgets('sent and waiting: «Ajustar», only until the customer says yes',
      (tester) async {
    var adjusted = 0;
    Future<void> pump(String status, {JobQuoteHistory? sent}) => _pump(
          tester,
          JobApprovalBlock(
            job: _proposal(status: status, total: 67000),
            approval: null,
            quoteHistory: sent,
            onRegister: (_) {},
            onAdjust: () => adjusted++,
          ),
        );
    await pump('pending', sent: history());
    await tester.tap(find.text('Ajustar'));
    expect(adjusted, 1);
    await pump('pending');
    expect(find.text('Ajustar'), findsNothing);
    for (final status in const ['approved', 'rejected', 'expired']) {
      await pump(status, sent: history());
      expect(find.text('Ajustar'), findsNothing, reason: status);
    }
  });

  testWidgets('changed after sending: what changed and «Reenviar»',
      (tester) async {
    var resent = false;
    await _pump(
      tester,
      JobApprovalBlock(
        job: _proposal(total: 73000),
        approval: null,
        quoteHistory: history(pending: {
          'total': 73000,
          'changes': {
            'lines': [
              {
                'kind': 'added',
                'name': 'Puños 10TEN Niño Black Grey 92mm',
                'amount': 6000,
                'after_quantity': 1,
              },
            ],
            'discount': 0,
            'amount': 6000,
          },
        }),
        onRegister: (_) {},
        onSendQuote: () => resent = true,
        onReject: () {},
      ),
    );
    expect(find.text('Enviado v1 · \$67.000'), findsOneWidget);
    expect(find.text('Hoy \$73.000'), findsOneWidget);
    expect(find.text('+ Puños 10TEN Niño Black Grey 92mm · \$6.000'),
        findsOneWidget);
    await tester.tap(find.text('Reenviar presupuesto'));
    expect(resent, isTrue);
  });
}
