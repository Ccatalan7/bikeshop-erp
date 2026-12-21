import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../modules/accounting/models/dashboard_metrics.dart';
import '../../../modules/accounting/models/period_detail_breakdown.dart';
import '../../themes/vinabike_theme_roles.dart';
import '../home_range.dart';
import 'home_ui.dart';

/// Cuántas partes tiene el anillo: siete con nombre y el resto junto.
const homeSpendingSlices = 8;

/// Una parte del anillo de gastos.
class HomeSpendingSlice {
  const HomeSpendingSlice({
    required this.key,
    required this.label,
    required this.amount,
    required this.colorIndex,
  });

  /// La misma llave del grupo en el detalle ([PeriodDetailBreakdown]).
  final String key;
  final String label;
  final double amount;
  final int colorIndex;
}

/// Los gastos (o pagos) de un mes repartidos como los reparte el detalle: por
/// cuenta, con proveedores y anticipos aparte, y lo menor junto al final.
class HomeSpending {
  const HomeSpending({
    required this.month,
    required this.slices,
    required this.total,
  });

  final DateTime month;
  final List<HomeSpendingSlice> slices;
  final double total;

  factory HomeSpending.of(
    DateTime month,
    List<PeriodDetailItem> items, {
    required bool cash,
  }) {
    final breakdown = PeriodDetailBreakdown.of(
      items,
      cash ? PeriodDetailKind.expenseCash : PeriodDetailKind.expenseAccrual,
      maxBuckets: homeSpendingSlices,
    );
    final slices = <HomeSpendingSlice>[];
    var color = 0;
    for (final bucket in breakdown.buckets) {
      final others = bucket.key == PeriodDetailBreakdown.othersKey;
      slices.add(HomeSpendingSlice(
        key: bucket.key,
        label: others
            ? 'Otros menores (${breakdown.mergedCount})'
            : bucket.label,
        amount: bucket.amount,
        colorIndex: others ? homeSpendingSlices - 1 : color++,
      ));
    }
    return HomeSpending(
      month: month,
      slices: slices,
      total: breakdown.total,
    );
  }

  double shareOf(HomeSpendingSlice slice) =>
      total <= 0 ? 0 : slice.amount / total;
}

/// Lo que puede pedir el anillo: el detalle del mes, entero o de un grupo.
typedef HomeOpenSpending = void Function(String? bucketKey);

/// «Gastos por categoría» del mes elegido.
class HomeSpendingCard extends StatefulWidget {
  const HomeSpendingCard({
    super.key,
    required this.title,
    required this.spending,
    required this.loading,
    required this.failed,
    required this.onRetry,
    required this.onOpen,
    required this.layout,
    this.subtitle,
  });

  final String title;

  /// «1–18 dic 2026 · sin IVA» o «Noviembre 2026 · sin IVA».
  final String? subtitle;
  final HomeSpending? spending;
  final bool loading;
  final bool failed;
  final VoidCallback onRetry;
  final HomeOpenSpending onOpen;
  final HomeSpendingLayout layout;

  @override
  State<HomeSpendingCard> createState() => _HomeSpendingCardState();
}

/// Cómo se acomoda: junto al gráfico y de su mismo alto, a lo ancho debajo de
/// él, o en el teléfono con las tres más grandes.
enum HomeSpendingLayout { column, row, phone }

class _HomeSpendingCardState extends State<HomeSpendingCard> {
  int? _light;

  @override
  void didUpdateWidget(covariant HomeSpendingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spending != widget.spending) _light = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final spending = widget.spending;
    final layout = widget.layout;
    final phone = layout == HomeSpendingLayout.phone;
    // Junto al gráfico la tarjeta tiene su alto: el pie baja a la línea del
    // pie del gráfico.
    final fill = layout == HomeSpendingLayout.column;
    final monthName = spending == null ? '' : homeMonthLong(spending.month);

