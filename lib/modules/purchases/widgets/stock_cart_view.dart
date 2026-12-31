import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/services/aliexpress_listing.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/purchase_month.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../../accounting/widgets/purchase_budget.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/ali_offer.dart';
import '../models/ali_purchase_run.dart';
import '../models/ali_sale.dart';
import '../models/stock_cart.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import '../models/stock_offer.dart';
import '../services/ali_account_service.dart';
import '../services/ali_purchase_tabs.dart';
import '../services/stock_needs_controller.dart';
import 'ali_account_strip.dart';
import 'ali_coupon_box.dart';
import 'ali_match_sheet.dart';
import 'ali_purchase_dialog.dart';
import 'stock_cart_add.dart';
import 'stock_controls.dart';
import 'stock_offers.dart';
import 'stock_order_panel.dart';
import 'stock_photo.dart';
import '../../../shared/utils/figures.dart';

class StockCartView extends StatelessWidget {
  const StockCartView(
      {super.key,
      required this.controller,
      required this.order,
      required this.write,
      required this.ordered,
      this.cashService,
      this.ali,
      this.clock = shopNow});

  final StockNeedsController controller;
  final StockOrder order;
  final ValueChanged<StockOrder> write, ordered;
  final CashAheadService? cashService;
  final AliAccountController? ali;
  final DateTime Function() clock;
  bool get _busy => controller.cartBusy || controller.isBusy(order.supplierId);

  String get _total =>
      order.hasTotal ? _money(order.payable) : 'Faltan precios';

  /// La campaña de cupones que ya está contada en ese total.
  AliSale? get _sale => ali?.account?.sale;

  /// Lo que se puede abrir y comprar hoy en AliExpress.
  List<_Row> get _open => [
        for (final row in _rows)
          if (row.buyable) row
      ];

  /// Si el ERP puede llevar la compra en su navegador.
  bool _guides(BuildContext context) =>
      ali != null &&
      _open.isNotEmpty &&
      canGuideAliPurchase(context.read<WorkspaceManager?>());

