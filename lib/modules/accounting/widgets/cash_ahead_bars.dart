import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../models/cash_ahead.dart';
import '../models/cash_ahead_copy.dart';
import '../models/cash_count_copy.dart';

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Lo que queda al final de cada semana. Una barra se toca y dice de qué sale.
class AheadBars extends StatelessWidget {
  const AheadBars({
    super.key,
    required this.ahead,
    required this.spend,
    required this.selected,
    required this.touch,
    required this.onPick,
  });

  final CashAhead ahead;

  /// Una compra hecha hoy; cero si se compra lo que se puede cada semana.
  final int spend;

  /// La semana abierta.
  final int? selected;
  final bool touch;
  final ValueChanged<int> onPick;

  static const double _axis = 24;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final weeks = ahead.weeks;
    final left = ahead.leftByWeek(spend: spend);
    var tightest = 0;
    for (final (index, value) in left.indexed) {
      if (value < left[tightest]) tightest = index;
    }
    final shown = selected ?? tightest;
    final alert = roles.warning;
    final line =
        roles.brightness == Brightness.dark ? alert.accent : alert.onContainer;
    final small = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: scheme.onSurfaceVariant,
      fontFeatures: _figures,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        // Sobre cada barra sólo si cabe entera; si no, la elegida va arriba.
        final labels = box.maxWidth / weeks.length / scale >= 72;
        final height = labels ? 190.0 : 132.0;
        final top = math.max(left.fold(0, math.max), ahead.cushion);
        final low = math.min(left.fold(0, math.min), 0);
        final room = height - (labels ? 24 * scale : 4);
        final unit = room / math.max(top - low, 1);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!labels) ...[
              Wrap(
                spacing: 8,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${left[shown] < 0 ? '−' : ''}${aheadAbout(left[shown])}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: left[shown] < 0 ? scheme.error : scheme.onSurface,
                      fontFeatures: _figures,
                    ),
                  ),
                  Text(
                    'al ${aheadDay(weeks[shown].to, today: ahead.today)}'
                    '${shown == tightest ? ', la semana más justa' : ''}',
                    style: small.copyWith(fontWeight: FontWeight.w500),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            SizedBox(
              height: height,
              child: Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, week) in weeks.indexed) ...[
                        if (index > 0) SizedBox(width: touch ? 10 : 12),
                        Expanded(
                          child: _bar(
                            context,
                            week: week,
                            value: left[index],
                            base: -low * unit,
                            size: left[index].abs() * unit,
                            strong: index == shown,
                            tightest: index == tightest,
                            onTap: () => onPick(index),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (ahead.cushion > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: (ahead.cushion - low) * unit - 0.75,
                      height: 1.5,
                      child: IgnorePointer(
                        child: CustomPaint(painter: _Dashes(line)),
                      ),
                    ),
                  // Las cifras van encima de la línea, que si no las tacha.
                  if (labels)
                    IgnorePointer(
                      child: ExcludeSemantics(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (index, value) in left.indexed) ...[
                              if (index > 0) SizedBox(width: touch ? 10 : 12),
                              Expanded(
                                child: _figure(
                                  context,
                                  value,
                                  bottom: math.max(value - low, -low) * unit,
                                  strong: index == shown,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: _axis * math.max(scale, 1),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (index, week) in weeks.indexed) ...[
                    if (index > 0) SizedBox(width: touch ? 10 : 12),
                    Expanded(
                      child: ExcludeSemantics(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            aheadShortDay(week.to),
                            style: small.copyWith(
                              fontSize: 12.6,
                              fontWeight: index == shown
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: index == shown ? scheme.onSurface : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 18,
              runSpacing: 4,
              children: [
                Text(_pace(), style: small),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 1.5,
                      child: CustomPaint(painter: _Dashes(line)),
                    ),
                    const SizedBox(width: 7),
                    Text('una semana de sueldos',
                        style: small.copyWith(color: line)),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// Con qué compras sale cada barra.
  String _pace() {
    if (spend <= 0) {
      return ahead.budget > 0
          ? 'Comprando ${cashMoney(ahead.budget)} por semana'
          : 'Sin comprar nada';
    }
    final after = ahead.spendOutcome(spend)?.perWeek ?? 0;
    return 'Con la compra de ${cashMoney(spend)} y '
        '${after > 0 ? '${cashMoney(after)} por semana' : 'ninguna más'}';
  }

  Widget _bar(
    BuildContext context, {
    required CashWeek week,
    required int value,
    required double base,
    required double size,
    required bool strong,
    required bool tightest,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final under = value < 0;
    final said = 'Al ${aheadDay(week.to, today: ahead.today)} '
        '${under ? 'faltan' : 'quedan'} ${aheadAbout(value)}'
        '${tightest ? ', la semana más justa' : ''}';
    const round = Radius.circular(7);
    final height = math.max(3.0, size);
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      container: true,
      button: true,
      selected: strong,
      label: said,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('ahead-week-${aheadShortDay(week.to)}'),
        onTap: onTap,
        borderRadius: const BorderRadius.all(round),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedPositioned(
              duration:
                  still ? Duration.zero : const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              left: 0,
              right: 0,
              bottom: under ? base - height : base,
              height: height,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: under
                      ? scheme.error
                      : strong
                          ? scheme.onSurface
                          : Color.lerp(scheme.surface, scheme.onSurface,
                              scheme.brightness == Brightness.dark ? .34 : .26),
                  borderRadius: under
                      ? const BorderRadius.vertical(bottom: round)
                      : const BorderRadius.vertical(top: round),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _figure(
    BuildContext context,
    int value, {
    required double bottom,
    required bool strong,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedPositioned(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          left: -8,
          right: -8,
          bottom: math.max(bottom, 3) + 3,
          child: Center(
            child: ColoredBox(
              color: scheme.surface.withValues(alpha: 0.9),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(
                  aheadRound(value),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13.2,
                    fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
                    letterSpacing: -0.1,
                    color: value < 0
                        ? scheme.error
                        : strong
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                    fontFeatures: _figures,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Dashes extends CustomPainter {
  const _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.height;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + 4, size.width), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.color != color;
}

/// De qué sale lo que queda esa semana: con qué parte, qué entra y qué sale.
class AheadWeekDetail extends StatelessWidget {
  const AheadWeekDetail({
    super.key,
    required this.ahead,
    required this.index,
    required this.spend,
  });

  final CashAhead ahead;
  final int index;
  final int spend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final week = ahead.weeks[index];
    final left = ahead.leftByWeek(spend: spend);
    final start = index == 0 ? ahead.total : left[index - 1];
    // Lo que venció y se debe se paga en la primera semana.
    final due = [
      for (final bill in ahead.coming)
        if (week
            .contains(bill.on.isBefore(ahead.today) ? ahead.today : bill.on))
          bill,
    ];
    final paid = due.fold(0, (sum, bill) => sum + bill.amount);
    final bought = start + week.income - week.others - paid - left[index];
    final rows = <(String, int, bool)>[
      ('Al empezar', start, true),
      (
        week.season.abs() < 5
            ? 'Ventas'
            : 'Ventas, ${week.season.abs()} % ${week.season < 0 ? 'menos' : 'más'} que ahora',
        week.income,
        false
      ),
      for (final bill in due) (bill.title, -bill.amount, false),
      if (week.others > 0) ('Otros gastos', -week.others, false),
      if (bought > 0) ('Compras', -bought, false),
      ('Al terminar', left[index], true),
    ];
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              aheadWeekTitle(week),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 7),
            for (final (label, amount, total) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13.6,
                          height: 1.35,
                          fontWeight: total ? FontWeight.w700 : FontWeight.w500,
                          color: total
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      total ? _signed(amount) : cashSigned(amount),
                      style: TextStyle(
                        fontSize: 13.8,
                        fontWeight: total ? FontWeight.w800 : FontWeight.w600,
                        color: scheme.onSurface,
                        fontFeatures: _figures,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _signed(int amount) =>
      amount < 0 ? '−${cashMoney(-amount)}' : cashMoney(amount);
}
