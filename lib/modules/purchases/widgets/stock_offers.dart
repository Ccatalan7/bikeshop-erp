import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/stock_need_copy.dart';
import '../models/stock_offer.dart';
import 'stock_cart_table.dart';
import 'stock_controls.dart';

// Lo que falta y este proveedor también vende: en su carro, en el pedido de
// «Compras» y en el que se abre desde el repuesto de un trabajo.

/// Cuántas se muestran sin abrir el resto.
const int stockOffersShown = 3;

/// Por qué conviene sumarla: lo que queda y cuánto antes llega.
class _Why extends StatelessWidget {
  const _Why({required this.entry, required this.named, this.size = 12.4});

  final StockOrderOffer entry;

  /// Dice también quién es el de siempre.
  final bool named;
  final double size;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(
            text: stockLeft(entry.need),
            style: entry.need.have <= 0
                ? TextStyle(
                    fontWeight: FontWeight.w700, color: stockUrgentInk(context))
                : null,
          ),
          TextSpan(
              text: [
            '',
            if (stockComing(entry.need) case final coming?) coming,
            stockOfferWhy(entry, named: named),
          ].join(' · ')),
        ]),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: size,
          height: 1.3,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
}

/// Cuál es, con su nota.
class _What extends StatelessWidget {
  const _What({
    required this.offer,
    this.full = false,
    this.priced = false,
    this.size = 12.4,
  });

  final StockOffer offer;

  /// El nombre de la ficha y no sólo la marca, donde cabe.
  final bool full;

  /// Con la diferencia de precio, donde no va bajo el monto.
  final bool priced;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = stockProductName(offer.buy.name);
    final style = TextStyle(
      fontSize: size,
      height: 1.3,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final better = offer.better;
    final grade = [
      if (stockOfferGrade(offer) case final text?) ...[
        const TextSpan(text: ' '),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(Icons.star_rounded,
              size: size + 1.5, color: VinabikeThemeRoles.of(context).rating),
        ),
        TextSpan(
          text: ' $text',
          style: better == 0
              ? null
              : _tone(context, good: better > 0, weight: FontWeight.w600),
        ),
      ],
    ];
    return full
        ? Row(children: [
            Flexible(
              child: Text(name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
            ),
            Text.rich(TextSpan(children: grade), style: style),
          ])
        : Text.rich(
            TextSpan(children: [
              TextSpan(text: offer.brand ?? name),
              ...grade,
              if (priced) ...[
                const TextSpan(text: ' · '),
                // Si no cabe, baja entero: «+$160 c/u» se partía en el signo.
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: Text(
                    stockOfferPrice(offer),
                    softWrap: false,
                    // El texto que lo lleva ya lo agranda.
                    textScaler: TextScaler.noScaling,
                    style: style.merge(_priceTone(context, offer)),
                  ),
                ),
              ],
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
  }
}

TextStyle _tone(BuildContext context,
        {required bool good, required FontWeight weight}) =>
    TextStyle(
      fontWeight: weight,
      color: good ? stockGoodInk(context) : stockUrgentInk(context),
    );

/// Más caro avisa, más barato se nota, y sin fecha no compara.
TextStyle? _priceTone(BuildContext context, StockOffer offer) =>
    switch (offer.dearer) {
      null || 0 => null,
      final more => _tone(context, good: more < 0, weight: FontWeight.w600),
    };

/// Lo que cada una cuesta de más o de menos, bajo el monto.
class _Against extends StatelessWidget {
  const _Against({required this.offer});

  final StockOffer offer;

  @override
  Widget build(BuildContext context) => Text(
        stockOfferPrice(offer),
        textAlign: TextAlign.end,
        style: TextStyle(
          fontSize: 12,
          height: 1.35,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ).merge(_priceTone(context, offer)),
      );
}

/// El monto que sumaría. Con «≈» si el precio está por confirmar.
class _Amount extends StatelessWidget {
  const _Amount({required this.entry, required this.size});

  final StockOrderOffer entry;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
        '${entry.offer.costOn == null ? '≈ ' : ''}${jobStepMoney(entry.net)}',
        semanticsLabel: entry.offer.costOn == null
            ? '${jobStepMoney(entry.net)}, por confirmar'
            : null,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
}

/// Las tres primeras y, si hay más, cómo verlas.
mixin _ShowsMore<T extends StatefulWidget> on State<T> {
  bool _all = false;

  List<StockOrderOffer> shown(List<StockOrderOffer> entries) =>
      _all ? entries : entries.take(stockOffersShown).toList();

  /// [names] es dónde parten los nombres.
  Widget? more(List<StockOrderOffer> entries,
          {required bool touch, required double names}) =>
      _all || entries.length <= stockOffersShown
          ? null
          : Padding(
              // Menos lo que el enlace trae a cada lado.
              padding: EdgeInsets.only(left: names - 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: StockLink(
                  label: 'Ver ${entries.length - stockOffersShown} más',
                  touch: touch,
                  onPressed: () => setState(() => _all = true),
                ),
              ),
            );
}

/// En el pedido de un proveedor.
class StockOrderOffers extends StatefulWidget {
  const StockOrderOffers({
    super.key,
    required this.entries,
    required this.onTake,
    required this.touch,
  });

  final List<StockOrderOffer> entries;
  final ValueChanged<StockOrderOffer> onTake;
  final bool touch;

  @override
  State<StockOrderOffers> createState() => _StockOrderOffersState();
}

class _StockOrderOffersState extends State<StockOrderOffers> with _ShowsMore {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in shown(widget.entries))
          Padding(
            key: ValueKey('stock-offer-${entry.need.key}'),
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  // El ancho del más y menos: los nombres parten de la misma
                  // línea que lo que ya va en el pedido.
                  constraints: BoxConstraints(
                      minWidth: StockStepper.widthOf(touch: widget.touch)),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: 1,
                    child: StockOrderPill(
                      quantity: entry.offer.units,
                      selected: false,
                      label: entry.need.label,
                      touch: widget.touch,
                      onPressed: () => widget.onTake(entry),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _beside(
                        Text(
                          entry.need.label,
                          style: TextStyle(
                            fontSize: 13.6,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        _Amount(entry: entry, size: 13.4),
                      ),
                      const SizedBox(height: 1),
                      _Why(entry: entry, named: false),
                      // Con el más y menos del teléfono no caben al lado.
                      if (widget.touch)
                        _What(offer: entry.offer, priced: true)
                      else
                        _beside(_What(offer: entry.offer),
                            _Against(offer: entry.offer)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (more(widget.entries,
                touch: widget.touch,
                names: StockStepper.widthOf(touch: widget.touch) + 12)
            case final link?)
          link,
      ],
    );
  }

  Widget _beside(Widget text, Widget figure) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: text), const SizedBox(width: 10), figure],
      );
}

