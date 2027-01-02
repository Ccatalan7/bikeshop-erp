import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/purchase_month.dart';
import '../../accounting/widgets/purchase_budget.dart';
import '../models/ali_sale.dart';
import '../models/purchase_plan.dart';
import '../models/stock_cart_row.dart';
import '../models/stock_need_copy.dart';
import '../services/ali_account_service.dart';
import '../services/stock_needs_controller.dart';
import 'ali_coupon_copy.dart';
import 'stock_cart_table.dart';
import 'stock_controls.dart';

/// Lo que se hace con el carro: el botón grande y, más chico, lo demás.
typedef StockCartDeed = ({
  String label,
  IconData? icon,
  VoidCallback? run,
  bool busy,

  /// Comprar ahora se puede y no es lo que conviene: el cupón todavía no parte.
  bool quiet,
});

/// El resumen del carro como una boleta: lo que suman las cosas, lo que baja el
/// cupón o sube el IVA, y el total con su botón. Debajo, lo que conviene sumar y
/// si cabe en el mes.
class StockCartSummary extends StatelessWidget {
  const StockCartSummary({
    super.key,
    required this.order,
    required this.sale,
    required this.touch,
    this.arrives,
    this.main,
    this.onOrdered,
    this.onFollow,
    this.onBoost,
    this.onExtra,
    this.plan,
    this.onMonth,
    this.prices,
    this.decided,
  });

  final StockOrder order;

  /// La campaña con que cuenta el total, abierta o por venir.
  final AliSale? sale;
  final bool touch;

  /// Cuándo llega lo que se compra, si se sabe de todo.
  final String? arrives;
  final StockCartDeed? main;
  final VoidCallback? onOrdered, onFollow, onBoost, onMonth;
  final ValueChanged<StockOrderLine>? onExtra;
  final PurchaseMonth? plan;

  /// De cuándo son los precios, donde la cabecera no los dice.
  final Widget? prices;

  /// Cómo se decidió la compra entera.
  final PurchasePlan? decided;

