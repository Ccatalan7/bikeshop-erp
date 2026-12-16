import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/ai_assistant_answer_blocks.dart';

/// Un gráfico dentro de la respuesta del asistente (dueño, 2026-12-16: «puede
/// presentar gráficos interactivos»). Una idea por gráfico: barras de una
/// cosa, o dos cosas lado a lado, o dos líneas.
///
/// Se lee quieto —arriba va siempre el dato elegido— y se recorre con el dedo,
/// con el mouse o con las flechas. Parte en lo que contesta la pregunta: la
/// barra más alta, o el último punto que tienen las dos líneas.
class AIAssistantChartView extends StatefulWidget {
  const AIAssistantChartView({super.key, required this.chart});

  final AIAssistantAnswerChart chart;

  @override
  State<AIAssistantChartView> createState() => _AIAssistantChartViewState();
}

class _AIAssistantChartViewState extends State<AIAssistantChartView> {
  static const double _plotHeight = 148;

  late int _selected = _start(widget.chart);
  bool _focused = false;

  @override
  void didUpdateWidget(AIAssistantChartView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chart.labels.length != widget.chart.labels.length) {
      _selected = _start(widget.chart);
    }
  }

  static int _start(AIAssistantAnswerChart chart) {
    if (chart.series.length > 1) {
      for (var at = chart.labels.length - 1; at >= 0; at -= 1) {
        if (chart.series.every((one) => one.values[at] != null)) return at;
      }
    }
    final values = chart.series.first.values;
    var best = 0;
    for (final (at, value) in values.indexed) {
      final top = values[best];
      if (value != null && (top == null || value > top)) best = at;
    }
    return best;
  }

  void _select(int index) {
    final next = index.clamp(0, widget.chart.labels.length - 1);
    if (next != _selected) setState(() => _selected = next);
  }

  void _selectAt(double x, double width) =>
      _select((x / width * widget.chart.labels.length).floor());

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final move = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (move == 0) return KeyEventResult.ignored;
    _select(_selected + move);
    return KeyEventResult.handled;
  }

  String _label(int index) {
    final label = widget.chart.labels[index];
    final numbered = int.tryParse(label) != null;
    return switch (widget.chart.step) {
      'semana' when !numbered => 'Semana del $label',
      final String step when numbered && step.isNotEmpty =>
        '${step[0].toUpperCase()}${step.substring(1)} $label',
      _ => label,
    };
  }

  String _spoken(int index) {
    final chart = widget.chart;
    return <String>[
      _label(index),
      for (final one in chart.series)
        if (one.values[index] case final value?)
          chart.series.length > 1
              ? '${one.name}, ${chartAmount(value, chart.unit)}'
              : chartAmount(value, chart.unit),
    ].join(': ');
  }

  @override
  Widget build(BuildContext context) {
    final chart = widget.chart;
    final look = _ChartLook.of(context);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final last = chart.labels.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(chart.title, style: look.title),
        ),
        const SizedBox(height: 10),
        _Readout(
          look: look,
          chart: chart,
          label: _label(_selected),
          selected: _selected,
        ),
        const SizedBox(height: 14),
        Semantics(
          label: chart.title,
          value: _spoken(_selected),
          increasedValue: _selected < last ? _spoken(_selected + 1) : null,
          decreasedValue: _selected > 0 ? _spoken(_selected - 1) : null,
          onIncrease: _selected < last ? () => _select(_selected + 1) : null,
          onDecrease: _selected > 0 ? () => _select(_selected - 1) : null,
          child: Focus(
            onKeyEvent: _onKey,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final scale = _Scale.of(chart);
                final gutter = look.gutter(context, scale, chart.unit);
                final width = constraints.maxWidth - gutter;
                return MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onHover: (event) => _selectAt(event.localPosition.dx, width),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) =>
                        _selectAt(details.localPosition.dx, width),
                    onHorizontalDragUpdate: (details) =>
                        _selectAt(details.localPosition.dx, width),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: still ? 1 : 0, end: 1),
                      duration: still
                          ? Duration.zero
                          : const Duration(milliseconds: 420),
                      curve: Curves.easeOutCubic,
                      builder: (context, grown, _) => CustomPaint(
                        size: Size(constraints.maxWidth, _plotHeight + 24),
                        painter: _ChartPainter(
                          chart: chart,
                          look: look,
                          scale: scale,
                          plotWidth: width,
                          plotHeight: _plotHeight,
                          selected: _selected,
                          grown: grown,
                          focused: _focused,
                          scaler: MediaQuery.textScalerOf(context),
                          direction: Directionality.of(context),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// «$1.201.700», «12 %», «1,5 kg».
String chartAmount(double value, String unit) {
  final whole = value == value.roundToDouble();
  final fixed = value.abs().toStringAsFixed(whole ? 0 : 1).split('.');
  final digits = fixed.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  final text = '${value < 0 ? '−' : ''}${unit == r'$' ? r'$' : ''}$digits'
      '${fixed.length > 1 ? ',${fixed.last}' : ''}';
  return unit.isEmpty || unit == r'$' ? text : '$text $unit';
}

/// La cifra corta del eje: «$250 mil», «$1,5 M».
String chartTick(double value, String unit) {
  String short(double amount) => amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(1).replaceAll('.', ',');
  final size = value.abs();
  final sign = unit == r'$' ? r'$' : '';
  if (size >= 1000000) return '$sign${short(value / 1000000)} M';
  if (size >= 10000) return '$sign${short(value / 1000)} mil';
  return chartAmount(value, unit);
}

/// Hasta dónde llega el eje: números redondos, y siempre desde el cero.
class _Scale {
  const _Scale(this.low, this.high, this.step);

  factory _Scale.of(AIAssistantAnswerChart chart) {
    final values = <double>[
      0,
      for (final one in chart.series) ...one.values.nonNulls,
    ];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    final span = high - low == 0 ? 1.0 : high - low;
    // De dos a cuatro tramos redondos: gana el que deja menos aire arriba y,
    // si empatan, el de menos líneas.
    _Scale? best;
    for (final parts in const <int>[2, 3, 4]) {
      final rough = span / parts;
      final power =
          math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
      final step = <double>[1, 2, 2.5, 5, 10]
              .firstWhere((nice) => nice * power >= rough - power * 1e-9) *
          power;
      final one = _Scale(
        (low / step).floorToDouble() * step,
        (high / step).ceilToDouble() * step,
        step,
      );
      if (best == null || one.high - one.low < best.high - best.low) best = one;
    }
    return best!;
  }

  final double low;
  final double high;
  final double step;

  double at(double value, double height) =>
      height - (value - low) / (high - low) * height;

  Iterable<double> get ticks sync* {
    for (var value = low; value <= high + step / 2; value += step) {
      yield value;
    }
  }
}

class _ChartLook {
  const _ChartLook({
    required this.title,
    required this.value,
    required this.quiet,
    required this.tick,
    required this.line,
    required this.axis,
    required this.first,
    required this.firstRest,
    required this.second,
    required this.secondRest,
    required this.surface,
  });

  factory _ChartLook.of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final base = DefaultTextStyle.of(context)
        .style
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Color over(Color color, double amount) =>
        Color.lerp(scheme.surface, color, amount)!;
    return _ChartLook(
      title: base.copyWith(
        fontSize: 14.4,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.15,
        color: scheme.onSurface,
      ),
      value: base.copyWith(
        fontSize: 17,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: scheme.onSurface,
      ),
      quiet: base.copyWith(
        fontSize: 12.6,
        height: 1.3,
        color: scheme.onSurfaceVariant,
      ),
      tick: base.copyWith(
        fontSize: 11.4,
        height: 1.2,
        color: scheme.onSurfaceVariant,
      ),
      line: VinabikeThemeRoles.of(context).hairline,
      axis: scheme.outlineVariant,
      first: scheme.primary,
      firstRest: over(scheme.primary, dark ? 0.46 : 0.36),
      second: over(scheme.onSurface, dark ? 0.62 : 0.55),
      secondRest: over(scheme.onSurface, dark ? 0.34 : 0.26),
      surface: scheme.surface,
    );
  }

  final TextStyle title;
  final TextStyle value;
  final TextStyle quiet;
  final TextStyle tick;
  final Color line;
  final Color axis;
  final Color first;
  final Color firstRest;
  final Color second;
  final Color secondRest;
  final Color surface;

  Color of(int series, {required bool strong}) => series == 0
      ? (strong ? first : firstRest)
      : (strong ? second : secondRest);

  /// Lo que ocupan las cifras del eje, a la derecha del dibujo.
  double gutter(BuildContext context, _Scale scale, String unit) {
    var widest = 0.0;
    for (final value in scale.ticks) {
      final painter = TextPainter(
        text: TextSpan(text: chartTick(value, unit), style: tick),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest.ceilToDouble() + 8;
  }
}

/// El dato elegido, siempre a la vista: no hace falta tocar nada para leerlo.
class _Readout extends StatelessWidget {
  const _Readout({
    required this.look,
    required this.chart,
    required this.label,
    required this.selected,
  });

  final _ChartLook look;
  final AIAssistantAnswerChart chart;
  final String label;
  final int selected;

  @override
  Widget build(BuildContext context) {
    String amount(AIAssistantChartSeries one) {
      final value = one.values[selected];
      return value == null ? '—' : chartAmount(value, chart.unit);
    }

    if (chart.series.length == 1) {
      return ExcludeSemantics(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: <Widget>[
            Text(amount(chart.series.single), style: look.value),
            Text(label, style: look.quiet),
          ],
        ),
      );
    }
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: look.quiet),
          const SizedBox(height: 5),
          Wrap(
            spacing: 22,
            runSpacing: 8,
            children: <Widget>[
              for (final (index, one) in chart.series.indexed)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          width: 14,
                          height: chart.lines ? 3 : 9,
                          decoration: BoxDecoration(
                            color: look.of(index, strong: true),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(one.name, style: look.quiet),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(amount(one), style: look.value),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter({
    required this.chart,
    required this.look,
    required this.scale,
    required this.plotWidth,
    required this.plotHeight,
    required this.selected,
    required this.grown,
    required this.focused,
    required this.scaler,
    required this.direction,
  });

  final AIAssistantAnswerChart chart;
  final _ChartLook look;
  final _Scale scale;
  final double plotWidth;
  final double plotHeight;
  final int selected;
  final double grown;
  final bool focused;
  final TextScaler scaler;
  final TextDirection direction;

  double get _slot => plotWidth / chart.labels.length;

  @override
  void paint(Canvas canvas, Size size) {
    for (final value in scale.ticks) {
      final y = scale.at(value, plotHeight).roundToDouble() + 0.5;
      canvas.drawLine(
        Offset(0, y),
        Offset(plotWidth, y),
        Paint()
          ..color = value == 0 ? look.axis : look.line
          ..strokeWidth = 1,
      );
      final tick = _text(chartTick(value, chart.unit));
      tick.paint(
        canvas,
        Offset(size.width - tick.width, y - tick.height / 2),
      );
      tick.dispose();
    }
    if (chart.lines) {
      _paintLines(canvas);
    } else {
      _paintBars(canvas);
    }
    _paintLabels(canvas);
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            _slot * selected,
            -3,
            _slot,
            plotHeight + 3,
          ).inflate(1),
          const Radius.circular(6),
        ),
        Paint()
          ..color = look.first
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  void _paintBars(Canvas canvas) {
    final count = chart.series.length;
    // Barras delgadas con aire entre ellas; las de un mismo día, juntas.
    final group = math.min(_slot * 0.78, count * 30.0);
    final width = (group - (count - 1) * 2) / count;
    final zero = scale.at(0, plotHeight);
    for (var at = 0; at < chart.labels.length; at += 1) {
      for (final (index, one) in chart.series.indexed) {
        final value = one.values[at];
        if (value == null || value == 0) continue;
        final left = _slot * at + (_slot - group) / 2 + index * (width + 2);
        final top = zero + (scale.at(value, plotHeight) - zero) * grown;
        final radius = Radius.circular(math.min(4, width / 2));
        canvas.drawRRect(
          value > 0
              ? RRect.fromLTRBAndCorners(left, top, left + width, zero,
                  topLeft: radius, topRight: radius)
              : RRect.fromLTRBAndCorners(left, zero, left + width, top,
                  bottomLeft: radius, bottomRight: radius),
          Paint()..color = look.of(index, strong: at == selected),
        );
      }
    }
  }

  void _paintLines(Canvas canvas) {
    final x = _slot * selected + _slot / 2;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, plotHeight),
      Paint()
        ..color = look.axis
        ..strokeWidth = 1,
    );
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, -8, plotWidth * grown, plotHeight + 16));
    // La primera es de la que se pregunta: va encima.
    for (var index = chart.series.length - 1; index >= 0; index -= 1) {
      final values = chart.series[index].values;
      final path = Path();
      var open = false;
      for (final (at, value) in values.indexed) {
        if (value == null) {
          open = false;
          continue;
        }
        final point = Offset(
          _slot * at + _slot / 2,
          scale.at(value, plotHeight),
        );
        open
            ? path.lineTo(point.dx, point.dy)
            : path.moveTo(point.dx, point.dy);
        open = true;
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = look.of(index, strong: true)
          ..style = PaintingStyle.stroke
          ..strokeWidth = index == 0 ? 2.5 : 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      final value = values[selected];
      if (value == null) continue;
      final point = Offset(x, scale.at(value, plotHeight));
      canvas
        ..drawCircle(point, 6.5, Paint()..color = look.surface)
        ..drawCircle(point, 4.5, Paint()..color = look.of(index, strong: true));
    }
    canvas.restore();
  }

  /// Las etiquetas a pasos iguales, contadas desde la última: la más nueva
  /// siempre lleva la suya y ninguna queda encima de otra.
  void _paintLabels(Canvas canvas) {
    final texts = <TextPainter>[for (final one in chart.labels) _text(one)];
    final widest = texts.fold(0.0, (most, one) => math.max(most, one.width));
    final every = math.max(1, ((widest + 12) / _slot).ceil());
    for (var at = texts.length - 1; at >= 0; at -= every) {
      final text = texts[at];
      final left = (_slot * at + _slot / 2 - text.width / 2)
          .clamp(0.0, math.max(0.0, plotWidth - text.width))
          .toDouble();
      text.paint(canvas, Offset(left, plotHeight + 8));
    }
    for (final one in texts) {
      one.dispose();
    }
  }

  TextPainter _text(String text) => TextPainter(
        text: TextSpan(text: text, style: look.tick),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.chart != chart ||
      old.selected != selected ||
      old.grown != grown ||
      old.focused != focused ||
      old.plotWidth != plotWidth ||
      old.scaler != scaler ||
      old.look.first != look.first ||
      old.look.surface != look.surface;
}
