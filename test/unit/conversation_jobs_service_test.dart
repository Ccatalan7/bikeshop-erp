import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_quote_version.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_stage.dart';
import 'package:vinabike_erp/modules/messaging/services/conversation_jobs_service.dart';

// B2.2 (R-27): las reglas de la franja del trabajo en el chat, sobre lo que
// devuelve `conversation_jobs_v1` (B2.1).

Map<String, Object?> _row({
  String jobId = 'job-1',
  String? jobNumber = 'PG-00743',
  bool isPrimary = false,
  bool linked = true,
  bool isOpen = true,
  String? stage = 'para_retirar',
  String? workflowKind = 'quotation',
  String? quotationStatus = 'pending',
  Object? jobTotal = 43000,
  String? invoiceId,
  Object? total = 43000,
  Object? paid = 0,
  Object? balance = 43000,
  String? approvalId,
  Object? approvedTotal,
  String? updatedAt = '2026-12-04T18:49:00Z',
}) =>
    {
      'job_id': jobId,
      'job_number': jobNumber,
      'is_primary': isPrimary,
      'linked': linked,
      'is_open': isOpen,
      'status_id': 'status-1',
      'status_code': 'FINALIZADO',
      'status_name': 'Terminado',
      'status_color': '#84CC16',
      'stage': stage,
      'bike_label': 'Scott Aspect 960',
      'bike_count': 1,
      'workflow_kind': workflowKind,
      'quotation_status': quotationStatus,
      'job_total': jobTotal,
      'invoice_id': invoiceId,
      'invoice_number': invoiceId == null ? null : 'FV-01000',
      'invoice_status': invoiceId == null ? null : 'confirmed',
      'total': total,
      'paid': paid,
      'balance': balance,
      'approval_id': approvalId,
      'approval_scope': approvalId == null ? null : 'quote',
      'approval_channel': approvalId == null ? null : 'whatsapp_text',
      'approved_total': approvedTotal,
      'approved_at': approvalId == null ? null : '2026-12-04T15:36:00Z',
      'updated_at': updatedAt,
      'customer_id': 'customer-1',
      'customer_name': 'Cliente',
      'customer_phone': '+56900000000',
    };

ConversationJob _job(Map<String, Object?> row) => ConversationJob.fromMap(row)!;