  @override
  Widget build(BuildContext context) {
    final boost = onBoost == null ? null : order.boost;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bill(context),
        if (boost != null) ...[
          const SizedBox(height: 12),
          StockBoostCard(boost: boost, touch: touch, onAdd: onBoost!),
        ],
        if (plan case final plan? when order.hasTotal && order.isNotEmpty) ...[
          const SizedBox(height: 12),
          StockCartCard(
            onTap: plan.isOpen ? onMonth : null,
            key: const ValueKey('purchase-budget'),
            child: PurchaseMonthBar(plan: plan, amount: order.payable.round()),
          ),
        ],
        if (order.extras.isNotEmpty && onExtra != null) ...[
          const SizedBox(height: 12),
          StockCartExtras(order: order, touch: touch, onAdd: onExtra!),
        ],
        if (onOrdered != null || onFollow != null) ...[
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceAround,
            children: [
              if (onOrdered case final onOrdered?)
                StockLink(
                  label: order.hasListings && main == null
                      ? 'Ya pedí lo del catálogo'
                      : 'Ya lo pedí',
                  touch: touch,
                  onPressed: onOrdered,
                ),
              if (onFollow case final onFollow?)
                StockLink(
                  key: const ValueKey('ali-purchase'),
                  label: 'Traer una compra',
                  touch: touch,
                  onPressed: onFollow,
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// Lo que baja, con su nombre: el código que alcanza, o lo que se espera de una
  /// campaña que todavía no muestra los suyos.
  ({Widget label, double amount})? _less(BuildContext context) {
    final sale = this.sale;
    if (sale == null || !order.hasTotal) return null;
    if (order.sale != null) {
      final coupon = order.coupon;
      return coupon == null
          ? null
          : (
              label: Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('Cupón'),
                const SizedBox(width: 8),
                Flexible(child: StockCouponChip(code: coupon.code)),
              ]),
              amount: order.listed - order.payable,
            );
    }
    final days = aliSaleDays(sale, short: true);
    return (
      label: Text(sale.open ? 'Cupón, $days' : 'Con cupón, $days'),
      amount: sale.without(order.payable) - order.payable,
    );
  }

  Widget _bill(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final less = _less(context), sale = this.sale;
    final tax = order.noTax ? 0.0 : order.payable - order.net;
    final things = '${order.count} '
        '${order.count == 1 ? 'producto' : 'productos'}';
    final next = order.sale?.nextOn(order.listed);
    final dates = arrives;
    Widget pair(Widget label, String amount, {Color? ink}) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(children: [
            Expanded(
                child: DefaultTextStyle.merge(
                    style: TextStyle(fontSize: 14, color: muted),
                    child: label)),
            const SizedBox(width: 12),
            Text(amount,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: ink ?? scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        );
    final small = TextStyle(
        fontSize: 13,
        height: 1.35,
        color: muted,
        fontFeatures: const [FontFeature.tabularFigures()]);
    return StockCartCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Resumen',
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.15,
                  color: scheme.onSurface)),
          const SizedBox(height: 6),
          if (order.hasTotal && less != null) ...[
            pair(Text(things), stockCartMoney(order.payable + less.amount)),
            pair(less.label, '−${stockCartMoney(less.amount)}',
                ink: stockGoodInk(context)),
          ] else if (order.hasTotal && tax > 0.5) ...[
            pair(Text(things), stockCartMoney(order.net)),
            pair(const Text('IVA'), stockCartMoney(tax)),
          ] else
            Text(
                '$things · ${order.units} '
                '${order.units == 1 ? 'unidad' : 'unidades'}',
                style: small),
          if (sale != null && sale.open && !sale.couponApart)
            Text('Código en la portada de AliExpress', style: small),
          if (next != null && order.boost == null)
            Text(
                'Faltan ${stockCartMoney(next.missing)} para el cupón de '
                '${stockCartMoney(next.coupon.off * AliSale.tax)}',
                style: small),
          Divider(height: 23, color: VinabikeThemeRoles.of(context).hairline),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('Total',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface)),
              const SizedBox(width: 10),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    order.hasTotal
                        ? stockCartMoney(order.payable)
                        : 'Faltan precios',
                    key: const ValueKey('cart-total'),
                    style: TextStyle(
                        fontSize: order.hasTotal ? 30 : 20,
                        height: 1.1,
                        letterSpacing: -0.8,
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
              ),
            ],
          ),
          if (dates != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(dates, textAlign: TextAlign.end, style: small),
            ),
          if (order.payback?.months case final months? when months > 0)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                  'La plata vuelve en ${stockLasts(months)!.toLowerCase()}',
                  textAlign: TextAlign.end,
                  style: small),
            ),
          if (decided?.saves case final saves? when saves >= 1000)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text('${stockCartMoney(saves)} menos que lo de siempre',
                  textAlign: TextAlign.end,
                  style: small.copyWith(
                      fontWeight: FontWeight.w600,
                      color: stockGoodInk(context))),
            ),
          if (decided?.waitUntil case final until?)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                  'Conviene esperar al ${until.day} ${stockMonth(until)}'
                  '${decided!.waitSaves >= 1000 ? ', ${stockCartMoney(decided!.waitSaves)} menos' : ''}',
                  textAlign: TextAlign.end,
                  style: small.copyWith(
                      fontWeight: FontWeight.w600,
                      color: stockUrgentInk(context))),
            ),
          if (prices case final prices?) prices,
          if (main case final main?) ...[
            const SizedBox(height: 14),
            VbButton(
              label: main.label,
              trailingIcon: main.icon,
              expand: true,
              busy: main.busy,
              variant: main.quiet
                  ? VbButtonVariant.secondary
                  : VbButtonVariant.primary,
              onPressed: main.run,
            ),
          ],
        ],
      ),
    );
  }
}

