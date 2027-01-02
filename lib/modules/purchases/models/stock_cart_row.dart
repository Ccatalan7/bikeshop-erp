import 'package:flutter/foundation.dart';

import '../../../shared/services/aliexpress_listing.dart' show aliItemId;
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../services/stock_needs_controller.dart';
import 'ali_offer.dart';
import 'ali_purchase_run.dart';
import 'ali_sale.dart';
import 'purchase_plan.dart';
import 'stock_cart.dart';
import 'stock_need.dart';
import 'stock_need_copy.dart';

String _money(double amount) => jobStepMoney(amount.roundToDouble());

/// Cuánto más se paga por llegar al cupón que sigue: `2 más por $119 · el cupón
/// pasa a $17.850`.
String stockBoostWords(StockBoost boost) {
  final more = boost.more.round();
  return '${boost.units} más '
      '${more >= 1 ? 'por ${_money(boost.more)}' : more == 0 ? 'por lo mismo' : 'y baja ${_money(-boost.more)}'}'
      ' · el cupón pasa a ${_money(boost.coupon.off * AliSale.tax)}';
}

/// Un repuesto que espera un trabajo, vaya o no en el pedido.
StockCartRow stockJobRow(StockOrder order, StockOrderJobLine job,
        {required DateTime now}) =>
    StockCartRow(
        line: job.edit.edit(units: job.quantity, from: job.buy),
        need: null,
        buys: job.buy,
        paid: job.net > 0 ? order.paid(job.net) : null,
        job: job,
        couponApart: order.sale != null,
        priceOf: order.paid,
        now: now);

/// Las líneas de un pedido como se leen: las del carro y las mismas que se compran
/// en AliExpress desde «Hoy» o desde el asistente. Primero lo que espera un
/// trabajo; al final, lo que hoy no tiene dónde comprarse.
List<StockCartRow> stockCartRows(StockOrder order,
    {required StockNeed? Function(String? key) needFor,
    PurchasePlan? plan,
    required DateTime now}) {
  final payback = order.payback;
  StockCartRow row(StockCartLine line,
          {StockNeed? need,
          StockNeedBuy? buy,
          double? paid,
          StockOrderJobLine? job,
          bool isOut = false}) =>
      StockCartRow(
          line: line,
          need: need,
          buys: buy,
          paid: paid,
          job: job,
          isOut: isOut,
          paybackMonths: isOut ? null : payback?.lines[line.needKey]?.months,
          couponApart: order.sale != null,
          plan: plan,
          priceOf: order.paid,
          now: now);
  return [
    for (final x in order.jobs)
      if (x.included) stockJobRow(order, x, now: now),
    for (final x in order.lines)
      row(x.edit,
          need: x.need, buy: x.buy, paid: x.net > 0 ? order.paid(x.net) : null),
    for (final line in order.added)
      row(line,
          need: needFor(line.needKey),
          buy: line.buy,
          paid: order.paidFor(line)),
    for (final line in order.apart)
      row(line,
          need: needFor(line.needKey),
          buy: line.buy,
          paid: order.paidFor(line),
          job: order.jobs
              .where((job) => job.part.id == line.jobPartId)
              .firstOrNull,
          isOut: true),
  ];
}

/// Una línea del carro con lo que se sabe de ella hoy: cuánto se paga, dónde se
/// compra, para cuánto alcanza y qué falta mirar.
@immutable
class StockCartRow {
  const StockCartRow({
    required this.line,
    required this.need,
    required this.buys,
    required this.paid,
    required this.priceOf,
    required this.now,
    this.job,
    this.isOut = false,
    this.paybackMonths,
    this.couponApart = false,
    this.plan,
  });

  final StockCartLine line;
  final StockNeed? need;
  final DateTime now;

  /// El repuesto que espera un trabajo.
  final StockOrderJobLine? job;

  /// Hoy no tiene dónde comprarse: no va en la compra ni en su total.
  final bool isOut;
  final double? paybackMonths;

  /// Se puede comprar, y al decidir la compra entera se dejó fuera: quien la
  /// quiera igual la suma.
  bool get isSkipped => isOut && offer?.state == AliOfferState.skipped;

  /// Lo que se paga por un costo neto de este proveedor.
  final double Function(double net) priceOf;

  /// Lo que se paga por la línea. Nulo si no se sabe.
  final double? paid;

  /// El cupón va aparte y [paid] es su precio en la página.
  final bool couponApart;

