import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../accounting/models/purchase_month.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../../accounting/widgets/purchase_budget.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../purchases/models/ali_purchase_run.dart';
import '../../purchases/models/ali_sale.dart';
import '../../purchases/models/stock_cart.dart';
import '../../purchases/models/stock_cart_row.dart';
import '../../purchases/models/stock_need.dart';
import '../../purchases/models/stock_need_copy.dart';
import '../../purchases/models/stock_offer.dart';
import '../../purchases/models/supplier_due_copy.dart';
import '../../purchases/services/stock_needs_controller.dart';
import '../../purchases/services/supplier_dues_service.dart';
import '../../purchases/widgets/stock_controls.dart';
import '../../purchases/widgets/stock_order_actions.dart';
import '../../purchases/widgets/stock_photo.dart';
import '../models/agent_today.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_sheet_view.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart' show AILink;

/// De dónde salen el pedido y lo que queda del mes. Una prueba pone los suyos.
@visibleForTesting
StockNeedsController Function() openBuyNeeds = StockNeedsController.new;
@visibleForTesting
CashAheadService? buyMonthService;

/// «Pedir a un proveedor», entera: cuánto es y si cabe en lo que queda del mes,
/// cada cosa con la cantidad que conviene ya puesta, y el pedido escrito en su
/// chat. Lo manda una persona.
///
/// Es el mismo carro de «Compras» ([StockNeedsController]): lo que se cambia aquí
/// queda cambiado allá y para el resto del equipo.
class AgentTodayBuy extends StatefulWidget {
  const AgentTodayBuy({super.key, required this.item, required this.now});

  final AgentTodayItem item;
  final DateTime now;

  @override
  State<AgentTodayBuy> createState() => _AgentTodayBuyState();
}

/// Lo que no se pierde al ir al chat y volver.
class _Draft {
  StockOrder? order;

  /// Quedó escrito en su chat desde aquí.
  bool written = false;

  /// Se abrió en AliExpress desde aquí, cuando iban tantas compras registradas.
  int? buying;
}

class _AgentTodayBuyState extends State<AgentTodayBuy> with StockOrderActions {
  late final StockNeedsController _needs = openBuyNeeds();
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late final _Draft _draft;
  final Set<String> _opened = {};
  bool _showsAll = false;
  bool _writing = false;

  static const _few = 6;

  @override
  StockNeedsController get stockNeeds => _needs;

  AgentTodaySheet get _sheet => _today.sheet;
  String get _supplierId => widget.item.turn!.supplierId;

  StockOrder? get _order => _needs.orders
      .where((order) => order.supplierId == _supplierId)
      .firstOrNull;

  @override
  void initState() {
    super.initState();
    _draft = _sheet.draft<_Draft>() ?? _Draft();
    _sheet.keepDraft(_draft);
    _needs.addListener(_changed);
    SupplierDuesService.shared.follow();
    unawaited(_needs.load());
  }

