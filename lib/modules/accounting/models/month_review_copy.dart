import '../../../shared/utils/shop_time.dart';
import 'cash_ahead_copy.dart';
import 'cash_count_copy.dart';
import 'month_review.dart';

// Con qué palabras se muestra un mes: etiquetas, cifras y estados.

/// Qué dice la cifra grande: `En noviembre quedaron`, `En abril faltaron` y, el
/// que va corriendo, `En diciembre, hasta el 17, faltan`.
String monthFigureLabel(MonthMark mark, {required DateTime today}) {
  final name = aheadMonth(mark.month, today: today);
  final short = mark.result < 0;
  return mark.partial
      ? 'En $name, hasta el ${today.day}, ${short ? 'faltan' : 'quedan'}'
      : 'En $name ${short ? 'faltaron' : 'quedaron'}';
}

/// Contra el mes anterior, con su propia cifra: entre dos meses en que faltó,
/// «$200.000 más» se lee al revés.
String monthBeforeLabel(MonthMark before, {required DateTime today}) =>
    '${monthFigureLabel(before, today: today)} '
    '${cashMoney(before.result.abs())}';

/// Un mes entero, para quien no ve las barras: `En octubre quedaron $41.555`.
String monthSpoken(MonthMark mark, {required DateTime today}) =>
    monthBeforeLabel(mark, today: today);

/// `827`, `−258`: miles de pesos, para una barra angosta.
String monthThousands(int amount) {
  final thousands = (amount.abs() / 1000).round();
  return '${amount < 0 && thousands > 0 ? '−' : ''}'
      '${cashMoney(thousands).substring(1)}';
}

/// Lo que quedó, con su estado: la última línea de la cuenta.
String monthLeftTitle(MonthMark mark) => mark.partial
    ? (mark.result < 0 ? 'Faltan' : 'Quedan')
    : (mark.result < 0 ? 'Faltaron' : 'Quedaron');

String monthPartTitle(MonthPartKind kind) => switch (kind) {
      MonthPartKind.sales => 'Vendido, sin IVA',
      MonthPartKind.goods => 'Mercadería',
      MonthPartKind.wages => 'Sueldos',
      MonthPartKind.rent => 'Arriendo',
      MonthPartKind.other => 'Otros gastos',
    };

/// Cuánto cambió una parte y qué línea la movió: `$195.711 menos`,
/// `Repuestos −$235.246`.
List<String> monthPartFacts(MonthPart part, {required bool partial}) {
  final change = part.change;
  final driver = part.driver;
  return [
    if (part.estimated)
      switch (part.kind) {
        MonthPartKind.wages => 'Según las horas marcadas',
        MonthPartKind.rent => 'Según el último arriendo',
        _ => 'Estimado',
      }
    else if (partial && part.kind == MonthPartKind.rent)
      'Lo que va del mes',
    if (change != null)
      change.abs() < 100
          ? 'Igual'
          : '${cashMoney(change.abs())} ${change < 0 ? 'menos' : 'más'}',
    if (driver != null) '${driver.label} ${cashSigned(driver.change)}',
  ];
}

/// Algo que falta para creerle al mes: qué es y en qué está.
({String title, List<String> facts}) monthCheckText(
  MonthCheck check, {
  required DateTime today,
}) {
  final amount = cashMoney((check.amount ?? 0).abs());
  return switch (check.kind) {
    MonthCheckKind.statement => (
        title: 'Cartola',
        facts: [
          if (check.on case final on?)
            'Llega hasta el ${aheadDay(on, today: today)}'
          else
            'Sin cargar',
        ],
      ),
    MonthCheckKind.bank => (
        title: 'Banco',
        facts: [
          check.count == 1
              ? '1 movimiento sin explicar'
              : '${check.count} movimientos sin explicar',
          amount,
        ],
      ),
    MonthCheckKind.cash => (
        title: 'Caja',
        facts: [
          '${(check.amount ?? 0) < 0 ? 'Sobraron' : 'Faltaron'} $amount',
          'sin explicar',
        ],
      ),
    MonthCheckKind.wages => (title: 'Sueldos', facts: ['Sin anotar']),
    MonthCheckKind.rent => (title: 'Arriendo', facts: ['Sin anotar']),
    MonthCheckKind.bill => (
        title: check.title ?? 'Un pago',
        facts: [amount, _due(check, today: today)],
      ),
    MonthCheckKind.owed => (
        title: 'Ventas por cobrar',
        facts: [check.count == 1 ? '1 venta' : '${check.count} ventas', amount],
      ),
  };
}

String _due(MonthCheck check, {required DateTime today}) {
  final on = check.on;
  if (!check.waiting || on == null) return 'no aparece pagado';
  if (on.isBefore(today)) return 'venció el ${aheadDay(on, today: today)}';
  final when = aheadWhen(on, today: today);
  return when == 'hoy' || when == 'mañana' ? 'vence $when' : 'vence el $when';
}

/// Dónde se arregla. Nulo si se abre ahí mismo.
String? monthCheckRoute(MonthCheck check) => switch (check.kind) {
      MonthCheckKind.statement ||
      MonthCheckKind.bank =>
        check.lines.isEmpty ? '/accounting/bank-reconciliation' : null,
      MonthCheckKind.cash => '/accounting/cash',
      MonthCheckKind.wages => '/hr/payroll',
      MonthCheckKind.rent => '/accounting/expenses',
      MonthCheckKind.bill => Uri(
          path: '/accounting/available',
          queryParameters: {'bill': check.billKey ?? ''},
        ).toString(),
      MonthCheckKind.owed => null,
    };

/// Adónde lleva uno de los que hay que mirar.
String monthCheckLineRoute(MonthCheck check, MonthCheckLine line) =>
    line.id == null
        ? '/accounting/bank-reconciliation'
        : '/sales/invoices/${line.id}';

/// Su número y su día. Es de un mes abierto: el año ya se sabe.
List<String> monthCheckLineFacts(MonthCheckLine line) => [
      if (line.number case final number?) number,
      if (line.on case final on?) aheadDay(on, today: on),
    ];

/// `Gasto del 5 de noviembre`.
String monthLateFact(MonthLate late) => [
      late.isExpense ? 'Gasto' : 'Asiento',
      if (late.on case final on?) 'del ${aheadDay(on, today: on)}',
    ].join(' ');

/// `Cerrado el 4 de diciembre`.
String monthClosedLabel(DateTime closedAt, {required DateTime today}) {
  final day = shopTime(closedAt);
  return 'Cerrado el '
      '${aheadDay(DateTime.utc(day.year, day.month, day.day), today: today)}';
}