  /// Una publicación tras otra, con la opción y los paquetes de cada una.
  void _buy(BuildContext context) {
    final steps = [for (final row in _open) row.step];
    final jobs = order.jobs.where((line) => line.included).length;
    final opened = openAliPurchase(context.read<WorkspaceManager>(), steps,
        sale: _sale, missing: _rows.length + jobs - steps.length);
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo abrir AliExpress')));
    }
  }

  Future<void> _remove(BuildContext context, List<_Row> rows) async {
    final changed =
        await controller.removeLines(rows.map((r) => r.line).toList());
    if (!changed && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No se guardó el cambio · Revisa el carro')));
    }
  }

  /// Lo del taller y lo encontrado, lado a lado. Con su precio de verdad puede
  /// dejar de convenir, o convenir otra cantidad: se dice, porque la línea cambia
  /// sola.
  Future<void> _confirm(BuildContext context, _Row row) async {
    final buy = row.buys, match = row.found ?? row.maybe;
    if (buy == null || match == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final before = row.line.quantity;
    final same = await showAliMatch(context,
        buy: buy,
        match: match,
        quantity: before,
        decide: (same) => controller.decideFind(buy.productId, match, same),
        open: () => unawaited(_openListing(context, row, other: match)));
    if (same == null) return;
    final now = controller.orders
        .where((o) => o.supplierId == order.supplierId)
        .expand((o) => [for (final l in o.lines) l.edit, ...o.added])
        .where((l) => l.key == row.line.key)
        .firstOrNull;
    final each = match.unitCostFor(before);
    final said = !same
        ? 'Descartada'
        : now == null && each != null
            ? 'Confirmada · Ya no conviene a ${_money(each)} c/u'
            : now != null && now.quantity != before
                ? 'Confirmada · De $before a ${now.quantity}'
                : 'Confirmada';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          persist: false,
          content: Text(said),
          action: SnackBarAction(
              label: 'Deshacer',
              onPressed: () async {
                final failure =
                    await controller.decideFind(buy.productId, match, null);
                if (failure == null) return;
                messenger.showSnackBar(
                    const SnackBar(content: Text('No se guardó')));
              })));
  }

  /// Una compra ya hecha, por su número.
  Future<void> _follow(BuildContext context) async {
    final id = await showAliPurchaseDialog(context, service: ali?.service);
    if (id == null || !context.mounted) return;
    _openPage(context, '/purchases/box/$id');
  }

  void _openBudget(BuildContext context) =>
      _openPage(context, '/accounting/available');

  void _openPage(BuildContext context, String route) {
    final spaces = context.read<WorkspaceManager?>();
    if (spaces != null) {
      unawaited(spaces.pushActiveWorkspace<void>(route));
    } else {
      unawaited(context.push<void>(route));
    }
  }

  List<_Row> get _rows => [
        for (final x in order.lines)
          _Row(x.edit, x.need, x.net > 0 ? order.paid(x.net) : null, x.buy.ali,
              x.buy, order.paid, clock()),
        for (final line in order.added)
          _Row(
              line,
              controller.needFor(line.needKey),
              order.paidFor(line),
              line.isListing ? line.official : line.buy?.ali,
              line.buy,
              order.paid,
              clock()),
      ];

  @override
  Widget build(BuildContext context) => switch (ali) {
        null => _page(context),
        final ali => ListenableBuilder(
            listenable: ali, builder: (context, _) => _page(context)),
      };

  /// Si este pedido cabe en el mes. [builder], para lo demás que mira el mes en
  /// la misma pantalla.
  PurchaseBudget _budget(BuildContext context,
          {Widget Function(BuildContext, Widget, PurchaseMonth?)? builder}) =>
      PurchaseBudget(
          amount: order.payable.round(),
          label: order.noTax ? 'Este pedido' : null,
          service: cashService,
          onOpen: () => _openBudget(context),
          builder: builder);

  Widget _page(BuildContext context) => _budget(context,
      builder: (context, budget, month) => _body(context, budget, month));

  Widget _body(BuildContext context, Widget budget, PurchaseMonth? month) {
    final scheme = Theme.of(context).colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final guides = _guides(context);
    final all = _rows;
    final carry = all.where((r) => !r.over).toList();
    final over = all.where((r) => r.over).toList();
    final actors = <String, StockCartLine>{
      for (final x in [
        ...all.map((r) => r.line),
        ...order.jobs.map((j) => j.edit)
      ])
        if (_touched(x)) x.actorId ?? x.actor: x
    };
    return Material(
        color: scheme.surface,
        child: SafeArea(child: LayoutBuilder(builder: (context, box) {
          final phone = box.maxWidth < 780;
          final wide = box.maxWidth >= 1080;
          final touch = MediaQuery.sizeOf(context).width < 900;
          final edge = phone ? 12.0 : 24.0;
          final pad = EdgeInsets.symmetric(horizontal: edge);
          final summary = _summary(context, phone: phone, budget: budget);
          final offers = order.isEmpty
              ? const <StockOrderOffer>[]
              : order.offersWithin(month);
          return Column(children: [
            Container(
                padding: EdgeInsets.fromLTRB(
                    phone ? 2 : 10, phone ? 3 : 10, edge, phone ? 3 : 10),
                decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: hair))),
                child: Row(children: [
                  IconButton(
                      tooltip: 'Volver',
                      icon: const Icon(Icons.arrow_back_ios_new, size: 19),
                      onPressed: () => ReturnNavigation.close(context,
                          fallbackRoute: '/purchases/needs')),
                  Expanded(
                      child: Text('Carro de ${order.supplier}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: phone ? 19 : 24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.45))),
                  if (!phone) ...[
                    for (final actor in actors.values.take(5))
                      Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: _Author(actor, size: 28)),
                    const SizedBox(width: 14),
                  ],
                  if (phone)
                    IconButton(
                        tooltip: 'Agregar al carro',
                        icon: const Icon(Icons.add),
                        onPressed: () => addToStockCart(
                            context, controller, order.supplierId))
                  else
                    VbButton(
                        icon: Icons.add,
                        label: 'Agregar',
                        variant: VbButtonVariant.secondary,
                        onPressed: () => addToStockCart(
                            context, controller, order.supplierId)),
                ])),
            if (ali case final ali?) AliAccountStrip(controller: ali),
            if (controller.isStale)
              ListTile(
                  leading: const Icon(Icons.cloud_off_outlined),
                  title: const Text('Sin actualizar'),
                  trailing: TextButton(
                      onPressed: controller.load,
                      child: const Text('Reintentar'))),
            Expanded(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Expanded(
                      child: ListView(
                          padding: const EdgeInsets.only(bottom: 18),
                          children: [
                        if (!phone)
                          Padding(
                              padding: pad.add(const EdgeInsets.only(top: 16)),
                              child: _Columns(wide: wide))
                        else if (_sale case final sale? when order.isNotEmpty)
                          Padding(
                              padding: pad.add(
                                  const EdgeInsets.only(top: 12, bottom: 4)),
                              child: AliCouponBox(
                                  sale: sale,
                                  total: order.hasTotal ? order.payable : null,
                                  short: true)),
                        if (order.jobs.isNotEmpty) ...[
                          Padding(
                              padding: pad,
                              child: _heading(context, 'Para trabajos',
                                  order.jobs.where((l) => l.included).length)),
                          for (final j in order.jobs)
                            ListTile(
                                contentPadding: pad,
                                leading: StockOrderPill(
                                    quantity: j.quantity,
                                    selected: j.included,
                                    label: j.part.name,
                                    touch: touch,
                                    onPressed: () => controller.toggleJob(j)),
                                title: Text(j.part.name),
                                subtitle: Text(
                                    stockOrderJobDetail(j.job, j.part.since)),
                                trailing: Text(j.included && j.net > 0
                                    ? _money(order.paid(j.net))
                                    : '—')),
                        ],
                        for (final group in [carry, over]) ...[
                          if (group.isNotEmpty) ...[
                            if (group == over)
                              Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Divider(color: hair, height: 1)),
                            Padding(
                                padding: pad,
                                child: _heading(
                                    context,
                                    group == over
                                        ? 'Ya hay para más de un año'
                                        : 'Para llevar',
                                    group.length,
                                    action: group != over
                                        ? null
                                        : StockLink(
                                            label: switch (over.length) {
                                              1 => 'Sacar',
                                              2 => 'Sacar los dos',
                                              3 => 'Sacar los tres',
                                              _ => 'Sacar los ${over.length}'
                                            },
                                            touch: touch,
                                            onPressed: _busy
                                                ? null
                                                : () => _remove(context, over)),
                                    subtotal: phone ||
                                            group.any((r) => r.paid == null)
                                        ? null
                                        : group.fold<double>(
                                            0, (sum, r) => sum + r.paid!))),
                            for (final r in group)
                              Padding(
                                  padding: pad,
                                  child: _CartItem(
                                      key: ValueKey('cart-${r.line.key}'),
                                      row: r,
                                      wide: wide,
                                      phone: phone,
                                      change: (v) =>
                                          controller.editInOrder(r.line, v),
                                      confirm: () =>
                                          unawaited(_confirm(context, r)))),
                          ],
                          if (group == carry && offers.isNotEmpty) ...[
                            Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Divider(color: hair, height: 1)),
                            Padding(
                                padding: pad,
                                child: _heading(context, 'También lo vende',
                                    offers.length)),
                            Padding(
                                padding: pad,
                                child: StockCartOffers(
                                    entries: offers,
                                    paid: order.paid,
                                    onTake: controller.take,
                                    wide: wide,
                                    phone: phone,
                                    closeSpace: _Columns.closeSpace)),
                          ],
                        ],
                        if (order.isEmpty)
                          Padding(
                              padding: const EdgeInsets.all(38),
                              child: Column(children: [
                                Icon(Icons.shopping_cart_outlined,
                                    size: 32, color: scheme.onSurfaceVariant),
                                const SizedBox(height: 10),
                                const Text('Carro vacío'),
                                const SizedBox(height: 12),
                                StockQuietButton(
                                    label: 'Agregar al carro',
                                    touch: touch,
                                    onPressed: () => addToStockCart(
                                        context, controller, order.supplierId)),
                                if (phone && ali != null)
                                  _Follow(
                                      controller: ali!,
                                      onPressed: () =>
                                          unawaited(_follow(context))),
                              ])),
                        if (phone) Padding(padding: pad, child: summary),
                      ])),
                  if (!phone)
                    Container(
                        width: wide ? 316 : 270,
                        decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow,
                            border: Border(left: BorderSide(color: hair))),
                        child: ListView(
                            padding: const EdgeInsets.all(20),
                            children: [summary])),
                ])),
            if (phone && order.isNotEmpty)
              Container(
                  decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: hair))),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(children: [
                    Expanded(
                        child: InkWell(
                            onTap: guides ? () => _sheet(context) : null,
                            borderRadius: BorderRadius.circular(8),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_total,
                                      style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold)),
                                  Text.rich(
                                      TextSpan(children: [
                                        TextSpan(
                                            text: '${order.units} '
                                                '${order.units == 1 ? 'unidad' : 'unidades'}'),
                                        if (guides)
                                          TextSpan(
                                              text: '  Ver ›',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  color: scheme.primary)),
                                      ]),
                                      style: TextStyle(
                                          color: scheme.onSurfaceVariant)),
                                ]))),
                    if (guides)
                      VbButton(
                          label: 'Comprar',
                          variant: _buyLook,
                          onPressed: () => _buy(context))
                    else
                      VbButton(
                          label: order.canOrder ? 'Pedir' : 'Comprar',
                          onPressed: () => _sheet(context)),
                  ])),
          ]);
        })));
  }

  /// Con el cupón por venir, comprar ahora se puede y no es lo que conviene.
  VbButtonVariant get _buyLook => _sale?.open == false
      ? VbButtonVariant.secondary
      : VbButtonVariant.primary;

  /// En el teléfono, lo que en escritorio va en la columna del lado.
  Future<void> _sheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ListenableBuilder(
              listenable: controller,
              builder: (sheet, _) {
                final fresh = controller.orders
                    .where((o) => o.supplierId == order.supplierId)
                    .firstOrNull;
                if (fresh == null || fresh.isEmpty) {
                  return const Text('Carro vacío');
                }
                return StockCartView(
                    controller: controller,
                    order: fresh,
                    cashService: cashService,
                    ali: ali,
                    clock: clock,
                    write: (o) {
                      Navigator.pop(sheet);
                      write(o);
                    },
                    ordered: (o) {
                      Navigator.pop(sheet);
                      ordered(o);
                    })._summary(context, phone: false, sheet: true);
              })));

  Widget _heading(BuildContext context, String title, int count,
      {Widget? action, double? subtotal}) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
              child: Wrap(
                  spacing: 9,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w700)),
                if (action == null || subtotal != null)
                  Text('$count',
                      style:
                          TextStyle(color: muted, fontWeight: FontWeight.w600)),
                if (action != null) action,
              ])),
          if (subtotal != null)
            Padding(
                padding: const EdgeInsets.only(right: _Columns.closeSpace),
                child: Text(_money(subtotal),
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color:
                            action != null ? stockUrgentInk(context) : muted))),
        ]));
  }

  /// [sheet]: en el teléfono el cupón y comprar ya están en la pantalla que la
  /// hoja deja debajo.
  Widget _summary(BuildContext context,
      {required bool phone, bool sheet = false, Widget? budget}) {
    final scheme = Theme.of(context).colorScheme;
    final open = _open, sale = _sale;
    final guides = _guides(context);
    final from = [for (final r in open) r.arrivesFrom].nonNulls.toList()
      ..sort();
    final to = [for (final r in open) r.arrivesTo].nonNulls.toList()..sort();
    // Las fechas son pagando hoy: si se espera el cupón, se corren con él.
    final wait =
        sale == null || sale.open ? 0 : _daysUntil(sale.startsOn).clamp(0, 60);
    final arrives =
        open.isEmpty || from.length < open.length || to.length < open.length
            ? null
            : stockDays(from.first.add(Duration(days: wait)),
                to.last.add(Duration(days: wait)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!phone && order.isNotEmpty) ...[
        Text('Este pedido',
            style: TextStyle(
                color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
        Text(_total,
            style: TextStyle(
                fontSize: order.hasTotal ? 32 : 21,
                letterSpacing: -.75,
                fontWeight: FontWeight.w800)),
        Text(
            '${order.count} ${order.count == 1 ? 'producto' : 'productos'} · ${order.units} ${order.units == 1 ? 'unidad' : 'unidades'}',
            style: TextStyle(color: scheme.onSurfaceVariant)),
        if (sale != null && !sheet)
          Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 2),
              child: AliCouponBox(
                  sale: sale, total: order.hasTotal ? order.payable : null)),
        if (ali case final ali?)
          _PricesRead(controller: ali)
        else
          const SizedBox(height: 18),
        if (order.hasTotal) budget ?? _budget(context),
        if (arrives != null)
          Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Row(children: [
                Expanded(
                    child: Text(
                        wait > 0
                            ? 'Llega, si se paga el '
                                '${stockDay(sale!.startsOn, now: sale.startsOn)}'
                            : 'Llega',
                        style: TextStyle(color: scheme.onSurfaceVariant))),
                Text(arrives,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ])),
      ],
      if (order.extras.isNotEmpty) ...[
        const SizedBox(height: 18),
        const Text('Falta poner',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        for (final e in order.extras)
          Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('${e.quantity} ${e.need.label}',
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600)),
                      Text(
                          [
                            if (!e.need.byEye) 'Hay ${e.need.have}',
                            if (e.buy.cost > 0)
                              '${_money(order.paid(e.buy.cost))} c/u'
                          ].join(' · '),
                          style: TextStyle(
                              fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    ])),
                StockLink(
                    label: 'Agregar',
                    touch: phone,
                    onPressed: () =>
                        controller.setQuantity(e.need, e.quantity)),
              ])),
      ],
      if (!phone && !sheet && guides) ...[
        const SizedBox(height: 22),
        VbButton(
            label: 'Comprar en AliExpress',
            expand: true,
            variant: _buyLook,
            onPressed: () => _buy(context)),
      ],
      if (!phone && order.canOrder) ...[
        SizedBox(height: guides && !sheet ? 8 : 24),
        if (order.hasListings)
          const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('Sólo lo del catálogo')),
        if (order.chatId != null) ...[
          VbButton(
              label: 'Escribirle el pedido',
              busy: _busy,
              onPressed: () => write(order)),
          const SizedBox(height: 8),
        ],
        StockQuietButton(
            label: 'Ya lo pedí',
            touch: MediaQuery.sizeOf(context).width < 900,
            onPressed: _busy ? null : () => ordered(order)),
      ],
      if (!phone)
        if (ali case final ali?)
          _Follow(
              controller: ali, onPressed: () => unawaited(_follow(context))),
      // Sin navegador propio (la web), cada publicación se abre aparte.
      if (!phone && !guides && open.isNotEmpty) ...[
        const SizedBox(height: 20),
        const Text('Abrir en AliExpress',
            style: TextStyle(fontWeight: FontWeight.bold)),
        for (final r in open)
          ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title:
                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: switch (
                  r.instead?.variant ?? r.line.variant ?? r.offer?.variant) {
                null => null,
                final variant =>
                  Text(variant, maxLines: 1, overflow: TextOverflow.ellipsis),
              },
              trailing: const Icon(Icons.open_in_new, size: 16),
              onTap: () => _openListing(context, r, other: r.instead)),
      ],
    ]);
  }
}

