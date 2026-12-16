import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../purchases/widgets/stock_controls.dart' show stockUrgentInk;
import '../models/week_review.dart';

/// La semana que terminó: cada cifra, su normal y cómo venía.
class AgentTodayWeek extends StatelessWidget {
  const AgentTodayWeek({super.key, required this.week});

  final WeekReview week;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            week.span,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ),
        for (final (index, line) in week.lines.indexed)
          _WeekLine(line: line, divider: index > 0),
      ],
    );
  }
}

class _WeekLine extends StatelessWidget {
  const _WeekLine({required this.line, required this.divider});

  final WeekReviewLine line;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final against = switch ((line.usualFigure, line.changeFigure)) {
      (final usual?, _) => 'normal $usual',
      (_, final change?) => '$change en la semana',
      _ => null,
    };
    // Con dos semanas no se ve cómo venía.
    final drawn = line.weeks.nonNulls.length >= 3;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [line.measure.label, line.figure, if (against != null) against]
          .join(', '),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: divider
            ? BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: VinabikeThemeRoles.of(context).hairline,
                  ),
                ),
              )
            : null,
        child: Row(
          children: [
            Expanded(
              child: Text(
                line.measure.label,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (drawn) ...[
              const SizedBox(width: 12),
              _Weeks(weeks: line.weeks),
            ],
            const SizedBox(width: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 92),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    line.figure,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: line.isLow
                          ? stockUrgentInk(context)
                          : scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (against != null)
                    Text(
                      against,
                      style: TextStyle(
                        fontSize: 12.2,
                        height: 1.3,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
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
}

/// Las nueve semanas, una barra cada una; la última es la que terminó.
class _Weeks extends StatelessWidget {
  const _Weeks({required this.weeks});

  final List<double?> weeks;

  static const _height = 28.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final top = weeks.nonNulls.fold(0.0, math.max);
    final quiet = Color.lerp(scheme.surface, scheme.onSurfaceVariant, 0.36)!;
    return SizedBox(
      height: _height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (index, week) in weeks.indexed)
            Container(
              width: 6,
              height: switch (week) {
                // Una semana que no se medía deja su lugar vacío.
                null => 0,
                _ when top <= 0 => 2,
                final value => math.max(2, value / top * _height),
              },
              margin: EdgeInsets.only(left: index == 0 ? 0 : 3),
              decoration: BoxDecoration(
                color: index == weeks.length - 1 ? scheme.primary : quiet,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(2)),
              ),
            ),
        ],
      ),
    );
  }
}
