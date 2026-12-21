import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../themes/vinabike_theme_roles.dart';
import '../home_money.dart';
import '../home_range.dart';
import 'home_ui.dart';

/// Los nombres de las dos series y del resultado, según la base contable.
class HomeMoneyLabels {
  const HomeMoneyLabels({required this.cash});

  final bool cash;

  String get income => cash ? 'Cobrado' : 'Ventas sin IVA';
  String get expense => cash ? 'Pagado' : 'Gastos';
  String get result => cash ? 'Flujo neto' : 'Resultado';
  String get title => cash ? 'Cobros y pagos' : 'Ventas y gastos';
  String get spending => cash ? 'Pagos por categoría' : 'Gastos por categoría';
}

/// Lo que el gráfico necesita para dibujarse y para avisar lo que se tocó.
class HomeChartModel {
  HomeChartModel({
    required this.points,
    required this.today,
    required this.selectedMonth,
    required this.labels,
  }) : top = homeNiceTop(points.fold<double>(
          0,
          (max, p) => math.max(max, math.max(p.income, p.expense ?? 0)),
        ));

  final List<HomeMoneyPoint> points;
  final DateTime today;
  final DateTime selectedMonth;
  final HomeMoneyLabels labels;
  final double top;

  bool get hasExpense => points.any((p) => p.expense != null);

  /// La columna resaltada: el mes elegido; por día u hora, la que va en curso.
  bool highlighted(HomeMoneyPoint point) => point.unit == HomeChartUnit.month
      ? point.month == selectedMonth
      : point.running;

  bool chosen(HomeMoneyPoint point) => point.month == selectedMonth;
}

typedef HomeOpenPoint = void Function(int index, bool income);

/// Escritorio: ventas y gastos lado a lado, con su eje, su ayuda al pasar y el
/// mes elegido resaltado. Tocar una barra abre su detalle; tocar el nombre del
/// mes, sus cifras.
class HomePairedChart extends StatefulWidget {
  const HomePairedChart({
    super.key,
    required this.model,
    required this.onOpen,
    required this.onSelect,
  });

  final HomeChartModel model;
  final HomeOpenPoint onOpen;
  final ValueChanged<int> onSelect;

  @override
  State<HomePairedChart> createState() => _HomePairedChartState();
}

class _HomePairedChartState extends State<HomePairedChart> {
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final chart = roles.chart;
    final points = model.points;
    final count = math.max(1, points.length);

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final height =
          constraints.maxHeight.isFinite ? constraints.maxHeight : 260.0;
      const axis = 52.0;
      const xAxis = 38.0;
      final plotWidth = math.max(1.0, width - axis);
      final plotHeight = math.max(1.0, height - xAxis);
      // Reservar media etiqueta en cada extremo antes de repartir los
      // centros. Correr sólo la última hacia adentro superpone dos toques.
      final captionWidth = math.max(30.0, plotWidth / count);
      final slot =
          count == 1 ? plotWidth : (plotWidth - captionWidth) / (count - 1);
      final origin = axis + (captionWidth - slot) / 2;
      final captionStep = (30 / slot).ceil();
      final gap = math.min(3.0, slot * .2);
      final pairBar = math.min(slot * .3, 30.0);
      final soloBar = math.min(slot * .42, 34.0);
      final years = points.isNotEmpty &&
          points.first.month.year != points.last.month.year &&
          points.first.unit == HomeChartUnit.month;
      final dimOthers =
          points.isNotEmpty && points.first.unit == HomeChartUnit.month;
      final axisStyle = theme.textTheme.bodySmall?.copyWith(
        fontSize: 12,
        color: roles.faintForeground,
        fontFeatures: homeTabular,
      );

      double barHeight(double value) =>
          value <= 0 ? 0 : math.max(2, plotHeight * (value / model.top));