String _money(double amount) => jobStepMoney(amount.roundToDouble());

/// Días que faltan, contados en el calendario del taller.
int _daysUntil(DateTime day) {
  final today = shopTime(shopNow());
  return DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
}

/// La publicación de esa línea, o la otra donde conviene comprarla.
Future<void> _openListing(BuildContext context, _Row row,
    {AliOtherListing? other}) async {
  final uri = other?.url ?? row.link;
  final opened = uri != null &&
      await openAliExpressListing(context, uri,
          variant: other != null
              ? other.variant
              : row.line.variant ?? row.offer?.variant,
          skuId: other?.skuId ?? row.offer?.skuId,
          needKey: row.line.needKey ?? row.need?.key);
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir la publicación')));
  }
}

class _Row {
  const _Row(this.line, this.need, this.paid, this.offer, this._buys,
      this.priceOf, this.now);
  final StockCartLine line;
  final StockNeed? need;
  final DateTime now;

  /// Lo que se paga por un costo neto de este proveedor.
  final double Function(double net) priceOf;

  /// Lo que se paga por la línea. Nulo si no se sabe.
  final double? paid;

  /// Lo que AliExpress cobra hoy por lo mismo que se compró antes, o por la
  /// publicación que se eligió.
  final AliOffer? offer;