  @override
  void dispose() {
    _needs.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_needs.needs != null) {
      final order = _order;
      // Lo escrito ya salió por su chat, o la compra ya se pagó: lo pedido viene
      // en camino.
      final bought = _draft.buying != null &&
          AliPurchaseRun.registered.value > _draft.buying! &&
          (order == null || aliPurchaseOf(order) == null);
      if ((bought || (_draft.written && (order == null || order.isEmpty))) &&
          _sheet.outcome == null &&
          _sheet.item?.key == widget.item.key) {
        _today.settle(widget.item);
        _sheet.finish(AgentTodayOutcome(
          '${bought ? 'Comprado en' : 'Pedido a'} '
          '${widget.item.turn!.supplier}',
          detail: bought ? 'Registrado en Compras' : 'Enviado por su chat',
        ));
      }
      _draft.order = order;
    }
    setState(() {});
  }

  void _say(String? problem) {
    if (mounted && _sheet.item?.key == widget.item.key) {
      _sheet.showProblem(problem);
    }
  }

  /// Lo que avisa el carro se dice en la ficha, no al pie de la pantalla.
  @override
  void stockToast(String message, {SnackBarAction? action}) {
    if (!mounted || _sheet.item?.key != widget.item.key) return;
    message.startsWith('No se')
        ? _sheet.showProblem(message)
        : _sheet.showNotice(message);
  }

  // ── Lo que se hace ──────────────────────────────────────────────────────

  Future<void> _write(StockOrder order) async {
    if (_writing) return;
    _say(null);
    setState(() => _writing = true);
    try {
      if (await writeStockOrder(order)) _draft.written = true;
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  /// Se pidió por otro lado: en su portal, por teléfono o en su local.
  Future<void> _ordered(StockOrder order) async {
    _say(null);
    final ids = await _needs.ask(order, inChat: false);
    if (!mounted) return;
    if (ids == null) return _say('No se guardó');
    _today.settle(widget.item);
    _sheet.finish(AgentTodayOutcome(
      'Pedido a ${order.supplier}',
      detail: order.hasTotal ? cashMoney(order.payable.round()) : null,
      undo: () async {
        if (await _needs.cancelAsks(_supplierId, ids) != null) {
          return 'No se pudo deshacer';
        }
        await _today.refresh(quiet: true);
        return null;
      },
    ));
  }

  void _openChat(String chatId) =>
      context.read<RightToolbarService>().openChat(chatId, supplier: true);

  // ── Lo que se ve ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final order = _needs.needs == null ? _draft.order : _order;
    final failed = _needs.error != null;
    final loading = _needs.needs == null && !failed;
    final amount = (order?.payable ?? widget.item.payable ?? 0).round();
    return PurchaseBudget(
      amount: amount,
      service: buyMonthService,
      builder: (context, _, month) => AgentTodaySheetFrame(
        item: widget.item,
        now: widget.now,
        action: _action(context, order, loading: loading),
        options: [
          if (order != null && order.canOrder && !loading)
            AgentTodaySheetOption(
              Icons.task_alt,
              'Ya lo pedí',
              () => unawaited(_ordered(order)),
              key: const ValueKey('agent-today-buy-ordered'),
            ),
        ],
        children: [
          _hero(context, order, amount: amount, month: month),
          if (failed)
            AgentTodaySheetCard(children: [
              AgentTodaySheetRow(
                title: 'No cargó el pedido',
                trailing: AgentTodaySheetButton(
                  label: 'Reintentar',
                  onPressed: () => unawaited(_needs.load()),
                ),
              ),
            ])
          else if (order == null && loading)
            const AgentTodaySheetLoading()
          else if (order != null) ...[
            if (order.isNotEmpty) _things(context, order),
            ..._details(context, order, month),
          ],
        ],
      ),
    );
  }

  /// En AliExpress, la confirmación con todo adentro; con chat, el pedido escrito;
  /// si no, su carro, que es donde se compra.
  AgentTodaySheetAction? _action(BuildContext context, StockOrder? order,
      {required bool loading}) {
    if (order == null) {
      return loading
          ? const AgentTodaySheetAction('Escribirle el pedido', null,
              busy: true)
          : null;
    }
    if (order.isEmpty) return null;
    if (aliPurchaseOf(order) case final buy?) {
      return AgentTodaySheetAction('Comprar en AliExpress', (_) {
        _draft.buying ??= AliPurchaseRun.registered.value;
        buy();
      });
    }
    final chatId = order.chatId;
    if (chatId == null || !order.canOrder) {
      return AgentTodaySheetAction(
          'Abrir su carro', (_) => unawaited(openStockCart(_supplierId)));
    }
    return _isWritten(context, order)
        ? AgentTodaySheetAction('Abrir su chat', (_) => _openChat(chatId))
        : AgentTodaySheetAction(
            'Escribirle el pedido',
            (_) => unawaited(_write(order)),
            busy: _writing || _needs.isBusy(_supplierId),
          );
  }

  bool _isWritten(BuildContext context, StockOrder order) =>
      switch (order.chatId) {
        null => false,
        final chatId =>
          context.watch<ChatProvider>().getConversationDraft(chatId)?.title ==
              stockOrderDraftTitle(order),
      };

  Widget _hero(
    BuildContext context,
    StockOrder? order, {
    required int amount,
    required PurchaseMonth? month,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13.5,
      height: 1.4,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final turn = widget.item.turn!;
    final count = order?.count ?? widget.item.count;
    return AgentTodaySheetCard(marks: true, children: [
      Padding(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 14, AISurface.inset, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                count == 1 ? '1 cosa' : '$count cosas',
                if (turn.days case final days?) 'última compra hace $days días',
              ].join(' · '),
              style: muted,
            ),
            if (amount > 0)
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: cashMoney(amount),
                    style: TextStyle(
                      fontSize: 33,
                      height: 1.25,
                      letterSpacing: -0.9,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  TextSpan(
                    text: order != null && !order.hasTotal
                        ? '  faltan precios'
                        : (order?.noTax ?? false)
                            ? ''
                            : '  con IVA',
                    style: muted,
                  ),
                ]),
                key: const ValueKey('agent-today-buy-amount'),
              ),
            if (month != null && amount > 0)
              PurchaseFitResult(plan: month, amount: amount, today: widget.now),
            if (order?.sale ?? turn.sale case final sale?)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  switch (order?.coupon) {
                    final coupon? => 'Cupón ${coupon.code} de '
                        '${cashMoney((order!.listed - order.payable).round())} '
                        '${aliSaleDays(sale)}',
                    null =>
                      '${sale.expected ? 'Campaña esperada' : 'Con cupón'} '
                          '${aliSaleDays(sale)}',
                  },
                  style: muted.copyWith(
                    fontWeight: FontWeight.w600,
                    color: stockGoodInk(context),
                  ),
                ),
              ),
          ],
        ),
      ),
      if (order != null && _isWritten(context, order))
        const AgentTodaySheetRow(
          title: 'Escrito en su chat',
          value: 'Sin enviar',
        ),
    ]);
  }

  /// Lo que se pide, con la cantidad que conviene ya puesta: primero lo que
  /// espera un trabajo, después lo que no queda. Se toca para cambiarla.
  Widget _things(BuildContext context, StockOrder order) {
    final lines = [...order.lines]..sort((a, b) {
        final gone =
            (a.need.have <= 0 ? 0 : 1).compareTo(b.need.have <= 0 ? 0 : 1);
        return gone != 0 ? gone : b.need.perMonth.compareTo(a.need.perMonth);
      });
    // Sin ninguna foto, un cuadro vacío en cada renglón sólo angosta el texto.
    final pictured = lines.any((line) => _photoOf(line.buy) != null) ||
        order.added
            .any((line) => (line.photoUrl ?? _photoOf(line.buy)) != null);
    final rows = [
      for (final line in order.jobs)
        AgentTodaySheetCheck(
          key: ValueKey('agent-today-buy-job-${line.part.id}'),
          title: stockProductName(line.part.name),
          detail:
              stockOrderJobDetail(line.job, line.part, now: widget.now.toUtc()),
          leading: pictured ? const _Photo(url: null) : null,
          isOn: line.included,
          onTap: () => _needs.toggleJob(line),
        ),
      for (final line in lines)
        _Thing(
          key: ValueKey('agent-today-buy-${line.need.key}'),
          title: line.need.label,
          detail: _why(line.need),
          urgent: line.need.have <= 0,
          quantity: line.units,
          amount: line.net,
          isNet: !order.noTax,
          buy: line.buy,
          photo: pictured ? _Photo(url: _photoOf(line.buy)) : null,
          isOpen: _opened.contains(line.need.key),
          onTap: () => _toggle(line.need.key),
          onChanged: (value) => _change(line.edit, value),
        ),
      for (final line in order.added)
        _Thing(
          key: ValueKey('agent-today-buy-${line.key}'),
          title: line.title,
          detail: line.variant,
          quantity: line.quantity,
          amount: order.netOf(line) ?? 0,
          isNet: !order.noTax,
          buy: line.buy,
          photo: pictured
              ? _Photo(url: line.photoUrl ?? _photoOf(line.buy))
              : null,
          step: line.packSize ?? 1,
          isOpen: _opened.contains(line.key),
          onTap: () => _toggle(line.key),
          onChanged: (value) => _change(line, value),
        ),
    ];
    // Uno solo de más no se esconde: el renglón que lo diría ocupa lo mismo.
    final shown =
        _showsAll || rows.length <= _few + 1 ? rows : rows.sublist(0, _few);
    return AgentTodaySheetCard(marks: true, children: [
      ...shown,
      if (shown.length < rows.length)
        AgentTodaySheetRow(
          title: 'Ver las ${rows.length}',
          trailing: const AgentTodaySheetMark.opens(isOpen: false),
          onTap: () => setState(() => _showsAll = true),
        ),
    ]);
  }

  void _toggle(String key) => setState(() {
        final opens = !_opened.contains(key);
        _opened.clear();
        if (opens) _opened.add(key);
      });

  void _change(StockCartLine line, int quantity) {
    _say(null);
    unawaited(_needs.editInOrder(line, quantity));
  }

  /// `No queda · salen 9 al mes`, `Quedan 9 · para 4 semanas`.
  static String _why(StockNeed need) => [
        stockLeft(need),
        stockComing(need),
        if (need.have > 0)
          (need.months ?? 0) > 0
              ? 'para ${stockLasts(need.months)!.toLowerCase()}'
              : null
        else if (need.perMonth >= 1.5)
          'salen ${need.perMonth.round()} al mes'
        else if (need.perMonth * 12 >= 1.5)
          'salen ${(need.perMonth * 12).round()} al año',
      ].nonNulls.join(' · ');

  /// Lo que se mira a veces: qué más conviene sumar, qué debe y su carro.
  List<Widget> _details(
      BuildContext context, StockOrder order, PurchaseMonth? month) {
    final offers = order.offersWithin(month);
    final extras = order.extras;
    final more = offers.length + extras.length;
    final boost = order.boost, apart = order.apart;
    return [
      if (boost != null)
        AgentTodaySheetCard(marks: true, children: [
          AgentTodaySheetRow(
            key: const ValueKey('agent-today-buy-boost'),
            title: boost.line.need.label,
            detail: stockBoostWords(boost),
            trailing: const AgentTodaySheetMark.adds(),
            onTap: () {
              _say(null);
              unawaited(_needs.addBoost(order, boost));
            },
          ),
        ]),
      ListenableBuilder(
        listenable: SupplierDuesService.shared,
        builder: (context, _) {
          final dues =
              supplierDuesToAsk(SupplierDuesService.shared.of(_supplierId));
          return AgentTodaySheetCard(marks: true, children: [
            if (more > 0)
              AgentTodaySheetFold(
                key: const ValueKey('agent-today-buy-more'),
                title: 'Para sumar',
                detail: switch (order.sale?.nextOn(order.listed)) {
                  final next? when boost == null =>
                    'Faltan ${cashMoney(next.missing.ceil())} para el cupón de '
                        '${cashMoney((next.coupon.off * AliSale.tax).round())}',
                  _ => null,
                },
                value: '$more',
                isOpen: _opened.contains('sumar'),
                onTap: () => _toggle('sumar'),
                child: Column(children: [
                  for (final entry in offers) _offer(entry),
                  for (final line in extras) _extra(line),
                ]),
              ),
            if (dues.isNotEmpty)
              AgentTodaySheetRow(
                title: supplierDuesHeading(dues),
                detail: 'Va escrito en el pedido',
                value: supplierDuesLine(dues),
                isDatum: true,
              ),
            if (apart.isNotEmpty)
              AgentTodaySheetRow(
                key: const ValueKey('agent-today-buy-apart'),
                title: 'No va en esta compra',
                detail: [
                  for (final line in apart)
                    _needs.needFor(line.needKey)?.label ??
                        stockProductName(line.title),
                ].join(' · '),
                value: '${apart.length}',
                trailing: const AgentTodaySheetMark.goes(),
                onTap: () => unawaited(openStockCart(_supplierId)),
              ),
            AgentTodaySheetRow(
              key: const ValueKey('agent-today-buy-cart'),
              title: 'Su carro',
              trailing: const AgentTodaySheetMark.goes(),
              onTap: () => unawaited(openStockCart(_supplierId)),
            ),
          ]);
        },
      ),
    ];
  }

  /// Falta, va en el pedido de otro y éste también lo vende.
  Widget _offer(StockOrderOffer entry) => AgentTodaySheetRow(
        key: ValueKey('agent-today-buy-offer-${entry.need.key}'),
        title: entry.need.label,
        detail: [
          stockLeft(entry.need),
          // En medio: al final, «+$160 c/u» se partía en el signo.
          stockOfferPrice(entry.offer),
          stockOfferWhy(entry),
        ].join(' · '),
        value: '${entry.offer.units}',
        valueDetail: cashMoney(entry.net.round()),
        trailing: const AgentTodaySheetMark.adds(),
        onTap: () {
          _say(null);
          unawaited(_needs.take(entry));
        },
      );

  /// Todavía alcanza, pero el flete se paga igual.
  Widget _extra(StockOrderLine line) => AgentTodaySheetRow(
        key: ValueKey('agent-today-buy-extra-${line.need.key}'),
        title: line.need.label,
        detail: _why(line.need),
        value: '${line.quantity}',
        valueDetail: line.net > 0 ? cashMoney(line.net.round()) : null,
        trailing: const AgentTodaySheetMark.adds(),
        onTap: () {
          _say(null);
          _needs.setQuantity(line.need, line.quantity);
        },
      );
}

