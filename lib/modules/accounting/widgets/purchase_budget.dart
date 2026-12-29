import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../models/cash_ahead_copy.dart';
import '../models/cash_count_copy.dart';
import '../models/purchase_month.dart';
import '../services/cash_ahead_service.dart';
import '../services/cash_count_service.dart';

/// Si un pedido cabe en lo que queda para comprar este mes. Quien compra sin llevar
/// la contabilidad ve cuánto queda, y no de dónde sale; quien no compra no lo ve, y
/// si no carga, no estorba.
class PurchaseBudget extends StatefulWidget {
  const PurchaseBudget({
    super.key,
    required this.amount,
    required this.onOpen,
    this.label,
    this.service,
    this.clock,
    this.padding = EdgeInsets.zero,
    this.builder,
  });

  /// Lo que se paga por el pedido: con IVA, si el proveedor lo cobra aparte.
  final int amount;

  /// De qué es el monto. Sin decirlo, lleva IVA.
  final String? label;
  final VoidCallback onOpen;
  final CashAheadService? service;
  final DateTime Function()? clock;
  final EdgeInsetsGeometry padding;

  /// El panel y el corte en la lista comparten una sola lectura y permisos. Sólo si
  /// el pedido se pasa, la lista recibe el mes para ubicar la primera línea que ya
  /// no cabe.
  final Widget Function(BuildContext, Widget card, PurchaseMonth? over)?
      builder;

  @override
  State<PurchaseBudget> createState() => _PurchaseBudgetState();
}

class _PurchaseBudgetState extends State<PurchaseBudget> {
  late final CashAheadService _service = widget.service ?? CashAheadService();
  PurchaseMonth? _plan;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    CashCountService.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    CashCountService.changes.removeListener(_load);
    super.dispose();
  }

  void _load() => unawaited(_read());

  Future<void> _read() async {
    final request = ++_request;
    try {
      final plan = await _service.loadForBuying();
      if (mounted && request == _request) setState(() => _plan = plan);
    } catch (error) {
      if (mounted && request == _request) setState(() => _plan = null);
      if (!CashAheadService.isForbidden(error)) {
        debugPrint('[Ahead] budget not loaded: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    if (plan == null) {
      const empty = SizedBox.shrink();
      return widget.builder?.call(context, empty, null) ?? empty;
    }
    final card = Padding(
      padding: widget.padding,
      child: AISurface(
        child: Semantics(
          button: plan.isOpen,
          child: InkWell(
            key: const ValueKey('purchase-budget'),
            onTap: plan.isOpen ? widget.onOpen : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 11, 15, 13),
              child: PurchaseMonthSummary(
                plan: plan,
                amount: widget.amount,
                label: widget.label ?? 'Este pedido, con IVA',
                today: (widget.clock ?? DateTime.now)(),
              ),
            ),
          ),
        ),
      ),
    );
    return widget.builder
            ?.call(context, card, plan.fits(widget.amount) ? null : plan) ??
        card;
  }
}

/// Lo que queda para comprar este mes, de dónde sale y, con un monto, si cabe.
class PurchaseMonthSummary extends StatelessWidget {
  const PurchaseMonthSummary({
    super.key,
    required this.plan,
    required this.amount,
    required this.label,
    required this.today,
  });

  final PurchaseMonth plan;
  final int amount;

  /// De qué es el monto.
  final String label;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget pair(String label, String amount, {Color? color}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.6,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
            Text(
              amount,
              style: TextStyle(
                fontSize: 17,
                height: 1.3,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: color ?? scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 30,
          runSpacing: 8,
          children: [
            pair(
              purchaseLeftLabel(plan),
              aheadAbout(plan.left),
              color: plan.left < 0 ? _overInk(context) : null,
            ),
            if (amount > 0) pair(label, cashMoney(amount)),
          ],
        ),
        if (plan.isOpen) ...[
          const SizedBox(height: 5),
          Text(
            purchaseBudgetFacts(plan).join(' · '),
            style: TextStyle(
              fontSize: 12.8,
              height: 1.35,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
        if (amount > 0) ...[
          const SizedBox(height: 8),
          PurchaseFitResult(plan: plan, amount: amount, today: today),
        ],
      ],
    );
  }
}

/// `Cabe · quedan $178.000 para diciembre`, `Se pasa · $35.000 sobre el presupuesto`.
class PurchaseFitResult extends StatelessWidget {
  const PurchaseFitResult({
    super.key,
    required this.plan,
    required this.amount,
    required this.today,
  });

  final PurchaseMonth plan;
  final int amount;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final label = purchaseFitLabel(plan, amount, today: today);
    final ink = label.fits
        ? roles.brightness == Brightness.dark
            ? roles.success.accent
            : roles.success.onContainer
        : _overInk(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(label.fits ? Icons.check : Icons.priority_high,
                size: 16, color: ink),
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
                color: Theme.of(context).colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pasarse del presupuesto se avisa; no es un error.
Color _overInk(BuildContext context) {
  final roles = VinabikeThemeRoles.of(context);
  return roles.brightness == Brightness.dark
      ? roles.warning.accent
      : roles.warning.onContainer;
}
