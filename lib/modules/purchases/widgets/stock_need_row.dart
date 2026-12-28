import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import 'stock_controls.dart';

/// Lo que se puede hacer desde una fila. Lo cumple la página.
abstract interface class StockNeedActions {
  StockNeedBuy? buyOf(StockNeed need);
  int quantityOf(StockNeed need);
  bool isBusy(StockNeed need);

  /// No cobra IVA aparte: el costo es todo lo que se paga.
  bool hasNoTax(String? supplierId);
  DateTime get now;

  void toggleOrder(StockNeed need);
  void setQuantity(StockNeed need, int quantity);
  void pick(StockNeed need, StockNeedProduct product);
  void check(StockNeed need, StockSeen seen);
  void decide(StockNeed need, {StockRhythm? rhythm, int? minUnits});
  void count(StockNeedProduct product, BuildContext anchor);
  void openProduct(String productId);
  void cancelAsk(StockNeed need, StockAsk ask);
}

/// Los anchos de la tabla, para que el encabezado y las filas calcen.
abstract final class StockNeedColumns {
  static const double perMonth = 66;
  static const double have = 52;
  static const double coming = 58;
  static const double lasts = 214;
  static const double order = 78;
  static const double gutter = 24;
  static const double narrowGutter = 20;

  /// Bajo este ancho va la fila del teléfono.
  static const double wide = 740;

  static double gutterOf({required bool wide}) => wide ? gutter : narrowGutter;
}

/// Una necesidad: lo que se va, lo que hay, lo que viene y para cuánto
/// alcanza. Tocarla la abre ahí mismo, con los productos que sirven para lo
/// mismo.
class StockNeedRow extends StatelessWidget {
  const StockNeedRow({
    super.key,
    required this.need,
    required this.actions,
    this.forecast,
    required this.open,
    required this.onToggle,
    required this.wide,
  });

