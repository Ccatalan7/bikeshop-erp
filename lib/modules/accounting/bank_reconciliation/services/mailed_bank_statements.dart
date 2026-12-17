import '../../../../shared/utils/shop_time.dart';
import '../../../mail/work/mail_work_models.dart';
import '../../../mail/work/mail_work_service.dart';
import 'bank_reconciliation_service.dart';

/// A statement the bank mailed to the company.
class MailedBankStatement {
  const MailedBankStatement({
    required this.messageId,
    required this.receivedAt,
    required this.file,
  });

  final String messageId;
  final DateTime receivedAt;
  final MailAttachmentRef file;

  /// «6 de octubre»: the day it came, on the shop's clock. What it covers is
  /// only known once it is read.
  String get day {
    final local = shopTime(receivedAt);
    return '${local.day} de ${_months[local.month - 1]}';
  }

  /// Every mailed file has the same name: this one says which it is.
  String get fileName => 'Cartola del $day.pdf';

  static const _months = <String>[
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
    'septiembre', 'octubre', 'noviembre', 'diciembre', //
  ];
}

/// The statements of the mailbox nobody has imported, oldest first. All of
/// them: «Mensual» and «Diaria» are pages of the same account, one every
/// thirty movements or so and one when the month ends, and each starts where
/// the previous one ended.
List<MailedBankStatement> pendingMailedBankStatements(List<MailItem> mails) {
  final statements = <MailedBankStatement>[];
  for (final mail in mails) {
    if (mail.kind != 'statement' || mail.state.done) continue;
    final file = mail.visibleAttachments
        .where((file) =>
            file.mimeType == 'application/pdf' ||
            file.filename.toLowerCase().endsWith('.pdf'))
        .firstOrNull;
    if (file == null) continue;
    statements.add(MailedBankStatement(
      messageId: mail.id,
      receivedAt: mail.receivedAt,
      file: file,
    ));
  }
  statements.sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
  return statements;
}

/// The bank's mails in the shop's mailbox, read for Conciliación.
class MailedBankStatements {
  MailedBankStatements({MailWorkService? mail})
      : _mail = mail ?? MailWorkService();

  final MailWorkService _mail;

  Future<List<MailedBankStatement>> pending() async {
    final mails = await _mail.inbox(
      view: MailView.all,
      space: 'banco',
      limit: 200,
    );
    return pendingMailedBankStatements(mails);
  }

  Future<BankStatementFileInput> fetch(MailedBankStatement statement) async {
    final data = await _mail.attachment(statement.messageId, statement.file);
    return BankStatementFileInput(
      bytes: data.bytes,
      filename: statement.fileName,
      mailMessageId: statement.messageId,
    );
  }
}
