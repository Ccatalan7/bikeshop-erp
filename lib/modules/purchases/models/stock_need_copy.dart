import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../bikeshop/models/job_parts.dart';
import '../../bikeshop/models/job_parts_copy.dart' show jobPartDay;
import 'ali_offer.dart';
import 'ali_sale.dart';
import 'part_grade.dart';
import 'stock_need.dart';
import 'stock_offer.dart';

// Cómo se lee «Lo que no puede faltar»: en qué grupo va cada cosa y con qué
// palabras. Etiquetas y cifras, nunca frases.

/// En qué parte de la lista va una necesidad.
enum StockNeedGroup {
  missing('Falta', null),

  /// Vale la pena y hoy no alcanza la plata. Vuelve sola a «Falta».
  later('Para después', 'cuando haya más plata', folds: true),

  /// Todavía alcanza, pero conviene sumarlo si a ese proveedor ya se le pide
  /// algo: el flete se paga igual.
  tight('Justo', 'para sumar de paso'),

  /// Insumos que el ERP no descuenta y nadie ha mirado en un mes.
  look('Por mirar', 'en el estante'),
  gone('No queda', null, folds: true),
  over('Sobra', 'para más de un año', folds: true),
  fine('Bien', null, folds: true);

  const StockNeedGroup(this.label, this.note, {this.folds = false});

  final String label;
  final String? note;

  /// Parte cerrada: no hay nada que hacer ahí hoy.
  final bool folds;
}

StockNeedGroup stockGroupOf(StockNeed need) {
  if (need.suggest > 0) return StockNeedGroup.missing;
  if (need.waits) return StockNeedGroup.later;
  // Lo que nunca se ha comprado no tiene a quién sumarle nada.
  if (need.topup > 0 && need.buy != null) return StockNeedGroup.tight;
  if (need.state == StockNeedState.unseen) {
    // Un insumo que casi no se usa no hay que ir a mirarlo.
    return need.rhythm == StockRhythm.always
        ? StockNeedGroup.look
        : StockNeedGroup.fine;
  }
  if (need.state == StockNeedState.over) return StockNeedGroup.over;
  if (need.state == StockNeedState.none && need.coming <= 0) {
    return StockNeedGroup.gone;
  }
  return StockNeedGroup.fine;
}