void main() {
  group('ConversationJob.fromMap', () {
    test('lee montos que llegan como texto y la aprobación vigente', () {
      final job = _job(_row(
        jobTotal: '43000.00',
        total: '43000',
        paid: '0',
        balance: '43000',
        approvalId: 'approval-1',
        approvedTotal: '43000.00',
      ));
      expect(job.numberLabel, 'PG-00743');
      expect(job.stage, JobStage.readyForPickup);
      expect(job.jobTotal, 43000);
      expect(job.balance, 43000);
      expect(job.approval?.channelLabel, 'WhatsApp escrito');
      expect(job.approval?.approvedTotal, 43000);
      expect(job.customerName, 'Cliente');
    });

    test('un trabajo sin número nunca muestra su id', () {
      final job = _job(_row(jobNumber: null));
      expect(job.numberLabel, 'Trabajo');
    });

    test('una etapa desconocida queda vacía, no se inventa', () {
      expect(_job(_row(stage: 'otra')).stage, isNull);
      expect(_job(_row(stage: null)).stage, isNull);
    });

    test('una fila sin trabajo se descarta', () {
      expect(ConversationJob.fromMap({'job_id': ''}), isNull);
      expect(ConversationJob.fromMap('x'), isNull);
    });

    test('dos bicis se dicen como +1', () {
      final job = _job({..._row(), 'bike_count': 2});
      expect(job.bikeTitle, 'Scott Aspect 960 +1');
    });
  });

  group('el trabajo que muestra la franja', () {
    final closedPrimary = _job(_row(
      jobId: 'old',
      jobNumber: 'PG-00700',
      isPrimary: true,
      isOpen: false,
      stage: 'cerrado',
    ));
    final openOne = _job(_row(jobId: 'new', jobNumber: 'PG-00750'));
    final openTwo = _job(_row(jobId: 'other', jobNumber: 'PG-00751'));

    test('lo elegido manda', () {
      expect(
        conversationFocusJob([openOne, openTwo], selectedJobId: 'other')?.jobId,
        'other',
      );
    });

    test('un principal ya entregado no tapa al trabajo nuevo', () {
      expect(conversationFocusJob([closedPrimary, openOne])?.jobId, 'new');
    });

    test('un principal abierto va primero', () {
      final openPrimary = _job(_row(jobId: 'primary', isPrimary: true));
      expect(
        conversationFocusJob([openOne, openPrimary])?.jobId,
        'primary',
      );
    });

    test('sin abiertos, el principal; sin nada, nada', () {
      expect(conversationFocusJob([closedPrimary])?.jobId, 'old');
      expect(conversationFocusJob(const []), isNull);
    });
  });

  group('lo aprobado', () {
    test('aprobado con su monto', () {
      final job = _job(_row(approvalId: 'a', approvedTotal: 43000));
      expect(conversationJobApprovalLine(job), r'Aprobado $43.000');
    });

    test('un cambio después del sí dice lo que falta aprobar', () {
      final job = _job(_row(
        approvalId: 'a',
        approvedTotal: 43000,
        jobTotal: 48000,
      ));
      expect(
        conversationJobApprovalLine(job),
        r'Aprobado $43.000 · +$5.000 sin aprobar',
      );
    });

    test('un presupuesto sin sí dice su monto', () {
      final job = _job(_row(stage: 'con_cliente'));
      expect(conversationJobApprovalLine(job), r'Sin aprobación · $43.000');
    });

    test('un presupuesto que salió dice su versión y si cambió (bloque 2)', () {
      final job = _job(_row(stage: 'con_cliente'));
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
          },
        ],
      });
      expect(
          conversationJobApprovalLine(job, quote: sent), r'Enviado v1 $43.000');
      final changed = JobQuoteHistory(
        jobId: 'job-1',
        versions: sent!.versions,
        pending: JobQuotePending.fromMap({
          'total': 49000,
          'changes': {'lines': [], 'discount': 0, 'amount': 6000},
        }),
      );
      expect(conversationJobApprovalLine(job, quote: changed),
          r'Enviado v1 $43.000 · Cambió +$6.000');
    });

    test('sin líneas, sin presupuesto', () {
      final job = _job(_row(stage: 'recepcion', jobTotal: 0));
      expect(conversationJobApprovalLine(job), 'Sin presupuesto');
    });

    test('un trabajo de servicio sin sí registrado no dice nada', () {
      final job = _job(_row(workflowKind: 'service', quotationStatus: null));
      expect(conversationJobApprovalLine(job), isNull);
    });

    test('rechazado y vencido se dicen', () {
      expect(
        conversationJobApprovalLine(_job(_row(quotationStatus: 'rejected'))),
        'No aceptó',
      );
      expect(
        conversationJobApprovalLine(_job(_row(quotationStatus: 'expired'))),
        'Presupuesto vencido',
      );
    });
  });

  group('el saldo', () {
    test('para retirar, el saldo con su monto', () {
      expect(conversationJobBalanceLine(_job(_row())), r'Saldo $43.000');
    });

    test('en recepción sin factura no hay deuda que mostrar', () {
      final job = _job(_row(stage: 'recepcion'));
      expect(conversationJobBalanceLine(job), isNull);
    });

    test('pagado entero', () {
      final job = _job(_row(paid: 43000, balance: 0));
      expect(conversationJobBalanceLine(job), 'Pagado');
    });
  });

  group('la acción según la etapa', () {
    test('para retirar con factura y saldo: cobrar', () {
      final job = _job(_row(invoiceId: 'invoice-1'));
      expect(conversationJobAction(job), ConversationJobAction.collect);
    });

    test('una factura anulada no deja saldo ni cobro', () {
      final job = _job({
        ..._row(invoiceId: 'invoice-1', stage: 'cerrado', isOpen: false),
        'invoice_status': 'cancelado',
      });
      expect(conversationJobAction(job), isNull);
      expect(conversationJobBalanceLine(job), isNull);
    });

    test('sin factura no se cobra desde la franja', () {
      expect(conversationJobAction(_job(_row())), isNull);
    });

    test('un presupuesto sin sí, en recepción: enviar presupuesto', () {
      final job = _job(_row(stage: 'recepcion'));
      expect(conversationJobAction(job), ConversationJobAction.sendQuote);
      expect(conversationJobAction(job, canSendQuote: false), isNull);
    });

    test('el presupuesto se reenvía antes del retiro, no después', () {
      expect(_job(_row(stage: 'taller')).quoteCanBeSent, isTrue);
      expect(_job(_row(stage: 'para_retirar')).quoteCanBeSent, isFalse);
      expect(
          _job(_row(stage: 'cerrado', isOpen: false)).quoteCanBeSent, isFalse);
      expect(
          _job(_row(stage: 'recepcion', jobTotal: 0)).quoteCanBeSent, isFalse);
    });

    test('ya aprobado no se vuelve a ofrecer', () {
      final job = _job(_row(
        stage: 'con_cliente',
        approvalId: 'a',
        approvedTotal: 43000,
      ));
      expect(conversationJobAction(job), isNull);
    });
  });
}
