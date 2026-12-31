import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/part_grade.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import 'brand_mark.dart';
import 'part_grade_view.dart';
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

  /// Un pedido atrasado: lo que trae la caja si llegó, o que no viene.
  void openLate(StockLateOrder order);
  void closeLate(StockNeed need, StockLateOrder order);

  /// La nota de calidad de esa marca en este tipo de pieza o, con [own], de
  /// esa ficha sola. Sin [value] vuelve a la que propuso Claude. Dice si quedó.
  Future<bool> grade(
    StockNeed need,
    StockNeedProduct product, {
    required bool own,
    double? value,
    String? reason,
  });

  /// Cómo le ha ido en los trabajos, a la marca o a esa ficha sola.
  Future<PartGradeRecord?> gradeRecord(
    StockNeed need,
    StockNeedProduct product, {
    required bool own,
  });
}

/// Otra igual o mejor por menos, para lo que se va a pedir. Con la misma nota
/// tiene que bajar el pedido en algo que se note: por quinientos pesos no se
/// cambia de proveedor.
StockBetter? _betterOf(StockNeed need, StockNeedActions actions) {
  final units = [actions.quantityOf(need), need.suggest, need.topup]
      .firstWhere((units) => units > 0, orElse: () => 0);
  if (units == 0) return null;
  final buy = actions.buyOf(need);
  final better = stockBetter(need, buy, now: actions.now);
  if (better == null || better.saves * units >= 1000) return better;
  final picked =
      need.products.firstWhere((product) => product.id == buy!.productId);
  return better.product.grade!.value > picked.grade!.value ? better : null;
}