    final head = HomeCardHead(
      title: widget.title,
      subtitle: phone ? null : widget.subtitle,
      compact: phone,
      trailing: spending == null || !phone
          ? null
          : TextButton.icon(
              onPressed: () => widget.onOpen(null),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: scheme.primary,
                textStyle: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.north_east_rounded, size: 15),
              label: Text(spending.slices.length <= 3
                  ? 'Ver detalle'
                  : 'Ver las ${spending.slices.length}'),
            ),
    );

    Widget body;
    if (spending == null) {
      body = SizedBox(
        height: phone ? 220 : 240,
        child: Center(
          child: widget.failed
              ? TextButton.icon(
                  onPressed: widget.onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('No cargó · Reintentar'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                )
              : const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
        ),
      );
    } else if (phone) {
      final rows = (spending.slices.toList()
            ..sort((a, b) => b.amount.compareTo(a.amount)))
          .take(3)
          .toList();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 6),
          Center(
            child: _Donut(
              spending: spending,
              light: _light,
              size: 196,
              onTap: () => widget.onOpen(null),
            ),
          ),
          const SizedBox(height: 20),
          for (final slice in rows)
            _LegendRow(
              slice: slice,
              share: spending.shareOf(slice),
              lit: _light == slice.colorIndex,
              divided: true,
              onHover: (on) =>
                  setState(() => _light = on ? slice.colorIndex : null),
              onTap: () => widget.onOpen(slice.key),
            ),
        ],
      );
    } else {
      body = LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final rows = spending.slices;
        // Al apilar, reserva primero las ocho posibles filas. En el mínimo
        // quedan 288 px: 112 de anillo, 8 de aire y 8 × 21 para la lista.
        final below = width < 400;
        final double donutSize;
        if (below) {
          final room = height - 8 - rows.length * 21;
          donutSize = math.min(room, math.min(width * .58, height * .52));
        } else if (height.isFinite) {
          // Con la lista al lado reservar 252 px para nombre, monto y %.
          final room = math.min(height, width - 16 - 252);
          donutSize = math.min(room, width * .22 + height * .20);
        } else {
          donutSize = 158;
        }
        final twoColumns =
            !below && width - donutSize - 16 >= 536 && rows.length > 4;
        final half = (rows.length / 2).ceil();
        final count = math.max(1, twoColumns ? half : rows.length);
        final listHeight = below ? height - donutSize - 8 : height;
        final rowHeight = height.isFinite
            ? math.min(below ? 36.0 : 56.0, listHeight / count)
            : 40.0;
        final donut = _Donut(
          spending: spending,
          light: _light,
          size: donutSize,
          onTap: () => widget.onOpen(null),
        );
        final biggest = rows.isEmpty
            ? null
            : rows.reduce((a, b) => a.amount >= b.amount ? a : b);
        Widget row(HomeSpendingSlice slice) => _LegendRow(
              slice: slice,
              share: spending.shareOf(slice),
              lit: _light == null
                  ? slice == biggest
                  : _light == slice.colorIndex,
              divided: false,
              compact: below,
              onHover: (on) =>
                  setState(() => _light = on ? slice.colorIndex : null),
              onTap: () => widget.onOpen(slice.key),
            );
        Widget list(Iterable<HomeSpendingSlice> part) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final slice in part)
                  SizedBox(height: rowHeight, child: row(slice)),
              ],
            );
        if (below) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [donut, const SizedBox(height: 8), list(rows)],
          );
        }
        final legend = twoColumns
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: list(rows.take(half))),
                  const SizedBox(width: 16),
                  Expanded(child: list(rows.skip(half))),
                ],
              )
            : list(rows);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            donut,
            const SizedBox(width: 16),
            Expanded(child: legend),
          ],
        );
      });
    }

    final foot = phone || spending == null
        ? null
        : Container(
            height: 44,
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: roles.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    spending.slices.length == 1
                        ? '1 grupo'
                        : '${spending.slices.length} grupos',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                HomeLink(
                  label: 'Ver detalle',
                  semanticsLabel:
                      'Detalle de ${widget.title.toLowerCase()} · $monthName',
                  onTap: () => widget.onOpen(null),
                ),
              ],
            ),
          );

    return HomeCard(
      semanticsLabel: 'Distribución de gastos · $monthName',
      padding: phone
          ? const EdgeInsets.fromLTRB(16, 6, 12, 10)
          : const EdgeInsets.fromLTRB(20, 18, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (phone) head else SizedBox(height: 40, child: head),
          if (widget.loading && spending != null)
            const LinearProgressIndicator(minHeight: 2)
          else
            const SizedBox(height: 2),
          if (!phone) const SizedBox(height: 12),
          if (fill) Expanded(child: Center(child: body)) else body,
          if (foot != null) foot,
        ],
      ),
    );
  }
}

class _Donut extends StatelessWidget {
  const _Donut({
    required this.spending,
    required this.light,
    required this.size,
    required this.onTap,
  });