/// Una cosa del pedido: cerrada dice cuántas y cuánto; abierta, cuál es y su
/// cantidad para cambiarla.
class _Thing extends StatelessWidget {
  const _Thing({
    super.key,
    required this.title,
    required this.detail,
    required this.quantity,
    required this.amount,
    required this.buy,
    required this.isOpen,
    required this.onTap,
    required this.onChanged,
    required this.isNet,
    this.urgent = false,
    this.photo,
    this.step,
  });

  final String title;
  final String? detail;
  final bool urgent;
  final int quantity;
  final double amount;

  /// Falta sumarle el IVA: este proveedor lo cobra aparte.
  final bool isNet;
  final StockNeedBuy? buy;

  final Widget? photo;
  final int? step;
  final bool isOpen;
  final VoidCallback onTap;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    final buy = this.buy;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return AgentTodaySheetFold(
      title: title,
      detail: detail,
      leading: photo,
      urgent: urgent,
      value: '$quantity',
      valueDetail: amount > 0 ? cashMoney(amount.round()) : 'Sin precio',
      isDatum: false,
      isOpen: isOpen,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AISurface.inset, 2, AISurface.inset - AILink.padding, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (buy != null && buy.name.isNotEmpty) ...[
              Text(
                stockProductName(buy.name),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: muted.copyWith(color: scheme.onSurface),
              ),
              if (quantity > 0 && amount > 0)
                Text(
                    '${cashMoney((amount / quantity).round())} '
                    '${isNet ? 'neto ' : ''}cada una',
                    style: muted),
              const SizedBox(height: 8),
            ],
            Row(children: [
              StockStepper(
                value: quantity,
                label: title,
                stepSize: step ?? buy?.step ?? 1,
                least: step ?? buy?.step ?? 1,
                limit: 500,
                touch: touch,
                onChanged: onChanged,
              ),
              const Spacer(),
              AILink(
                label: 'Sacar',
                touch: touch,
                onPressed: () => onChanged(0),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

String? _photoOf(StockNeedBuy? buy) =>
    buy?.imageUrl ?? buy?.ali?.photoUrl ?? buy?.other?.photoUrl;

class _Photo extends StatelessWidget {
  const _Photo({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = Icon(Icons.inventory_2_outlined,
        size: 18, color: scheme.onSurfaceVariant);
    return ExcludeSemantics(
      child: Container(
        // No más alta que sus dos renglones: la ficha mostraba una cosa menos.
        width: 38,
        height: 38,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(9),
        ),
        child: url == null ? empty : StockPhoto(url: url!, fallback: empty),
      ),
    );
  }
}