  /// De una línea del catálogo, su ficha y dónde está.
  final StockNeedBuy? _buys;

  /// Lo mismo en otra publicación, si conviene para lo que se lleva. A la que
  /// alguien ya eligió no se le busca otra.
  AliOtherListing? get other => switch (_buys?.other) {
        final other?
            when !line.isListing && other.worthFor(offer, line.quantity) =>
          other,
        _ => null,
      };

  /// La única que se conoce, y su precio es el de la línea: nunca quedó en qué
  /// publicación se compró.
  AliOtherListing? get found =>
      line.isListing ? null : _buys?.foundFor(line.quantity);

  /// Una que puede ser la misma, si no hay otra que sí.
  AliOtherListing? get maybe => switch (_buys?.maybe) {
        final maybe?
            when !line.isListing &&
                offer?.buyable != true &&
                line.quantity > 0 &&
                maybe.enoughFor(line.quantity) =>
          maybe,
        _ => null,
      };

  /// La publicación elegida, o la que se compró antes.
  Uri? get link => line.isListing
      ? Uri.tryParse(line.listing?['url']?.toString() ?? '')
      : offer?.url;

  /// La otra publicación, cuando la suya hoy no se puede comprar o nunca se
  /// compró en AliExpress: es la única donde está.
  AliOtherListing? get instead =>
      link != null && offer?.buyable != false ? null : other;
  bool get buyable =>
      instead != null || (link != null && offer?.buyable != false);

