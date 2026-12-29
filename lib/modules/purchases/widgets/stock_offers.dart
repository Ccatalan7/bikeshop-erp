import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/stock_need_copy.dart';
import '../models/stock_offer.dart';
import 'stock_controls.dart';
import 'stock_photo.dart';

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
            stockOfferSooner(entry.offer, named: named),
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
    required this.wide,
    required this.phone,
    required this.closeSpace,
  });

  final List<StockOrderOffer> entries;

  /// Lo que se paga por un costo neto de este proveedor.
  final double Function(double net) paid;
  final ValueChanged<StockOrderOffer> onTake;
  final bool wide, phone;

  /// Lo que ocupa la equis en las demás filas.
  final double closeSpace;

  @override
  State<StockCartOffers> createState() => _StockCartOffersState();
}

class _StockCartOffersState extends State<StockCartOffers> with _ShowsMore {
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in shown(widget.entries))
            KeyedSubtree(
              key: ValueKey('cart-offer-${entry.need.key}'),
              child:
                  widget.phone ? _phone(context, entry) : _desk(context, entry),
            ),
          if (more(widget.entries,
                  touch: widget.phone, names: widget.phone ? 60 : 52)
              case final link?)
            link,
        ],
      );

  Widget _photo(BuildContext context, StockOrderOffer entry) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Icon(Icons.inventory_2_outlined,
        size: 22, color: scheme.onSurfaceVariant);
    final url = entry.offer.buy.imageUrl;
    return Container(
      width: 42,
      height: 42,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: VinabikeThemeRoles.of(context).hairline),
      ),
      child: url == null || url.isEmpty
          ? fallback
          : StockPhoto(key: ValueKey(url), url: url, fallback: fallback),
    );
  }

  Widget _name(BuildContext context, StockOrderOffer entry) => Text(
        entry.need.label,
        maxLines: widget.phone ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      );

  Widget _pill(StockOrderOffer entry) => StockOrderPill(
        quantity: entry.offer.units,
        selected: false,
        label: entry.need.label,
        touch: widget.phone,
        onPressed: () => widget.onTake(entry),
      );

  Widget _money(BuildContext context, StockOrderOffer entry, double size) {
    final amount = jobStepMoney(widget.paid(entry.net).roundToDouble());
    final sure = entry.offer.costOn != null;
    return Text(
      '${sure ? '' : '≈ '}$amount',
      semanticsLabel: sure ? null : '$amount, por confirmar',
      textAlign: TextAlign.end,
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  Widget _desk(BuildContext context, StockOrderOffer entry) {
    final scheme = Theme.of(context).colorScheme;
    final need = entry.need;
    final quiet = stockCell(context, color: scheme.onSurfaceVariant);
    Widget cell(String text, double width) => SizedBox(
        width: width,
        child: Text(text, textAlign: TextAlign.right, style: quiet));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        _photo(context, entry),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _name(context, entry),
              const SizedBox(height: 3),
              _Why(entry: entry, named: true, size: 12.5),
              _What(offer: entry.offer, full: true, size: 12.5),
            ],
          ),
        ),
        if (widget.wide) ...[
          cell(stockNumber(need.perMonth), 58),
          cell('${need.have}', 48),
        ],
        const SizedBox(width: 12),
        // Con lo que se sumaría, como en las filas de arriba.
        StockGauge(need: need, width: 56, extra: entry.offer.units),
        const SizedBox(width: 8),
        SizedBox(
          width: 88,
          child: Text(
            stockCovers(stockMonthsWith(need, entry.offer.units)),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: StockStepper.widthOf(touch: false),
          child: Align(alignment: Alignment.centerRight, child: _pill(entry)),
        ),
        SizedBox(
          width: 88,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _money(context, entry, 14),
              _Against(offer: entry.offer),
            ],
          ),
        ),
        SizedBox(width: widget.closeSpace),
      ]),
    );
  }

  Widget _phone(BuildContext context, StockOrderOffer entry) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: VinabikeThemeRoles.of(context).hairline),
          ),
          padding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
          child: Row(children: [
            _photo(context, entry),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _name(context, entry),
                  const SizedBox(height: 2),
                  _Why(entry: entry, named: false, size: 12.5),
                  _What(offer: entry.offer, priced: true, size: 12.5),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _pill(entry),
                const SizedBox(height: 4),
                _money(context, entry, 13),
              ],
            ),
          ]),
        ),
      );
}
