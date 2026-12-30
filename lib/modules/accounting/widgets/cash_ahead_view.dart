import 'package:flutter/material.dart';

import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_ahead.dart';
import '../models/cash_ahead_copy.dart';
import '../models/cash_count_copy.dart';
import 'cash_ahead_forms.dart';
import 'cash_count_parts.dart';
import 'purchase_budget.dart';
import 'purchase_month_bars.dart';

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Donde parte el texto de un renglón con su ícono.
const double _waitingIndent = 32;

/// Cuánto queda para comprar este mes, cuánto hay y qué viene.
class CashAheadView extends StatefulWidget {
  const CashAheadView({
    super.key,
    required this.ahead,
    required this.onRefresh,
    required this.onOpenRoute,
    required this.onSettle,
    required this.onSave,
    required this.onRemove,
    this.openBill,
    this.error,
    this.header,
  });

  /// Nula mientras carga.
  final CashAhead? ahead;
  final Object? error;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onOpenRoute;

  /// Devuelven si quedó guardado: si no, lo escrito sigue ahí.
  final Future<bool> Function(CashBill bill, BillSettled settled) onSettle;
  final Future<bool> Function(PlannedBill bill) onSave;
  final Future<bool> Function(PlannedBill bill) onRemove;

  /// El pago que se abrió desde «Hoy».
  final String? openBill;
  final Widget? header;

  static const String title = 'Disponible';
  static const double wideMin = 860;

  @override
  State<CashAheadView> createState() => _CashAheadViewState();
}

class _CashAheadViewState extends State<CashAheadView> {
  final GlobalKey _asked = GlobalKey();
  int? _spend;
  String? _open;

  /// Cambiar el pago abierto en vez de darlo por hecho.
  bool _editing = false;
  bool _adding = false;
  bool _busy = false;
  bool _shown = false;

  /// Cuáles son los que faltan que aparezcan.
  bool _showsWaiting = false;

  @override
  void initState() {
    super.initState();
    _open = widget.openBill;
    _showAsked();
  }

  @override
  void didUpdateWidget(CashAheadView old) {
    super.didUpdateWidget(old);
    if (old.openBill != widget.openBill) {
      _open = widget.openBill;
      _editing = false;
      _shown = false;
    }
    _showAsked();
  }