  DateTime? get arrivesFrom =>
      instead?.arrivesFrom ??
      (line.isListing ? line.arrivesFrom : offer?.arrivesFrom);
  DateTime? get arrivesTo =>
      instead?.arrivesTo ??
      (line.isListing ? line.arrivesTo : offer?.arrivesTo);
  bool get over => need?.byEye == false && (need?.months ?? 0) > 12;

  /// Lo mismo en la compra que acompaña el navegador del ERP. Sólo si es
  /// [buyable].
  AliPurchaseStep get step {
    final instead = this.instead;
    final each = instead?.units ?? line.packSize ?? offer?.units ?? 1;
    final packs = (line.quantity / each).ceil();
    final url = instead?.url ?? link!;
    return AliPurchaseStep(
      key: line.key,
      title: title,
      itemId: aliItemId(url) ?? '',
      url: url,
      skuId: instead?.skuId ?? offer?.skuId,
      variant:
          instead != null ? instead.variant : line.variant ?? offer?.variant,
      units: packs * each,
      packs: packs,
      store:
          instead?.store ?? offer?.store ?? line.listing?['store']?.toString(),
      photoUrl: line.photoUrl ?? offer?.photoUrl,
      paid: instead?.totalFor(line.quantity) ?? paid,
      toConfirm: instead != null,
    );
  }

  /// Para cuántos meses alcanza lo que se lleva de algo que no se cuenta: una
  /// caja de cien son cien.
  double? get _byEyeMonths {
    final n = need;
    if (n == null || !n.byEye || n.perMonth <= 0 || line.quantity <= 0) {
      return null;
    }
    return line.quantity * ((line.buy ?? n.buy)?.contents ?? 1) / n.perMonth;
  }

  String get title => line.isListing || line.buy != null
      ? line.title
      : need?.label ?? line.title;
  String get lasts {
    final n = need;
    final byEye = _byEyeMonths;
    if (n == null || n.perMonth <= 0 || (n.byEye && byEye == null)) {
      return 'Sin contar';
    }
    return stockCovers(
        byEye ?? stockMonthsWith(n, line.coversNeed ? line.quantity : 0));
  }

  /// La ficha de la línea, para compararla con lo encontrado.
  StockNeedBuy? get buys => line.isListing ? null : _buys;

  /// Lo del catálogo que no se compra en AliExpress: su precio lo dice el
  /// proveedor.
  StockNeedBuy? get _bought =>
      line.isListing || offer != null ? null : line.buy;

  /// Nunca se le ha comprado, o hace más de un año: hay que confirmarlo.
  bool get unsure =>
      found == null &&
      _bought != null &&
      !stockCostIsFresh(_bought!.costOn, now: now);

  /// Por qué hoy no se puede comprar.
  String? get blocked => switch ((offer, _bought)) {
        (final offer?, _) when !offer.buyable => offer.state.label,
        (_, final buy?) when buy.gone => stockGone(buy.goneBrand, starts: true),
        _ => null,
      };

  /// Cuánto subió o bajó cada una desde la última compra: `14 %`. De lo que hoy
  /// no se puede comprar no importa.
  String? get moved => switch (offer) {
        _ when blocked != null => null,
        final offer? => aliChange(offer, line.quantity),
        null => stockChange(_foundChange ?? _bought?.change,
            still: found?.listCost == null ? 0.03 : 0.15),
      };
  bool get rose =>
      (offer?.changeFor(line.quantity) ??
          _foundChange ??
          _bought?.change ??
          0) >
      0;

  /// Contra el costo con que se decidió pedirla: el de su última compra o, si
  /// no hay, el de la ficha.
  double? get _foundChange {
    final now = found?.unitCostFor(line.quantity), before = _bought?.cost ?? 0;
    return now == null || before <= 0 ? null : now / before - 1;
  }

  /// Desde cuándo cuenta [moved].
  String get movedSince => found != null && _bought?.boughtOn == null
      ? 'desde el costo de la ficha'
      : 'desde la última compra';

  /// Lo que se paga por cada una, de dónde sale y lo que se pagó antes.
  List<String> get priceFacts {
    final buy = _bought;
    if (buy == null || buy.cost <= 0) return const [];
    String each(double net) => '${_money(priceOf(net))} c/u';
    if (found?.unitCostFor(line.quantity) case final today?) {
      return [
        'Hoy ${each(today)}',
        'Antes ${each(buy.cost)} · ${switch (buy.boughtOn) {
          final day? => stockDay(day, now: now),
          null => 'Costo de la ficha',
        }}',
      ];
    }
    return [
      '${each(buy.cost)} · ${stockCostSource(buy, now: now)}',
      if (buy.today?.before case final before?)
        [
          'Antes ${each(before)}',
          if (buy.boughtOn case final day?) stockDay(day, now: now),
        ].join(' · '),
    ];
  }
}

