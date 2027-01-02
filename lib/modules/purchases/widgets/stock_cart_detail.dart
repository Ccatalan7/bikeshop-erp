import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../models/stock_cart_row.dart';
import '../models/stock_need_copy.dart';
import 'purchase_choice.dart';
import 'stock_cart_table.dart';
import 'stock_controls.dart';

/// Lo demás de una cosa del carro: cuál es, cómo viene, qué se pagó antes, quién
/// la vende y cuándo llega. La fila sólo dice lo que se necesita para decidir. Con
/// [choices], cómo se eligió y qué más calza.
Future<void> showStockCartDetail(
  BuildContext context,
  StockCartRow row, {
  required VoidCallback? onOpen,
  required VoidCallback? onElsewhere,
  required VoidCallback? onRemove,
  PurchaseChoices? choices,
}) {
  Widget view(BuildContext context) => choices != null
      ? PurchaseChoice(
          row: row,
          choices: choices,
          onOpen: onOpen,
          onElsewhere: onElsewhere,
          onRemove: onRemove)
      : StockCartDetail(
          row: row,
          onOpen: onOpen,
          onElsewhere: onElsewhere,
          onRemove: onRemove);
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: view);
  }
  return showDialog<void>(
      context: context,
      barrierLabel: 'Cerrar',
      builder: (context) => Dialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          surfaceTintColor: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(20),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(
              constraints:
                  BoxConstraints(maxWidth: choices == null ? 480 : 980),
              child: view(context))));
}

class StockCartDetail extends StatelessWidget {
  const StockCartDetail({
    super.key,
    required this.row,
    required this.onOpen,
    required this.onElsewhere,
    required this.onRemove,
  });

  final StockCartRow row;

  /// Abre su publicación. Nulo si no tiene.
  final VoidCallback? onOpen;
  final VoidCallback? onElsewhere;
  final VoidCallback? onRemove;

  /// Lo que se sabe, en pares. Cada cosa una vez, y sólo lo que hay.
  List<({String label, String value, String? note})> get _facts {
    final line = row.line, offer = row.offer, instead = row.instead;
    final quantity = row.units;
    final store =
        instead?.store ?? offer?.store ?? line.listing?['store']?.toString();
    final rating = instead?.rating ?? offer?.rating;
    final variant = switch ((instead, line.variant, offer?.variant)) {
      (final instead?, _, _) => instead.variant,
      (_, final chosen?, _) => chosen,
      (_, _, final usual) => usual,
    };
    final shipping = instead?.shippingCost ?? offer?.shippingCost;
    final freeOver = instead?.freeOver ?? offer?.freeOver;
    final paid = row.paid, each = row.each;
    return [
      if (row.left case final left?)
        (
          label: row.job == null ? 'En el taller' : 'Para',
          value: left,
          note: null
        ),
      (
        label: 'Esta compra',
        value: [
          '$quantity ${quantity == 1 ? 'unidad' : 'unidades'}',
          if (row.packs case final packs?) packs,
          if (row.reach case final reach?) reach,
        ].join(' · '),
        note: stockCartTouched(line) ? stockCartBy(line) : null
      ),
      if (paid != null && !row.isOut)
        (
          label: 'Precio',
          value: [
            if (each == null || quantity > 1) stockCartMoney(paid),
            if (each != null) '${stockCartMoney(each)} cada una',
          ].join(' · '),
          note: row.priceNote
        ),
      if (row.before case final before?)
        (label: 'Antes', value: '${before.value} cada una', note: before.note),
      if (shipping != null)
        (
          label: 'Envío',
          value: freeOver != null
              ? 'Gratis desde ${stockCartMoney(freeOver)}'
              : shipping <= 0
                  ? 'Incluido'
                  : stockCartMoney(shipping),
          note: null
        ),
      if (stockDays(row.arrivesFrom, row.arrivesTo) case final days?)
        (label: 'Llega', value: days, note: null),
      if (store != null)
        (
          label: 'Tienda',
          value: store,
          note: rating == null ? null : '${stockNumber(rating)} de 5'
        ),
      if (variant != null && aliOption(variant).isNotEmpty)
        (label: 'Opción', value: aliOption(variant), note: null),
      if (offer?.packInDoubt == true)
        (label: 'Revisar', value: 'Cuántas trae el paquete', note: null),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final touch = MediaQuery.sizeOf(context).width < 600;
    final alert = row.blocked ?? row.unclear;
    void leave(VoidCallback? run) {
      Navigator.of(context).pop();
      run?.call();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 8, 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            StockCartPhoto(
                url: row.photoUrl, size: 72, isListing: row.line.isListing),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 2),
                  Semantics(
                    header: true,
                    child: Text(row.title,
                        style: TextStyle(
                            fontSize: 18,
                            height: 1.25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: scheme.onSurface)),
                  ),
                  if (row.productName case final name?)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(name,
                          style: TextStyle(
                              fontSize: 13.5,
                              height: 1.35,
                              color: scheme.onSurfaceVariant)),
                    ),
                  if (alert != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(alert,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: stockUrgentInk(context))),
                    ),
                ],
              ),
            ),
            IconButton(
                tooltip: 'Cerrar',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.of(context).pop()),
          ]),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final fact in _facts)
                  Container(
                    decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: hair))),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: MergeSemantics(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 104,
                            child: Text(fact.label,
                                style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.35,
                                    color: scheme.onSurfaceVariant)),
                          ),
                          Expanded(
                            child: Text.rich(
                              TextSpan(children: [
                                TextSpan(text: fact.value),
                                if (fact.note case final note?)
                                  TextSpan(
                                      text: '  $note',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w400,
                                          color: scheme.onSurfaceVariant)),
                              ]),
                              style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ]),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (row.other != null && onElsewhere != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 8),
                    child:
                        StockCartCheaper(row, onTap: () => leave(onElsewhere)),
                  ),
              ],
            ),
          ),
        ),
        Container(
          decoration:
              BoxDecoration(border: Border(top: BorderSide(color: hair))),
          padding: const EdgeInsets.fromLTRB(12, 12, 20, 14),
          child: Row(children: [
            if (onRemove != null)
              StockLink(
                  label: 'Sacar del carro',
                  touch: touch,
                  onPressed: () => leave(onRemove)),
            const Spacer(),
            if (onOpen != null)
              VbButton(
                  label: 'Ver en AliExpress',
                  variant: VbButtonVariant.secondary,
                  onPressed: () => leave(onOpen))
            else
              VbButton(
                  label: 'Cerrar',
                  variant: VbButtonVariant.secondary,
                  onPressed: () => Navigator.of(context).pop()),
          ]),
        ),
      ],
    );
  }
}

/// La misma cosa por menos: cuánto y quién la vende.
class StockCartCheaper extends StatelessWidget {
  const StockCartCheaper(this.row, {super.key, required this.onTap});

  final StockCartRow row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = stockGoodInk(context);
    final other = row.other!;
    final title = '${stockCartMoney((row.paid ?? 0) - row.otherTotal(other))} '
        'menos en otra tienda';
    final detail = '${stockCartMoney(row.otherTotal(other))} · '
        '${aliOtherFacts(other, row.line.quantity)}';
    return Material(
      color: VinabikeThemeRoles.of(context).success.container,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: ink)),
                  const SizedBox(height: 2),
                  Text(detail,
                      style:
                          TextStyle(fontSize: 12.5, height: 1.35, color: ink)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text('Ver ›',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: ink)),
          ]),
        ),
      ),
    );
  }
}