  /// El que se pidió desde «Hoy» puede estar más abajo.
  void _showAsked() {
    if (_shown || widget.openBill == null || widget.ahead == null) return;
    _shown = true;
    if (widget.ahead!.waiting?.items
            .any((bill) => bill.key == widget.openBill) ??
        false) {
      _showsWaiting = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _asked.currentContext;
      if (target == null || !mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.15,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _toggle(CashBill bill) => setState(() {
        _open = _open == bill.key ? null : bill.key;
        _editing = false;
        _adding = false;
      });

  Future<void> _send(Future<bool> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    final done = await work();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (done) {
        _open = null;
        _editing = false;
        _adding = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ahead = widget.ahead;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ahead == null
          ? _waiting(context)
          : LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= CashAheadView.wideMin;
                final touch = !wide;
                return RefreshIndicator(
                  onRefresh: widget.onRefresh,
                  child: ListView(
                    key: const PageStorageKey('cash-ahead'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: wide
                        ? const EdgeInsets.fromLTRB(24, 4, 24, 40)
                        : const EdgeInsets.fromLTRB(12, 12, 12, 28),
                    children: [
                      if (widget.header case final header?) header,
                      if (wide && ahead.plan != null)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Lo que sobra lo toma el gráfico.
                            Expanded(
                              flex: 6,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: _buying(ahead),
                              ),
                            ),
                            const SizedBox(width: 28),
                            Expanded(
                              flex: 5,
                              // Arriba de su columna, el primer título no
                              // lleva el aire de una parte más.
                              child: Transform.translate(
                                offset: const Offset(0, -8),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: _lists(ahead, touch: touch),
                                ),
                              ),
                            ),
                          ],
                        )
                      else ...[
                        ..._buying(ahead),
                        ..._lists(ahead, touch: touch),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _waiting(BuildContext context) {
    if (widget.error == null) {
      return const Center(child: BrandedLoading(size: 96));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'No cargó',
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          VbButton(
            label: 'Reintentar',
            variant: VbButtonVariant.secondary,
            onPressed: widget.onRefresh,
          ),
        ],
      ),
    );
  }

  // Cuánto se puede comprar ----------------------------------------------------

  /// Sale de lo que el taller compra y de lo que entra este mes, no del saldo.
  List<Widget> _buying(CashAhead ahead) {
    final plan = ahead.plan;
    if (plan == null) return const [];
    final scheme = Theme.of(context).colorScheme;
    final spend = _spend ?? 0;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              purchaseLeftLabel(plan),
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                aheadAbout(plan.left),
                style: TextStyle(
                  fontSize: 46,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.6,
                  color: scheme.onSurface,
                  fontFeatures: _figures,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                purchaseBudgetFacts(plan).join(' · '),
                style: TextStyle(
                  fontSize: 13.8,
                  height: 1.4,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: _figures,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      AISurface(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 18, AISurface.inset, 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CashAmountField(
              key: const ValueKey('ahead-spend'),
              label: 'Una compra de',
              value: _spend,
              onChanged: (value) => setState(() => _spend = value),
            ),
            if (spend > 0) ...[
              const SizedBox(height: 11),
              PurchaseFitResult(plan: plan, amount: spend, today: ahead.today),
            ],
          ],
        ),
      ),
      if (plan.isOpen) ...[
        const AISurfaceTitle(title: 'Comprado cada mes'),
        AISurface(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: PurchaseMonthBars(plan: plan),
        ),
      ],
    ];
  }

  // Lo que hay, lo que viene y lo que no calza ---------------------------------

  List<Widget> _lists(CashAhead ahead, {required bool touch}) {
    final coming = ahead.coming;
    // Los sueldos que vienen son un renglón, en su primera fecha. Otra semana
    // que se debe desde antes es otra deuda, y lleva el suyo.
    final weeks = [
      for (final bill in coming)
        if (bill.kind == CashBillKind.wages) bill,
    ];
    final owed = weeks.where((week) => week.on.isBefore(ahead.today)).length;
    final older = weeks.take(owed > 1 ? owed - 1 : 0).toList();
    final wages = weeks.skip(older.length).toList();
    final rows = [
      for (final bill in coming)
        if (bill.kind != CashBillKind.wages ||
            older.contains(bill) ||
            identical(bill, wages.first))
          bill,
    ];
    final unclear = ahead.unclear;
    return [
      const AISurfaceTitle(title: 'Hay hoy'),
      AISurface.rows(children: _funds(ahead, touch: touch)),
      if (unclear.isNotEmpty) ...[
        AISurfaceTitle(
          title: 'No aparece pagado',
          trailing: unclear.length > 1 ? '${unclear.length}' : null,
        ),
        AISurface.rows(children: [
          for (final (index, bill) in unclear.indexed) ...[
            if (index > 0) const AISurfaceRule(),
            _bill(ahead, bill, touch: touch),
          ],
        ]),
      ],
      const AISurfaceTitle(title: 'Lo que viene'),
      AISurface.rows(children: [
        // Con lo que dicen la caja y la cartola: se mira, no decide una compra.
        if (ahead.short case final short?) ...[
          CashAmountRow(
            key: const ValueKey('ahead-short'),
            icon: Icons.priority_high,
            title: 'Falta para cubrirlo',
            facts: [
              if (ahead.tight case final day?)
                'La semana del ${aheadDay(day, today: ahead.today)}, con los sueldos de otra'
              else
                'Con los sueldos de una semana',
            ],
            amount: short,
            touch: touch,
            strong: true,
          ),
          const AISurfaceRule(),
        ],
        for (final bill in rows) ...[
          if (bill.kind == CashBillKind.wages)
            CashAmountRow(
              key: ValueKey(older.contains(bill)
                  ? 'ahead-wages-${bill.key}'
                  : 'ahead-wages'),
              icon: Icons.person_outline,
              title: bill.title,
              facts: older.contains(bill)
                  ? aheadWeekFacts(bill, today: ahead.today)
                  : aheadWagesFacts(wages, today: ahead.today),
              amount: bill.amount,
              touch: touch,
              arrow: Icons.chevron_right,
              onTap: () => widget.onOpenRoute(bill.route ?? '/hr/payroll'),
            )
          else
            _bill(ahead, bill, touch: touch),
          const AISurfaceRule(),
        ],
        if (_adding)
          PlannedBillForm(
            key: const ValueKey('planned-new'),
            today: ahead.today,
            busy: _busy,
            touch: touch,
            onSave: (bill) => _send(() => widget.onSave(bill)),
            onClose: () => setState(() => _adding = false),
          )
        else
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AISurface.inset - AILink.padding,
                vertical: 5,
              ),
              child: AILink(
                key: const ValueKey('planned-add'),
                label: 'Agregar un pago',
                touch: touch,
                onPressed: () => setState(() {
                  _adding = true;
                  _open = null;
                }),
              ),
            ),
          ),
      ]),
    ];
  }

