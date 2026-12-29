import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/cash_ahead_copy.dart';
import '../models/purchase_month.dart';

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Lo comprado cada mes contra su presupuesto. La barra es lo comprado; la raya, la
/// parte de lo que entró ese mes. Al tocar un mes, arriba van sus cifras.
class PurchaseMonthBars extends StatefulWidget {
  const PurchaseMonthBars({super.key, required this.plan});

  final PurchaseMonth plan;

  @override
  State<PurchaseMonthBars> createState() => _PurchaseMonthBarsState();
}

class _PurchaseMonthBarsState extends State<PurchaseMonthBars> {
  DateTime? _picked;

  /// Bajo este ancho, trece meses quedan más angostos que un dedo: va el último año.
  static const double _narrow = 420;
  static const double _height = 150;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final all = plan.turns;
      final turns = box.maxWidth < _narrow && all.length > 12
          ? all.sublist(all.length - 12)
          : all;
      final shown = turns.where((turn) => turn.month == _picked).firstOrNull ??
          turns.last;
      final top = turns.fold(
          1,
          (most, turn) => math.max(
              most, math.max(plan.spentIn(turn), plan.budgetOf(turn))));
      final gap = box.maxWidth < _narrow ? 5.0 : 9.0;
      // Bajo cada mes, qué parte fue. En el teléfono la dice la línea de arriba.
      final percents = box.maxWidth / turns.length >=
          42 * MediaQuery.textScalerOf(context).scale(1);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Shown(plan: plan, turn: shown),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (index, turn) in turns.indexed) ...[
                if (index > 0) SizedBox(width: gap),
                Expanded(
                  child: _Month(
                    plan: plan,
                    turn: turn,
                    unit: _height / top,
                    strong: turn.month == shown.month,
                    percent: percents,
                    onTap: () => setState(() =>
                        _picked = _picked == turn.month ? null : turn.month),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 2,
                child: ColoredBox(color: scheme.onSurface),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Presupuesto · ${purchaseShare(plan)} % de lo que entra',
                  style: TextStyle(
                    fontSize: 12.6,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: _figures,
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    });
  }
}

/// `$971.000 en noviembre` y qué parte fue.
class _Shown extends StatelessWidget {
  const _Shown({required this.plan, required this.turn});

  final PurchaseMonth plan;
  final PurchaseTurn turn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 9,
      runSpacing: 1,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${aheadAbout(turn.bought)} en ${purchaseMonthName(turn.month, plan)}',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
            color: scheme.onSurface,
            fontFeatures: _figures,
          ),
        ),
        Text(
          purchaseTurnFacts(turn, plan).join(' · '),
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: scheme.onSurfaceVariant,
            fontFeatures: _figures,
          ),
        ),
      ],
    );
  }
}

class _Month extends StatelessWidget {
  const _Month({
    required this.plan,
    required this.turn,
    required this.unit,
    required this.strong,
    required this.percent,
    required this.onTap,
  });

  final PurchaseMonth plan;
  final PurchaseTurn turn;
  final double unit;
  final bool strong;
  final bool percent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final budget = plan.budgetOf(turn);
    final over = plan.spentIn(turn) > budget;
    final tone = over ? roles.warning.accent : scheme.primary;
    final fill = strong
        ? tone
        : Color.alphaBlend(tone.withValues(alpha: 0.42), scheme.surface);
    final bought = math.max(turn.bought * unit, turn.bought > 0 ? 2.0 : 0.0);
    final ordered = (plan.spentIn(turn) - turn.bought) * unit;
    const round = Radius.circular(5);
    return Semantics(
      container: true,
      button: true,
      selected: strong,
      label: '${purchaseMonthName(turn.month, plan)}: '
          'comprado ${aheadAbout(turn.bought)}, '
          'presupuesto ${aheadAbout(budget)}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('purchase-month-${turn.month.year}-${turn.month.month}'),
        onTap: onTap,
        borderRadius: const BorderRadius.all(round),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: _PurchaseMonthBarsState._height + 4,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: bought + ordered,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(top: round),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (ordered > 0)
                            SizedBox(
                              height: ordered,
                              child: ColoredBox(
                                color: Color.alphaBlend(
                                    tone.withValues(alpha: 0.24),
                                    scheme.surface),
                              ),
                            ),
                          Expanded(child: ColoredBox(color: fill)),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: -2,
                    right: -2,
                    bottom: math.max(budget * unit - 1, 0),
                    height: 2,
                    child: ColoredBox(
                      color:
                          scheme.onSurface.withValues(alpha: strong ? 1 : 0.62),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                aheadShortMonth(turn.month),
                style: TextStyle(
                  fontSize: 12.4,
                  fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                  color: strong ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (percent)
              Text(
                turn.percent == null ? '' : '${turn.percent} %',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                  color: strong ? scheme.onSurface : scheme.onSurfaceVariant,
                  fontFeatures: _figures,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