/// De cuándo son los precios de AliExpress, y volver a leerlos.
class _PricesRead extends StatelessWidget {
  const _PricesRead({required this.controller});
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
          return const SizedBox(height: 18);
        }
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        return Row(children: [
          Flexible(
              child: Text(
                  controller.reading
                      ? 'Leyendo precios de AliExpress'
                      : 'Precios de AliExpress · '
                          '${stockReadAt(readAt!, now: shopNow())}',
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

/// Traer una compra ya hecha en AliExpress. Sólo con la cuenta conectada.
class _Follow extends StatelessWidget {
  const _Follow({required this.controller, required this.onPressed});
  final AliAccountController controller;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) =>
          controller.account?.state == AliAccountState.active
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Center(
                      child: StockLink(
                          key: const ValueKey('ali-purchase'),
                          label: 'Traer una compra',
                          touch: MediaQuery.sizeOf(context).width < 900,
                          onPressed: onPressed)))
              : const SizedBox.shrink());
}

class _Columns extends StatelessWidget {
  const _Columns({required this.wide});
  final bool wide;
  @override
  Widget build(BuildContext context) {
    Widget title(String text, double width) => SizedBox(
        width: width,
        child: Text(text,
            textAlign: TextAlign.right,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12.5,
                fontWeight: FontWeight.w600)));
    return Row(children: [
      const Spacer(),
      if (wide) ...[title('Al mes', 58), title('Hay', 48)],
      title('Alcanza', 78),
      const SizedBox(width: wideSpace),
      title('Llevar', 80),
      title('Total', 104),
      const SizedBox(width: closeSpace),
    ]);
  }

  static const double wideSpace = 80;

  /// La equis de cada fila: así cada monto queda bajo «Total».
  static const double closeSpace = 48;
}

class _CartItem extends StatelessWidget {
  const _CartItem(
      {super.key,
      required this.row,
      required this.wide,
      required this.phone,
      required this.change,
      required this.confirm});
  final _Row row;
  final bool wide, phone;
  final ValueChanged<int> change;

