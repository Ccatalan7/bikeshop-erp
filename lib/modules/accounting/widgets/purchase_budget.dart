import 'dart:async';

import 'package:flutter/material.dart';

import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../models/cash_ahead.dart';
import '../models/cash_count_copy.dart';
import '../services/cash_ahead_service.dart';
import '../services/cash_count_service.dart';
import 'cash_ahead_view.dart';

/// Si un pedido alcanza, con la misma cuenta de Contabilidad › Disponible. Quien
/// compra sin llevar la contabilidad ve cuánto queda, y no de dónde sale; quien
/// no compra no lo ve, y si no carga, no estorba.
class PurchaseBudget extends StatefulWidget {
  const PurchaseBudget({
    super.key,
    required this.amount,
    required this.onOpen,
    this.label,
    this.service,
    this.padding = EdgeInsets.zero,
    this.builder,
  });

  /// Lo que se paga por el pedido: con IVA, si el proveedor lo cobra aparte.
  final int amount;

  /// De qué es el monto. Sin decirlo, lleva IVA.
  final String? label;
  final VoidCallback onOpen;
  final CashAheadService? service;
  final EdgeInsetsGeometry padding;

  /// El panel y el corte en la lista comparten una sola lectura y permisos.
  /// Sólo si el pedido da «No alcanza», la lista recibe la misma prueba
  /// para ubicar la primera línea que ya no se puede pagar.
  final Widget Function(BuildContext, Widget card, bool Function(int)? isShort)?
      builder;

  @override
  State<PurchaseBudget> createState() => _PurchaseBudgetState();
}

class _PurchaseBudgetState extends State<PurchaseBudget> {
  late final CashAheadService _service = widget.service ?? CashAheadService();
  CashAhead? _ahead;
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
      final ahead = await _service.loadForBuying();
      if (mounted && request == _request) setState(() => _ahead = ahead);
    } catch (error) {
      if (mounted && request == _request) setState(() => _ahead = null);
      if (!CashAheadService.isForbidden(error)) {
        debugPrint('[Ahead] budget not loaded: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ahead = _ahead;
    if (ahead == null || ahead.isEmpty || ahead.weeks.isEmpty) {
      const empty = SizedBox.shrink();
      return widget.builder?.call(context, empty, null) ?? empty;
    }
    final card = Padding(
      padding: widget.padding,
      child: AISurface(
        child: Semantics(
          button: !ahead.onlyBudget,
          child: InkWell(
            key: const ValueKey('purchase-budget'),
            onTap: ahead.onlyBudget ? null : widget.onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 11, 15, 13),
              child: AheadBudgetSummary(
                ahead: ahead,
                amount: widget.amount,
                label: widget.label ?? 'Este pedido, con IVA',
              ),
            ),
          ),
        ),
      ),
    );
    bool isShort(int amount) =>
        ahead.spendOutcome(amount)?.state == SpendState.short;
    return widget.builder
            ?.call(context, card, isShort(widget.amount) ? isShort : null) ??
        card;
  }
}

/// Lo que queda para comprar a la semana y, con un monto, si alcanza.
class AheadBudgetSummary extends StatelessWidget {
  const AheadBudgetSummary({
    super.key,
    required this.ahead,
    required this.amount,
    required this.label,
  });

  final CashAhead ahead;
  final int amount;

  /// De qué es el monto.
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final short = ahead.short;
    final outcome = ahead.spendOutcome(amount);
    Widget pair(String label, int amount, {Color? color}) => Column(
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
              cashMoney(amount),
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
            if (short == null)
              pair('Para comprar a la semana', ahead.budget)
            else
              pair('Falta, sin comprar nada', short, color: scheme.error),
            if (amount > 0) pair(label, amount),
          ],
        ),
        if (outcome != null) ...[
          const SizedBox(height: 9),
          AheadSpendResult(outcome: outcome, today: ahead.today),
        ],
      ],
    );
  }
}
