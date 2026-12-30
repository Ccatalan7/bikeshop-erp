import '../../bank_reconciliation/services/bank_counterparty_identity.dart';
import '../../models/cash_ahead_copy.dart' show aheadShortDay;
import '../../models/cash_count_copy.dart' show cashMoney;
import 'receipt_option.dart';
import 'transfer_receipt.dart';

// Lo que dice la pantalla de un comprobante: etiquetas, cifras y estados.

const _months = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];

/// «Hoy 12:32», «Ayer 18:04», «21 dic 12:32».
String receiptWhen(DateTime on, {required DateTime today, String? time}) {
  final day = switch (today.difference(on).inDays) {
    0 => 'Hoy',
    1 => 'Ayer',
    _ => aheadShortDay(on),
  };
  return time == null ? day : '$day $time';
}

/// «del 21 al 27 dic», «del 28 dic al 3 ene».
String _span(DateTime from, DateTime to) => from.month == to.month
    ? 'del ${from.day} al ${aheadShortDay(to)}'
    : 'del ${aheadShortDay(from)} al ${aheadShortDay(to)}';

String _wages(DateTime? from, DateTime? to) =>
    from == null || to == null ? 'Sueldo' : 'Sueldo ${_span(from, to)}';

/// El nombre del banco, si no se entiende que es la misma persona: «Importadora
/// Rodados SpA» para Rodados del Sur.
String? receiptOtherName(TransferReceiptReading reading, String? party) {
  if (party == null) return null;
  final said = BankCounterpartyIdentity.tokens(reading.payee).toSet();
  final known = BankCounterpartyIdentity.tokens(party);
  return known.every(said.contains) ? null : reading.payee;
}

/// A qué corresponde.
String receiptOptionTitle(ReceiptOption option) => switch (option) {
      WagesOption(:final week) => _wages(week.from, week.to),
      AdvanceOption() => 'Anticipo de sueldo',
      PayrollOption() => 'Otro sueldo',
      SupplyOption(:final supply) => switch (supply.kind) {
          ReceiptSupplyKind.order =>
            supply.ref == null ? 'Su pedido' : 'Pedido ${supply.ref}',
          ReceiptSupplyKind.quote =>
            supply.ref == null ? 'Lo que cotizó' : 'Cotización ${supply.ref}',
          ReceiptSupplyKind.purchase =>
            supply.ref == null ? 'Su factura' : 'Factura ${supply.ref}',
        },
      SupplierOption() => 'Compra por ingresar',
      BillOption(:final bill) =>
        '${bill.label} · ${_months[bill.month.month - 1]}',
      ExpenseOption() => 'Un gasto',
      RegisteredOption(:final payment) => switch (payment.what) {
          RegisteredPaymentKind.wages => _wages(payment.from, payment.to),
          RegisteredPaymentKind.advance => 'Anticipo de sueldo',
          RegisteredPaymentKind.supplier =>
            payment.ref == null ? 'Transferencia' : 'Pedido ${payment.ref}',
          RegisteredPaymentKind.purchase =>
            payment.ref == null ? 'Una compra' : 'Factura ${payment.ref}',
          RegisteredPaymentKind.expense => payment.label ?? 'Un gasto',
        },
    };