/// Los anchos de la tabla, para que el encabezado y las filas calcen.
abstract final class StockNeedColumns {
  static const double pace = 104;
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
    // Abierta, las dos cosas las dice su detalle.
    final held =
        !open && need.suggest + need.topup > 0 && actions.quantityOf(need) == 0
            ? stockHeld(need, now: actions.now)
            : null;
    final better = open || held != null ? null : _betterOf(need, actions);
    final spoken = [
      need.label,
      'se vende ${stockPace(need.perMonth)}',
      if (!need.byEye) need.have == 0 ? 'no queda' : 'hay ${need.have}',
      if (need.incoming > 0) 'vienen ${stockNumber(need.incoming)}',
      if (!need.byEye && lasts != null && need.have + need.incoming > 0)
        'alcanza $lasts',
      if (need.byEye) need.seen?.label ?? 'sin mirar',
      if (held != null) held,
      if (better != null)
        '${better.product.brand ?? better.product.name}, nota '
            '${partGradeText(better.product.grade!.value)}, '
            '${jobStepMoney(better.saves)} menos',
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
              wide
                  ? _buildWide(context, held, better)
                  : _buildNarrow(context, held, better),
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

  /// Bajo el nombre: por qué no va en el pedido, o con qué conviene cambiarla.
  static Widget? _below(String? held, StockBetter? better, double size,
          {int lines = 1}) =>
      held != null
          ? _HeldLine(held, fontSize: size, lines: lines)
          : better == null
              ? null
              : _BetterLine(better: better, fontSize: size);

  Widget _buildWide(BuildContext context, String? held, StockBetter? better) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = stockCell(context, color: scheme.onSurfaceVariant);
    final below = _below(held, better, 12);
    return SizedBox(
      height: 46,
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: StockNeedColumns.gutter),
        child: Row(
          children: [
            Expanded(
              child: IgnorePointer(
                child: below == null
                    ? _name(context, 14)
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [_name(context, 14), below],
                      ),
              ),
            ),
            IgnorePointer(
              child: SizedBox(
                width: StockNeedColumns.pace,
                child: Text(stockPace(need.perMonth),
                    maxLines: 1, textAlign: TextAlign.right, style: quiet),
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

  Widget _buildNarrow(BuildContext context, String? held, StockBetter? better) {
    final scheme = Theme.of(context).colorScheme;
    final lasts = stockLasts(need.months);
    final below = _below(held, better, 13, lines: 2);
    final facts = _capital([
      if (!need.byEye) need.have == 0 ? 'No queda' : 'Quedan ${need.have}',
      if (need.byEye && need.seen != null && need.seenAt != null)
        stockSeenAgo(need.seenAt!, now: actions.now),
      if (need.incoming > 0) 'vienen ${stockNumber(need.incoming)}',
      if (!need.byEye && need.have + need.incoming > 0 && lasts != null)
        'alcanza ${lasts.toLowerCase()}'
      else
        'se vende ${stockPace(need.perMonth)}',
    ].join(' · '));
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
                      if (below != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: below,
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

/// «Distribuidora Norte hoy no tiene», «5 atrasadas · Distribuidora Norte · 10
/// dic».
class _HeldLine extends StatelessWidget {
  const _HeldLine(this.text, {required this.fontSize, required this.lines});

  final String text;
  final double fontSize;
  final int lines;

  @override
  Widget build(BuildContext context) => Text(
        text,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: fontSize,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: stockUrgentInk(context),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
}

/// «Vittoria ★ 4,5 · Andes Industrial · −$547»: con qué se cambia, a quién se
/// le compra y cuánto baja cada una.
class _BetterLine extends StatelessWidget {
  const _BetterLine({required this.better, required this.fontSize});

  final StockBetter better;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final color = stockGoodInk(context);
    final StockNeedProduct(:brand, :name, :supplier, :grade) = better.product;
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '${brand ?? stockProductName(name)} '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Icons.star_rounded, size: fontSize + 1.5, color: color),
          ),
          TextSpan(
            text: [
              ' ${partGradeText(grade!.value)}',
              if (supplier != null) supplier,
              '−${jobStepMoney(better.saves)}',
            ].join(' · '),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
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
    final now = actions.now;
    final free = !actions.isBusy(need);
    final asked = {for (final ask in need.asks) ask.id};
    final owed = {for (final order in need.late) order.id};
    return Container(
      padding: EdgeInsets.fromLTRB(gutter, 2, gutter, 18),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: roles.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (forecast != null) forecast!,
          if (need.asks.isNotEmpty ||
              need.late.isNotEmpty ||
              need.onSite > 0) ...[
            for (final order in need.late)
              if (!asked.contains(order.id))
                _Fact(
                  icon: Icons.schedule,
                  text: stockLate(order.units, order.supplier, order.askedOn,
                      now: now),
                  late: true,
                  actions: {
                    'Llegó': () => actions.openLate(order),
                    'No viene':
                        free ? () => actions.closeLate(need, order) : null,
                  },
                ),
            for (final ask in need.asks)
              _Fact(
                icon: owed.contains(ask.id)
                    ? Icons.schedule
                    : Icons.local_shipping_outlined,
                text: owed.contains(ask.id)
                    ? stockLate(ask.quantity, ask.supplier, ask.askedAt,
                        now: now)
                    : [
                        ask.quantity == 1
                            ? '1 pedida'
                            : '${ask.quantity} pedidas',
                        if (ask.supplier != null) ask.supplier!,
                        stockDay(ask.askedAt, now: now),
                      ].join(' · '),
                late: owed.contains(ask.id),
                actions: {
                  'No viene': free ? () => actions.cancelAsk(need, ask) : null,
                },
              ),
            if (need.onSite > 0)
              _Fact(
                icon: Icons.inventory_2_outlined,
                text: '${stockNumber(need.onSite)} en el local, sin ingresar',
              ),
            const SizedBox(height: 6),
          ],
          if (need.products.isNotEmpty)
            _ProductTable(need: need, actions: actions, wide: wide),
          const SizedBox(height: 14),
          Wrap(
            spacing: 26,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 204,
                child: VbSegmented<bool>(
                  groupLabel: 'Cómo se compra',
                  value: need.restocks,
                  options: const [
                    VbSegmentedOption(value: true, label: 'Se repone'),
                    VbSegmentedOption(value: false, label: 'A pedido'),
                  ],
                  onChanged: (restocks) => actions.decide(
                    need,
                    // Qué y cuánto lo decide el cálculo; un insumo no se
                    // descuenta, y ahí lo dice la persona.
                    rhythm: !restocks
                        ? StockRhythm.order
                        : need.byEye
                            ? StockRhythm.always
                            : null,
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
                            rhythm: !need.restocks || need.byEye && need.chosen
                                ? need.rhythm
                                : null,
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
                    stepSize: need.buy?.step ?? 1,
                    label: 'Pedir de ${need.label}',
                    touch: !wide,
                    onChanged: (value) => actions.setQuantity(need, value),
                  ),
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
    this.late = false,
    this.actions = const {},
  });

  final IconData icon;
  final String text;
  final bool late;

  /// Lo que se puede hacer con ella, por su nombre.
  final Map<String, VoidCallback?> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final urgent = stockUrgentInk(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 34),
      child: Row(
        children: [
          Icon(icon, size: 17, color: late ? urgent : scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.2,
                fontWeight: late ? FontWeight.w600 : null,
                color: late ? urgent : scheme.onSurface,
              ),
            ),
          ),
          for (final MapEntry(key: label, value: onPressed) in actions.entries)
            StockLink(
              label: label,
              touch: MediaQuery.sizeOf(context).width < 900,
              onPressed: onPressed,
            ),
        ],
      ),
    );
  }
}

/// Las que sirven para lo mismo, con su nota y lo que cuestan una al lado de
/// la otra. Tocar una nota la abre ahí mismo para corregirla.
class _ProductTable extends StatefulWidget {
  const _ProductTable({
    required this.need,
    required this.actions,
    required this.wide,
  });

  final StockNeed need;
  final StockNeedActions actions;
  final bool wide;

  /// Con menos, el costo sigue bajo el nombre y no hay logo.
  static const double _roomy = 760;

  static const double grade = 66;
  static const double cost = 88;
  static const double sold = 76;
  static const double have = 50;
  static const double links = 206;

  @override
  State<_ProductTable> createState() => _ProductTableState();
}

class _ProductTableState extends State<_ProductTable> {
  String? _grading;

  @override
  Widget build(BuildContext context) {
    final _ProductTable(:need, :actions, :wide) = widget;
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final buy = actions.buyOf(need);
    final savings = stockSavings(need, buy, now: actions.now);
    final small = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
    );
    Widget head(String text, double width) => SizedBox(
          width: width,
          child: Text(text, textAlign: TextAlign.right, style: small),
        );
    return LayoutBuilder(builder: (context, constraints) {
      final roomy = wide && constraints.maxWidth >= _ProductTable._roomy;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                Expanded(child: Text('Sirven para lo mismo', style: small)),
                if (wide) ...[
                  head('Calidad', _ProductTable.grade),
                  if (roomy) head('Costo neto', _ProductTable.cost),
                  head('En un año', _ProductTable.sold),
                  head('Hay', _ProductTable.have),
                  const SizedBox(width: _ProductTable.links),
                ],
              ],
            ),
          ),
          for (final (index, product) in need.products.indexed) ...[
            if (index > 0) Container(height: 1, color: roles.hairline),
            _ProductLine(
              key: ValueKey('stock-product-${product.id}'),
              product: product,
              byEye: need.byEye,
              // Lo que no va en el pedido no «se pide»: se puede sumar.
              picked:
                  buy?.productId == product.id && actions.quantityOf(need) > 0,
              saves: savings[product.id],
              wide: wide,
              roomy: roomy,
              actions: actions,
              grading: _grading == product.id,
              onGrade: () => setState(
                  () => _grading = _grading == product.id ? null : product.id),
              onPick: product.supplierId == null
                  ? null
                  : () => actions.pick(need, product),
            ),
            if (_grading == product.id)
              Padding(
                padding: EdgeInsets.only(left: wide && !roomy ? 0 : 48),
                child: PartGradeEditor(
                  key: ValueKey('part-grade-${product.id}'),
                  need: need,
                  product: product,
                  now: actions.now,
                  touch: !wide,
                  onSave: ({required own, value, reason}) => actions.grade(
                    need,
                    product,
                    own: own,
                    value: value,
                    reason: reason,
                  ),
                  onRecord: ({required own}) =>
                      actions.gradeRecord(need, product, own: own),
                ),
              ),
          ],
        ],
      );
    });
  }
}

