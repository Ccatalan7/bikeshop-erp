import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../bikeshop/models/job_parts_copy.dart' show jobPartShortDay;
import 'supplier_due.dart';

/// `$6.000 a favor`, `1 biela izquierda`, `Reclamo por cámaras`.
String supplierDueTitle(SupplierDue due) {
  if (!due.isMoney) return '${due.quantity} ${_lower(due.item ?? 'pieza')}';
  final amount = due.amount;
  if (amount != null) return '${cashMoney(amount)} a favor';
  return due.item == null ? 'Reclamo' : 'Reclamo por ${_lower(due.item!)}';
}

/// Todo lo que debe, en una línea: `$6.000 · biela izquierda`. La plata va
/// sumada; lo que se dijo descontado ya no se cobra.
String supplierDuesLine(Iterable<SupplierDue> dues) {
  final pending = supplierDuesToAsk(dues);
  final money = pending
      .where((due) => due.isMoney)
      .fold(0, (sum, due) => sum + (due.amount ?? 0));
  final rest = [
    for (final due in pending)
      if (!due.isMoney)
        due.quantity == 1
            ? _lower(due.item ?? 'una pieza')
            : '${due.quantity} ${_lower(due.item ?? 'piezas')}'
      else if (due.amount == null)
        _lower(supplierDueTitle(due)),
  ];
  return [
    if (money > 0) cashMoney(money),
    ...rest.take(2),
    if (rest.length > 2) '${rest.length - 2} más',
  ].join(' · ');
}

/// Lo que todavía hay que cobrarle.
List<SupplierDue> supplierDuesToAsk(Iterable<SupplierDue> dues) => [
      for (final due in dues)
        if (!due.isDiscounted) due
    ];

/// `Factura 9001 · 14 oct`.
String supplierDueWhere(SupplierDue due, {required DateTime now}) => [
      if (due.invoice case final invoice?) 'Factura $invoice',
      if (due.since case final since?) jobPartShortDay(since, now: now),
    ].join(' · ');

/// Con qué se encabeza: lo que sólo se ha reclamado no es una deuda todavía.
String supplierDuesHeading(Iterable<SupplierDue> dues) =>
    dues.isNotEmpty && dues.every((due) => due.isClaimed)
        ? 'Reclamado'
        : 'Nos debe';

/// Cómo está, si no es simplemente que lo debe.
String? supplierDueState(SupplierDue due) => due.isDiscounted
    ? 'Descontado · falta ingresar esa compra'
    : due.isClaimed
        ? 'Reclamado · sin respuesta'
        : due.official != null
            ? 'Nota de crédito ${due.official}'
            : due.lacksDocument
                ? 'Falta su nota de crédito'
                : null;

/// Lo que se le recuerda al proveedor dentro de un pedido. Nulo si no debe nada.
///
/// `Quedaron de antes $6.000 a favor (factura 9001) y 1 biela izquierda que
/// faltó en la factura 9002: ¿los puede considerar en este pedido?`
String? supplierDuesInOrder(Iterable<SupplierDue> dues) {
  final said = _said(dues);
  if (said == null) return null;
  return 'Quedaron de antes ${said.text}: '
      '¿${said.many ? 'los' : 'lo'} puede considerar en este pedido'
      '${_document(dues)}?';
}

/// El mensaje que se le escribe cuando se le cobra por su cuenta. Si ya se
/// saludaron hoy, va directo.
String? supplierDuesReminder(
  Iterable<SupplierDue> dues, {
  String? greeting,
  bool greeted = false,
}) {
  final said = _said(dues);
  if (said == null) return null;
  final open =
      greeted ? 'Nos' : '${greeting == null ? 'Hola' : 'Hola $greeting'}, nos';
  return '$open quedaron pendientes ${said.text}. '
      '¿${said.many ? 'Los' : 'Lo'} puede considerar en el próximo pedido'
      '${_document(dues)}? Gracias.';
}

/// La nota de crédito formal se pide a quien cobró lo que no llegó.
String _document(Iterable<SupplierDue> dues) {
  final lacking = [
    for (final due in supplierDuesToAsk(dues))
      if (due.lacksDocument) due,
  ];
  if (lacking.isEmpty) return '';
  final invoices = {
    for (final due in lacking)
      if (due.invoice case final invoice?) invoice,
  };
  return ' y enviarme la nota de crédito'
      '${invoices.length == 1 ? ' de la factura ${invoices.single}' : ''}';
}

({String text, bool many})? _said(Iterable<SupplierDue> dues) {
  final parts = [
    for (final due in supplierDuesToAsk(dues))
      if (due.isMoney && due.amount != null)
        '${cashMoney(due.amount!)} a favor'
            '${due.invoice == null ? '' : ' (factura ${due.invoice})'}'
      else if (due.item != null)
        '${due.isMoney ? 'el valor de ' : ''}${_piece(due)}',
  ];
  if (parts.isEmpty) return null;
  return (
    text: parts.length == 1
        ? parts.single
        : '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}',
    many: parts.length > 1,
  );
}

/// `1 biela izquierda que faltó en la factura 9002`. Sin «×»: así se escribe
/// cada línea de lo que se está pidiendo, y la base las reconoce por eso.
String _piece(SupplierDue due) {
  final many = due.quantity > 1;
  final what = switch (due.reason) {
    'damaged' => many ? 'que llegaron con daño' : 'que llegó con daño',
    'swapped' => 'que no ${many ? 'eran' : 'era'} lo pedido',
    _ => many ? 'que faltaron' : 'que faltó',
  };
  return '${due.quantity} ${_lower(due.item!)} $what'
      '${due.invoice == null ? '' : ' en la factura ${due.invoice}'}';
}

/// `Biela izquierda` va dentro de una frase; `KMC X8` se deja como está.
String _lower(String text) =>
    text.length > 1 && text[1] == text[1].toLowerCase() && text[1] != ' '
        ? '${text[0].toLowerCase()}${text.substring(1)}'
        : text;
