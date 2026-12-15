import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_approval_service.dart';

void main() {
  group('JobApproval (B1.4)', () {
    test('reads the row and the command answer alike', () {
      final fromRow = JobApproval.fromMap({
        'id': 'a1',
        'job_id': 'j1',
        'channel': 'whatsapp_button',
        'scope': 'quote',
        'approved_total': 43000,
        'approved_at': '2026-12-04T15:36:00Z',
      })!;
      final fromCommand = JobApproval.fromMap({
        'approval_id': 'a1',
        'job_id': 'j1',
        'channel': 'whatsapp_button',
        'approved_total': '43000.00',
        'approved_at': '2026-12-04T15:36:00Z',
      })!;
      expect(fromRow.id, fromCommand.id);
      expect(fromRow.approvedTotal, 43000);
      expect(fromCommand.approvedTotal, 43000);
      expect(fromRow.headline, 'Aprobado · WhatsApp');
      expect(fromRow.compactHeadline, 'Aprobado · WhatsApp');
    });

    test('the date is read on the shop clock, whatever the device zone', () {
      final approval = JobApproval.fromMap({
        'id': 'a6',
        'job_id': 'j1',
        'channel': 'whatsapp_text',
        'approved_total': 43000,
        'approved_at': '2026-12-04T15:36:46Z',
      })!;
      expect(jobApprovalDetail(approval), 'vie 04-12, 12:36 · \$43.000');
    });

    test('the table line uses the short channel name', () {
      final written = JobApproval.fromMap({
        'id': 'a5',
        'job_id': 'j1',
        'channel': 'whatsapp_text',
        'approved_at': '2026-12-04T15:36:00Z',
      })!;
      expect(written.headline, 'Aprobado · WhatsApp escrito');
      expect(written.compactHeadline, 'Aprobado · WhatsApp');
    });

    test('a change says so, and an unknown channel is shown as it is', () {
      final change = JobApproval.fromMap({
        'id': 'a2',
        'job_id': 'j1',
        'channel': 'in_person',
        'scope': 'change',
        'approved_at': '2026-12-05T12:00:00Z',
      })!;
      expect(change.headline, 'Cambio aprobado · En persona');
      final unknown = JobApproval.fromMap({
        'id': 'a3',
        'job_id': 'j1',
        'channel': 'paloma',
        'approved_at': '2026-12-05T12:00:00Z',
      })!;
      expect(unknown.channelLabel, 'paloma');
    });

    test('incomplete rows are dropped instead of shown half-way', () {
      expect(JobApproval.fromMap({'id': 'a', 'job_id': 'j'}), isNull);
      expect(JobApproval.fromMap('no es un mapa'), isNull);
    });

    test('the difference is against today\'s total, and unknown without amount',
        () {
      final approval = JobApproval.fromMap({
        'id': 'a1',
        'job_id': 'j1',
        'channel': 'phone',
        'approved_total': 28000,
        'approved_at': '2026-12-05T12:00:00Z',
      })!;
      expect(approval.differenceAgainst(40000), 12000);
      expect(approval.differenceAgainst(null), isNull);
      final noAmount = JobApproval.fromMap({
        'id': 'a4',
        'job_id': 'j1',
        'channel': 'whatsapp_button',
        'approved_at': '2026-12-05T12:00:00Z',
      })!;
      expect(noAmount.differenceAgainst(40000), isNull);
    });

    test('labels are the database ones (mechanic_job_approval_channel_label)',
        () {
      expect(
        {for (final c in JobApprovalChannel.values) c.code: c.label},
        {
          'whatsapp_button': 'WhatsApp',
          'whatsapp_text': 'WhatsApp escrito',
          'in_person': 'En persona',
          'phone': 'Por teléfono',
          'workshop': 'Autorización del taller',
          'customer_link': 'Enlace del cliente',
          'erp': 'En el ERP',
        },
      );
      expect(JobApprovalChannel.registrable, [
        JobApprovalChannel.inPerson,
        JobApprovalChannel.phone,
        JobApprovalChannel.whatsappText,
        JobApprovalChannel.workshop,
      ]);
    });

    test('the one-line state: approval, waiting, or nothing', () {
      final approval = JobApproval.fromMap({
        'id': 'a1',
        'job_id': 'j1',
        'channel': 'whatsapp_text',
        'approved_at': '2026-12-05T12:00:00Z',
      });
      expect(jobApprovalLine(approval: approval, awaitsApproval: true),
          'Aprobado · WhatsApp escrito');
      expect(jobApprovalLine(approval: null, awaitsApproval: true),
          'Sin aprobación');
      expect(jobApprovalLine(approval: null, awaitsApproval: false), isNull);
    });
  });
}