/// El código del cupón, que se copia al tocarlo: se pega al pagar.
class StockCouponChip extends StatelessWidget {
  const StockCouponChip({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    final ink = stockGoodInk(context);
    return AliCouponCopy(
      code: code,
      builder: (context, copied, copy) => Semantics(
        button: true,
        label: copied ? 'Copiado' : 'Copiar el cupón $code',
        excludeSemantics: true,
        onTap: copy,
        child: Material(
          color: tone.container,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: BorderSide(color: ink.withValues(alpha: 0.35)),
          ),
          child: InkWell(
            key: const ValueKey('cart-coupon'),
            borderRadius: BorderRadius.circular(7),
            onTap: copy,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 28),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(
                      copied ? 'Copiado' : code,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                          color: ink),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(copied ? Icons.check : Icons.copy_outlined,
                      size: 14, color: ink),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Algo que ya hace falta y con lo que se llega a un cupón más grande.
class StockBoostCard extends StatelessWidget {
  const StockBoostCard({
    super.key,
    required this.boost,
    required this.touch,
    required this.onAdd,
  });

  final StockBoost boost;
  final bool touch;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    final ink = stockGoodInk(context);
    return Container(
      key: const ValueKey('cart-boost'),
      padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(boost.line.need.label,
                  style: TextStyle(
                      fontSize: 13.5,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: ink)),
              const SizedBox(height: 2),
              Text(stockBoostWords(boost),
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: ink,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
        ),
        const SizedBox(width: 10),
        TextButton(
          onPressed: onAdd,
          style: TextButton.styleFrom(
            backgroundColor: ink,
            foregroundColor: tone.container,
            minimumSize: Size(0, touch ? 48 : 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            textStyle: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          child: const Text('Sumar'),
        ),
      ]),
    );
  }
}

/// Lo que todavía alcanza y conviene sumar de paso.
class StockCartExtras extends StatelessWidget {
  const StockCartExtras({
    super.key,
    required this.order,
    required this.touch,
    required this.onAdd,
  });

  final StockOrder order;
  final bool touch;
  final ValueChanged<StockOrderLine> onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StockCartCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Para sumar',
              style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.15,
                  color: scheme.onSurface)),
          for (final extra in order.extras)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${extra.quantity} ${extra.need.label}',
                          style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.27,
                              fontWeight: FontWeight.w600)),
                      Text(
                          [
                            if (!extra.need.byEye) stockLeft(extra.need),
                            if (extra.net > 0)
                              stockCartMoney(order.paid(extra.net)),
                          ].join(' · '),
                          style: TextStyle(
                              fontSize: 12.5,
                              height: 1.35,
                              color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                StockLink(
                    label: 'Agregar',
                    semanticLabel: 'Agregar ${extra.need.label}',
                    touch: touch,
                    onPressed: () => onAdd(extra)),
              ]),
            ),
        ],
      ),
    );
  }
}

/// Una tarjeta plana del resumen.
class StockCartCard extends StatelessWidget {
  const StockCartCard({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 15), child: child),
        ),
      );
}

/// De cuándo son los precios de AliExpress, y volver a leerlos.
class StockCartPrices extends StatelessWidget {
  const StockCartPrices({super.key, required this.controller});

  final AliAccountController controller;

  Future<void> _read(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = await controller.readPrices();
    if (failed != null) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final account = controller.account;
        final readAt = account?.readAt;
        if (account == null ||
            !account.showsPrices ||
            (readAt == null && !controller.reading)) {
          return const SizedBox.shrink();
        }
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
              child: Text(
                  controller.reading
                      ? 'Leyendo precios'
                      : 'Precios de ${stockReadAt(readAt!, now: shopNow())}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: muted))),
          SizedBox.square(
              dimension: 48,
              child: controller.reading
                  ? const Center(
                      child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2)))
                  : IconButton(
                      tooltip: 'Leer los precios de ahora',
                      icon: Icon(Icons.refresh, size: 19, color: muted),
                      onPressed: () => _read(context))),
        ]);
      });
}
