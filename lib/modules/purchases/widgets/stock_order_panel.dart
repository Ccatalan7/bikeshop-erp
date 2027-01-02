import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/purchase_month.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/stock_cart.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import '../models/stock_offer.dart';
import '../models/supplier_due_copy.dart';
import '../services/stock_needs_controller.dart';
import '../services/supplier_dues_service.dart';
import 'stock_controls.dart';
import 'stock_offers.dart';

/// El pedido que se va armando, por proveedor: qué, cuántos y cuánto suma.
/// Debajo de cada uno va lo que conviene sumar de paso.
class StockOrderPanel extends StatelessWidget {
  const StockOrderPanel({
    super.key,
    required this.orders,
    required this.isBusy,
    required this.onQuantity,
    required this.onJob,
    required this.onWrite,
    required this.onOrdered,
    this.buyOf,
    this.onOpen,
    this.onAdded,
    this.onTake,
    this.month,
    this.showTitle = true,
    this.onChoose,
    this.budget,
  });

  final List<StockOrder> orders;
  final bool Function(String supplierId) isBusy;
  final void Function(StockNeed need, int quantity) onQuantity;

  /// Saca del pedido lo que espera un trabajo, o lo devuelve.
  final ValueChanged<StockOrderJobLine> onJob;

  /// Deja el pedido escrito en el chat del proveedor.
  final ValueChanged<StockOrder> onWrite;

  /// Ya se pidió, en su portal o por otro lado.
  final ValueChanged<StockOrder> onOrdered;

  /// Comprarlo en AliExpress, si es ahí y se puede.
  final VoidCallback? Function(StockOrder order)? buyOf;
  final bool showTitle;
  final VoidCallback? onChoose;
  final ValueChanged<String>? onOpen;
  final void Function(StockCartLine, int)? onAdded;

  /// Suma al pedido algo que falta y ese proveedor también vende.
  final ValueChanged<StockOrderOffer>? onTake;

  /// Lo que queda del mes: lo que no cabe no se ofrece.
  final PurchaseMonth? month;

  /// Si alcanza para este pedido, debajo del título.
  final Widget? budget;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                if (orders.any((o) => o.isNotEmpty) &&
                    orders.every((o) => o.hasTotal))
                  StockNet.total(orders, size: 16),
                if (onChoose != null)
                  IconButton(
                      tooltip: 'Abrir otro carro',
                      onPressed: onChoose,
                      icon: const Icon(Icons.add_shopping_cart_outlined,
                          size: 20)),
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
            onOpen: onOpen == null ? null : () => onOpen!(order.supplierId),
            onAdded: onAdded,
            // Con todos los pedidos a la vista, sólo en el que ya sale: lo mismo
            // lo venden varios.
            offers: [
              for (final entry in order.offersWithin(month))
                if (entry.offer.due) entry,
            ],
            onTake: onTake,
            onQuantity: onQuantity,
            onJob: onJob,
            onWrite: () => onWrite(order),
            onOrdered: () => onOrdered(order),
            onBuy: buyOf?.call(order),
          ),
      ],
    );
  }
}

/// «$30.690 neto». Al proveedor que no cobra IVA aparte se le paga eso mismo:
/// va sin apellido.
class StockNet extends StatelessWidget {
  StockNet(StockOrder order, {super.key, required this.size})
      : amount = order.noTax ? order.payable : order.net,
        note = order.noTax ? null : 'neto';

  /// Lo que se paga por varios pedidos juntos. Sumar lo neto de cada uno daba
  /// una cifra que no salía en ninguna otra parte.
  StockNet.total(List<StockOrder> orders, {super.key, required this.size})
      : amount = StockOrder.payableOf(orders).toDouble(),
        note = orders.every((order) => order.noTax) ? null : 'con IVA';