  List<Widget> _funds(CashAhead ahead, {required bool touch}) {
    final funds = ahead.funds;
    final now = ahead.today.add(const Duration(hours: 15));
    return [
      CashAmountRow(
        icon: Icons.payments_outlined,
        title: 'Caja',
        facts: [
          if (funds.cashAt case final at?)
            'Contada ${cashSinceDay(at, now: now)}'
          else
            'Sin contar todavía',
        ],
        amount: funds.cash,
        touch: touch,
        arrow: Icons.chevron_right,
        onTap: () => widget.onOpenRoute('/accounting/cash'),
      ),
      const AISurfaceRule(),
      CashAmountRow(
        icon: Icons.account_balance_outlined,
        title: 'Banco',
        facts: [
          if (funds.bankAt case final at?)
            'Cartola al ${aheadDay(at, today: ahead.today)}'
          else
            'Según el libro, sin cartola',
        ],
        amount: funds.bank,
        touch: touch,
        arrow: Icons.chevron_right,
        onTap: () => widget.onOpenRoute('/accounting/bank-reconciliation'),
      ),
      if (funds.cards > 0) ...[
        const AISurfaceRule(),
        CashAmountRow(
          icon: Icons.credit_card_outlined,
          title: 'Tarjetas por abonar',
          facts: [if (aheadCardsDetail(funds) case final detail?) detail],
          amount: funds.cards,
          touch: touch,
        ),
      ],
      if (ahead.waiting case final waiting?) ...[
        const AISurfaceRule(),
        CashAmountRow(
          key: const ValueKey('ahead-waiting'),
          icon: Icons.hourglass_empty,
          title: aheadWaitingTitle(waiting),
          facts: _showsWaiting ? const [] : aheadWaitingFacts(waiting),
          amount: -waiting.total,
          touch: touch,
          expanded: _showsWaiting,
          arrow: _showsWaiting ? Icons.expand_less : Icons.expand_more,
          onTap: () => setState(() {
            _showsWaiting = !_showsWaiting;
            _open = null;
          }),
        ),
        if (_showsWaiting)
          for (final bill in waiting.rows) ...[
            const AISurfaceRule.inner(indent: _waitingIndent),
            _waitingBill(ahead, bill, touch: touch),
          ],
      ],
      const AISurfaceRule(),
      CashAmountRow(
          title: 'Total', amount: ahead.available, touch: touch, strong: true),
      if (funds.outside > 0) ...[
        const AISurfaceRule(),
        CashAmountRow(
          icon: Icons.move_up_outlined,
          title: 'Por depositar, aparte',
          facts: const ['Salió de la caja y no ha llegado al banco'],
          amount: funds.outside,
          touch: touch,
          arrow: Icons.chevron_right,
          onTap: () => widget.onOpenRoute('/accounting/cash'),
        ),
      ],
    ];
  }