  /// Cómo se decidió la compra entera.
  final PurchasePlan? plan;

  /// Por cuánto se multiplica un precio con el descuento habitual para decirlo como
  /// los demás, que van a su precio de la página.
  double get withoutCoupon => switch ((
        instead?.listCost ?? offer?.listCost,
        instead?.packCost ?? offer?.packCost
      )) {
        (final list?, final pack?) when couponApart && pack > 0 => list / pack,
        _ => 1,
      };

  /// Por qué se compra otra y no la de siempre, cuál se eligió si no había una, o qué
  /// conviene mirar: `En vez de ZTTO · 2 pares más por lo mismo`, `Shimano · deja el
  /// doble`, `TANKE también calza, $11.186 menos`.
  String? get hint {
    if (line.isListing || job != null || need == null) return null;
    final offer = this.offer;
    if (isChosen) {
      final brand = instead!.brand ?? 'Sin marca', why = instead!.why;
      // La marca no se dice dos veces: «Shimano, deja el doble».
      return why != null &&
              RegExp(RegExp.escape(brand), caseSensitive: false).hasMatch(why)
          ? why
          : [brand, if (why != null) why].join(' · ');
    }
    if (offer?.usual case final usual? when offer!.buyable) {
      return [
        'En vez de ${usual.brand ?? 'la de siempre'}',
        if (offer.why case final why?) why,
      ].join(' · ');
    }
    if (plan?.brandFor(line.needKey) case final found? when !isOut) {
      return '${found.brand ?? 'Otra marca'} también calza, '
          '${_money(found.saves)} menos';
    }
    return plan?.leftFor(line.needKey)?.why;
  }

  /// De una línea del catálogo, su ficha y dónde está.
  final StockNeedBuy? buys;

  /// Lo que AliExpress cobra hoy por lo mismo que se compró antes, o por la
  /// publicación que se eligió.
  AliOffer? get offer => line.isListing ? line.official : buys?.ali;

  /// La otra publicación donde se compra: en la de siempre hoy no se puede, o
  /// nunca se supo cuál era.
  AliOtherListing? get instead =>
      line.isListing ? null : buys?.insteadFor(line.quantity);

  /// Se eligió entre todas las que calzan, y no reemplaza a una que se compraba.
  bool get isChosen => instead?.fits == true;

  /// Nunca quedó en qué publicación se compró y ésta se encontró sola: falta
  /// mirar que sea la misma. Una que se eligió por calzar ya está mirada.
  AliOtherListing? get found => offer == null && !isChosen ? instead : null;

  /// Lo mismo por menos en otra publicación. A la que alguien ya eligió no se le
  /// busca otra.
  AliOtherListing? get other => switch (buys?.other) {
        final other?
            when !line.isListing &&
                instead == null &&
                other.worthFor(offer, line.quantity) =>
          other,
        _ => null,
      };

  /// Lo que sale en [other] con la cantidad del carro.
  double otherTotal(AliOtherListing other) => couponApart
      ? other.listTotalFor(line.quantity)
      : other.totalFor(line.quantity);

  /// Una que puede ser la misma, si no hay otra que sí.
  AliOtherListing? get maybe => switch (buys?.maybe) {
        final maybe?
            when !line.isListing &&
                offer?.buyable != true &&
                instead == null &&
                line.quantity > 0 &&
                maybe.enoughFor(line.quantity) =>
          maybe,
        _ => null,
      };

  /// La opción que se va a comprar, con lo que se sabe de ella: es la misma que abre
  /// [step], no la de siempre cuando hoy se compra en otra.
  ({
    String itemId,
    String skuId,
    String? brand,
    String? variant,
    String? photoUrl,
    String? store,
    double? rating
  })? get bought {
    if (instead case final other?) {
      return (
        itemId: other.itemId,
        skuId: other.skuId,
        brand: other.brand,
        variant: other.variant,
        photoUrl: other.photoUrl,
        store: other.store,
        rating: other.rating
      );
    }
    final offer = this.offer;
    return offer == null
        ? null
        : (
            itemId: offer.itemId,
            skuId: offer.skuId,
            brand: offer.brand,
            variant: offer.variant,
            photoUrl: offer.photoUrl,
            store: offer.store,
            rating: offer.rating
          );
  }

  /// La publicación elegida, o la que se compró antes.
  Uri? get link => line.isListing
      ? Uri.tryParse(line.listing?['url']?.toString() ?? '')
      : instead?.url ?? offer?.url;