      final children = <Widget>[
        // La cuadrícula: cuatro líneas finas y la base, más marcada.
        for (var k = 0; k <= 4; k++)
          Positioned(
            left: axis,
            right: 0,
            top: plotHeight * (1 - k / 4),
            child: Container(
              height: 1,
              color: k == 0 ? scheme.outlineVariant : roles.hairline,
            ),
          ),
        for (var k = 0; k <= 4; k++)
          Positioned(
            left: 0,
            width: axis - 4,
            top: plotHeight * (1 - k / 4) - 8,
            child: ExcludeSemantics(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(homeAxisMoney(model.top * k / 4), style: axisStyle),
              ),
            ),
          ),
      ];

      for (var i = 0; i < points.length; i++) {
        final point = points[i];
        final left = origin + slot * i;
        final highlighted = model.highlighted(point);
        final hovered = _hover == i;
        if (highlighted || hovered) {
          // El mes elegido, en su columna gris con borde; el que está bajo
          // el puntero, sólo en gris.
          final inset = math.max(1.0, (slot - pairBar * 2 - gap) / 2 - 6);
          children.add(Positioned(
            left: left + inset,
            width: slot - inset * 2,
            top: -6,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: highlighted
                    ? scheme.surfaceContainerLow
                    : scheme.onSurfaceVariant.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(9),
                border: highlighted
                    ? Border.all(color: scheme.outlineVariant)
                    : null,
              ),
            ),
          ));
        }
        // Con un mes elegido, los demás bajan un poco el tono.
        final dim = dimOthers && !highlighted && !hovered;
        final name = point.name(today: model.today);
        Widget bar({
          required bool income,
          required double value,
          required double barWidth,
          required double barLeft,
        }) {
          final h = barHeight(value);
          return Positioned(
            left: barLeft,
            width: barWidth,
            top: 0,
            height: plotHeight,
            child: Semantics(
              button: true,
              label:
                  '$name, ${income ? model.labels.income : model.labels.expense} ${homeMoney(value)}',
              excludeSemantics: true,
              onTap: () => widget.onOpen(i, income),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onOpen(i, income),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      height: h,
                      width: barWidth,
                      child: h == 0
                          ? null
                          : HomeBar(
                              top: (income ? chart.sales : chart.spend)
                                  .withValues(alpha: dim ? 0.82 : 1),
                              deep: (income ? chart.salesDeep : chart.spendDeep)
                                  .withValues(alpha: dim ? 0.82 : 1),
                              running: point.running,
                              // Ventas con la punta redonda y gastos casi
                              // rectos: se distinguen también sin color.
                              radius: income
                                  ? BorderRadius.vertical(
                                      top: Radius.circular(
                                          math.min(8, barWidth / 2)),
                                    )
                                  : const BorderRadius.vertical(
                                      top: Radius.circular(2),
                                    ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        if (point.expense == null) {
          children.add(bar(
            income: true,
            value: point.income,
            barWidth: soloBar,
            barLeft: left + (slot - soloBar) / 2,
          ));
        } else {
          final half = slot / 2;
          children
            ..add(bar(
              income: true,
              value: point.income,
              barWidth: pairBar,
              barLeft: left + half - pairBar - gap / 2,
            ))
            ..add(bar(
              income: false,
              value: point.expense!,
              barWidth: pairBar,
              barLeft: left + half + gap / 2,
            ));
        }

        if (i % captionStep == 0) {
          final chosen =
              model.chosen(point) && point.unit == HomeChartUnit.month;
          children.add(Positioned(
            left: axis + slot * i,
            width: captionWidth,
            top: plotHeight,
            height: xAxis,
            child: Semantics(
              button: true,
              selected: model.chosen(point),
              label: 'Mostrar cifras de ${homeMonthLong(point.month)}',
              excludeSemantics: true,
              onTap: () => widget.onSelect(i),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onSelect(i),
                  child: FittedBox(
                    alignment: Alignment.topCenter,
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 8),
                        Text(
                          point.label,
                          maxLines: 1,
                          overflow: TextOverflow.visible,
                          softWrap: false,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                            fontWeight:
                                chosen ? FontWeight.w700 : FontWeight.w500,
                            color: chosen
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                            fontFeatures: homeTabular,
                          ),
                        ),
                        // Primera etiqueta visible de cada año.
                        if (years &&
                            (i == 0 ||
                                point.month.year !=
                                    points[i - captionStep].month.year))
                          Text(
                            '${point.month.year}',
                            maxLines: 1,
                            softWrap: false,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 10.5,
                              height: 1.2,
                              color: roles.faintForeground,
                              fontFeatures: homeTabular,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ));
        }

        // La zona que despierta la ayuda: toda la columna.
        children.add(Positioned(
          left: left,
          width: slot,
          top: 0,
          height: plotHeight,
          child: IgnorePointer(
            ignoring: false,
            child: MouseRegion(
              opaque: false,
              hitTestBehavior: HitTestBehavior.translucent,
              onEnter: (_) => setState(() => _hover = i),
              onExit: (_) {
                if (_hover == i) setState(() => _hover = null);
              },
            ),
          ),
        ));
      }

      final hover = _hover;
      if (hover != null && hover < points.length) {
        const tipWidth = 236.0;
        final slotLeft = origin + slot * hover;
        final right = slotLeft + slot + 6;
        final tipLeft = right + tipWidth < width
            ? right
            : math.max(0.0, slotLeft - tipWidth - 6);
        children.add(Positioned(
          left: tipLeft,
          top: -6,
          width: tipWidth,
          child: IgnorePointer(
            child: _ChartTip(point: points[hover], model: model),
          ),
        ));
      }

      return Stack(clipBehavior: Clip.none, children: children);
    });
  }
}

class _ChartTip extends StatelessWidget {
  const _ChartTip({required this.point, required this.model});

  final HomeMoneyPoint point;
  final HomeChartModel model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final chart = roles.chart;
    final expense = point.expense;
    final result = expense == null ? null : point.income - expense;
    Widget line(String label, String value, {Widget? swatch, Color? color}) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            if (swatch != null) ...[swatch, const SizedBox(width: 6)],
            Expanded(
              child: Text(label,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 13)),
            ),
            Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color ?? scheme.onSurface,
                fontFeatures: homeTabular,
              ),
            ),
          ],
        ),
      );
    }

    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
          boxShadow: [
            BoxShadow(
              color: roles.shadow.withValues(alpha: 0.16),
              blurRadius: 24,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    point.name(today: model.today),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (point.running) const HomeTag('En curso'),
              ],
            ),
            line(
              model.labels.income,
              homeMoney(point.income),
              swatch: HomeSwatch(color: chart.sales, round: true, size: 9),
            ),
            if (expense != null)
              line(
                model.labels.expense,
                homeMoney(expense),
                swatch: HomeSwatch(color: chart.spend, size: 9),
              ),
            if (result != null)
              line(
                model.labels.result,
                homeSigned(result),
                color: result < 0
                    ? roles.danger.accent
                    : result > 0
                        ? scheme.primary
                        : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0.5), Offset(math.min(x + 3.5, size.width), 0.5),
          paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Teléfono: ventas hacia arriba y gastos hacia abajo, una sola columna por
