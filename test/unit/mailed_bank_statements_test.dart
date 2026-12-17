import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/mailed_bank_statements.dart';
import 'package:vinabike_erp/modules/mail/work/mail_work_models.dart';

void main() {
  test('every one that waits, oldest first: each starts where another ended',
      () {
    final pending = pendingMailedBankStatements([
      _mail('dic', 'Cartola Cuenta Vista Diaria', '2026-12-17T07:33:00Z'),
      _mail('nov', 'Cartola Cuenta Vista Mensual', '2026-12-06T00:08:00Z'),
      _mail('nov-25', 'Cartola Cuenta Vista Diaria', '2026-11-25T16:20:00Z'),
      _mail('oct', 'Cartola Cuenta Vista Mensual', '2026-11-06T00:17:00Z'),
    ]);

    expect(pending.map((statement) => statement.messageId), [
      'oct',
      'nov-25',
      'nov',
      'dic',
    ]);
  });

  test('the day is the shop\'s, whatever the computer says', () {
    final statement = pendingMailedBankStatements([
      _mail('nov', 'Cartola Cuenta Vista Mensual', '2026-12-06T02:08:00Z'),
    ]).single;
    expect(statement.day, '5 de diciembre');
    expect(statement.fileName, 'Cartola del 5 de diciembre.pdf');
  });

  test('what was imported, what has no PDF and what is not a statement wait',
      () {
    expect(
      pendingMailedBankStatements([
        _mail('hecha', 'Cartola Mensual', '2026-12-06T00:08:00Z', done: true),
        _mail('sin-pdf', 'Cartola Mensual', '2026-12-06T00:08:00Z',
            file: 'cartola.html', mime: 'text/html'),
        _mail('aviso', 'Aviso de transferencia', '2026-12-06T00:08:00Z',
            kind: 'transfer'),
      ]),
      isEmpty,
    );
  });
}

MailItem _mail(
  String id,
  String subject,
  String receivedAt, {
  bool done = false,
  String kind = 'statement',
  String file = 'CartolaCtaVista.pdf',
  String mime = 'application/pdf',
}) =>
    MailItem.fromJson({
      'id': id,
      'kind': kind,
      'subject': subject,
      'received_at': receivedAt,
      'state': {'actionable': true, 'action': 'import_statement', 'done': done},
      'attachments': [
        {'filename': file, 'mime_type': mime, 'attachment_id': 'a-$id'},
      ],
    });
