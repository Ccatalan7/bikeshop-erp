import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import 'cash_count.dart';

// Con qué palabras se muestra la caja: etiquetas, cifras y estados. Las horas
// son las del taller, esté donde esté quien mira.

String cashMoney(int amount) => jobStepMoney(amount.toDouble());

/// `−$13.150` o `+$20.000`: cuánto mueve la caja.
String cashSigned(int amount) =>
    '${amount < 0 ? '−' : '+'}${cashMoney(amount.abs())}';

String cashStateLabel(CashState state) => switch (state) {
      CashState.even => 'Cuadra',
      CashState.short => 'Faltan',
      CashState.over => 'Sobran',
    };

/// Cómo quedó un conteo ya guardado: `Cuadra`, `Faltaron $9.000`.
String cashOutcome(CashCount count) => switch (count.state) {
      CashState.even => 'Cuadra',
      CashState.short => 'Faltaron ${cashMoney(-count.difference)}',
      CashState.over => 'Sobraron ${cashMoney(count.difference)}',
    };

/// Lo que se ve al guardar: `Caja contada · cuadra`.
String cashSavedLabel(CashCount count) =>
    'Caja contada · ${switch (count.state) {
      CashState.even => 'cuadra',
      CashState.short => 'faltan ${cashMoney(-count.difference)}',
      CashState.over => 'sobran ${cashMoney(count.difference)}',
    }}';

/// `hoy`, `ayer`, `9 de diciembre`, `2 de diciembre de 2025`.
String cashDay(DateTime at, {required DateTime now}) {
  final day = shopTime(at);
  final today = shopTime(now);
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(day.year, day.month, day.day))
      .inDays;
  if (days == 0) return 'hoy';
  if (days == 1) return 'ayer';
  return '${day.day} de ${_months[day.month - 1]}'
      '${day.year == today.year ? '' : ' de ${day.year}'}';
}

/// Desde cuándo: `ayer`, `el 9 de diciembre`.
String cashSinceDay(DateTime at, {required DateTime now}) {
  final day = cashDay(at, now: now);
  return day == 'hoy' || day == 'ayer' ? day : 'el $day';
}

/// Lo mismo para una fecha sin hora (el día de un asiento): no se corre de día
/// al pasarla al reloj del taller.
String cashPlainDay(DateTime day, {required DateTime now}) =>
    cashDay(_noon(day), now: now);

String cashSincePlainDay(DateTime day, {required DateTime now}) =>
    cashSinceDay(_noon(day), now: now);

DateTime _noon(DateTime day) =>
    shopClockToUtc(day.year, day.month, day.day, 12);

/// `ayer 17:42`, o sólo el día si se anotó en otro: esa hora no es la suya.
String? cashWhen({DateTime? day, DateTime? at, required DateTime now}) {
  if (at == null) return day == null ? null : cashPlainDay(day, now: now);
  final clock = shopTime(at);
  final own = day == null ||
      (day.year, day.month, day.day) == (clock.year, clock.month, clock.day);
  return own
      ? '${cashDay(at, now: now)} ${cashClock(at)}'
      : cashPlainDay(day, now: now);
}

/// `16 dic`, y con su año si es otro.
String cashShortDay(DateTime at, {required DateTime now}) {
  final day = shopTime(at);
  final short = '${day.day} ${_months[day.month - 1].substring(0, 3)}';
  return day.year == shopTime(now).year ? short : '$short ${day.year}';
}

String cashClock(DateTime at) {
  final local = shopTime(at);
  return '${local.hour}:${local.minute.toString().padLeft(2, '0')}';
}

/// `Contada hoy, 19:34 · Vicente`. Un conteo dicho por mensaje no tiene hora
/// de pantalla: `Contada el 9 de diciembre · por mensaje`.
String cashCountedLabel(CashCount count, {required DateTime now}) {
  final day = cashDay(count.at, now: now);
  final when = day == 'hoy' || day == 'ayer' ? day : 'el $day';
  return [
    count.fromChat ? 'Contada $when' : 'Contada $when, ${cashClock(count.at)}',
    if (count.fromChat)
      'por mensaje'
    else if (cashFirstName(count.by) case final name?)
      name,
  ].join(' · ');
}

/// `Vicente`, aunque la empresa de envíos lo escriba «VICENTE LINDOR A».
String? cashFirstName(String? name) {
  final first = name?.trim().split(RegExp(r'\s+')).first ?? '';
  if (first.isEmpty) return null;
  return first[0].toUpperCase() + first.substring(1).toLowerCase();
}

/// Un renglón: qué es y sus datos.
typedef CashLine = ({String title, List<String> facts});

CashLine cashHintLine(CashHint hint, {required DateTime now}) {
  final at = hint.at;
  return switch (hint.kind) {
    CashHintKind.freight => (
        title: 'Flete de ${hint.supplier ?? 'un pedido'}',
        facts: [
          cashMoney(hint.amount.abs()),
          if (hint.carrier case final carrier?) carrier,
          if (cashFirstName(hint.receivedBy) case final name?)
            'lo recibió $name',
          if (cashWhen(at: at, now: now) case final moment?) moment,
        ],
      ),
    CashHintKind.saleTransferred => (
        title: 'Cobro de ${hint.customer ?? 'una venta'}',
        facts: [
          cashMoney(hint.amount.abs()),
          'llegó por transferencia',
          if (hint.number case final number?) number,
        ],
      ),
    CashHintKind.owes => (
        title: '${hint.customer ?? 'Un trabajo'} quedó debiendo',
        facts: [
          cashMoney(hint.amount.abs()),
          if (at != null) 'entregado ${cashDay(at, now: now)}',
          if (hint.jobNumber ?? hint.number case final number?) number,
        ],
      ),
  };
}

/// Qué dice su botón.
String cashHintAction(CashHint hint) => switch (hint.kind) {
      CashHintKind.freight => 'Anotar',
      CashHintKind.saleTransferred => 'Corregir',
      CashHintKind.owes => 'Cobrar',
    };

/// Lo que se anota con el conteo, como renglón.
CashLine cashItemLine(CashItem item) => (
      title: switch (item.kind) {
        CashItemKind.wage => 'A ${item.title}',
        CashItemKind.saleMethod => 'Cobro de ${item.title}',
        _ => item.title,
      },
      facts: [
        cashSigned(item.amount),
        switch (item.kind) {
          CashItemKind.freight => 'flete',
          CashItemKind.saleMethod => item.detail ?? 'fue en efectivo',
          CashItemKind.purchase =>
            (item.category ?? CashPurchaseCategory.other) ==
                    CashPurchaseCategory.other
                ? 'compra'
                : item.category!.label.toLowerCase(),
          CashItemKind.wage => 'a cuenta del sueldo',
          CashItemKind.deposit =>
            item.detail == null ? 'al banco' : 'se lo llevó ${item.detail}',
        },
      ],
    );

/// Lo mismo, ya guardado, en la historia de un conteo.
CashLine cashRecordedLine(CashRecorded item) => (
      title: switch (item.kind) {
        CashItemKind.wage => 'A ${item.title}',
        CashItemKind.saleMethod => 'Cobro de ${item.title}',
        _ => item.title,
      },
      facts: [
        if (!item.ok) 'no se pudo anotar',
        if (item.ok)
          if (item.amount case final amount?) cashSigned(amount),
        if (item.detail case final detail?)
          item.kind == CashItemKind.deposit ? 'se lo llevó $detail' : detail,
        if (item.number case final number?) number,
        if (item.late) 'anotado después',
      ],
    );

const List<String> _months = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];
