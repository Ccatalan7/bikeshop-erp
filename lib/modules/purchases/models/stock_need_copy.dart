import '../../../shared/utils/shop_time.dart';
import 'ali_offer.dart';
import 'ali_sale.dart';
import 'stock_need.dart';

// Cómo se lee «Lo que no puede faltar»: en qué grupo va cada cosa y con qué
// palabras. Etiquetas y cifras, nunca frases.

/// En qué parte de la lista va una necesidad.
enum StockNeedGroup {
  missing('Falta', null),

  /// Todavía alcanza, pero conviene sumarlo si a ese proveedor ya se le pide
  /// algo: el flete se paga igual.
  tight('Justo', 'para sumar de paso'),

  /// Insumos que el ERP no descuenta y nadie ha mirado en un mes.
  look('Por mirar', 'en el estante'),
  gone('No queda', null),
  over('Sobra', 'para más de un año'),
  fine('Bien', null);

  const StockNeedGroup(this.label, this.note);

  final String label;
  final String? note;
}

StockNeedGroup stockGroupOf(StockNeed need) {
  if (need.suggest > 0) return StockNeedGroup.missing;
  // Lo que nunca se ha comprado no tiene a quién sumarle nada.
  if (need.topup > 0 && need.buy != null) return StockNeedGroup.tight;
  if (need.state == StockNeedState.unseen) {
    // Un insumo que casi no se usa no hay que ir a mirarlo.
    return need.rhythm == StockRhythm.always
        ? StockNeedGroup.look
        : StockNeedGroup.fine;
  }
  if (need.state == StockNeedState.over) return StockNeedGroup.over;
  if (need.rhythm != StockRhythm.always &&
      need.state == StockNeedState.none &&
      need.coming <= 0) {
    return StockNeedGroup.gone;
  }
  return StockNeedGroup.fine;
}

/// En «Falta» manda el margen esperado por peso. A igual valor, y con la
/// regla anterior, primero lo agotado y luego lo que más se mueve.
List<(StockNeedGroup, List<StockNeed>)> stockGroups(Iterable<StockNeed> needs) {
  final byGroup = <StockNeedGroup, List<StockNeed>>{};
  for (final need in needs) {
    byGroup.putIfAbsent(stockGroupOf(need), () => []).add(need);
  }
  int byUse(StockNeed a, StockNeed b) {
    final byMonth = b.perMonth.compareTo(a.perMonth);
    return byMonth != 0 ? byMonth : a.label.compareTo(b.label);
  }

  return [
    for (final group in StockNeedGroup.values)
      if (byGroup[group] case final members?)
        (
          group,
          members
            ..sort(switch (group) {
              StockNeedGroup.missing => (a, b) {
                  final worth = (b.worth ?? -1).compareTo(a.worth ?? -1);
                  if (worth != 0) return worth;
                  final empty = (a.state == StockNeedState.none ? 0 : 1)
                      .compareTo(b.state == StockNeedState.none ? 0 : 1);
                  if (empty != 0) return empty;
                  final use = byUse(a, b);
                  return use != 0 ? use : a.key.compareTo(b.key);
                },
              StockNeedGroup.over => (a, b) =>
                  (b.months ?? 999).compareTo(a.months ?? 999),
              _ => byUse,
            })
        ),
  ];
}

/// `2,2`, `3`, `0,3`.
String stockNumber(double value) {
  final text = value.toStringAsFixed(1);
  return (text.endsWith('.0') ? text.substring(0, text.length - 2) : text)
      .replaceAll('.', ',');
}

/// Para cuánto alcanza: `3 semanas`, `5 meses`, `2 años`. Nada si no se sabe.
String? stockLasts(double? months) {
  if (months == null) return null;
  if (months <= 0) return 'Nada';
  if (months < 2) {
    final weeks = (months * 4.35).round();
    if (weeks < 1) return 'Días';
    return weeks == 1 ? '1 semana' : '$weeks semanas';
  }
  if (months < 24) return '${months.round()} meses';
  return '${(months / 12).round()} años';
}

/// `27 oct`, y con año cuando no es de éste.
String stockDay(DateTime date, {required DateTime now}) {
  // Una compra trae sólo el día; un mensaje, la hora en UTC.
  final day = date.isUtc ? shopTime(date) : date;
  final text = '${day.day} ${_months[day.month - 1]}';
  return day.year == shopTime(now).year ? text : '$text ${day.year}';
}