  Widget _bill(CashAhead ahead, CashBill bill, {required bool touch}) {
    final open = _open == bill.key;
    final route = bill.route;
    return _billWithForm(
      ahead,
      bill,
      touch: touch,
      unseenUntil: bill.missing,
      row: CashAmountRow(
        key: ValueKey('ahead-bill-${bill.key}'),
        icon: switch (bill.kind) {
          CashBillKind.vat => Icons.account_balance_wallet_outlined,
          CashBillKind.monthly => Icons.event_repeat_outlined,
          CashBillKind.purchase ||
          CashBillKind.order =>
            Icons.inventory_2_outlined,
          _ => Icons.receipt_long_outlined,
        },
        title: bill.title,
        facts: bill.unclear
            ? [
                cashMoney(bill.amount),
                'venció el ${aheadDay(bill.on, today: ahead.today)}',
              ]
            : aheadBillFacts(
                bill,
                today: ahead.today,
                planned: _plannedOf(ahead, bill),
              ),
        amount: bill.unclear ? null : bill.amount,
        touch: touch,
        expanded: bill.canSettle ? open : null,
        arrow: bill.unclear
            ? null
            : route != null
                ? Icons.chevron_right
                : open
                    ? Icons.expand_less
                    : Icons.expand_more,
        reservesArrow: !bill.unclear,
        trailing: !bill.unclear
            ? null
            : AIRowButton(
                key: ValueKey('ahead-settle-${bill.key}'),
                label: 'Ya se pagó',
                busy: open && _busy,
                touch: touch,
                width: AIRowButton.columnWidth,
                semanticLabel: 'Ya se pagó: ${bill.title}',
                onPressed: () => _toggle(bill),
              ),
        onTap: bill.unclear
            ? null
            : route != null
                ? () => widget.onOpenRoute(route)
                : () => _toggle(bill),
      ),
    );
  }

  /// Uno de los que faltan que aparezcan: resta, y va adentro de su renglón.
  /// La próxima cartola lo contesta sola; tocarlo lo anota antes.
  Widget _waitingBill(CashAhead ahead, CashBill bill, {required bool touch}) {
    final open = _open == bill.key;
    final route = bill.route;
    return _billWithForm(
      ahead,
      bill,
      touch: touch,
      unseenUntil: ahead.waiting?.through,
      row: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: CashAmountRow(
          key: ValueKey('ahead-waits-${bill.key}'),
          indent: _waitingIndent,
          title: bill.title,
          facts: aheadWaitingBillFacts(bill, today: ahead.today),
          amount: -bill.amount,
          touch: touch,
          expanded: bill.canSettle ? open : null,
          arrow: route != null
              ? Icons.chevron_right
              : !bill.canSettle
                  ? null
                  : open
                      ? Icons.expand_less
                      : Icons.expand_more,
          onTap: route != null
              ? () => widget.onOpenRoute(route)
              : bill.canSettle
                  ? () => _toggle(bill)
                  : null,
        ),
      ),
    );
  }

  PlannedBill? _plannedOf(CashAhead ahead, CashBill bill) =>
      bill.kind == CashBillKind.planned
          ? ahead.planned.where((entry) => entry.id == bill.refId).firstOrNull
          : null;

  /// El renglón de un pago y, abierto, lo que se anota de él.
  Widget _billWithForm(
    CashAhead ahead,
    CashBill bill, {
    required bool touch,
    required Widget row,
    DateTime? unseenUntil,
  }) {
    final planned = _plannedOf(ahead, bill);
    return Column(
      key: bill.key == widget.openBill ? _asked : ValueKey(bill.key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (_open == bill.key && bill.canSettle)
          _editing && planned != null
              ? PlannedBillForm(
                  key: ValueKey('planned-edit-${bill.key}'),
                  bill: planned,
                  on: bill.on,
                  today: ahead.today,
                  busy: _busy,
                  touch: touch,
                  onSave: (next) => _send(() => widget.onSave(next)),
                  onClose: () => _toggle(bill),
                  onRemove: () => _send(() => widget.onRemove(planned)),
                )
              : BillSettleForm(
                  key: ValueKey('settle-${bill.key}'),
                  bill: bill,
                  today: ahead.today,
                  unseenUntil: unseenUntil,
                  outside: ahead.funds.outside,
                  busy: _busy,
                  touch: touch,
                  onSave: (settled) =>
                      _send(() => widget.onSettle(bill, settled)),
                  onClose: () => _toggle(bill),
                  onEdit: planned == null
                      ? null
                      : () => setState(() => _editing = true),
                ),
      ],
    );
  }
}