  /// Comparar la que se encontró y decir si es la misma.
  final VoidCallback confirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = row.need, line = row.line;
    final muted = scheme.onSurfaceVariant;
    final warning = stockUrgentInk(context);
    final view = line.listing;
    final hasPhoto = line.photoUrl != null && line.photoUrl!.isNotEmpty;
    final thumb = Icon(
        view == null ? Icons.inventory_2_outlined : Icons.shopping_bag_outlined,
        size: 22,
        color: muted);
    final success = VinabikeThemeRoles.of(context).success.accent;
    // Si no se puede volver a comprar, por qué: el total queda con el de la
    // última vez.
    final blocked = row.blocked;
    final color = switch (view?['verdict']) {
      'match' => success,
      'conflict' => scheme.error,
      _ => view != null || blocked != null ? warning : muted,
    };
    final label = switch (view?['verdict']) {
      'match' => 'Calza',
      'conflict' => 'No calza',
      _ => 'Falta saber',
    };
    final offer = row.offer, found = row.found;
    final arrives = stockDays(offer?.arrivesFrom ?? found?.arrivesFrom,
        offer?.arrivesTo ?? found?.arrivesTo);
    // Con el precio de hoy importa cómo viene y cuándo llega.
    final detail = [
      if (blocked != null)
        blocked
      else if (offer != null || found != null) ...[
        if (offer != null
                ? aliPacks(offer, line.quantity)
                : aliOtherPacks(found!, line.quantity)
            case final packs?)
          packs,
        if (arrives != null) 'Llega $arrives',
      ],
      if (view == null && n != null && offer == null && found == null) n.label,
      if (view != null) label,
      if (line.variant != null) line.variant!,
      if (view != null && view['verdict'] != 'match' && view['reason'] != null)
        view['reason'].toString(),
      if (offer?.buyable != true && (line.packSize ?? 1) > 1)
        '${line.packSize} por paquete',
    ].join(' · ');
    final cost = row.paid != null
        ? '${row.unsure ? '≈ ' : ''}${_money(row.paid!)}'
        : line.listedTotal != null
            ? '${line.currency} ${figure(line.listedTotal!, decimals: 2)}'
            : 'Sin precio';
    final moved = row.moved, rose = row.rose;
    final tone = rose ? warning : success;
    final changed = moved == null
        ? null
        : Semantics(
            label: '${rose ? 'Subió' : 'Bajó'} $moved ${row.movedSince}',
            excludeSemantics: true,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(rose ? Icons.arrow_upward : Icons.arrow_downward,
                  size: 13, color: tone),
              const SizedBox(width: 1),
              Text(moved,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tone,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ]));
    final step = StockStepper(
        value: line.quantity,
        label: row.title,
        stepSize: line.packSize ?? offer?.step ?? found?.units ?? 1,
        limit: line.isListing ? 100000 : 500,
        touch: phone,
        onChanged: change);
    final item = InkWell(
        onTap: () => _details(context, detail, cost, color),
        child: Row(children: [
          Container(
              width: 42,
              height: 42,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                      color: VinabikeThemeRoles.of(context).hairline)),
              child: hasPhoto
                  ? StockPhoto(
                      key: ValueKey(line.photoUrl),
                      url: line.photoUrl!,
                      fallback: thumb)
                  : thumb),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                // En el teléfono el nombre es lo único que dice cuál es.
                Text(row.title,
                    maxLines: phone ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Row(children: [
                  if (_touched(line)) ...[
                    _Author(line),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                      child: Text(phone ? cost : detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: phone ? 13 : 12.5,
                              color: phone
                                  ? (blocked != null ? muted : scheme.onSurface)
                                  : color,
                              fontWeight:
                                  phone ? FontWeight.w700 : FontWeight.w500))),
                  if (phone && changed != null) ...[
                    const SizedBox(width: 6),
                    changed,
                  ],
                ]),
                if (phone)
                  Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                          TextSpan(children: [
                            if (blocked != null)
                              TextSpan(
                                  text: '$blocked · ',
                                  style: TextStyle(
                                      color: warning,
                                      fontWeight: FontWeight.w600)),
                            TextSpan(text: row.lasts),
                          ]),
                          // El nombre de una marca puede pedir otra línea.
                          maxLines: blocked != null ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              color: row.over ? warning : muted,
                              fontWeight: FontWeight.w500))),
                if (phone && view != null && view['verdict'] != 'match')
                  Text(label,
                      style: TextStyle(
                          fontSize: 12,
                          color: color,
                          fontWeight: FontWeight.w600)),
              ])),
        ]));
    if (phone) {
      return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(9),
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 9, 8, 9),
                  child: Column(children: [
                    Row(children: [
                      Expanded(child: item),
                      const SizedBox(width: 6),
                      step
                    ]),
                    if (_beside(context, phone: true) case final beside?)
                      beside,
                  ]))));
    }
    Widget amount(String text, double width) => SizedBox(
        width: width,
        child: Text(text,
            textAlign: TextAlign.right,
            style: stockCell(context, color: muted)));
    final desk = Row(children: [
      Expanded(child: item),
      if (wide) ...[
        amount(n == null ? '—' : stockNumber(n.perMonth), 58),
        amount(
            n == null
                ? line.buy?.stock?.toString() ?? '—'
                : n.byEye
                    ? '—'
                    : '${n.have}',
            48),
      ],
      const SizedBox(width: 12),
      if (n != null && !n.byEye && n.perMonth > 0)
        StockGauge(
            need: n,
            width: 56,
            over: row.over,
            extra: line.coversNeed ? line.quantity : 0)
      else
        SizedBox(
            width: 56,
            child: Divider(thickness: 5, color: scheme.outlineVariant)),
      const SizedBox(width: 8),
      SizedBox(
          width: 88,
          child: Text(row.lasts,
              style: TextStyle(
                  fontSize: 12.5,
                  color: row.over ? warning : muted,
                  fontWeight: row.over ? FontWeight.w700 : FontWeight.w500))),
      const SizedBox(width: 8),
      step,
      SizedBox(
          width: 88,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(cost,
                    semanticsLabel: row.unsure ? '$cost, por confirmar' : null,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: blocked != null ? muted : null,
                        fontFeatures: const [FontFeature.tabularFigures()])),
                if (changed != null) changed,
              ])),
      SizedBox(
          width: _Columns.closeSpace,
          child: IconButton(
              tooltip: 'Sacar ${row.title}',
              icon: const Icon(Icons.close, size: 16),
              onPressed: () => change(0))),
    ]);
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(children: [
          desk,
          if (_beside(context, phone: false) case final beside?) beside,
        ]));
  }

  /// Bajo la línea, a lo más una cosa: la que falta confirmar o la que conviene
  /// más que la de siempre.
  Widget? _beside(BuildContext context, {required bool phone}) =>
      switch ((row.found ?? row.maybe, row.other)) {
        (final match?, _) =>
          _ToConfirm(row: row, match: match, phone: phone, onTap: confirm),
        (_, final other?) => _Elsewhere(row: row, other: other, phone: phone),
        _ => null,
      };

  void _details(BuildContext context, String detail, String cost, Color color) {
    final line = row.line;
    final view = line.listing;
    final unit =
        line.listedTotal == null ? null : line.listedTotal! / line.quantity;
    showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: Text(row.title),
              content: SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(detail,
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    if (view?['store'] != null) Text(view!['store'].toString()),
                    if (row.need case final n?)
                      Text([
                        if (!n.byEye) 'Hay ${n.have}',
                        '${stockNumber(n.perMonth)} al mes'
                      ].join(' · ')),
                    Text(
                        '${line.quantity} ${line.quantity == 1 ? 'unidad' : 'unidades'} · $cost'),
                    for (final fact in row.priceFacts) Text(fact),
                    if (row.offer case final offer?) ..._offerFacts(offer),
                    if (view != null && row.offer == null) ...[
                      if (unit != null)
                        Text(
                            '${line.currency == 'CLP' ? jobStepMoney(unit) : '${line.currency} ${figure(unit, decimals: 2)}'} c/u con envío'),
                      if (line.packSize == null)
                        const Text('Sin unidades por paquete'),
                      if (view['shipping'] == null)
                        const Text('Sin envío informado'),
                      if (line.arrivesFrom != null && line.arrivesTo != null)
                        Text(
                            'Llega ${stockDay(line.arrivesFrom!, now: shopNow())} – ${stockDay(line.arrivesTo!, now: shopNow())}'),
                    ],
                    const SizedBox(height: 8),
                    Text(_by(line)),
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Cerrar')),
                TextButton(
                    onPressed: () {
                      Navigator.pop(dialog);
                      change(0);
                    },
                    child: const Text('Sacar')),
                if (row.link != null)
                  VbButton(
                      label: 'Abrir en AliExpress',
                      onPressed: () {
                        Navigator.pop(dialog);
                        unawaited(_openListing(context, row));
                      }),
              ],
            ));
  }

  /// Los paquetes y la llegada ya van arriba, en la línea que resume el
  /// producto: aquí sólo lo que ahí no está.
  List<Widget> _offerFacts(AliOffer offer) {
    final now = shopNow();
    String each(double value) => '${jobStepMoney(value)} c/u';
    return [
      if (offer.variant case final variant?) Text(variant),
      if (offer.buyable) ...[
        if (offer.packInDoubt) const Text('Revisar cuántas trae'),
        if (offer.unitCostFor(row.line.quantity) case final today?)
          Text('Hoy ${each(today)}'),
        if (offer.listUnitCostFor(row.line.quantity) case final full?)
          Text('Sin descuentos ${each(full)}'),
        if (offer.shippingCost case final shipping?)
          Text(offer.freeOver != null
              ? 'Envío gratis desde ${jobStepMoney(offer.freeOver!)}'
              : shipping <= 0
                  ? 'Envío incluido'
                  : 'Envío ${jobStepMoney(shipping)}'),
      ],
      if (offer.paid case final paid?)
        Text([
          'Antes ${each(paid)}',
          if (offer.boughtOn case final day?) stockDay(day, now: now),
        ].join(' · ')),
      if (offer.store case final store?)
        Text([
          store,
          if (offer.rating case final rating?) '${stockNumber(rating)} de 5',
        ].join(' · ')),
    ];
  }
}