class _ProductLine extends StatelessWidget {
  const _ProductLine({
    super.key,
    required this.product,
    required this.byEye,
    required this.picked,
    required this.saves,
    required this.wide,
    required this.roomy,
    required this.actions,
    required this.grading,
    required this.onGrade,
    required this.onPick,
  });

  final StockNeedProduct product;
  final bool byEye;
  final bool picked;

  /// Lo que baja cada una si se pide ésta, siendo igual o mejor.
  final double? saves;
  final bool wide;
  final bool roomy;
  final StockNeedActions actions;
  final bool grading;
  final VoidCallback onGrade;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sure = product.ali != null ||
        stockCostIsFresh(product.costOn, now: actions.now);
    final about = sure ? '' : '≈ ';
    final money = product.cost > 0
        ? '${jobStepMoney(product.cost)}'
            '${actions.hasNoTax(product.supplierId) ? '' : ' neto'}'
        : null;
    // Quién la vende, de cuándo es el precio y, si no cabe al lado, cuánto.
    final seller = [
      if (product.supplier case final name?) TextSpan(text: name),
      if (product.gone)
        TextSpan(
            text: stockGone(product.goneBrand),
            style: TextStyle(
                fontWeight: FontWeight.w600, color: stockUrgentInk(context)))
      else if (product.costOn case final on?)
        TextSpan(text: stockPriceDay(on, now: actions.now)),
      if (!roomy && money != null) TextSpan(text: '$about$money'),
    ];
    final less = saves == null ? null : '−${jobStepMoney(saves!)}';
    final good = TextStyle(
      fontSize: 12.4,
      fontWeight: FontWeight.w700,
      color: stockGoodInk(context),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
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
            if (seller.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text.rich(
                  TextSpan(children: [
                    for (final (index, part) in seller.indexed) ...[
                      if (index > 0) const TextSpan(text: ' · '),
                      part,
                    ],
                    if (!roomy && less != null)
                      TextSpan(text: '  $less', style: good),
                  ]),
                  style:
                      TextStyle(fontSize: 12.4, color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
    final mark = ExcludeSemantics(
      child: product.brand == null
          ? const SizedBox(width: 36)
          : BrandMark(
              name: product.brand!, logoUrl: product.brandLogo, size: 36),
    );
    final value = product.grade?.value;
    final whose = product.brand ?? product.name;
    final grade = Semantics(
      button: true,
      expanded: grading,
      label: value == null
          ? 'Poner la calidad de $whose'
          : 'Calidad de $whose, ${partGradeText(value)} de 5',
      excludeSemantics: true,
      onTap: onGrade,
      child: InkWell(
        onTap: onGrade,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: BoxConstraints(
              minHeight: wide ? 34 : 48, minWidth: wide ? 0 : 48),
          alignment: Alignment.centerRight,
          padding: EdgeInsets.only(left: wide ? 4 : 8),
          child: PartGradeMark(value: value),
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
          if (roomy) ...[mark, const SizedBox(width: 12)],
          Expanded(child: name),
          SizedBox(width: _ProductTable.grade, child: grade),
          if (roomy)
            SizedBox(
              width: _ProductTable.cost,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (money != null)
                    Text('$about${jobStepMoney(product.cost)}',
                        semanticsLabel: sure ? money : '$money, por confirmar',
                        style: stockCell(context, color: scheme.onSurface)),
                  if (less != null) Text(less, style: good),
                ],
              ),
            ),
          SizedBox(
            width: _ProductTable.sold,
            child: Text(
              product.sold > 0 ? stockNumber(product.sold) : '',
              textAlign: TextAlign.right,
              style: quiet,
            ),
          ),
          SizedBox(
            width: _ProductTable.have,
            child: Text('${product.stock}',
                textAlign: TextAlign.right, style: stockStyle),
          ),
          SizedBox(
            width: _ProductTable.links,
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 10), child: mark),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: name), grade],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: 'Hay ${product.stock}', style: stockStyle),
                          if (product.sold > 0)
                            TextSpan(
                                text:
                                    ' · ${stockNumber(product.sold)} en un año'),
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
          ),
        ],
      ),
    );
  }
}
