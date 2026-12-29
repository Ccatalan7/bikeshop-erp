import '../../../shared/utils/shop_time.dart';
import '../../accounting/models/cash_ahead.dart' show BillSource;
import '../../accounting/models/cash_count_copy.dart'
    show cashMoney, cashPlainDay;
import 'supplier_due.dart';
import 'supplier_due_copy.dart' show supplierDuesInOrder;
import 'supplier_quote.dart';
import 'supplier_quote_copy.dart' show supplierQuoteQuestion;
import 'supplier_transfer.dart';

/// Con las mismas palabras que un pago en «Disponible».
String supplierTransferSourceLabel(SupplierTransferSource source) =>
    switch (source) {
      SupplierTransferSource.bank => BillSource.bank.label,
      SupplierTransferSource.cash => BillSource.cash.label,
      SupplierTransferSource.owner => BillSource.owner.label,
    };

/// `ayer · del banco`, `23 de diciembre · de la caja`.
String supplierAdvanceDetail(SupplierAdvance advance,
        {required DateTime now}) =>
    [
      cashPlainDay(advance.on, now: now),
      _lower(supplierTransferSourceLabel(advance.source)),
    ].join(' · ');

/// Lo que se lleva al banco: sólo cifras, como las recibe su formulario.
String supplierTransferCopyAmount(int amount) => '$amount';

/// Lo que se le escribe al proveedor con el comprobante. Si se le pagó menos de
/// lo que pidió, dice por qué: si no, lo ve como un pago incompleto.
String supplierTransferProofText(
  SupplierAdvance advance, {
  Iterable<SupplierDue> discounted = const [],
  String? greeting,
}) {
  final total = discounted.fold(0, (sum, due) => sum + (due.amount ?? 0));
  final invoices = {
    for (final due in discounted)
      if (due.invoice case final invoice?) invoice,
  };
  return '${greeting == null ? 'Hola' : 'Hola $greeting'}, ya está la '
      'transferencia por ${cashMoney(advance.amount)}'
      '${advance.ref == null ? '' : ' (${advance.ref})'}'
      '${total == 0 ? '' : ', descontando los ${cashMoney(total)} a favor'
          '${invoices.length == 1 ? ' de la factura ${invoices.single}' : ''}'}'
      '. Adjunto el comprobante. Gracias.';
}

/// Un solo mensaje con todo lo que falta antes de pagarle: lo que no viene en
/// esta cotización y, aparte, las piezas que quedaron de antes. Nulo si no falta
/// nada.
String? supplierTransferQuestion({
  required SupplierQuote? quote,
  required Iterable<SupplierDue> pieces,
  String? greeting,
  bool greeted = false,
}) {
  final gap = quote == null
      ? null
      : supplierQuoteQuestion(quote, greeting: greeting, greeted: greeted);
  final owed = supplierDuesInOrder(pieces);
  if (gap == null && owed == null) return null;
  if (gap != null) return [gap, owed].nonNulls.join('\n\n');
  return greeted
      ? owed
      : '${greeting == null ? 'Hola' : 'Hola $greeting'}, buen día. $owed';
}

/// El día del taller, sin hora: así se guarda cuándo salió la plata.
DateTime supplierTransferDay(DateTime now, {int daysAgo = 0}) {
  final local = shopTime(now);
  return DateTime(local.year, local.month, local.day - daysAgo);
}

String _lower(String text) =>
    text.isEmpty ? text : '${text[0].toLowerCase()}${text.substring(1)}';