  final StockNeed need;
  final StockNeedActions actions;
  final Widget? forecast;
  final bool open;
  final VoidCallback onToggle;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final lasts = stockLasts(need.months);
    final spoken = [
      need.label,
      '${stockNumber(need.perMonth)} al mes',
      if (!need.byEye) need.have == 0 ? 'no queda' : 'hay ${need.have}',
      if (need.incoming > 0) 'vienen ${stockNumber(need.incoming)}',
      if (!need.byEye && lasts != null && need.have + need.incoming > 0)
        'alcanza $lasts',
      if (need.byEye) need.seen?.label ?? 'sin mirar',
    ].join(', ');
    return ColoredBox(
      color: open ? scheme.surfaceContainerLow : Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              Positioned.fill(
                child: Semantics(
                  button: true,
                  expanded: open,
                  label: spoken,
                  excludeSemantics: true,
                  onTap: onToggle,
                  child: InkWell(onTap: onToggle),
                ),
              ),
              wide ? _buildWide(context) : _buildNarrow(context),
            ],
          ),
          if (open)
            StockNeedDetail(
                need: need, actions: actions, wide: wide, forecast: forecast)
          else
            Container(
              height: 1,
              margin: EdgeInsets.symmetric(
                horizontal: StockNeedColumns.gutterOf(wide: wide),
              ),
              color: roles.hairline,
            ),
        ],
      ),
    );
  }

  Widget _buildWide(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = stockCell(context, color: scheme.onSurfaceVariant);
    return SizedBox(
      height: 46,
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: StockNeedColumns.gutter),
        child: Row(
          children: [
            Expanded(child: IgnorePointer(child: _name(context, 14))),
            IgnorePointer(
              child: SizedBox(
                width: StockNeedColumns.perMonth,
                child: Text(stockNumber(need.perMonth),
                    textAlign: TextAlign.right, style: quiet),
              ),
            ),
            if (need.byEye)
              SizedBox(
                width: StockNeedColumns.have +
                    StockNeedColumns.coming +
                    StockNeedColumns.lasts,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (need.seen != null && need.seenAt != null)
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Text(
                            stockSeenAgo(need.seenAt!, now: actions.now),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: quiet.copyWith(fontSize: 12.5),
                          ),
                        ),
                      ),
                    StockSeenControl(
                      value: need.seen,
                      label: need.label,
                      onChanged: actions.isBusy(need)
                          ? null
                          : (seen) => actions.check(need, seen),
                    ),
                  ],
                ),
              )
            else ...[
              IgnorePointer(
                child: SizedBox(
                  width: StockNeedColumns.have,
                  child: Text(
                    '${need.have}',
                    textAlign: TextAlign.right,
                    style: need.have == 0
                        ? stockCell(context,
                            color: stockUrgentInk(context),
                            weight: FontWeight.w800)
                        : quiet,
                  ),
                ),
              ),
              IgnorePointer(
                child: SizedBox(
                  width: StockNeedColumns.coming,
                  child: Text(
                    need.incoming > 0 ? stockNumber(need.incoming) : '',
                    textAlign: TextAlign.right,
                    style: quiet,
                  ),
                ),
              ),
              IgnorePointer(
                child: SizedBox(
                  width: StockNeedColumns.lasts,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 26),
                    child: Row(
                      children: [
                        StockGauge(need: need),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            stockLasts(need.months) ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: quiet.copyWith(fontSize: 12.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            SizedBox(
              width: StockNeedColumns.order,
              child: Align(
                alignment: Alignment.centerRight,
                child: _orderPill(touch: false),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNarrow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lasts = stockLasts(need.months);
    final facts = [
      if (!need.byEye) need.have == 0 ? 'No queda' : 'Quedan ${need.have}',
      if (need.byEye && need.seen != null && need.seenAt != null)
        _capital(stockSeenAgo(need.seenAt!, now: actions.now)),
      if (need.incoming > 0) 'vienen ${stockNumber(need.incoming)}',
      if (!need.byEye && need.have + need.incoming > 0 && lasts != null)
        'alcanza ${lasts.toLowerCase()}'
      else
        '${stockNumber(need.perMonth)} al mes',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StockNeedColumns.narrowGutter,
        10,
        StockNeedColumns.narrowGutter,
        10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _name(context, 15, lines: 2),
                      const SizedBox(height: 2),
                      Text(
                        facts,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: !need.byEye && need.have == 0
                              ? stockUrgentInk(context)
                              : scheme.onSurfaceVariant,
                          fontWeight: !need.byEye && need.have == 0
                              ? FontWeight.w600
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(widthFactor: 1, child: _orderPill(touch: true)),
              ),
            ],
          ),
          if (need.byEye) ...[
            const SizedBox(height: 10),
            StockSeenControl(
              value: need.seen,
              label: need.label,
              touch: true,
              onChanged: actions.isBusy(need)
                  ? null
                  : (seen) => actions.check(need, seen),
            ),
          ],
        ],
      ),
    );
  }

  Widget _name(BuildContext context, double size, {int lines = 1}) => Text(
        need.label,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: size,
          height: 1.25,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      );

  Widget _orderPill({required bool touch}) {
    final quantity = actions.quantityOf(need);
    final offered = need.suggest > 0 ? need.suggest : need.topup;
    if (actions.buyOf(need) == null || (quantity <= 0 && offered <= 0)) {
      return const SizedBox.shrink();
    }
    return StockOrderPill(
      quantity: quantity > 0 ? quantity : offered,
      selected: quantity > 0,
      label: need.label,
      touch: touch,
      onPressed: () => actions.toggleOrder(need),
    );
  }
}

String _capital(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Los productos que sirven para lo mismo, lo que ya se pidió y lo que decide
/// una persona.
class StockNeedDetail extends StatelessWidget {
  const StockNeedDetail({
    super.key,
    required this.need,
    required this.actions,
    required this.wide,
    this.forecast,
  });

  final StockNeed need;
  final StockNeedActions actions;
  final Widget? forecast;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final gutter = StockNeedColumns.gutterOf(wide: wide);
    final buy = actions.buyOf(need);
    final small = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );
    return Container(
      padding: EdgeInsets.fromLTRB(gutter, 2, gutter, 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: roles.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (forecast != null) forecast!,
          if (need.asks.isNotEmpty || need.onSite > 0) ...[
            for (final ask in need.asks)
              _Fact(
                icon: Icons.local_shipping_outlined,
                text: [
                  '${ask.quantity} pedidas',
                  if (ask.supplier != null) ask.supplier!,
                  stockDay(ask.askedAt, now: actions.now),
                ].join(' · '),
                action: 'No viene',
                onPressed: actions.isBusy(need)
                    ? null
                    : () => actions.cancelAsk(need, ask),
              ),
            if (need.onSite > 0)
              _Fact(
                icon: Icons.inventory_2_outlined,
                text: '${stockNumber(need.onSite)} en el local, sin ingresar',
              ),
            const SizedBox(height: 6),
          ],
          if (need.products.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Expanded(child: Text('Sirven para lo mismo', style: small)),
                  if (wide) ...[
                    SizedBox(
                      width: 76,
                      child: Text('En un año',
                          textAlign: TextAlign.right, style: small),
                    ),
                    SizedBox(
                      width: 56,
                      child:
                          Text('Hay', textAlign: TextAlign.right, style: small),
                    ),
                    const SizedBox(width: 214),
                  ],
                ],
              ),
            ),
          for (final (index, product) in need.products.indexed) ...[
            if (index > 0) Container(height: 1, color: roles.hairline),
            _ProductLine(
              product: product,
              byEye: need.byEye,
              picked: buy?.productId == product.id,
              wide: wide,
              actions: actions,
              onPick: product.supplierId == null
                  ? null
                  : () => actions.pick(need, product),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 26,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 264,
                child: VbSegmented<StockRhythm>(
                  groupLabel: 'Cada cuánto se repone',
                  value: need.rhythm,
                  options: [
                    for (final rhythm in StockRhythm.values)
                      VbSegmentedOption(value: rhythm, label: rhythm.label),
                  ],
                  onChanged: (rhythm) => actions.decide(
                    need,
                    rhythm: rhythm,
                    minUnits: need.minUnits,
                  ),
                ),
              ),
              _Labelled(
                label: 'Mínimo',
                wide: wide,
                child: StockStepper(
                  value: need.minUnits ?? 0,
                  empty: '–',
                  label: 'Mínimo de ${need.label}',
                  touch: !wide,
                  onChanged: actions.isBusy(need)
                      ? null
                      : (value) => actions.decide(
                            need,
                            rhythm: need.chosen ? need.rhythm : null,
                            minUnits: value == 0 ? null : value,
                          ),
                ),
              ),
              if (buy != null)
                _Labelled(
                  label: 'Pedir',
                  wide: wide,
                  child: StockStepper(
                    value: actions.quantityOf(need),
                    stepSize: need.buy?.ali?.step ?? 1,
                    label: 'Pedir de ${need.label}',
                    touch: !wide,
                    onChanged: (value) => actions.setQuantity(need, value),
                  ),
                ),
              if (need.chosen)
                StockLink(
                  label: 'Volver a lo calculado',
                  touch: !wide,
                  onPressed:
                      actions.isBusy(need) ? null : () => actions.decide(need),
                ),
            ],
          ),
          if (need.note != null) ...[
            const SizedBox(height: 10),
            Text(
              need.note!,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _Labelled extends StatelessWidget {
  const _Labelled({
    required this.label,
    required this.child,
    required this.wide,
  });

  final String label;
  final Widget child;
  final bool wide;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: SizedBox(
              // En el teléfono van uno bajo el otro: los controles parten de la
              // misma línea.
              width: wide ? null : 64,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          child,
        ],
      );
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.text,
    this.action,
    this.onPressed,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 34),
      child: Row(
        children: [
          Icon(icon, size: 17, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13.2, color: scheme.onSurface),
            ),
          ),
          if (action != null)
            StockLink(
              label: action!,
              touch: MediaQuery.sizeOf(context).width < 900,
              onPressed: onPressed,
            ),
        ],
      ),
    );
  }
}

