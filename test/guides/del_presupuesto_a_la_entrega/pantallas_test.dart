// Las pantallas de «Del presupuesto a la entrega». Cada una se compara con lo
// que decía cuando se escribió la guía, y de aquí salen sus imágenes:
// docs/guides/README.md.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_phase.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_adjust.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_move_questions.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_phase_cell.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_phase_track.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_quote_adjust_sheet.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_status_step_cell.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/pages/invoice_payment_page.dart';
import 'package:vinabike_erp/modules/sales/widgets/payment_charge_view.dart';
import 'package:vinabike_erp/shared/models/payment_method.dart';
import 'package:vinabike_erp/shared/models/tax_treatment.dart';

import '../../support/frame_capture.dart';
import '../../support/job_phase_fixtures.dart';
import '../../support/job_quote_adjust_fakes.dart';
import 'historia.dart';

/// La parte de la ventana que se muestra: el resto es fondo vacío.
Widget _cut(Size size, Widget child) => Stack(children: [
      Positioned(
          left: 0,
          top: 0,
          child: IgnorePointer(
              child: SizedBox.fromSize(key: _cutKey, size: size))),
      Positioned.fill(child: child),
    ]);
const _cutKey = ValueKey('recorte');

void main() {
  setUpAll(prepareFrameCapture);
  setUpAll(() => initializeDateFormatting('es'));

  final approval = {
    'id': 'ap-1',
    'channel': 'customer_button',
    'at': '2026-12-22T18:00:00Z',
  };

  Map<String, dynamic> ready({required double paid}) => jobPhasePlanJson(
        code: 'FINALIZADO',
        stage: 'para_retirar',
        steps: [if (paid < total) 'collect', 'deliver', 'back_to_workshop'],
        total: total,
        balance: total - paid,
        facts: {
          'workflow_kind': 'service',
          'quotation_status': null,
          'approval': approval,
          'finished_at': '2026-12-22T20:40:00Z',
          'invoice': {
            'number': 'FV-00941',
            'status': paid < total ? 'confirmed' : 'paid',
            'total': total,
            'paid': paid,
            if (paid > 0) 'paid_at': '2026-12-22T21:10:00Z',
          },
        },
      );

  /// «Pasos del trabajo», abierto en la fase que toca.
  Future<void> steps(
      WidgetTester tester, String name, Map<String, dynamic> plan) async {
    sizeTo(tester, const Size(1000, 560));
    final read = jobPhaseRead([plan]);
    await tester.pumpWidget(app(_cut(
        const Size(420, 350),
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: SizedBox(
              width: 300,
              child: JobPhaseCell(
                board: JobPhaseBoard.fromPlan(read.plans.values.single,
                    targets: read.targets),
                jobLabel: job,
                onAction: (_, __, ___) {},
              ),
            ),
          ),
        ))));
    await tester.tap(find.byType(JobPhaseTrack));
    await tester.pumpAndSettle();
    await guide.screen(tester, name, of: find.byKey(_cutKey));
  }

  testWidgets('el presupuesto por enviar', (tester) async {
    await steps(
        tester,
        'p-enviar',
        jobPhasePlanJson(
          code: 'DIAGNOSTICO',
          stage: 'recepcion',
          steps: ['send_quote', 'approve'],
          needsApproval: true,
          total: total,
          facts: {'diagnosed_at': '2026-12-22T15:20:00Z'},
        ));
  });

  testWidgets('el sí de palabra', (tester) async {
    await steps(
        tester,
        'p-aprobo',
        jobPhasePlanJson(
          code: 'ESPERANDO_APROBACION',
          stage: 'con_cliente',
          steps: ['approve', 'resend_quote', 'decline'],
          needsApproval: true,
          total: total,
          quoteSentAt: '2026-12-22T15:30:00Z',
          quoteTotal: total,
          facts: {
            'diagnosed_at': '2026-12-22T15:20:00Z',
            'quote_sent_at': '2026-12-22T15:30:00Z',
          },
        ));
  });

  testWidgets('terminada, por cobrar', (tester) async {
    await steps(tester, 'p-cobrar', ready(paid: 0));
  });

  testWidgets('pagada, por entregar', (tester) async {
    await steps(tester, 'p-entregar', ready(paid: total));
  });

  /// La columna «Etapa» de Trabajos: el estado, y a la derecha el que sigue.
  testWidgets('la etapa y la que sigue', (tester) async {
    sizeTo(tester, const Size(430, 250));
    JobTableNext? next(String code, String stage, List<String> steps) =>
        JobTableNext.fromPlan(JobNextPlan.fromMap(jobPhasePlanJson(
            code: code,
            stage: stage,
            steps: steps,
            total: total,
            facts: {'approval': approval})));
    final guard = JobStepPressGuard();
    Widget cell(String label, Color accent, String note, Color nextAccent,
            JobTableNext? next) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SizedBox(
            width: 278,
            child: JobStatusStepCell(
              key: ValueKey(label),
              guard: guard,
              mobile: false,
              busy: false,
              label: label,
              accent: accent,
              metaText: note,
              timestamp: DateTime.now().subtract(const Duration(hours: 2)),
              next: next,
              nextAccent: nextAccent,
              onStatus: (_) {},
              onNext: (_) {},
            ),
          ),
        );
    await tester.pumpWidget(app(Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        cell('COMENZAR', const Color(0xff326dd0), r'Aprobado $9.000',
            const Color(0xff16a34a), next('COMENZAR', 'taller', ['start'])),
        cell('En Curso', const Color(0xff16a34a), r'Aprobado $9.000',
            const Color(0xff0d7f75), next('EN_CURSO', 'taller', ['finish'])),
      ]),
    )));
    await tester.pumpAndSettle();
    await guide.screen(tester, 't-sigue');
  });

  /// Lo que pregunta al pulsar «Sigue» cuando falta algo.
  Future<void> questions(WidgetTester tester, String name, JobNextPlan plan,
      String target, String targetName,
      {JobStepCode? action}) async {
    sizeTo(tester, const Size(1000, 420));
    await tester.pumpWidget(app(_cut(
        const Size(420, 270),
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Builder(
              builder: (anchor) => TextButton(
                onPressed: () => presentJobMove(
                    anchor,
                    (finish) => JobMoveQuestions(
                        onDone: finish,
                        plan: plan,
                        action: action,
                        targetCode: target,
                        targetName: targetName),
                    anchorContext: anchor),
                child: const Text(job),
              ),
            ),
          ),
        ))));
    await tester.tap(find.text(job));
    await tester.pumpAndSettle();
    await guide.screen(tester, name, of: find.byKey(_cutKey));
  }

  testWidgets('si la bici sale sin pagar, pregunta', (tester) async {
    await questions(
        tester,
        'q-cobro',
        const JobNextPlan(
            jobId: 'job',
            hasMovePlan: true,
            statusCode: 'FINALIZADO',
            total: total,
            balance: total,
            steps: [
              JobStepOption(
                  step: JobStepCode.deliver,
                  targetCode: 'ENTREGADO',
                  targetName: 'Entregado',
                  targetStatusId: 'x')
            ],
            missing: [
              JobMissing('payment', amount: total)
            ]),
        'ENTREGADO',
        'Entregado');
  });

  testWidgets('le pareció caro', (tester) async {
    sizeTo(tester, const Size(1180, 720));
    final service = _Adjusting(_adjusting());
    await tester.pumpWidget(app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showJobQuoteAdjustSheet(context,
            jobId: 'job', jobNumber: job, service: service),
        child: const Text('Ajustar'),
      ),
    )));
    await tester.tap(find.text('Ajustar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quote-kind-essential')));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await guide.screen(tester, 'a-ajustar');
  });

  group('cobrar', () {
    testWidgets('con el medio elegido', (tester) async {
      await _charge(tester, chosen: 'card_debit');
      await guide.screen(tester, 'c-cobrar');
    });

    testWidgets('una transferencia sin su número', (tester) async {
      await _charge(tester, chosen: 'transfer');
      await tester.tap(find.byKey(const ValueKey('payment-charge-submit')));
      await tester.pumpAndSettle();
      await guide.screen(tester, 'c-transferencia');
    });

    testWidgets('con dos medios: primero una parte', (tester) async {
      await _charge(tester, chosen: 'cash');
      await tester.enterText(
          find.byKey(const ValueKey('payment-charge-amount')), '5000');
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await guide.screen(tester, 'c-abono');
    });
  });
}