  final HomeSpending spending;
  final int? light;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final lit = light == null
        ? null
        : spending.slices
            .where((slice) => slice.colorIndex == light)
            .firstOrNull;
    final month =
        '${homeMonthShort(spending.month.month)} ${spending.month.year}';
    final empty = spending.total <= 0 || spending.slices.isEmpty;
    return Semantics(
      button: true,
      label: empty
          ? 'Sin gastos en ${homeMonthLong(spending.month)}'
          : 'Ver los ${homeMoney(spending.total)} de gastos de ${homeMonthLong(spending.month)}',
      excludeSemantics: true,
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size.square(size),
                  painter: _DonutPainter(
                    values: [for (final s in spending.slices) s.amount],
                    colors: [
                      for (final s in spending.slices)
                        roles.chart.category(s.colorIndex),
                    ],
                    lit: lit == null ? null : spending.slices.indexOf(lit),
                    track: scheme.surfaceContainerHigh,
                    empty: empty,
                  ),
                ),
                SizedBox(
                  width: size * .66,
                  height: size * .55,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          empty
                              ? 'Sin gastos'
                              : homeMoney(lit?.amount ?? spending.total),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize:
                                size > 185 ? 20 : (size > 140 ? 16.5 : 15),
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            fontFeatures: homeTabular,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          lit == null
                              ? month
                              : homePercent(spending.shareOf(lit)),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                            color: roles.faintForeground,
                            fontFeatures: homeTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.values,
    required this.colors,
    required this.lit,
    required this.track,
    required this.empty,
  });

  final List<double> values;
  final List<Color> colors;
  final int? lit;
  final Color track;
  final bool empty;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 27 / 200;
    final radius = size.width / 2 - stroke / 2 - 1;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: radius);
    if (empty) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = track,
      );
      return;
    }
    final total = values.fold<double>(0, (sum, v) => sum + v.abs());
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = 2 * math.pi * values[i].abs() / total;
      final gap = math.min(0.5 / 100 * 2 * math.pi, sweep * 0.29);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lit == i ? stroke + 2 : stroke
        ..color = lit == null || lit == i
            ? colors[i]
            : colors[i].withValues(alpha: 0.37);
      if (sweep - gap > 0) {
        canvas.drawArc(rect, start + gap / 2, sweep - gap, false, paint);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.lit != lit ||
      old.empty != empty ||
      old.track != track ||
      old.values.length != values.length ||
      !_same(old.values, values) ||
      !_same(old.colors, colors);

  static bool _same<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.slice,
    required this.share,
    required this.lit,
    required this.divided,
    this.compact = false,
    required this.onHover,
    required this.onTap,
  });

  final HomeSpendingSlice slice;
  final double share;
  final bool lit;

  /// En el teléfono: filas con línea y el porcentaje al lado. En escritorio:
  /// el monto y su parte uno sobre otro, la fila resaltada en gris.
  final bool divided;
  final bool compact;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final amount = Text(
      homeMoney(slice.amount),
      maxLines: 1,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: divided ? 14 : 13.4,
        height: 1.15,
        fontWeight: FontWeight.w700,
        fontFeatures: homeTabular,
      ),
    );
    final part = Text(
      homePercent(share),
      maxLines: 1,
      textAlign: TextAlign.right,
      style: theme.textTheme.bodySmall?.copyWith(
        fontSize: divided ? 13 : 12.3,
        height: 1.15,
        color: roles.faintForeground,
        fontFeatures: homeTabular,
      ),
    );
    final label = Text(
      slice.label,
      maxLines: divided || compact ? 1 : null,
      overflow: divided ? TextOverflow.ellipsis : null,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: divided ? 14 : 13.4,
        height: divided ? null : 1.15,
        fontWeight: FontWeight.w500,
        color: divided ? scheme.onSurfaceVariant : null,
      ),
    );
    return Semantics(
      button: true,
      label:
          '${slice.label}, ${homeMoney(slice.amount)}, ${homePercent(share)}. Ver detalle',
      excludeSemantics: true,
      onTap: onTap,
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            hoverColor: Colors.transparent,
            child: Container(
              constraints: BoxConstraints(minHeight: divided ? 50 : 0),
              decoration: BoxDecoration(
                color: lit && !divided ? scheme.surfaceContainerLow : null,
                borderRadius: divided ? null : BorderRadius.circular(8),
                border: divided
                    ? Border(top: BorderSide(color: roles.hairline))
                    : null,
              ),
              padding: EdgeInsets.symmetric(
                horizontal: divided ? 6 : (compact ? 4 : 8),
              ),
              child: Row(
                children: [
                  HomeSwatch(color: roles.chart.category(slice.colorIndex)),
                  SizedBox(width: divided ? 11 : 9),
                  Expanded(
                    child: divided
                        ? label
                        : LayoutBuilder(builder: (context, box) {
                            // Si hay alto para dos líneas, aprovecharlo antes
                            // de reducir la letra de los nombres largos.
                            return FittedBox(
                              alignment: Alignment.centerLeft,
                              fit: BoxFit.scaleDown,
                              child: compact
                                  ? label
                                  : SizedBox(width: box.maxWidth, child: label),
                            );
                          }),
                  ),
                  const SizedBox(width: 8),
                  if (divided || compact) ...[
                    amount,
                    SizedBox(width: 58, child: part),
                  ] else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [amount, part],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
