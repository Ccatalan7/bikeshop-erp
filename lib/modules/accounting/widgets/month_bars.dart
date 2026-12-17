import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/cash_ahead_copy.dart';
import '../models/month_review.dart';
import '../models/month_review_copy.dart';

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Lo que quedó cada mes: arriba de la línea si quedó, abajo si faltó. Una
/// barra se toca y abre su mes.
class MonthBars extends StatelessWidget {
  const MonthBars({
    super.key,
    required this.months,
    required this.today,
    required this.selected,
    required this.onPick,
  });

  final List<MonthMark> months;
  final DateTime today;

  /// El mes abierto.
  final DateTime? selected;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final count = math.max(months.length, 1);
        // Sobre cada barra: `$827 mil` donde cabe, `827` donde no, y en el
        // teléfono la dice la cifra grande.
        final cell = box.maxWidth / count;
        final labels = cell >= 38 * scale;
        final whole = cell >= 62 * scale;
        final gap = labels ? 9.0 : 5.0;
        final height = labels ? 196.0 : 118.0;
        final high = months.fold(0, (most, one) => math.max(most, one.result));
        final low = months.fold(0, (least, one) => math.min(least, one.result));
        final edge = labels ? 22 * scale : 2.0;
        final top = high > 0 ? edge : 2.0;
        final bottom = low < 0 ? edge : 2.0;
        final unit = (height - top - bottom) / math.max(high - low, 1);
        final zero = top + high * unit;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: height,
              child: Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, mark) in months.indexed) ...[
                        if (index > 0) SizedBox(width: gap),
                        Expanded(
                          child: _bar(
                            context,
                            mark: mark,
                            zero: zero,
                            size: math.max(3, mark.result.abs() * unit),
                            label: labels ? 22 * scale : null,
                            whole: whole,
                          ),
                        ),
                      ],
                    ],
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: zero - 0.5,
                    height: 1,
                    child: IgnorePointer(
                      child: ColoredBox(color: scheme.outline),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            ExcludeSemantics(
              child: Stack(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (index, mark) in months.indexed) ...[
                        if (index > 0) SizedBox(width: gap),
                        Expanded(
                          child: _axis(
                            context,
                            mark,
                            year:
                                mark.month.month == 1 || (labels && index == 0),
                            small: !labels,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (labels && !whole)
                    // En la línea de los años: no agrega otra.
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Text(
                        'miles de pesos',
                        style: TextStyle(
                          fontSize: 11.6,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _axis(
    BuildContext context,
    MonthMark mark, {
    required bool year,
    required bool small,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final on = mark.month == selected;
    final name = aheadMonth(mark.month, today: mark.month).substring(0, 3);
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            name,
            style: TextStyle(
              fontSize: small ? 11.6 : 12.8,
              fontWeight: on ? FontWeight.w800 : FontWeight.w600,
              color: on ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
        if (year)
          // El año es más ancho que su barra en el teléfono: se sale parejo.
          SizedBox(
            height: 15 * MediaQuery.textScalerOf(context).scale(1),
            child: OverflowBox(
              maxWidth: 60 * MediaQuery.textScalerOf(context).scale(1),
              child: Text(
                '${mark.month.year}',
                style: TextStyle(
                  fontSize: 11.6,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: _figures,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _bar(
    BuildContext context, {
    required MonthMark mark,
    required double zero,
    required double size,
    required double? label,
    required bool whole,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final on = mark.month == selected;
    final under = mark.result < 0;
    final ink = under ? scheme.error : scheme.onSurface;
    final quiet = Color.lerp(
      scheme.surface,
      ink,
      under ? (dark ? .5 : .45) : (dark ? .34 : .26),
    )!;
    const round = Radius.circular(6);
    final shape = under
        ? const BorderRadius.vertical(bottom: round)
        : const BorderRadius.vertical(top: round);
    return Semantics(
      container: true,
      button: true,
      selected: on,
      label: monthSpoken(mark, today: today),
      onTap: () => onPick(mark.month),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('month-${monthCode(mark.month)}'),
        onTap: () => onPick(mark.month),
        borderRadius: const BorderRadius.all(round),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: under ? zero : zero - size,
              height: size,
              child: ClipRRect(
                borderRadius: shape,
                child: mark.partial
                    // El que va corriendo, a rayas: todavía se mueve.
                    ? CustomPaint(
                        painter: _Stripes(
                          ink: on ? ink : quiet,
                          ground: Color.lerp(scheme.surface, ink, .1)!,
                        ),
                      )
                    : ColoredBox(color: on ? ink : quiet),
              ),
            ),
            if (label != null)
              Positioned(
                left: -14,
                right: -14,
                top: under ? zero + size + 4 : zero - size - label,
                child: Center(
                  child: Text(
                    whole
                        ? aheadRound(mark.result)
                        : monthThousands(mark.result),
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12.6,
                      fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                      letterSpacing: -0.1,
                      color: on ? ink : scheme.onSurfaceVariant,
                      fontFeatures: _figures,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Stripes extends CustomPainter {
  const _Stripes({required this.ink, required this.ground});

  final Color ink;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final stroke = Paint()
      ..color = ink
      ..strokeWidth = 3;
    for (double x = -size.height; x < size.width + size.height; x += 7) {
      canvas.drawLine(
        Offset(x, size.height + 2),
        Offset(x + size.height + 4, -2),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_Stripes old) => old.ink != ink || old.ground != ground;
}