  bool get buyable => line.isListing ? line.buyable : line.buyable || _goes;
  bool get _goes => buys?.buyableFor(line.quantity) ?? false;

  DateTime? get arrivesFrom =>
      instead?.arrivesFrom ??
      (line.isListing ? line.arrivesFrom : offer?.arrivesFrom);
  DateTime? get arrivesTo =>
      instead?.arrivesTo ??
      (line.isListing ? line.arrivesTo : offer?.arrivesTo);
  bool get over => need?.byEye == false && (need?.months ?? 0) > 12;

  /// De la elegida en el navegador, lo que falta saber para decir que calza.
  String? get unclear => switch (line.listing?['verdict']) {
        null || 'match' => null,
        final verdict => [
            verdict == 'conflict' ? 'No calza' : 'Falta saber',
            if (line.listing?['reason'] case final reason?) '$reason',
          ].join(' · '),
      };

  /// Alguien tiene que mirarla antes de darla por lista.
  bool get isToCheck => !isOut && (found != null || unclear != null);

  /// Cuántas trae el paquete que se compra.
  int get _perPack =>
      instead?.units ??
      (offer?.buyable == true ? offer!.units : line.packSize ?? 1);
  int get _packs => (line.quantity / _perPack).ceil();

  /// Las que llegan: de un paquete de cuatro no se compran dos.
  int get units => _packs * _perPack;

  /// Lo mismo en la compra que se abre en AliExpress. Sólo si es [buyable].
  AliPurchaseStep get step {
    final instead = this.instead;
    final url = link!;
    return AliPurchaseStep(
      key: line.key,
      title: title,
      itemId: aliItemId(url) ?? '',
      url: url,
      skuId: instead?.skuId ?? line.skuId ?? offer?.skuId,
      productId: line.productId ?? buys?.productId,
      variant:
          instead != null ? instead.variant : line.variant ?? offer?.variant,
      units: units,
      packs: _packs,
      store:
          instead?.store ?? offer?.store ?? line.listing?['store']?.toString(),
      photoUrl: photoUrl,
      paid: paid,
      toConfirm: found != null,
    );
  }

  String? get photoUrl =>
      line.photoUrl ??
      buys?.imageUrl ??
      offer?.photoUrl ??
      instead?.photoUrl ??
      maybe?.photoUrl;

  /// Qué es, como lo dice el taller. Lo elegido a mano lleva su nombre.
  String get title => switch ((job, line.kind, need)) {
        (final job?, _, _) => stockProductName(job.part.name),
        (_, 'need', final need?) => need.label,
        _ => stockProductName(line.buy == null && !line.isListing
            ? buys?.name ?? need?.label ?? line.title
            : line.title),
      };

  /// La ficha del catálogo, si el título no es ella misma.
  String? get productName => switch (buys?.name) {
        final name? when name.isNotEmpty && stockProductName(name) != title =>
          stockProductName(name),
        _ => null,
      };

  /// Lo que queda y cómo sale: `Quedan 7 · salen 5 al mes`.
  String? get left {
    if (job case final job?) {
      return stockOrderJobDetail(job.job, job.part, now: now.toUtc());
    }
    final need = this.need;
    if (need == null) {
      return line.isListing
          ? line.variant
          : switch (line.buy?.stock) {
              null => null,
              final stock when stock <= 0 => 'No queda',
              1 => 'Queda 1',
              final stock => 'Quedan $stock',
            };
    }
    final each = (line.buy ?? buys ?? need.buy)?.contents ?? 1;
    return [
      if (!need.byEye) ...[
        stockLeft(need),
        if (stockComing(need) case final coming?) coming,
      ] else if (each > 1)
        'Caja de $each'
      else
        'Sin contar',
      if (stockUse(need) case final use?) use,
      // Se dice sólo cuando demora: de lo que rota rápido, lo normal no informa.
      if (paybackMonths case final months? when months > 3)
        'la plata vuelve en ${stockLasts(months)}',
    ].join(' · ');
  }

  /// Para cuántos meses alcanza con lo que se lleva. De lo que no se cuenta, sólo
  /// lo de este pedido: una caja de cien son cien.
  double? get months {
    final n = need;
    if (n == null || n.perMonth <= 0 || line.quantity <= 0) return null;
    if (!line.coversNeed) return null;
    return n.byEye
        ? units * ((line.buy ?? buys ?? n.buy)?.contents ?? 1) / n.perMonth
        : stockMonthsWith(n, units);
  }