/// fecha y el nombre al medio (dueño, 2026-12-18: «gráfico espejado»). Con más
/// de doce columnas, el gráfico corre de lado y parte en la última.
class HomeMirrorChart extends StatefulWidget {
  const HomeMirrorChart({
    super.key,
    required this.model,
    required this.half,
    required this.onOpen,
    required this.onSelect,
  });

  final HomeChartModel model;

  /// El alto de cada mitad.
  final double half;
  final HomeOpenPoint onOpen;
  final ValueChanged<int> onSelect;

  @override
  State<HomeMirrorChart> createState() => _HomeMirrorChartState();
}

class _HomeMirrorChartState extends State<HomeMirrorChart> {
  final ScrollController _scroll = ScrollController();
  int? _tracking;

  static const _rail = 34.0;
  static const _minColumn = 48.0;

  @override
  void initState() {
    super.initState();
    _jumpToEnd();
  }

  @override
  void didUpdateWidget(covariant HomeMirrorChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model.points.length != widget.model.points.length) {
      _jumpToEnd();
    }
  }

  void _jumpToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _track(Offset local, double column) {
    final count = widget.model.points.length;
    final index = (local.dx / column).floor().clamp(0, count - 1);
    if (index == _tracking) return;
    setState(() => _tracking = index);
    widget.onSelect(index);
  }

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final chart = roles.chart;
    final half = widget.half;
    final points = model.points;
    final hasExpense = model.hasExpense;
    final lower = hasExpense ? half : 0.0;
    final total = half + _rail + lower;
    final dense = points.length >= 10;

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final axis = width < 390 ? 31.0 : 36.0;
      final available = width - axis;
      final many = points.length > 12;
      final column =
          many ? _minColumn : available / math.max(1, points.length);
      final plotWidth = column * points.length;
      final axisStyle = theme.textTheme.bodySmall?.copyWith(
        fontSize: width < 390 ? 10 : 11,
        color: roles.faintForeground,
        fontFeatures: homeTabular,
      );

      double barHeight(double value) =>
          value <= 0 ? 0 : math.max(2, half * (value / model.top));

      Widget scaleLine(double top) => Positioned(
            left: axis,
            right: 0,
            top: top,
            child: CustomPaint(
              size: Size(available, 1),
              painter: _DashPainter(color: roles.hairline),
            ),
          );
      Widget scaleLabel(double center, String text) => Positioned(
            left: 0,
            width: axis + 20,
            top: center - 7,
            child: ExcludeSemantics(
              child: Text(text, maxLines: 1, softWrap: false, style: axisStyle),
            ),
          );

      final scale = <Widget>[
        scaleLine(0),
        scaleLabel(0, homeAxisMoney(model.top)),
        scaleLine(half / 2),
        scaleLabel(half / 2, homeAxisMoney(model.top / 2)),
        Positioned(
          left: axis,
          right: 0,
          top: half,
          child: Container(height: 1, color: scheme.outlineVariant),
        ),
        Positioned(
          left: axis,
          right: 0,
          top: half + _rail - 1,
          child: Container(height: 1, color: scheme.outlineVariant),
        ),
        scaleLabel(half + _rail / 2, r'$0'),
        if (hasExpense) ...[
          scaleLine(half + _rail + half / 2),
          scaleLabel(half + _rail + half / 2, homeAxisMoney(model.top / 2)),
          scaleLine(total - 1),
          scaleLabel(total - 1, homeAxisMoney(model.top)),
        ],
      ];

      final columns = <Widget>[];
      for (var i = 0; i < points.length; i++) {
        final point = points[i];
        final selected = model.highlighted(point) || _tracking == i;
        final chosen =
            (model.chosen(point) && point.unit == HomeChartUnit.month) ||
                _tracking == i;
        final barWidth = math.min(23.0, column * 0.51);
        final name = point.name(today: model.today);
        final up = barHeight(point.income);
        final down = barHeight(point.expense ?? 0);
        columns.add(SizedBox(
          width: column,
          height: total,
          child: Stack(
            children: [
              if (selected)
                Positioned.fill(
                  left: 2,
                  right: 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: half,
                child: Semantics(
                  button: true,
                  label:
                      '$name, ${model.labels.income} ${homeMoney(point.income)}',
                  excludeSemantics: true,
                  onTap: () => widget.onOpen(i, true),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onOpen(i, true),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(
                        width: barWidth,
                        height: up,
                        child: up == 0
                            ? null
                            : HomeBar(
                                top: chart.sales,
                                deep: chart.salesDeep,
                                running: point.running,
                                radius: const BorderRadius.vertical(
                                  top: Radius.circular(5),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: half,
                height: _rail,
                child: Semantics(
                  button: true,
                  selected: model.chosen(point),
                  label: 'Mostrar cifras de ${homeMonthLong(point.month)}',
                  excludeSemantics: true,
                  onTap: () => widget.onSelect(i),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => widget.onSelect(i),
                    child: Center(
                      child: Text(
                        point.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: dense
                              ? (width * 0.029).clamp(10.0, 13.0)
                              : (width * 0.0334).clamp(12.0, 14.0),
                          letterSpacing: -0.4,
                          fontWeight:
                              chosen ? FontWeight.w700 : FontWeight.w500,
                          color: chosen
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          decoration:
                              chosen ? TextDecoration.underline : null,
                          decorationColor: scheme.primary,
                          fontFeatures: homeTabular,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (hasExpense)
                Positioned(
                  left: 0,
                  right: 0,
                  top: half + _rail,
                  height: half,
                  child: Semantics(
                    button: true,
                    label:
                        '$name, ${model.labels.expense} ${homeMoney(point.expense ?? 0)}',
                    excludeSemantics: true,
                    onTap: () => widget.onOpen(i, false),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onOpen(i, false),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: barWidth,
                          height: down,
                          child: down == 0
                              ? null
                              : HomeBar(
                                  top: chart.spend,
                                  deep: chart.spendDeep,
                                  running: point.running,
                                  downward: true,
                                  radius: const BorderRadius.vertical(
                                    bottom: Radius.circular(3),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ));
      }

      Widget plot = SizedBox(
        width: plotWidth,
        height: total,
        child: Row(children: columns),
      );
      if (!many) {
        // Arrastrar de lado recorre los meses; el dedo que sube o baja sigue
        // moviendo la página.
        plot = RawGestureDetector(
          gestures: {
            HorizontalDragGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                    HorizontalDragGestureRecognizer>(
              () => HorizontalDragGestureRecognizer(),
              (recognizer) {
                recognizer.onStart = (details) {
                  _track(details.localPosition, column);
                };
                recognizer.onUpdate = (details) {
                  _track(details.localPosition, column);
                };
                recognizer.onEnd = (_) {
                  setState(() => _tracking = null);
                };
                recognizer.onCancel = () {
                  setState(() => _tracking = null);
                };
              },
            ),
          },
          child: plot,
        );
      } else {
        plot = SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: plot,
        );
      }

      return SizedBox(
        height: total,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ...scale,
            Positioned(
              left: axis,
              right: 0,
              top: 0,
              bottom: 0,
              child: Semantics(
                container: true,
                label: '${model.labels.title}, ${points.length} columnas',
                child: plot,
              ),
            ),
          ],
        ),
      );
    });
  }
}