/// La que encontró la búsqueda para algo que nunca quedó dónde se compró: quién
/// la vende y compararla. Si hay duda, qué falta saber y cuánto saldría, porque
/// la línea sigue con el costo de antes.
class _ToConfirm extends StatelessWidget {
  const _ToConfirm(
      {required this.row,
      required this.match,
      required this.phone,
      required this.onTap});
  final _Row row;
  final AliOtherListing match;
  final bool phone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final doubt = match.doubt;
    final tone = doubt == null ? scheme.onSurface : stockUrgentInk(context);
    final state = doubt == null
        ? 'Por confirmar'
        : 'En duda · ${aliDoubt(doubt).toLowerCase()}';
    final seller = aliSeller(match, sales: false);
    final total =
        doubt == null ? null : _money(match.totalFor(row.line.quantity));
    final strong =
        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tone);
    final quiet = TextStyle(fontSize: phone ? 12 : 12.5, color: muted);
    final icon = Icon(
        doubt == null ? Icons.travel_explore : Icons.help_outline_rounded,
        size: 16,
        color: tone);
    final look = Text('Comparar ›',
        style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: scheme.primary));
    return Semantics(
        button: true,
        label: [state, seller, if (total != null) total, 'Comparar'].join('. '),
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
            key: ValueKey('cart-match-${row.line.key}'),
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: phone ? 48 : 30),
                child: Padding(
                    padding: const EdgeInsets.only(left: 52),
                    child: phone
                        ? Row(children: [
                            Expanded(
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(
                                      [if (total != null) total, state]
                                          .join(' · '),
                                      style: strong),
                                  Text(seller,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: quiet),
                                ])),
                            const SizedBox(width: 8),
                            look,
                          ])
                        : Row(children: [
                            Expanded(
                                child: Row(children: [
                              icon,
                              const SizedBox(width: 6),
                              Text(state, style: strong),
                              const SizedBox(width: 8),
                              Flexible(
                                  child: Text(seller,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: quiet)),
                              const SizedBox(width: 10),
                              look,
                            ])),
                            if (total != null)
                              Text(total,
                                  style: strong.copyWith(
                                      fontSize: 14,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ])),
                            const SizedBox(width: _Columns.closeSpace),
                          ])))));
  }
}

/// La misma cosa en otra publicación: lo que se pagaría va debajo de lo que se
/// paga. Se abre en el navegador del ERP, donde se mira y se agrega.
class _Elsewhere extends StatelessWidget {
  const _Elsewhere(
      {required this.row, required this.other, required this.phone});
  final _Row row;
  final AliOtherListing other;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final success = VinabikeThemeRoles.of(context).success.accent;
    final muted = scheme.onSurfaceVariant;
    final quantity = row.line.quantity;
    final total = _money(other.totalFor(quantity));
    final saves = other.savesFor(row.offer, quantity);
    final gain = saves != null
        ? '${_money(saves)} menos'
        : row.offer == null
            ? 'En AliExpress'
            : 'En otra publicación';
    final facts = aliOtherFacts(other, quantity);
    // En verde sólo lo que se ahorra: sin una de siempre con que comparar, es un
    // precio más.
    final tone = saves != null ? success : scheme.onSurface;
    final strong =
        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tone);
    final look = Text('Ver ›',
        style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: scheme.primary));
    return Semantics(
        button: true,
        label: '$gain. $facts. $total. Ver la publicación',
        excludeSemantics: true,
        child: InkWell(
            key: ValueKey('cart-other-${row.line.key}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => unawaited(_openListing(context, row, other: other)),
            child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: phone ? 48 : 30),
                child: Padding(
                    padding: const EdgeInsets.only(left: 52),
                    child: phone
                        ? Row(children: [
                            Expanded(
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text('$total · $gain', style: strong),
                                  Text(facts,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12, color: muted)),
                                ])),
                            const SizedBox(width: 8),
                            look,
                          ])
                        : Row(children: [
                            Expanded(
                                child: Row(children: [
                              Icon(Icons.storefront_outlined,
                                  size: 16, color: tone),
                              const SizedBox(width: 6),
                              Text(gain, style: strong),
                              const SizedBox(width: 8),
                              Flexible(
                                  child: Text(facts,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12.5, color: muted))),
                              const SizedBox(width: 10),
                              look,
                            ])),
                            Text(total,
                                style: strong.copyWith(
                                    fontSize: 14,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ])),
                            const SizedBox(width: _Columns.closeSpace),
                          ])))));
  }
}

/// Si la puso o la cambió una persona. Lo que sigue como lo propuso el programa
/// no lleva marca: en todas las líneas no diría nada.
bool _touched(StockCartLine line) => line.revision > 0 && line.actor.isNotEmpty;

String _by(StockCartLine line) {
  if (line.revision == 0) return 'Sugerido';
  return [
    line.actor,
    if (line.updatedAt != null) stockDay(line.updatedAt!, now: shopNow())
  ].join(' · ');
}

/// La marca de quien la cambió, con la fecha al tocarla.
class _Author extends StatelessWidget {
  const _Author(this.line, {this.size = 18});
  final StockCartLine line;
  final double size;
  @override
  Widget build(BuildContext context) => Tooltip(
      message: _by(line),
      child: ChangeSign(
          ChangeActor(kind: ChangeActorKind.person, name: line.actor),
          size: size));
}