  /// `para 3 meses`.
  String? get reach => switch (months) {
        null => null,
        final months => stockReach(months),
      };

  /// Lo del catálogo que no se compra en AliExpress: su precio lo dice el
  /// proveedor.
  StockNeedBuy? get _bought => line.isListing || offer != null ? null : buys;

  /// Nunca se le ha comprado, o hace más de un año: hay que confirmarlo.
  bool get unsure =>
      instead == null &&
      _bought != null &&
      !stockCostIsFresh(_bought!.costOn, now: now);

  /// Por qué hoy no se puede comprar.
  String? get blocked => switch ((offer, _bought)) {
        _ when instead != null => null,
        _ when isOut && maybe != null =>
          'En duda · ${aliDoubt(maybe!.doubt ?? '').toLowerCase()}',
        _ when isSkipped => offer!.why ?? offer!.state.label,
        (final offer?, _) when !offer.buyable => offer.state.label,
        (final offer?, _) when !offer.sells(line.quantity) => switch (
              offer.stock! * offer.units) {
            <= 0 => 'Sin stock',
            1 => 'Queda 1 en AliExpress',
            final left => 'Quedan $left en AliExpress',
          },
        (_, final buy?) when buy.gone => stockGone(buy.goneBrand, starts: true),
        _ when isOut =>
          line.isListing ? 'Sin precio de hoy' : 'Sin publicación',
        _ => null,
      };

  /// Lo que se paga por cada una, con lo que se lleva.
  double? get each => paid == null || units <= 0 ? null : paid! / units;

  /// Cuánto subió o bajó cada una desde la última compra, o nulo si casi nada. De
  /// lo que hoy no se puede comprar no importa, y contra otra marca no dice nada.
  double? get change {
    if (blocked != null || isChosen) return null;
    final offer = instead == null ? this.offer : null;
    final now =
        offer?.changeFor(line.quantity) ?? _insteadChange ?? _bought?.change;
    final guessed = offer != null ? offer.listCost : instead?.listCost;
    return now == null || now.abs() < (guessed == null ? 0.03 : 0.15)
        ? null
        : now;
  }

  /// Contra lo que se pagó la última vez o, si no hay, el costo de la ficha.
  double? get _insteadChange {
    final now = instead?.unitCostFor(line.quantity);
    final before = offer?.paid ?? _bought?.cost ?? 0;
    return now == null || before <= 0 ? null : now / before - 1;
  }

  /// `subió 19 %`, `bajó 8 %`.
  String? get moved => switch (change) {
        null => null,
        final change => '${change > 0 ? 'subió' : 'bajó'} '
            '${(change.abs() * 100).round()} %',
      };

  /// Lo bastante como para mirarlo.
  bool get roseALot => (change ?? 0) >= 0.25;

  /// Lo que acompaña al precio: cuánto es sin el descuento que ya trae restado o,
  /// de lo que no se compra en AliExpress, de dónde sale.
  String? get priceNote {
    if (_bought case final buy? when instead == null) {
      return buy.cost > 0 ? stockCostSource(buy, now: now) : null;
    }
    final full = couponApart ? null : offer?.listUnitCostFor(line.quantity);
    return full == null ? null : 'sin cupón ${_money(priceOf(full))}';
  }

  /// Lo que costó antes cada una, y cuándo.
  ({String value, String? note})? get before {
    final buy = buys, offer = this.offer;
    final on = offer?.boughtOn ?? buy?.boughtOn;
    final day = on == null ? null : stockDay(on, now: now);
    final usual = offer != null || instead != null || isOut ? buy?.cost : null;
    return switch ((offer?.paid ?? usual, buy?.today?.before)) {
      (final paid?, _) when paid > 0 => (
          value: _money(priceOf(paid)),
          note: day ?? 'costo de la ficha'
        ),
      (_, final paid?) => (value: _money(priceOf(paid)), note: day),
      _ => null,
    };
  }

  /// Cómo viene: `2 paquetes de 4`.
  String? get packs => switch ((instead, offer)) {
        (final instead?, _) => aliOtherPacks(instead, line.quantity),
        (_, final offer?) when offer.buyable => aliPacks(offer, line.quantity),
        _ when (line.packSize ?? 1) > 1 => '${line.packSize} por paquete',
        _ => null,
      };
}
