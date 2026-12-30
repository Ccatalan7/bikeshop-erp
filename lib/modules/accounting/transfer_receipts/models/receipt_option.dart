import 'transfer_receipt.dart';

/// A qué puede corresponder un comprobante, y cómo se le dice a la base al
/// anotarlo (`p_pays` de `transfer_receipt_note_v1`).
sealed class ReceiptOption {
  const ReceiptOption();

  /// Distingue una opción de otra en la pantalla.
  String get key;
  Map<String, Object?> get pays;

  @override
  bool operator ==(Object other) => other is ReceiptOption && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// El sueldo de una semana.
class WagesOption extends ReceiptOption {
  const WagesOption(this.week);

  final ReceiptWeek week;

  @override
  String get key => 'wages:${week.line}';

  @override
  Map<String, Object?> get pays => {
        'kind': 'wages',
        'voucher': week.voucher,
        'version': week.version,
        'line': week.line,
      };
}

/// Un anticipo de sueldo.
class AdvanceOption extends ReceiptOption {
  const AdvanceOption(this.party);

  final ReceiptParty party;

  @override
  String get key => 'advance:${party.id}';

  @override
  Map<String, Object?> get pays => {'kind': 'advance', 'employee': party.id};
}

/// Un sueldo que no se puede anotar desde aquí: la semana no está guardada, o es
/// de otro monto. Lleva a Nóminas.
class PayrollOption extends ReceiptOption {
  const PayrollOption();

  @override
  String get key => 'payroll';

  @override
  Map<String, Object?> get pays => throw StateError('Se paga en Nóminas');
}

/// Un pedido, una cotización o una compra de un proveedor.
class SupplyOption extends ReceiptOption {
  const SupplyOption(this.supply, {this.usesCredit = false});

  final ReceiptSupply supply;

  /// Se le descontó lo que tenía a favor el taller.
  final bool usesCredit;

  @override
  String get key => supply.key;

  @override
  Map<String, Object?> get pays => {
        'kind': 'supplier',
        'key': supply.key,
        if (usesCredit) 'dues': supply.dues,
      };
}

/// Un proveedor, sin saber de qué pedido: queda esperando su compra.
class SupplierOption extends ReceiptOption {
  const SupplierOption(this.party);

  final ReceiptParty party;

  @override
  String get key => 'supplier:${party.id}';

  @override
  Map<String, Object?> get pays => {'kind': 'supplier', 'key': key};
}

/// Una cuenta del mes.
class BillOption extends ReceiptOption {
  const BillOption(this.bill);

  final ReceiptBill bill;

  @override
  String get key => bill.key;

  @override
  Map<String, Object?> get pays => {'kind': 'bill', 'key': bill.key};
}

/// Otro gasto. Sin [account], falta decir de qué es.
class ExpenseOption extends ReceiptOption {
  const ExpenseOption({this.party, this.account});

  final ReceiptParty? party;
  final ReceiptAccount? account;

  ExpenseOption of(ReceiptAccount account) =>
      ExpenseOption(party: party, account: account);

  @override
  String get key => 'expense';

  @override
  Map<String, Object?> get pays => {
        'kind': 'expense',
        if (party?.kind == ReceiptPartyKind.supplier) 'supplier': party!.id,
        if (party?.kind == ReceiptPartyKind.payee) 'name': party!.name,
        if (account != null) 'account': account!.id,
      };
}

/// Un pago que ya está en el libro: se le guarda el comprobante y nada más.
class RegisteredOption extends ReceiptOption {
  const RegisteredOption(this.payment);

  final RegisteredPayment payment;

  @override
  String get key => 'registered:${payment.targetId}';

  @override
  Map<String, Object?> get pays => {
        'kind': 'linked',
        'target_kind': payment.targetKind,
        'target_id': payment.targetId,
      };
}