/// En «Falta» y en «Para después» manda lo que devuelve la plata antes. A igual
/// valor, primero lo agotado y luego lo que más se mueve.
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
              StockNeedGroup.missing || StockNeedGroup.later => (a, b) {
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

/// Cada cuánto se vende: `9 al mes`, `2,3 al mes`, `cada 6 semanas`, `cada 4
/// meses`, `una al año`. «0,3 al mes» no le dice nada a nadie.
String stockPace(double perMonth) {
  if (perMonth <= 0) return '—';
  if (perMonth >= 0.95) {
    return '${perMonth >= 3 ? perMonth.round() : stockNumber(perMonth)} al mes';
  }
  final months = 1 / perMonth;
  if (months < 1.75) return 'cada ${(months * 4.345).round()} semanas';
  if (months >= 10.5) return 'una al año';
  return 'cada ${months.round()} meses';
}

/// Por qué espera algo que vale la pena: `Caro y lento: espera con el mes
/// apretado`. [money] es la plata que no alcanzó para todo.
String stockWaits(StockNeed need, double? money) {
  final slow = need.perMonth < 1 / 3;
  final why = switch (need) {
    _ when need.have > 0 => 'Todavía queda',
    _ when need.incoming > 0 => 'Ya viene',
    // Una sola se lleva buena parte de la vuelta.
    _ when slow && (need.buy?.cost ?? 0) * 40 > (money ?? double.infinity) =>
      'Caro y lento',
    _ when slow => 'Se vende poco',
    _ => 'Lo demás vuelve antes',
  };
  return '$why: espera con el mes apretado';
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

/// Para cuántos meses alcanzan lo que hay, lo que viene y [units] más.
double stockMonthsWith(StockNeed need, num units) =>
    ((need.have + need.onSite + need.coming + units) / need.perMonth)
        .clamp(0.0, double.infinity);

/// Para cuánto alcanza lo que se lleva: `para 3 meses`, `para 2 años`.
String stockReach(double months) => 'para ${stockLasts(months)!.toLowerCase()}';

/// Lo mismo en un pedido: `2,8 meses`, `3 semanas`, `Más de 2 años`.
String stockCovers(double months) {
  if (months > 24) return 'Más de 2 años';
  if (months < 1) return stockLasts(months) ?? '—';
  if (months == 1) return '1 mes';
  return '${stockNumber(months)} meses';
}

/// `No queda`, `Queda 1`, `Quedan 3`.
String stockLeft(StockNeed need) => switch (need.have) {
      <= 0 => 'No queda',
      1 => 'Queda 1',
      final left => 'Quedan $left',
    };

/// De qué trabajo es un repuesto y desde cuándo falta: `Ana · desde el 27 nov`.
String stockOrderJobDetail(JobParts job, JobPart part, {DateTime? now}) => [
      job.who ?? job.number ?? 'Un trabajo',
      part.heard != null
          ? 'pedido por confirmar'
          : 'desde ${jobPartDay(part.since, now: now ?? DateTime.now().toUtc())}',
    ].join(' · ');

/// Cómo sale: `salen 5 al mes`, `salen 6 al año`. Nada si casi no sale.
String? stockUse(StockNeed need) => switch (need.perMonth) {
      >= 1.5 => 'salen ${need.perMonth.round()} al mes',
      _ when need.perMonth * 12 >= 1.5 =>
        'salen ${(need.perMonth * 12).round()} al año',
      _ => null,
    };

/// Lo que ya se pidió: `viene 1`, `vienen 8`.
String? stockComing(StockNeed need) => switch (need.coming) {
      <= 0 => null,
      <= 1 => 'viene ${stockNumber(need.coming)}',
      final units => 'vienen ${stockNumber(units)}',
    };

/// `5 atrasadas · Distribuidora Norte · 10 dic`: cuántas, de quién y cuándo se
/// pidieron. Sin [now] no dice cuándo.
String stockLate(num units, String? supplier, DateTime? askedOn,
        {DateTime? now}) =>
    [
      units == 1 ? '1 atrasada' : '${stockNumber(units.toDouble())} atrasadas',
      if (supplier != null) supplier,
      if (askedOn != null && now != null) stockDay(askedOn, now: now),
    ].join(' · ');

/// `hoy no tiene` o, si dejó de traer esa marca, `ya no trae Shimano`. Con
/// [starts], parte la frase.
String stockGone(String? brand, {bool starts = false}) => brand == null
    ? '${starts ? 'Hoy' : 'hoy'} no tiene'
    : '${starts ? 'Ya' : 'ya'} no trae $brand';

/// Por qué algo que falta no va solo en el pedido de quien lo vende siempre:
/// `Distribuidora Norte hoy no tiene`, o lo que ya le debe.
String? stockHeld(StockNeed need, {DateTime? now}) {
  final buy = need.buy;
  if (buy == null || !buy.held) return null;
  if (buy.gone) {
    return '${buy.supplier ?? 'El de siempre'} ${stockGone(buy.goneBrand)}';
  }
  final owed = [
    for (final order in need.late)
      if (order.supplier == buy.supplier) order,
  ];
  if (owed.isEmpty) return 'Pedido atrasado · ${buy.supplier}';
  return stockLate(owed.fold(0.0, (sum, order) => sum + order.units),
      buy.supplier, owed.first.askedOn,
      now: now);
}

/// `llega 15 días antes`. Con [named], `llega 15 días antes que Distribuidora
/// Norte`.
String stockOfferSooner(StockOffer offer, {bool named = false}) => [
      'llega ${offer.sooner} días antes',
      if (named && offer.usualSupplier != null) 'que ${offer.usualSupplier}',
    ].join(' ');

/// Por qué conviene pedírselo a éste: cuánto antes llega o, si el de siempre no
/// lo tiene o ya lo debe, eso.
String stockOfferWhy(StockOrderOffer entry, {bool named = false}) =>
    stockHeld(entry.need) ?? stockOfferSooner(entry.offer, named: named);

/// Su nota: `3`, o `3 en vez de 4,5` si la de siempre tiene otra.
String? stockOfferGrade(StockOffer offer) => switch (offer.grade?.value) {
      null => null,
      final value => [
          partGradeText(value),
          if (offer.usualGrade case final usual? when usual != value)
            'en vez de ${partGradeText(usual)}',
        ].join(' '),
    };

/// Contra el de siempre: `+$162 c/u`, `−$480 c/u`, `Mismo precio`. De lo que
/// nunca se le ha comprado, `Por confirmar`.
String stockOfferPrice(StockOffer offer) => switch (offer.dearer) {
      null => offer.costOn == null ? 'Por confirmar' : 'Sin comparar',
      final more when more.abs() < 1 => 'Mismo precio',
      final more => '${more > 0 ? '+' : '−'}'
          '${jobStepMoney(more.abs().roundToDouble())} c/u',
    };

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
  final read = shopTime(at);
  final days = _daysSince(read, now: now);
  if (days > 1) return stockDay(at, now: now);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${days == 1 ? 'ayer' : 'hoy'} ${two(read.hour)}:${two(read.minute)}';
}

/// De cuándo es un precio: `hoy`, `ayer`, `22 dic`.
String stockPriceDay(DateTime on, {required DateTime now}) =>
    switch (_daysSince(on, now: now)) {
      <= 0 => 'hoy',
      1 => 'ayer',
      _ => stockDay(on, now: now),
    };

/// Días del calendario del taller desde ese día.
int _daysSince(DateTime day, {required DateTime now}) {
  final today = shopTime(now);
  return DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(day.year, day.month, day.day))
      .inDays;
}

