import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../models/cash_ahead.dart';
import '../models/cash_ahead_copy.dart';
import '../models/cash_count_copy.dart';
import 'cash_ahead_bars.dart';
import 'cash_ahead_forms.dart';
import 'cash_count_parts.dart';

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Cuánto queda para comprar: lo que hay, lo que viene y la semana más justa.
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
  int? _week;
  String? _open;

  /// Cambiar el pago abierto en vez de darlo por hecho.
  bool _editing = false;
  bool _adding = false;
  bool _busy = false;
  bool _shown = false;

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
                      if (wide)
                        Align(
                          alignment: Alignment.topLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1180),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: _buying(ahead, touch: touch),
                                  ),
                                ),
                                const SizedBox(width: 28),
                                Expanded(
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
                            ),
                          ),
                        )
                      else ...[
                        ..._buying(ahead, touch: touch),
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

  List<Widget> _buying(CashAhead ahead, {required bool touch}) {
    final scheme = Theme.of(context).colorScheme;
    final short = ahead.short;
    final last = ahead.weeks.lastOrNull;
    final spend = _spend ?? 0;
    final outcome = ahead.spendOutcome(spend);
    final season = aheadSeason(ahead.weeks);
    final detail = TextStyle(
      fontSize: 13.8,
      height: 1.4,
      color: scheme.onSurfaceVariant,
      fontFeatures: _figures,
    );
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              short == null ? 'Para comprar' : 'Faltan',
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
                cashMoney(short ?? ahead.budget),
                style: TextStyle(
                  fontSize: 46,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.6,
                  color: short == null ? scheme.onSurface : scheme.error,
                  fontFeatures: _figures,
                ),
              ),
            ),
            if (last != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  short == null
                      ? [
                          'a la semana, hasta el ${aheadShortDay(last.to)}',
                          if (ahead.usualPurchases > 0)
                            'promedio ${cashMoney(ahead.usualPurchases)}',
                        ].join(' · ')
                      : 'para guardar una semana de sueldos, sin comprar nada',
                  style: detail,
                ),
              ),
          ],
        ),
      ),
      if (ahead.weeks.isNotEmpty) ...[
        const SizedBox(height: 18),
        AISurface(
          padding: const EdgeInsets.fromLTRB(
              AISurface.inset, 18, AISurface.inset, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CashAmountField(
                key: const ValueKey('ahead-spend'),
                label: 'Una compra de',
                value: _spend,
                onChanged: (value) => setState(() => _spend = value),
              ),
              if (outcome != null) ...[
                const SizedBox(height: 11),
                AheadSpendResult(outcome: outcome, today: ahead.today),
              ],
            ],
          ),
        ),
        AISurfaceTitle(
          title: 'Lo que queda cada semana',
          trailing: season,
        ),
        AISurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 13),
                child: AheadBars(
                  ahead: ahead,
                  spend: spend,
                  selected: _week,
                  touch: touch,
                  onPick: (index) =>
                      setState(() => _week = _week == index ? null : index),
                ),
              ),
              if (_week case final index? when index < ahead.weeks.length)
                AheadWeekDetail(ahead: ahead, index: index, spend: spend),
            ],
          ),
        ),
      ],
    ];
  }

  // Lo que hay, lo que viene y lo que no calza ---------------------------------

  List<Widget> _lists(CashAhead ahead, {required bool touch}) {
    final coming = ahead.coming;
    final wages = [
      for (final bill in coming)
        if (bill.kind == CashBillKind.wages) bill,
    ];
    // Los sueldos van una vez, en su primera fecha.
    final rows = [
      for (final bill in coming)
        if (bill.kind != CashBillKind.wages || identical(bill, wages.first))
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
        for (final bill in rows) ...[
          if (bill.kind == CashBillKind.wages)
            CashAmountRow(
              key: const ValueKey('ahead-wages'),
              icon: Icons.person_outline,
              title: bill.title,
              facts: aheadWagesFacts(wages),
              amount: bill.amount,
              touch: touch,
              arrow: Icons.chevron_right,
              onTap: () => widget.onOpenRoute('/hr/payroll'),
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
      const AISurfaceRule(),
      CashAmountRow(
          title: 'Total', amount: ahead.total, touch: touch, strong: true),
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
    final planned = bill.kind == CashBillKind.planned
        ? ahead.planned.where((entry) => entry.id == bill.refId).firstOrNull
        : null;
    final open = _open == bill.key;
    final route = switch (bill) {
      CashBill(kind: CashBillKind.purchase, :final refId?) =>
        '/purchases/$refId',
      CashBill(kind: CashBillKind.order) => '/purchases',
      _ => null,
    };
    return Column(
      key: bill.key == widget.openBill ? _asked : ValueKey(bill.key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CashAmountRow(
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
              : aheadBillFacts(bill, today: ahead.today, planned: planned),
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
        if (open && bill.canSettle)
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

/// `Alcanza · quedan $130.000 a la semana`.
class AheadSpendResult extends StatelessWidget {
  const AheadSpendResult({
    super.key,
    required this.outcome,
    required this.today,
  });

  final SpendOutcome outcome;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final dark = roles.brightness == Brightness.dark;
    final label = aheadSpendLabel(outcome, today: today);
    final (icon, ink) = switch (outcome.state) {
      SpendState.enough => (
          Icons.check,
          dark ? roles.success.accent : roles.success.onContainer,
        ),
      SpendState.tight => (
          Icons.priority_high,
          dark ? roles.warning.accent : roles.warning.onContainer,
        ),
      SpendState.short => (Icons.close, scheme.error),
    };
    return Semantics(
      container: true,
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: ink),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: label.state,
                  style: TextStyle(fontWeight: FontWeight.w800, color: ink),
                ),
                TextSpan(text: ' · ${label.detail}'),
              ]),
              style: TextStyle(
                fontSize: 14.2,
                height: 1.4,
                color: scheme.onSurface,
                fontFeatures: _figures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
