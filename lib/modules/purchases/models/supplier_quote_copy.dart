import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../bikeshop/models/job_parts_copy.dart' show jobPartShortDay;
import 'supplier_quote.dart';

/// `Cotización 400123 · mar 29`, `Pidió transferir · mar 1`.
String supplierQuoteHeading(SupplierQuote quote, {required DateTime now}) => [
      if (quote.isDetailed)
        quote.ref == null ? 'Cotización' : 'Cotización ${quote.ref}'
      else
        'Pidió transferir',
      jobPartShortDay(quote.at, now: now),
      if (quote.isNoted) 'pagada',
    ].join(' · ');

/// Lo que hay que mirar antes de pagar. Nulo si no se sabe contra qué
/// compararla.
String? supplierQuoteState(SupplierQuote quote) {
  final parts = [
    if (quote.missing.isNotEmpty)
      '${quote.missing.length == 1 ? 'falta' : 'faltan'} '
          '${quote.missing.length} de ${quote.asked}',
    if (quote.less.isNotEmpty) '${quote.less.length} en menor cantidad',
  ];
  if (parts.isNotEmpty) return parts.join(' · ');
  if (quote.isDetailed) return quote.asked > 0 ? 'viene todo' : null;
  final under = quote.under;
  if (under == null) return null;
  if (under.abs() <= 5) return 'igual que lo pedido';
  return '${cashMoney(under.abs())} ${under > 0 ? 'menos' : 'más'} '
      'que lo pedido';
}

/// `3`, `5 de 8`, `$13.700`.
String supplierQuoteLineValue(SupplierQuoteLine line) => line.now != null
    ? cashMoney(line.now!)
    : line.asked == null
        ? '${line.quantity}'
        : '${line.quantity} de ${line.asked}';

/// Cuánto falta de un producto: `faltan 8`, `falta 1`, `faltan 4 de 12`.
String supplierQuoteLineLack(SupplierQuoteLine line) {
  final asked = line.asked;
  final lacks = asked == null ? line.quantity : asked - line.quantity;
  return '${lacks == 1 ? 'falta' : 'faltan'} $lacks'
      '${asked == null ? '' : ' de $asked'}';
}

/// Cuánto más caro que la última vez, en neto: `subió $1.827`.
String supplierQuoteLineRise(SupplierQuoteLine line) {
  final was = line.was;
  final now = line.now;
  return was == null || now == null ? 'subió' : 'subió ${cashMoney(now - was)}';
}

/// `antes $12.800`.
String? supplierQuoteLineBefore(SupplierQuoteLine line) =>
    line.was == null ? null : 'antes ${cashMoney(line.was!)}';

/// Lo que se le escribe para que diga qué pasó con lo que falta. Nulo si no
/// falta nada. Sin «×»: así se escribe un pedido, y la base los reconoce por
/// eso.
///
/// `En la cotización 400123 no aparecen Luz delantera (3) ni Funda (1). ¿Los
/// puede agregar?`
String? supplierQuoteQuestion(
  SupplierQuote quote, {
  String? greeting,
  bool greeted = false,
}) {
  if (!quote.hasGap) return null;
  final open = greeted
      ? ''
      : '${greeting == null ? 'Hola' : 'Hola $greeting'}, buen día. ';
  final what =
      quote.ref == null ? 'En la cotización' : 'En la cotización ${quote.ref}';
  if (quote.missing.isEmpty && quote.less.isEmpty) {
    return '${open}El pedido sumaba ${cashMoney(quote.orderTotal!)} y el total '
        'quedó en ${cashMoney(quote.total)}. ¿Qué productos no vienen?';
  }
  final many = quote.missing.length + quote.less.length > 1;
  final said = [
    if (quote.missing.isNotEmpty)
      '${quote.missing.length > 1 ? 'no aparecen' : 'no aparece'} '
          '${_joined([
            for (final line in quote.missing) '${line.name} (${line.quantity})',
          ], last: 'ni')}',
    if (quote.less.isNotEmpty)
      _joined([
        for (final line in quote.less)
          'de ${line.name} vienen ${line.quantity} y pedimos ${line.asked}',
      ]),
  ];
  return '$open$what ${_joined(said)}. '
      '¿${many ? 'Los' : 'Lo'} puede agregar o ya no '
      '${many ? 'quedan' : 'queda'}?';
}

String _joined(List<String> parts, {String last = 'y'}) => parts.length < 2
    ? parts.join()
    : '${parts.sublist(0, parts.length - 1).join(', ')} $last ${parts.last}';