/// Con el mensaje de esta historia.
class _Adjusting extends FakeJobQuoteAdjustService {
  _Adjusting(super.json);

  @override
  Future<JobQuoteAdjustMessage?> preview(String jobId, JobQuoteOut out,
      {String? conversationId}) async {
    final message =
        await super.preview(jobId, out, conversationId: conversationId);
    return message == null
        ? null
        : JobQuoteAdjustMessage(
            seen: message.seen,
            text: message.text.replaceAll('la Trek Marlin 7', 'tu Specialized'),
            total: message.total,
          );
  }
}

/// El presupuesto de Camila, cuando pregunta si se puede bajar.
Map<String, dynamic> _adjusting() => {
      ...jobQuoteAdjustJson(lines: [
        for (final (id, name, amount, kind, reason) in const [
          (
            'freno',
            'Regulación de freno trasero',
            4000,
            'essential',
            'Frena poco'
          ),
          (
            'limpieza',
            'Limpieza del sistema de transmisión',
            5000,
            'recommended',
            'Seca'
          ),
        ])
          {
            ...jobQuoteAdjustLines[1],
            'id': id,
            'name': name,
            'unit_price': amount,
            'amount': amount,
            'reason': reason,
            'kind': kind,
          },
      ]),
      'job_number': job,
      'item': 'Specialized Carve Comp 29',
      'said': [
        {'text': '¿Y se podrá hacer por menos?', 'at': '2026-12-22T17:20:00Z'},
      ],
    };

