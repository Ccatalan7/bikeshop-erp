import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/aliexpress_listing.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/purchase_month.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../../accounting/widgets/purchase_budget.dart';
import '../models/ali_offer.dart';
import '../models/ali_sale.dart';
import '../models/stock_cart_row.dart';
import '../models/stock_need_copy.dart';
import '../models/stock_offer.dart';
import '../services/ali_account_service.dart';
import '../services/ali_purchase_tabs.dart';
import '../services/stock_needs_controller.dart';
import 'ali_account_strip.dart';
import 'ali_match_sheet.dart';
import 'ali_need_search.dart';
import 'ali_purchase_dialog.dart';
import 'purchase_choice.dart';
import 'stock_cart_add.dart';
import 'stock_cart_detail.dart';
import 'stock_cart_summary.dart';
import 'stock_cart_table.dart';
import 'stock_controls.dart';
import 'stock_offers.dart';

/// El carro de un proveedor: la compra que armó el ERP, lista para mirarla y
/// hacerla. A la izquierda qué se lleva, en una tabla; a la derecha la boleta y su
/// botón. En el teléfono la boleta se abre desde el total.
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

  /// La campaña de cupones que ya está contada en el total.
  AliSale? get _sale => order.sale ?? ali?.account?.sale;

  List<StockCartRow> get _rows => stockCartRows(order,
      needFor: controller.needFor, plan: controller.plan, now: clock());

  // ── Lo que se hace ──────────────────────────────────────────────────────

  void _say(BuildContext context, String message) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));

  /// Si hay algo que llevar a la confirmación de AliExpress.
  bool _buys(BuildContext context, List<StockCartRow> rows) =>
      ali != null &&
      rows.any((row) => row.buyable && row.step.exact) &&
      context.read<WorkspaceManager?>() != null;

  /// A la confirmación, con todo adentro: falta el cupón y pagar.
  void _buy(BuildContext context) {
    final opened = openAliOrder(
        context.read<WorkspaceManager>(), controller, order,
        sale: _sale, now: clock());
    if (!opened) _say(context, 'No se pudo abrir AliExpress');
  }

  Future<void> _remove(BuildContext context, List<StockCartRow> rows) async {
    final changed =
        await controller.removeLines(rows.map((r) => r.line).toList());
    if (!changed && context.mounted) {
      _say(context, 'No se guardó el cambio · Revisa el carro');
    }
  }

  void _add(StockBoost boost) => unawaited(controller.addBoost(order, boost));

  /// Lo del taller y lo encontrado, lado a lado. Con su precio de verdad puede
  /// dejar de convenir, o convenir otra cantidad: se dice, porque la línea cambia
  /// sola. Falso si se cerró sin decir nada.
  Future<bool> _confirm(BuildContext context, StockCartRow row) async {
    final buy = row.buys, match = row.found ?? row.maybe;
    if (buy == null || match == null) return false;
    final messenger = ScaffoldMessenger.of(context);
    final before = row.line.quantity;
    final same = await showAliMatch(context,
        buy: buy,
        match: match,
        quantity: before,
        decide: (same) => controller.decideFind(buy.productId, match, same),
        open: () => unawaited(_openListing(context, row, other: match)));
    if (same == null) return false;
    final now = controller.orders
        .where((o) => o.supplierId == order.supplierId)
        .expand((o) => [for (final l in o.lines) l.edit, ...o.added])
        .where((l) => l.key == row.line.key)
        .firstOrNull;
    final each = match.unitCostFor(before);
    final said = !same
        ? 'Descartada'
        : now == null && each != null
            ? 'Confirmada · Ya no conviene a ${stockCartMoney(each)} c/u'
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
    return true;
  }

  /// Una tras otra, hasta que se cierre una sin contestar.
  Future<void> _compare(BuildContext context) async {
    final seen = <String>{};
    while (context.mounted) {
      final fresh = controller.orders
          .where((o) => o.supplierId == order.supplierId)
          .firstOrNull;
      if (fresh == null) return;
      final row = [
        for (final row in stockCartRows(fresh,
            needFor: controller.needFor, plan: controller.plan, now: clock()))
          if (!row.isOut && row.found != null && !seen.contains(row.line.key))
            row,
      ].firstOrNull;
      if (row == null) return;
      seen.add(row.line.key);
      if (!await _confirm(context, row)) return;
    }
  }

  /// La fila abierta: lo que falta confirmar se compara; lo demás se lee.
  void _open(BuildContext context, StockCartRow row) {
    if (row.found != null || (row.isOut && row.maybe != null)) {
      unawaited(_confirm(context, row));
      return;
    }
    unawaited(showStockCartDetail(context, row,
        choices: _choices(context, row),
        onOpen: row.link == null
            ? null
            : () => unawaited(_openListing(context, row)),
        onElsewhere: row.other == null
            ? null
            : () => unawaited(_openListing(context, row, other: row.other)),
        onRemove: row.job == null
            ? () => unawaited(controller.editInOrder(row.line, 0))
            : row.job!.included
                ? () => controller.toggleJob(row.job!)
                : null));
  }

  /// Las opciones de una cosa que se compra en AliExpress por lo que es, no por una
  /// publicación que alguien eligió.
  PurchaseChoices? _choices(BuildContext context, StockCartRow row) {
    final need = row.need;
    if (need == null ||
        row.line.isListing ||
        row.job != null ||
        controller.supplier(order.supplierId)?.ali != true) {
      return null;
    }
    return PurchaseChoices(
      load: () => controller.card(need.key),
      say: (option, say) => controller.sayOption(need.key, option, say),
      retire: (id) => controller.retireLesson(need.key, id),
      open: (url) =>
          unawaited(openAliExpressListing(context, url, needKey: need.key)),
    );
  }

  void _search(BuildContext anchor, StockCartRow row) {
    final need = row.need;
    if (need == null) return;
    unawaited(searchAliNeed(anchor,
        need: need,
        fit: controller.detail(need.key).then((detail) => detail.fit)));
  }

  /// Qué se hace con lo que hoy no se puede comprar.
  StockCartAction? _way(BuildContext context, StockCartRow row) => !row.isOut
      ? null
      : row.maybe != null
          ? (label: 'Comparar', run: (_) => unawaited(_confirm(context, row)))
          : row.isSkipped && row.need != null
              ? (
                  label: 'Llevar',
                  run: (_) => unawaited(
                      controller.takeAnyway(row.need!, row.line.quantity))
                )
              : row.need != null && !row.line.isListing
                  ? (label: 'Buscar', run: (anchor) => _search(anchor, row))
                  : row.link != null
                      ? (
                          label: 'Ver',
                          run: (_) => unawaited(_openListing(context, row))
                        )
                      : (label: 'Ver', run: (_) => _open(context, row));

  /// Una compra ya hecha, por su número.
  Future<void> _follow(BuildContext context) async {
    final id = await showAliPurchaseDialog(context, service: ali?.service);
    if (id == null || !context.mounted) return;
    _openPage(context, '/purchases/box/$id');
  }

  void _openPage(BuildContext context, String route) {
    final spaces = context.read<WorkspaceManager?>();
    if (spaces != null) {
      unawaited(spaces.pushActiveWorkspace<void>(route));
    } else {
      unawaited(context.push<void>(route));
    }
  }

  // ── Lo que se ve ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => switch (ali) {
        null => _page(context),
        final ali => ListenableBuilder(
            listenable: ali, builder: (context, _) => _page(context)),
      };

  Widget _page(BuildContext context) => PurchaseBudget(
      amount: order.payable.round(),
      service: cashService,
      builder: (context, _, month) => _body(context, month));

  Widget _body(BuildContext context, PurchaseMonth? month) {
    final scheme = Theme.of(context).colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final rows = _rows;
    return Material(
        color: scheme.surface,
        child: SafeArea(child: LayoutBuilder(builder: (context, box) {
          final phone = box.maxWidth < 780;
          final touch = MediaQuery.sizeOf(context).width < 900;
          final side = box.maxWidth >= 1120 ? 332.0 : 304.0;
          final edge = phone ? 16.0 : 24.0;
          final columns =
              StockCartColumns.of(box.maxWidth - (phone ? 0 : side) - edge * 2);
          return Column(children: [
            _header(context, phone: phone, edge: edge),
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
                          padding: EdgeInsets.fromLTRB(
                              edge, phone ? 8 : 16, edge, 24),
                          children: [
                        if (order.isEmpty && order.apart.isEmpty)
                          _empty(context, touch: touch)
                        else
                          ..._table(context, rows,
                              month: month,
                              columns: columns,
                              phone: phone,
                              touch: touch),
                      ])),
                  if (!phone)
                    Container(
                        width: side,
                        decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow,
                            border: Border(left: BorderSide(color: hair))),
                        child: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              _summary(context, rows,
                                  month: month, touch: touch, inHeader: true)
                            ])),
                ])),
            if (phone && order.isNotEmpty) _footer(context, rows, month),
          ]);
        })));
  }

  Widget _header(BuildContext context,
          {required bool phone, required double edge}) =>
      Container(
          constraints: BoxConstraints(minHeight: phone ? 56 : 68),
          padding: EdgeInsets.fromLTRB(phone ? 4 : 10, 4, edge, 4),
          decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(
                      color: VinabikeThemeRoles.of(context).hairline))),
          child: Row(children: [
            IconButton(
                tooltip: 'Volver',
                icon: const Icon(Icons.arrow_back_ios_new, size: 19),
                onPressed: () => ReturnNavigation.close(context,
                    fallbackRoute: '/purchases/needs')),
            Expanded(
                child: Semantics(
              header: true,
              child: Text('Carro de ${order.supplier}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: phone ? 19 : 23,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.45)),
            )),
            if (!phone)
              if (ali case final ali?) ...[
                ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: StockCartPrices(controller: ali)),
                const SizedBox(width: 8),
              ],
            if (phone)
              IconButton(
                  tooltip: 'Agregar al carro',
                  icon: const Icon(Icons.add),
                  onPressed: () =>
                      addToStockCart(context, controller, order.supplierId))
            else
              VbButton(
                  icon: Icons.add,
                  label: 'Agregar',
                  variant: VbButtonVariant.secondary,
                  onPressed: () =>
                      addToStockCart(context, controller, order.supplierId)),
          ]));

  /// Las cosas por lo que hay que hacer con ellas: primero lo de un trabajo, lo
  /// que falta mirar, lo que ya está, y lo que sobra o no se puede comprar.
  List<Widget> _table(BuildContext context, List<StockCartRow> rows,
      {required PurchaseMonth? month,
      required StockCartColumns columns,
      required bool phone,
      required bool touch}) {
    final going = [
      for (final row in rows)
        if (!row.isOut && row.job == null) row,
    ];
    final over = [
      for (final row in going)
        if (row.over) row,
    ];
    final check = [
      for (final row in going)
        if (!row.over && row.isToCheck) row,
    ];
    final ready = [
      for (final row in going)
        if (!row.over && !row.isToCheck) row,
    ];
    final found = check.where((row) => row.found != null).length;
    final out = [
      for (final row in rows)
        if (row.isOut) row,
    ];
    final offers =
        order.isEmpty ? const <StockOrderOffer>[] : order.offersWithin(month);
    final boost = phone ? order.boost : null;

    Widget group(String title, int count,
            {String? action, VoidCallback? onAction}) =>
        StockCartGroup(
            title: title,
            count: count,
            touch: touch,
            action: action,
            onAction: onAction);
    Widget tile(StockCartRow row) => StockCartTile(
        key: ValueKey('cart-${row.line.key}'),
        row: row,
        phone: phone,
        columns: columns,
        onOpen: () => _open(context, row),
        onChanged: row.job != null
            ? null
            : (value) => unawaited(controller.editInOrder(row.line, value)),
        onToggle: row.job == null ? null : () => controller.toggleJob(row.job!),
        onElsewhere: () => unawaited(
            _openListing(context, row, other: row.other ?? row.instead)),
        action: _way(context, row));

    return [
      if (!phone) StockCartHead(columns: columns),
      if (boost != null)
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: StockBoostCard(
                boost: boost, touch: touch, onAdd: () => _add(boost))),
      if (order.jobs.isNotEmpty) ...[
        group(
            'Para trabajos', order.jobs.where((line) => line.included).length),
        for (final job in order.jobs)
          tile(stockJobRow(order, job, now: clock())),
      ],
      if (check.isNotEmpty) ...[
        group('Por confirmar', check.length,
            action: switch (found) {
              0 => null,
              1 => 'Comparar ›',
              _ => 'Comparar ${found == check.length ? 'las' : ''} $found ›'
                  .replaceAll('  ', ' '),
            },
            onAction: () => unawaited(_compare(context))),
        for (final row in check) tile(row),
      ],
      if (ready.isNotEmpty) ...[
        group(check.isEmpty ? 'Para llevar' : 'Listas', ready.length),
        for (final row in ready) tile(row),
      ],
      if (over.isNotEmpty) ...[
        group('Ya hay para más de un año', over.length,
            action: switch (over.length) {
              1 => 'Sacar',
              2 => 'Sacar los dos',
              3 => 'Sacar los tres',
              _ => 'Sacar los ${over.length}'
            },
            onAction: _busy ? null : () => unawaited(_remove(context, over))),
        for (final row in over) tile(row),
      ],
      if (offers.isNotEmpty) ...[
        group('También lo vende', offers.length),
        StockCartOffers(
            entries: offers,
            paid: order.paid,
            onTake: controller.take,
            columns: columns,
            phone: phone),
      ],
      if (out.isNotEmpty) ...[
        group('No va en esta compra', out.length),
        for (final row in out) tile(row),
      ],
      if (phone && order.extras.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 20),
            child: StockCartExtras(
                order: order,
                touch: touch,
                onAdd: (extra) =>
                    controller.setQuantity(extra.need, extra.quantity))),
    ];
  }

  Widget _empty(BuildContext context, {required bool touch}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 22),
      child: Column(children: [
        Icon(Icons.shopping_cart_outlined,
            size: 32, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(height: 10),
        const Text('Carro vacío'),
        const SizedBox(height: 12),
        StockQuietButton(
            label: 'Agregar al carro',
            touch: touch,
            onPressed: () =>
                addToStockCart(context, controller, order.supplierId)),
        if (_canFollow) ...[
          const SizedBox(height: 6),
          StockLink(
              key: const ValueKey('ali-purchase'),
              label: 'Traer una compra',
              touch: touch,
              onPressed: () => unawaited(_follow(context))),
        ],
      ]));

  /// Sólo con la cuenta conectada.
  bool get _canFollow => ali?.account?.state == AliAccountState.active;

  /// Lo principal que se hace con este carro.
  StockCartDeed? _deed(BuildContext context, List<StockCartRow> rows) {
    if (_buys(context, rows)) {
      return (
        label: 'Comprar en AliExpress',
        icon: Icons.open_in_new,
        run: () => _buy(context),
        busy: false,
        quiet: _sale?.open == false,
      );
    }
    if (order.canOrder && order.chatId != null) {
      return (
        label: 'Escribirle el pedido',
        icon: null,
        run: () => write(order),
        busy: _busy,
        quiet: false,
      );
    }
    return null;
  }

  Widget _summary(BuildContext context, List<StockCartRow> rows,
      {required PurchaseMonth? month,
      required bool touch,
      bool inHeader = false}) {
    if (order.isEmpty) {
      return _canFollow && order.apart.isNotEmpty
          ? StockLink(
              label: 'Traer una compra',
              touch: touch,
              onPressed: () => unawaited(_follow(context)))
          : const SizedBox.shrink();
    }
    final boost = order.boost;
    return StockCartSummary(
      order: order,
      sale: _sale,
      touch: touch,
      arrives: _arrives(rows),
      main: _deed(context, rows),
      onOrdered: order.canOrder && !_busy ? () => ordered(order) : null,
      onFollow: _canFollow ? () => unawaited(_follow(context)) : null,
      onBoost: boost == null ? null : () => _add(boost),
      onExtra: (extra) => controller.setQuantity(extra.need, extra.quantity),
      plan: month,
      decided: controller.supplier(order.supplierId)?.ali == true
          ? controller.plan
          : null,
      onMonth: () => _openPage(context, '/accounting/available'),
      prices: inHeader || ali == null
          ? null
          : Align(
              alignment: Alignment.centerRight,
              child: StockCartPrices(controller: ali!)),
    );
  }

  /// Cuándo llega todo lo que se compra. Las fechas son pagando hoy: si se espera
  /// el cupón, se corren con él.
  String? _arrives(List<StockCartRow> rows) {
    final buys = [
      for (final row in rows)
        if (!row.isOut && row.buyable) row,
    ];
    final from = [for (final row in buys) row.arrivesFrom].nonNulls.toList()
      ..sort();
    final to = [for (final row in buys) row.arrivesTo].nonNulls.toList()
      ..sort();
    if (buys.isEmpty || from.length < buys.length || to.length < buys.length) {
      return null;
    }
    final sale = _sale;
    final wait = sale == null || sale.open
        ? 0
        : _daysUntil(sale.startsOn, clock()).clamp(0, 60);
    final days = stockDays(from.first.add(Duration(days: wait)),
        to.last.add(Duration(days: wait)));
    return wait > 0
        ? 'Llega $days, si se paga el '
            '${stockDay(sale!.startsOn, now: sale.startsOn)}'
        : 'Llega $days';
  }

  /// En el teléfono: el total, que abre la boleta, y el botón.
  Widget _footer(
      BuildContext context, List<StockCartRow> rows, PurchaseMonth? month) {
    final scheme = Theme.of(context).colorScheme;
    final coupon = order.coupon;
    final deed = _deed(context, rows);
    final buys = _buys(context, rows);
    return Container(
        decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(
                top: BorderSide(
                    color: VinabikeThemeRoles.of(context).hairline))),
        padding: const EdgeInsets.fromLTRB(16, 9, 16, 10),
        child: Row(children: [
          Expanded(
              child: Semantics(
                  button: true,
                  child: InkWell(
                      key: const ValueKey('cart-sheet'),
                      onTap: () => unawaited(_sheet(context)),
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    order.hasTotal
                                        ? stockCartMoney(order.payable)
                                        : 'Faltan precios',
                                    style: TextStyle(
                                        fontSize: order.hasTotal ? 21 : 17,
                                        height: 1.15,
                                        letterSpacing: -0.5,
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ])),
                                Text.rich(
                                    TextSpan(children: [
                                      TextSpan(
                                          text: coupon != null
                                              ? 'con cupón ${coupon.code}'
                                              : '${order.units} '
                                                  '${order.units == 1 ? 'unidad' : 'unidades'}'),
                                      TextSpan(
                                          text: '  Ver ›',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: scheme.primary)),
                                    ]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: scheme.onSurfaceVariant)),
                              ]))))),
          const SizedBox(width: 10),
          if (buys)
            VbButton(
                label: 'Comprar',
                variant: deed!.quiet
                    ? VbButtonVariant.secondary
                    : VbButtonVariant.primary,
                onPressed: deed.run)
          else
            VbButton(
                label: 'Pedir', onPressed: () => unawaited(_sheet(context))),
        ]));
  }

  /// La boleta en el teléfono, siempre con lo último del carro.
  Future<void> _sheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      builder: (_) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
          child: PurchaseBudget(
              amount: 0,
              service: cashService,
              builder: (_, __, month) => ListenableBuilder(
                  listenable: controller,
                  builder: (sheet, _) {
                    final fresh = controller.orders
                        .where((o) => o.supplierId == order.supplierId)
                        .firstOrNull;
                    if (fresh == null || fresh.isEmpty) {
                      return const Text('Carro vacío');
                    }
                    void leave(ValueChanged<StockOrder> run, StockOrder order) {
                      Navigator.pop(sheet);
                      run(order);
                    }

                    final view = StockCartView(
                        controller: controller,
                        order: fresh,
                        cashService: cashService,
                        ali: ali,
                        clock: clock,
                        write: (order) => leave(write, order),
                        ordered: (order) => leave(ordered, order));
                    return view._summary(context, view._rows,
                        month: month, touch: true);
                  }))));
}

/// Días que faltan, contados en el calendario del taller.
int _daysUntil(DateTime day, DateTime now) {
  final today = shopTime(now);
  return DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
}

/// La publicación de esa línea, o la otra donde conviene comprarla.
Future<void> _openListing(BuildContext context, StockCartRow row,
    {AliOtherListing? other}) async {
  final at = other ?? row.instead;
  final uri = at?.url ?? row.link;
  final opened = uri != null &&
      await openAliExpressListing(context, uri,
          variant:
              at != null ? at.variant : row.line.variant ?? row.offer?.variant,
          skuId: at?.skuId ?? row.line.skuId ?? row.offer?.skuId,
          needKey: row.line.needKey ?? row.need?.key);
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir la publicación')));
  }
}