class _ProductLine extends StatelessWidget {
  const _ProductLine({
    required this.product,
    required this.byEye,
    required this.picked,
    required this.wide,
    required this.actions,
    required this.onPick,
  });

  final StockNeedProduct product;
  final bool byEye;
  final bool picked;
  final bool wide;
  final StockNeedActions actions;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bought = [
      if (product.supplier != null) product.supplier!,
      if (product.boughtOn != null)
        stockDay(product.boughtOn!, now: actions.now),
      if (product.cost > 0)
        '${jobStepMoney(product.cost)}'
            '${actions.hasNoTax(product.supplierId) ? '' : ' neto'}',
    ].join(' · ');
    final quiet = stockCell(context, color: scheme.onSurfaceVariant);
    final name = InkWell(
      onTap: () => actions.openProduct(product.id),
      child: Padding(
        padding: EdgeInsets.only(top: 8, bottom: wide ? 8 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              stockProductName(product.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.4,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            if (bought.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(
                  bought,
                  style:
                      TextStyle(fontSize: 12.4, color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
    final choose = picked
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check, size: 15, color: scheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(
                  'Se pide',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        : onPick == null
            ? const SizedBox.shrink()
            : StockLink(
                label: 'Pedir éste',
                touch: !wide,
                semanticLabel: 'Pedir ${product.name}',
                onPressed: onPick,
              );
    final count = Builder(
      builder: (anchor) => StockLink(
        label: 'Contar',
        touch: !wide,
        semanticLabel: 'Contar ${product.name}',
        onPressed: () => actions.count(product, anchor),
      ),
    );
    // De un insumo el número del ERP no dice nada: no se alarma por él.
    final stockStyle = byEye
        ? quiet
        : product.stock <= 0
            ? stockCell(context,
                color: stockUrgentInk(context), weight: FontWeight.w800)
            : stockCell(context, color: scheme.onSurface);
    if (wide) {
      return Row(
        children: [
          Expanded(child: name),
          SizedBox(
            width: 76,
            child: Text(
              product.sold > 0 ? stockNumber(product.sold) : '',
              textAlign: TextAlign.right,
              style: quiet,
            ),
          ),
          SizedBox(
            width: 56,
            child: Text('${product.stock}',
                textAlign: TextAlign.right, style: stockStyle),
          ),
          SizedBox(
            width: 214,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [choose, const SizedBox(width: 6), count],
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          name,
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: 'Hay ${product.stock}', style: stockStyle),
                    if (product.sold > 0)
                      TextSpan(
                          text: ' · ${stockNumber(product.sold)} en un año'),
                  ]),
                  style: quiet,
                ),
              ),
              choose,
              count,
            ],
          ),
        ],
      ),
    );
  }
}