/// De dónde sale el precio de cada una: `Su archivo · hoy`, `Su tienda · 22
/// dic`, `Última compra · 3 mar 2025`. De lo que nunca se le ha comprado, `Por
/// confirmar`.
String stockCostSource(StockNeedBuy buy, {required DateTime now}) {
  final on = buy.costOn;
  if (on == null) return 'Por confirmar';
  return [
    switch (buy.today?.from) {
      StockCostFrom.file => 'Su archivo',
      StockCostFrom.store => 'Su tienda',
      StockCostFrom.quote => 'Su cotización',
      null => 'Última compra',
    },
    stockPriceDay(on, now: now),
  ].join(' · ');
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

/// Quién vende lo mismo en otra publicación: `TANKE Store · 4,7 · 47 reseñas ·
/// 88 vendidos · 3 paquetes de 2`.
String aliOtherFacts(AliOtherListing other, int quantity) => [
      aliSeller(other),
      if (aliOtherPacks(other, quantity) case final packs?) packs,
    ].join(' · ');

/// `TANKE Store · 4,7 · 47 reseñas · 88 vendidos`. Con [sales] en falso, sin lo
/// que ha vendido.
String aliSeller(AliOtherListing other, {bool sales = true}) => [
      if (other.store case final store?) store,
      if (other.rating case final rating?) stockNumber(rating),
      if (other.reviews case final reviews?) _reviews(reviews),
      if (other.sold case final sold? when sales) _sold(sold),
    ].join(' · ');

/// Con qué antecedentes vende: `4,7 de 5 · 47 reseñas · 88 vendidos`.
String aliRecord(AliOtherListing other) => [
      if (other.rating case final rating?) '${stockNumber(rating)} de 5',
      if (other.reviews case final reviews?) _reviews(reviews),
      if (other.sold case final sold?) _sold(sold),
    ].join(' · ');

String _reviews(int value) =>
    '${aliThousands(value)} ${value == 1 ? 'reseña' : 'reseñas'}';

/// AliExpress redondea las ventas desde 500: ahí van con un +.
String _sold(int value) =>
    '${aliThousands(value)}${value < 500 ? '' : '+'} vendidos';

/// `2.591`.
String aliThousands(int value) =>
    value.toString().replaceAll(RegExp(r'\B(?=(\d{3})+$)'), '.');

/// `3 paquetes de 2`. Nada si viene de a una.
String? aliOtherPacks(AliOtherListing other, int quantity) {
  if (other.units == 1) return null;
  final packs = other.packsFor(quantity);
  return '$packs ${packs == 1 ? 'paquete' : 'paquetes'} de ${other.units}';
}

/// Una opción como se lee: `RT56 180 mm` de «Color: RT56 180 mm; Envíos desde:
/// China». Los vendedores ponen de todo en «Color».
String aliOption(String variant) => [
      for (final part in variant.split(';'))
        if (!part.contains(_shipsFrom))
          part
              .trim()
              .replaceFirst(RegExp(r'^colou?r:\s*', caseSensitive: false), ''),
    ].where((part) => part.isNotEmpty).join(' · ');

final _shipsFrom =
    RegExp(r'^\s*(env[ií]os? desde|ships from)\b', caseSensitive: false);

/// Cómo se paga traerla: `Con $2.300 de envío`. Uno gratis puede pedir un mínimo
/// por toda la compra: `Envío gratis desde $9.000`.
String aliShipping(AliOtherListing other, int quantity) => switch (other) {
      _ when other.shippingCost > 0 =>
        'Con ${jobStepMoney(other.shippingCost)} de envío',
      AliOtherListing(:final freeOver?)
          when other.totalFor(quantity) < freeOver =>
        'Envío gratis desde ${jobStepMoney(freeOver)}',
      _ => 'Envío incluido',
    };

/// Lo que falta saber de una publicación para decir que es la misma, con las
/// palabras de `aliexpress_finds.differs`.
String aliDoubt(String code) => switch (code) {
      'marca' => 'La marca',
      'modelo' => 'El modelo',
      'medida' => 'La medida',
      'material' => 'El material',
      'lado' => 'El lado',
      'color' => 'El color',
      'contenido' => 'Qué trae',
      'cantidad' => 'Cuántas trae',
      _ => 'Si es la misma',
    };

/// `14 %`: cuánto subió o bajó desde la última compra. Nada si casi no se
/// movió, y con un descuento estimado eso es menos de 15 %: el de cada compra se
/// mueve así de por sí. Hacia dónde lo dice la flecha.
String? aliChange(AliOffer offer, int quantity) =>
    stockChange(offer.changeFor(quantity),
        still: offer.listCost == null ? 0.03 : 0.15);

/// Lo mismo de cualquier proveedor. Bajo [still] no se movió.
String? stockChange(double? change, {double still = 0.03}) =>
    change == null || change.abs() < still
        ? null
        : '${(change.abs() * 100).round()} %';

/// `visto hoy`, `visto hace 3 días`.
String stockSeenAgo(DateTime at, {required DateTime now}) =>
    switch (_daysSince(shopTime(at), now: now)) {
      <= 0 => 'visto hoy',
      1 => 'visto ayer',
      final days => 'visto hace $days días',
    };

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