/// En el carro, con las mismas columnas de lo que ya se lleva.
class StockCartOffers extends StatefulWidget {
  const StockCartOffers({
    super.key,
    required this.entries,
    required this.paid,
    required this.onTake,
    required this.columns,
    required this.phone,
  });

  final List<StockOrderOffer> entries;

  /// Lo que se paga por un costo neto de este proveedor.
  final double Function(double net) paid;
  final ValueChanged<StockOrderOffer> onTake;
  final StockCartColumns columns;
  final bool phone;

  @override
  State<StockCartOffers> createState() => _StockCartOffersState();
}

class _StockCartOffersState extends State<StockCartOffers> with _ShowsMore {
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in shown(widget.entries))
            DecoratedBox(
              key: ValueKey('cart-offer-${entry.need.key}'),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                      color: VinabikeThemeRoles.of(context).hairline),
                ),
              ),
              child:
                  widget.phone ? _phone(context, entry) : _desk(context, entry),
            ),
          if (more(widget.entries,
                  touch: widget.phone, names: widget.phone ? 66 : 60)
              case final link?)
            link,
        ],
      );

  Widget _what(StockOrderOffer entry) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            entry.need.label,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: widget.phone ? 15 : 14.5,
              height: 1.27,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 3),
          _Why(entry: entry, named: !widget.phone, size: 12.5),
          _What(
              offer: entry.offer,
              full: !widget.phone && widget.columns.each > 0,
              priced: widget.phone || widget.columns.each <= 0,
              size: 12.5),
        ],
      );

  Widget _pill(StockOrderOffer entry) => StockOrderPill(
        quantity: entry.offer.units,
        selected: false,
        label: entry.need.label,
        touch: widget.phone,
        onPressed: () => widget.onTake(entry),
      );

  /// Para cuánto alcanzaría, como en las filas de arriba.
  Widget _reach(BuildContext context, StockOrderOffer entry) => Text(
        stockReach(stockMonthsWith(entry.need, entry.offer.units)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: widget.phone ? 13 : 12.5,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );

  /// El monto que sumaría: todavía no va, y por eso no lleva la fuerza de uno que
  /// sí. Con «≈» si el precio está por confirmar.
  Widget _money(BuildContext context, StockOrderOffer entry) {
    final amount = stockCartMoney(widget.paid(entry.net));
    final sure = entry.offer.costOn != null;
    return Text(
      '${sure ? '' : '≈ '}$amount',
      semanticsLabel: sure ? null : '$amount, por confirmar',
      textAlign: TextAlign.end,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  Widget _desk(BuildContext context, StockOrderOffer entry) {
    Widget cell(double width, Widget child) => Padding(
          padding: const EdgeInsets.only(left: StockCartColumns.gap),
          child: SizedBox(width: width, child: child),
        );
    final columns = widget.columns;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(children: [
        StockCartPhoto(url: entry.offer.buy.imageUrl),
        const SizedBox(width: 12),
        Expanded(child: _what(entry)),
        cell(
          columns.quantity,
          Column(mainAxisSize: MainAxisSize.min, children: [
            _pill(entry),
            const SizedBox(height: 4),
            _reach(context, entry),
          ]),
        ),
        if (columns.each > 0) cell(columns.each, _Against(offer: entry.offer)),
        cell(columns.total, _money(context, entry)),
      ]),
    );
  }

  Widget _phone(BuildContext context, StockOrderOffer entry) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            StockCartPhoto(url: entry.offer.buy.imageUrl, size: 54),
            const SizedBox(width: 12),
            Expanded(child: _what(entry)),
          ]),
          const SizedBox(height: 9),
          Row(children: [
            _pill(entry),
            const SizedBox(width: 10),
            Expanded(child: _reach(context, entry)),
            const SizedBox(width: 8),
            _money(context, entry),
          ]),
        ]),
      );
}
