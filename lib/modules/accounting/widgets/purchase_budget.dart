import 'dart:async';

import 'package:flutter/material.dart';

import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../models/cash_ahead.dart';
import '../models/cash_count_copy.dart';
import '../services/cash_ahead_service.dart';
import '../services/cash_count_service.dart';
import 'cash_ahead_view.dart';

/// Si un pedido alcanza, con la misma cuenta de Contabilidad › Disponible. Quien
/// no lleva la contabilidad no lo ve, y si no carga, no estorba.
class PurchaseBudget extends StatefulWidget {
  const PurchaseBudget({
    super.key,
    required this.amount,
    required this.onOpen,
    this.service,
    this.padding = EdgeInsets.zero,
  });

  /// Lo que suma el pedido, con IVA.
  final int amount;
  final VoidCallback onOpen;
  final CashAheadService? service;
  final EdgeInsetsGeometry padding;

  @override
  State<PurchaseBudget> createState() => _PurchaseBudgetState();
}

class _PurchaseBudgetState extends State<PurchaseBudget> {
  late final CashAheadService _service = widget.service ?? CashAheadService();
  CashAhead? _ahead;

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
    try {
      final ahead = await _service.load();
      if (mounted) setState(() => _ahead = ahead);
    } catch (error) {
      if (!CashAheadService.isForbidden(error)) {
        debugPrint('[Ahead] budget not loaded: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ahead = _ahead;
    if (ahead == null || ahead.isEmpty || ahead.weeks.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: widget.padding,
      child: AISurface(
        child: Semantics(
          button: true,
          child: InkWell(
            key: const ValueKey('purchase-budget'),
            onTap: widget.onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 11, 15, 13),
              child: AheadBudgetSummary(
                ahead: ahead,
                amount: widget.amount,
                label: 'Este pedido, con IVA',
              ),
            ),
          ),
        ),
      ),
    );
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