/// `14–22 ene`, `28 ene – 6 feb`, `14 ene`. Lo que está por llegar no lleva
/// el año, aunque en diciembre sea el que viene.
String? stockDays(DateTime? from, DateTime? to) {
  if (from == null || to == null) return null;
  String day(DateTime date) => '${date.day} ${_months[date.month - 1]}';
  if (from == to) return day(to);
  return from.month == to.month
      ? '${from.day}–${day(to)}'
      : '${day(from)} – ${day(to)}';
}

/// `hoy 07:50`, `ayer 19:05`, `22 dic`.
String stockReadAt(DateTime at, {required DateTime now}) {
  final read = shopTime(at), today = shopTime(now);
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(read.year, read.month, read.day))
      .inDays;
  if (days > 1) return stockDay(at, now: now);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${days == 1 ? 'ayer' : 'hoy'} ${two(read.hour)}:${two(read.minute)}';
}

/// Cuándo hay cupones: `hasta el 7 de enero` si ya partió, `1 al 7 de enero` si
/// viene. Con [short], `hasta el 7 ene`.
String aliSaleDays(AliSale sale, {bool short = false}) {
  String day(DateTime date) => short
      ? '${date.day} ${_months[date.month - 1]}'
      : '${date.day} de ${_longMonths[date.month - 1]}';
  final from = sale.startsOn, to = sale.endsOn;
  if (sale.open) return 'hasta el ${day(to)}';
  return from.month == to.month
      ? '${from.day} al ${day(to)}'
      : '${day(from)} al ${day(to)}';
}

/// Cómo viene: `2 paquetes de 4`, `Viene en juego`. Nada si es de a uno.
String? aliPacks(AliOffer offer, int quantity) {
  if (offer.share < 1) return 'Viene en juego';
  if (offer.units == 1) return null;
  final packs = offer.packsFor(quantity);
  return '$packs ${packs == 1 ? 'paquete' : 'paquetes'} de ${offer.units}';
}

/// Quién vende lo mismo en otra publicación: `TANKE Store · 4,7 · 88 vendidos ·
/// 3 paquetes de 2`. AliExpress redondea las ventas desde 500: ahí van con un +.
String aliOtherFacts(AliOtherListing other, int quantity) {
  final packs = other.packsFor(quantity), sold = other.sold;
  return [
    if (other.store case final store?) store,
    if (other.rating case final rating?) stockNumber(rating),
    if (sold != null)
      '${sold.toString().replaceAll(RegExp(r'\B(?=(\d{3})+$)'), '.')}'
          '${sold < 500 ? '' : '+'} vendidos',
    if (other.units > 1)
      '$packs ${packs == 1 ? 'paquete' : 'paquetes'} de ${other.units}',
  ].join(' · ');
}

/// `14 %`: cuánto subió o bajó desde la última compra. Nada si casi no se
/// movió, y con un descuento estimado eso es menos de 15 %: el de cada compra se
/// mueve así de por sí. Hacia dónde lo dice la flecha.
String? aliChange(AliOffer offer, int quantity) {
  final change = offer.changeFor(quantity);
  final still = offer.listCost == null ? 0.03 : 0.15;
  if (change == null || change.abs() < still) return null;
  return '${(change.abs() * 100).round()} %';
}

/// `visto hoy`, `visto hace 3 días`.
String stockSeenAgo(DateTime at, {required DateTime now}) {
  final seen = shopTime(at);
  final today = shopTime(now);
  final days = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(seen.year, seen.month, seen.day))
      .inDays;
  return switch (days) {
    <= 0 => 'visto hoy',
    1 => 'visto ayer',
    _ => 'visto hace $days días',
  };
}

/// Un nombre del catálogo en mayúsculas grita en una lista: se baja a
/// minúsculas con su primera letra grande, sin tocar medidas ni modelos.
String stockProductName(String name) {
  final letters = name.replaceAll(RegExp('[^A-Za-zÁÉÍÓÚÑáéíóúñ]'), '');
  if (letters.isEmpty) return name;
  final upper = letters.replaceAll(RegExp('[^A-ZÁÉÍÓÚÑ]'), '').length;
  if (upper / letters.length < 0.8) return name;
  return name.split(' ').map((word) {
    if (_particles.contains(word)) return word.toLowerCase();
    // «29X2.25», «HG41», «MTB»: con cifras o muy corta, queda igual.
    if (word.length <= 3 || word.contains(RegExp('[0-9]'))) return word;
    return word[0] + word.substring(1).toLowerCase();
  }).join(' ');
}

const _particles = {
  'A', 'AL', 'CON', 'DE', 'DEL', 'EN', 'LA', 'O', 'PARA', 'POR', 'SIN', 'Y', //
};

String stockMonth(DateTime day) => _months[day.month - 1];

const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];

const _longMonths = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];
