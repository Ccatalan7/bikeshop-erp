import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import '../services/stock_needs_controller.dart';
import 'stock_controls.dart';

/// El pedido que se va armando, por proveedor: qué, cuántos y cuánto suma.
/// Debajo de cada uno va lo que conviene sumar de paso.
class StockOrderPanel extends StatelessWidget {
  const StockOrderPanel({
    super.key,
    required this.orders,
    required this.isBusy,
    required this.onQuantity,
    required this.onWrite,
    required this.onOrdered,
    this.showTitle = true,
    this.budget,
  });

  final List<StockOrder> orders;
  final bool Function(String supplierId) isBusy;
  final void Function(StockNeed need, int quantity) onQuantity;

  /// Deja el pedido escrito en el chat del proveedor.
  final ValueChanged<StockOrder> onWrite;

  /// Ya se pidió, en su portal o por otro lado.
  final ValueChanged<StockOrder> onOrdered;
  final bool showTitle;

  /// Si alcanza para este pedido, debajo del título.
  final Widget? budget;

  static double netOf(List<StockOrder> orders) =>
      orders.fold(0, (sum, order) => sum + order.net);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final net = netOf(orders);
    return ListView(
      key: const PageStorageKey('stock-order'),
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        if (showTitle)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 10),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Pedido',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                if (net > 0) StockNet(net, size: 16),
              ],
            ),
          ),
        if (budget case final budget?) budget,
        if (orders.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 0),
            child: Text(
              'Nada por pedir',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
          ),
        for (final order in orders)
          StockSupplierOrder(
            key: ValueKey('stock-order-${order.supplierId}'),
            order: order,
            busy: isBusy(order.supplierId),
            onQuantity: onQuantity,
            onWrite: () => onWrite(order),
            onOrdered: () => onOrdered(order),
          ),
      ],
    );
  }
}

/// «$30.690 neto».
class StockNet extends StatelessWidget {
  const StockNet(this.amount, {super.key, required this.size});

  final double amount;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text.rich(
      TextSpan(children: [
        TextSpan(
          text: jobStepMoney(amount),
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        TextSpan(
          text: ' neto',
          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

/// El pedido a un proveedor.
class StockSupplierOrder extends StatelessWidget {
  const StockSupplierOrder({
    super.key,
    required this.order,
    required this.busy,
    required this.onQuantity,
    required this.onWrite,
    required this.onOrdered,
    this.inset = 22,
    this.showsExtras = true,
  });

  final StockOrder order;
  final bool busy;
  final void Function(StockNeed need, int quantity) onQuantity;
  final VoidCallback onWrite;
  final VoidCallback onOrdered;

  /// El margen de los lados.
  final double inset;

  /// Lo que conviene sumar de paso.
  final bool showsExtras;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final touch = MediaQuery.sizeOf(context).width < 900;
    final hasChat = order.chatId != null;
    final extras = showsExtras ? order.extras : const <StockOrderLine>[];
    return Container(
      padding: EdgeInsets.fromLTRB(inset, 14, inset, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: roles.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  order.supplier,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (order.lines.isEmpty)
                Text(
                  'Nada urgente',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                StockNet(order.net, size: 14),
            ],
          ),
          const SizedBox(height: 4),
          for (final line in order.lines)
            _OrderLine(
              line: line,
              lead: StockStepper(
                value: line.quantity,
                label: line.need.label,
                touch: touch,
                onChanged: (value) => onQuantity(line.need, value),
              ),
            ),
          if (extras.isNotEmpty && order.lines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Para sumar de paso',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          for (final line in extras)
            _OrderLine(
              line: line,
              lead: StockOrderPill(
                quantity: line.quantity,
                selected: false,
                label: line.need.label,
                touch: touch,
                onPressed: () => onQuantity(line.need, line.quantity),
              ),
            ),
          if (order.lines.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (hasChat)
                  VbButton(
                    label: 'Escribirle el pedido',
                    busy: busy,
                    semanticLabel: 'Escribirle el pedido a ${order.supplier}',
                    onPressed: onWrite,
                  ),
                StockQuietButton(
                  label: 'Ya lo pedí',
                  semanticLabel: 'Ya se pidió a ${order.supplier}',
                  touch: touch,
                  onPressed: busy ? null : onOrdered,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderLine extends StatelessWidget {
  const _OrderLine({required this.line, required this.lead});

  final StockOrderLine line;
  final Widget lead;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          ConstrainedBox(
            // El ancho del más y menos: los nombres parten de la misma línea.
            constraints: BoxConstraints(
              minWidth: MediaQuery.sizeOf(context).width < 900 ? 122 : 84,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              child: lead,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.need.label,
                  style: TextStyle(
                    fontSize: 13.6,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  stockProductName(line.buy.name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            jobStepMoney(line.net),
            style: TextStyle(
              fontSize: 13.4,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