  final double amount;
  final double size;
  final String? note;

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
        if (note case final String note)
          TextSpan(
            text: ' $note',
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
    required this.onJob,
    required this.onWrite,
    required this.onOrdered,
    this.onBuy,
    this.onOpen,
    this.onAdded,
    this.offers = const [],
    this.onTake,
    this.inset = 22,
    this.showsExtras = true,
    this.titled = true,
  });

  final StockOrder order;
  final bool busy;
  final void Function(StockNeed need, int quantity) onQuantity;
  final ValueChanged<StockOrderJobLine> onJob;
  final VoidCallback onWrite;
  final VoidCallback onOrdered;

  /// Abrir la confirmación de AliExpress con todo adentro.
  final VoidCallback? onBuy;
  final VoidCallback? onOpen;
  final void Function(StockCartLine, int)? onAdded;

  /// Lo que falta y éste también vende, según dónde se mira el pedido.
  final List<StockOrderOffer> offers;
  final ValueChanged<StockOrderOffer>? onTake;

  /// El margen de los lados.
  final double inset;

  /// Lo que conviene sumar de paso.
  final bool showsExtras;

  /// Dice a quién va. Dentro de una superficie que ya lo dice, sobra.
  final bool titled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final touch = MediaQuery.sizeOf(context).width < 900;
    final hasChat = order.chatId != null;
    final extras = showsExtras ? order.extras : const <StockOrderLine>[];
    return Container(
      padding: EdgeInsets.fromLTRB(inset, titled ? 14 : 0, inset, 16),
      decoration: titled
          ? BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titled) ...[
            Row(
              children: [
                Expanded(
                  child: InkWell(
                      onTap: onOpen,
                      child: ConstrainedBox(
                          constraints:
                              BoxConstraints(minHeight: touch ? 48 : 32),
                          child: Row(children: [
                            Flexible(
                                child: Text(
                              order.supplier,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            )),
                            if (onOpen != null)
                              Icon(Icons.chevron_right,
                                  size: 18, color: scheme.primary),
                          ]))),
                ),
                if (order.isEmpty)
                  Text(
                    'Nada urgente',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                else if (order.hasTotal)
                  StockNet(order, size: 14)
                else
                  const Text('Faltan precios'),
              ],
            ),
            const SizedBox(height: 4),
          ],
          if (order.jobs.isNotEmpty) ...[
            _Part(title: 'Para trabajos', count: order.jobs.length),
            for (final line in order.jobs)
              _OrderLine(
                title: stockProductName(line.part.name),
                detail: stockOrderJobDetail(line.job, line.part),
                net: line.net,
                faded: !line.included,
                lead: StockOrderPill(
                  quantity: line.quantity,
                  selected: line.included,
                  label: line.part.name,
                  touch: touch,
                  onPressed: () => onJob(line),
                ),
              ),
            if (order.lines.isNotEmpty)
              _Part(title: 'Para tener', count: order.lines.length),
          ],
          for (final line in order.lines)
            _OrderLine(
              title: line.need.label,
              detail: [
                if (line.decision?.actor.isNotEmpty == true)
                  line.decision!.actor,
                stockProductName(line.buy.name)
              ].join(' · '),
              net: line.net,
              lead: StockStepper(
                value: line.units,
                stepSize: line.buy.step,
                label: line.need.label,
                limit: 500,
                touch: touch,
                onChanged: (value) => onAdded != null
                    ? onAdded!(line.edit, value)
                    : onQuantity(line.need, value),
              ),
            ),
          if (!titled && onOpen != null)
            Align(
                alignment: Alignment.centerLeft,
                child: StockLink(
                    label: 'Abrir carro', touch: touch, onPressed: onOpen)),
          for (final item in order.added)
            _OrderLine(
              title: item.title,
              detail: [
                if (item.variant != null) item.variant!,
                if (item.isListing)
                  switch (item.listing?['verdict']) {
                    'match' => 'Calza',
                    'conflict' => 'No calza',
                    _ => 'Falta saber'
                  },
                if (item.actor.isNotEmpty) item.actor
              ].join(' · '),
              net: order.netOf(item) ?? 0,
              lead: StockStepper(
                  value: item.quantity,
                  label: item.title,
                  touch: touch,
                  stepSize: item.packSize ?? 1,
                  limit: item.isListing ? 100000 : 500,
                  onChanged: onAdded == null || busy
                      ? null
                      : (v) => onAdded!(item, v)),
            ),
          if (order.apart.isNotEmpty) ...[
            _Part(title: 'No va en esta compra', count: order.apart.length),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                [
                  for (final line in order.apart) stockProductName(line.title),
                ].join(' · '),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          if (offers.isNotEmpty && onTake != null && order.isNotEmpty) ...[
            _Part(title: 'También lo vende', count: offers.length),
            StockOrderOffers(entries: offers, onTake: onTake!, touch: touch),
          ],
          if (extras.isNotEmpty && order.isNotEmpty)
            const _Part(title: 'Para sumar de paso'),
          for (final line in extras)
            _OrderLine(
              title: line.need.label,
              detail: stockProductName(line.buy.name),
              net: line.net,
              lead: StockOrderPill(
                quantity: line.quantity,
                selected: false,
                label: line.need.label,
                touch: touch,
                onPressed: () => onQuantity(line.need, line.quantity),
              ),
            ),
          if (order.canOrder) _Owed(supplierId: order.supplierId),
          if (order.canOrder || onBuy != null) ...[
            const SizedBox(height: 14),
            if (!titled && order.hasTotal)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    StockNet(order, size: 15),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onBuy case final onBuy?)
                  VbButton(
                    label: 'Comprar en AliExpress',
                    onPressed: onBuy,
                  )
                else if (hasChat)
                  VbButton(
                    label: 'Escribirle el pedido',
                    busy: busy,
                    semanticLabel: 'Escribirle el pedido a ${order.supplier}',
                    onPressed: onWrite,
                  ),
                if (order.canOrder)
                  StockQuietButton(
                    label: order.hasListings
                        ? 'Ya pedí lo del catálogo'
                        : 'Ya lo pedí',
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

/// Lo que ese proveedor quedó debiendo de antes: sale escrito en el pedido, que es
/// cuando se puede descontar. Sin deudas no ocupa lugar.
class _Owed extends StatefulWidget {
  const _Owed({required this.supplierId});

  final String supplierId;

  @override
  State<_Owed> createState() => _OwedState();
}

class _OwedState extends State<_Owed> {
  @override
  void initState() {
    super.initState();
    SupplierDuesService.shared.follow();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SupplierDuesService.shared,
        builder: (context, _) {
          final dues = supplierDuesToAsk(
              SupplierDuesService.shared.of(widget.supplierId));
          if (dues.isEmpty) return const SizedBox.shrink();
          final now = DateTime.now().toUtc();
          return Column(
            key: ValueKey('stock-order-owed-${widget.supplierId}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Part(title: supplierDuesHeading(dues), count: dues.length),
              for (final due in dues)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        supplierDueTitle(due),
                        style: TextStyle(
                          fontSize: 13.6,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        [
                          supplierDueWhere(due, now: now),
                          if (supplierDueState(due) case final state?) state,
                        ].where((part) => part.isNotEmpty).join(' · '),
                        style: TextStyle(
                          fontSize: 12.4,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      );
}

/// Una parte del pedido: lo de los trabajos, lo que es para tener.
class _Part extends StatelessWidget {
  const _Part({required this.title, this.count});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(child: Text(title, style: style)),
          if (count != null) Text('$count', style: style),
        ],
      ),
    );
  }
}

class _OrderLine extends StatelessWidget {
  const _OrderLine({
    required this.title,
    required this.detail,
    required this.net,
    required this.lead,
    this.faded = false,
  });

  final String title;
  final String detail;
  final double net;
  final Widget lead;

  /// Se sacó del pedido.
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = faded ? scheme.onSurfaceVariant : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          ConstrainedBox(
            // El ancho del más y menos: los nombres parten de la misma línea.
            constraints: BoxConstraints(
              minWidth: StockStepper.widthOf(
                  touch: MediaQuery.sizeOf(context).width < 900),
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
                  title,
                  style: TextStyle(
                    fontSize: 13.6,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  detail,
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
          if (net > 0)
            Text(
              jobStepMoney(net),
              style: TextStyle(
                fontSize: 13.4,
                fontWeight: FontWeight.w600,
                color: ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}