/// Lo que ayuda a decidir. [among]: hay otras a la vista, y se dice qué las
/// distingue. [who]: de quién es, si no es de quien dice el comprobante.
String? receiptOptionDetail(
  ReceiptOption option,
  TransferReceiptReading reading, {
  bool among = false,
  String? who,
}) {
  final detail = switch (option) {
    WagesOption(:final week) => [
        if (week.advanced > 0)
          '${cashMoney(week.due)} − ${cashMoney(week.advanced)} de anticipo'
        else if (week.toPay != reading.amount)
          cashMoney(week.toPay),
        if (among) _since(week, reading),
      ].join(' · '),
    AdvanceOption() => 'Se descuenta del sueldo que viene',
    PayrollOption() => 'Ninguna semana guardada es de ese monto',
    SupplyOption(:final supply, :final usesCredit) => [
        if (usesCredit)
          '${cashMoney(supply.total)} − ${cashMoney(supply.owes)} a favor'
        else if ((supply.total - reading.amount).abs() > 1)
          cashMoney(supply.total),
        supply.kind == ReceiptSupplyKind.purchase
            ? 'Falta pagarla'
            : 'Compra por ingresar',
      ].join(' · '),
    SupplierOption() => null,
    BillOption(:final bill) => bill.lastOn == null
        ? 'Vence el ${aheadShortDay(bill.dueOn)}'
        : 'La última ${cashMoney(bill.lastAmount ?? bill.amount)}'
            ' · ${aheadShortDay(bill.lastOn!)}',
    ExpenseOption(:final account) => account?.name,
    RegisteredOption(:final payment) =>
      'Ya anotado · ${aheadShortDay(payment.on)}',
  };
  final parts = [if (who != null) who, if (detail case final d?) d]
    ..removeWhere((part) => part.isEmpty);
  return parts.isEmpty ? null : parts.join(' · ');
}

String _since(ReceiptWeek week, TransferReceiptReading reading) =>
    switch (reading.on.difference(week.to).inDays) {
      < 1 => 'Recién terminada',
      1 => 'Terminó un día antes',
      final days => 'Terminó $days días antes',
    };

/// A qué quedó anotado.
String notedReceiptTitle(NotedReceipt receipt) {
  if (receipt.from != null) return _wages(receipt.from, receipt.to);
  if (receipt.month case final month?) {
    return '${receipt.label ?? 'Cuenta'} · ${_months[month.month - 1]}';
  }
  return switch (receipt.kind) {
    NotedReceiptKind.wages => 'Sueldo',
    NotedReceiptKind.advance => 'Anticipo de sueldo',
    NotedReceiptKind.supplier =>
      receipt.ref == null ? 'Compra por ingresar' : 'Pedido ${receipt.ref}',
    NotedReceiptKind.bill ||
    NotedReceiptKind.expense =>
      receipt.label ?? 'Un gasto',
    NotedReceiptKind.linked => receipt.ref ?? receipt.label ?? 'Un pago',
  };
}

/// Lo que va arriba, en verde: qué pasó.
({String title, String detail}) notedReceiptHeadline(
  NotedReceipt receipt, {
  required DateTime today,
}) {
  final who = receipt.party ?? receipt.payee;
  final paid = '${cashMoney(receipt.amount)} a $who';
  if (receipt.already) {
    final at = receipt.notedAt?.toLocal();
    return (
      title: 'Ya estaba anotado',
      detail: [
        if (receipt.by != null) receipt.by!,
        if (at != null)
          receiptWhen(
            DateTime.utc(at.year, at.month, at.day),
            today: today,
            time: '${'${at.hour}'.padLeft(2, '0')}'
                ':${'${at.minute}'.padLeft(2, '0')}',
          ),
      ].join(' · '),
    );
  }
  return receipt.kind == NotedReceiptKind.linked
      ? (title: 'Comprobante guardado', detail: paid)
      : (
          title: 'Pago anotado',
          detail:
              '$paid · ${receiptWhen(receipt.on, today: today).toLowerCase()}'
        );
}

/// Lo que se le cuenta al asistente de una ficha que mostró la app sin
/// preguntarle a él.
String receiptForTheAssistant(
  TransferReceiptReading reading, {
  ReceiptOption? option,
  NotedReceipt? noted,
}) {
  final paid = '${cashMoney(reading.amount)} a ${reading.payee}, '
      'del ${aheadShortDay(reading.on)}';
  final went = noted != null
      ? 'Quedó anotado: ${notedReceiptTitle(noted)}.'
      : 'Todavía no se anota'
          '${option == null ? '' : '; parece ${receiptOptionTitle(option)}'}. '
          'Lo anota la persona con el botón de la ficha, no tú.';
  return '[La persona pegó el comprobante de una transferencia ($paid) y la app '
      'le mostró su ficha. $went]';
}

/// En qué va con el banco.
String notedReceiptBank(NotedReceipt receipt) => switch (receipt.bankOn) {
      final day? => 'Salió el ${aheadShortDay(day)}',
      null => 'Por llegar',
    };