PaymentMethod _method(String code, String name,
        {bool number = false, bool iva = false, bool card = false}) =>
    PaymentMethod(
      id: code,
      tenantId: 't',
      code: code,
      name: name,
      accountId: 'a',
      requiresReference: number,
      defaultTaxTreatment: iva ? TaxTreatment.taxIncluded : TaxTreatment.noTax,
      paymentInstrument:
          card ? PaymentCardInstrument.debit : PaymentCardInstrument.unknown,
    );

final _methods = [
  _method('cash', 'Efectivo'),
  _method('transfer', 'Transferencia', number: true),
  _method('check', 'Cheque', number: true),
  _method('card_debit', 'Tarjeta de débito', iva: true, card: true),
  _method('mercadopago', 'MercadoPago', number: true, iva: true),
  _method('card_credit', 'Tarjeta de crédito', iva: true, card: true),
];

/// El cobro de la factura de Camila, como lo abre el trabajo.
Future<void> _charge(WidgetTester tester, {required String chosen}) async {
  sizeTo(tester, const Size(1120, 640));
  await tester.pumpWidget(app(SafeArea(child: _Charge(chosen: chosen))));
  await tester.pumpAndSettle();
}

class _Charge extends StatefulWidget {
  const _Charge({required this.chosen});

  final String chosen;

  @override
  State<_Charge> createState() => _ChargeState();
}

class _ChargeState extends State<_Charge> {
  final _amount = TextEditingController(text: '9.000');
  final _reference = TextEditingController();
  late PaymentMethod _chosen =
      _methods.firstWhere((method) => method.code == widget.chosen);

  final _invoice = Invoice(
    id: 'i',
    tenantId: 't',
    invoiceNumber: 'FV-00941',
    customerName: 'Camila Rojas',
    date: DateTime(2026, 12, 22),
    status: InvoiceStatus.confirmed,
    total: total,
    paidAmount: 0,
    balance: total,
    items: [
      InvoiceItem(
          productName: 'Regulación de freno trasero',
          quantity: 1,
          unitPrice: 4000,
          lineTotal: 4000,
          isService: true),
      InvoiceItem(
          productName: 'Limpieza del sistema de transmisión',
          quantity: 1,
          unitPrice: 5000,
          lineTotal: 5000,
          isService: true),
    ],
  );

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InvoiceChargeLayout(
        invoice: _invoice,
        onBack: () {},
        form: PaymentChargeView(
          balance: _invoice.amountDue,
          total: _invoice.total,
          amount: int.tryParse(_amount.text.replaceAll('.', '')),
          amountController: _amount,
          methods: _methods,
          method: _chosen,
          includesIva: _chosen.defaultTaxTreatment == TaxTreatment.taxIncluded,
          date: DateTime.now(),
          referenceController: _reference,
          isSaving: false,
          onMethod: (method) => setState(() => _chosen = method),
          onIva: (_) {},
          onDate: () {},
          onSubmit: () {},
        ),
      );
}
