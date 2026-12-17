import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/assistant_figures.dart';
import 'assistant_drawing_look.dart';

/// Un valor, o varios, por fecha u hora: barras o líneas.
@immutable
class AssistantPlot {
  const AssistantPlot({
    required this.labels,
    required this.series,
    required this.unit,
    this.lines = false,
    this.stacked = false,
    this.before,
    this.partial = const <bool>[],
  });

  /// Cortas: van bajo el dibujo.
  final List<String> labels;

  /// Una o más, la protagonista primero, con un valor (o ninguno) por etiqueta.
  final List<AssistantPlotSeries> series;
  final String unit;
  final bool lines;

  /// Las series son partes de lo mismo: una sobre otra. Si no, lado a lado.
  final bool stacked;

  /// Con barras, dónde llegaba cada una en el período anterior.
  final List<double?>? before;

  /// Lo que todavía va a medias.
  final List<bool> partial;

  int get length => labels.length;
  bool isPartial(int at) => at < partial.length && partial[at];

  AssistantDrawingScale get scale => AssistantDrawingScale.of(<double>[
        if (stacked)
          for (var at = 0; at < length; at++)
            series.fold<double>(
              0,
              (sum, one) => sum + math.max(one.values[at] ?? 0, 0),
            )
        else
          for (final one in series) ...one.values.nonNulls,
        ...?before?.nonNulls,
      ]);
}

@immutable
class AssistantPlotSeries {
  const AssistantPlotSeries({required this.name, required this.values});

  final String name;
  final List<double?> values;
}

/// El dibujo. Se recorre con el dedo, el mouse o las flechas, y se abre con un
/// toque, un clic o Intro. Lo elegido lo lleva quien lo usa, porque arriba se
/// lee su cifra y abajo lo que hay adentro.
class AssistantPlotView extends StatefulWidget {
  const AssistantPlotView({
    super.key,
    required this.plot,
    required this.selected,
    required this.onSelect,
    required this.semanticLabel,
    required this.spoken,
    this.onOpen,
    this.onClose,
    this.openAt,
    this.below,
  });

  final AssistantPlot plot;
  final int selected;

  /// Nulo cuando el mouse se va: vuelve a lo que estaba elegido.
  final ValueChanged<int?> onSelect;
  final String semanticLabel;
  final String Function(int at) spoken;

  /// Abre una; nulo si no hay nada detrás.
  final ValueChanged<int>? onOpen;
  final VoidCallback? onClose;

  /// La que está abierta, aunque el mouse esté mirando otra.
  final int? openAt;

  /// Lo que va pegado abajo, con el centro de la barra abierta.
  final Widget Function(double caret)? below;

  static const double height = 148;

  @override
  State<AssistantPlotView> createState() => _AssistantPlotViewState();
}

class _AssistantPlotViewState extends State<AssistantPlotView> {
  bool _focused = false;

  /// La última que se eligió: dos flechas antes del siguiente cuadro son dos
  /// pasos, no uno.
  late int _last = widget.selected;

  @override
  void didUpdateWidget(AssistantPlotView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _last = widget.selected;
  }

  void _step(int by) {
    _last = (_last + by).clamp(0, widget.plot.length - 1);
    widget.onSelect(_last);
  }

  int _at(double x, double slot) =>
      (x / slot).floor().clamp(0, widget.plot.length - 1);

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _step(-1);
      case LogicalKeyboardKey.arrowRight:
        _step(1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.space
          when widget.onOpen != null:
        widget.onOpen!(_last);
      case LogicalKeyboardKey.escape when widget.openAt != null:
        widget.onClose?.call();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final plot = widget.plot;
    final look = AssistantDrawingLook.of(context);
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final last = plot.length - 1;
    final selected = widget.selected;
    final open = widget.onOpen;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = plot.scale;
        final gutter = _gutter(context, look, scale, plot.unit);
        final width = math.max(constraints.maxWidth - gutter, 1.0);
        final slot = width / plot.length;
        final drawing = Semantics(
          container: true,
          label: widget.semanticLabel,
          value: widget.spoken(selected),
          increasedValue: selected < last ? widget.spoken(selected + 1) : null,
          decreasedValue: selected > 0 ? widget.spoken(selected - 1) : null,
          onIncrease:
              selected < last ? () => widget.onSelect(selected + 1) : null,
          onDecrease: selected > 0 ? () => widget.onSelect(selected - 1) : null,
          button: open != null,
          expanded: open == null ? null : widget.openAt == widget.selected,
          onTap: open == null ? null : () => open(selected),
          child: Focus(
            onKeyEvent: _onKey,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: MouseRegion(
              cursor:
                  open == null ? MouseCursor.defer : SystemMouseCursors.click,
              onHover: (event) =>
                  widget.onSelect(_at(event.localPosition.dx, slot)),
              onExit: (_) => widget.onSelect(null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (details) {
                  final at = _at(details.localPosition.dx, slot);
                  widget.onSelect(at);
                  open?.call(at);
                },
                onHorizontalDragUpdate: (details) =>
                    widget.onSelect(_at(details.localPosition.dx, slot)),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: still ? 1 : 0, end: 1),
                  duration:
                      still ? Duration.zero : const Duration(milliseconds: 420),
                  curve: Curves.easeOutCubic,
                  builder: (context, grown, _) => CustomPaint(
                    size: Size(
                      constraints.maxWidth,
                      AssistantPlotView.height + 30,
                    ),
                    painter: _PlotPainter(
                      plot: plot,
                      look: look,
                      scale: scale,
                      width: width,
                      selected: selected,
                      grown: grown,
                      focused: _focused,
                      scaler: MediaQuery.textScalerOf(context),
                      direction: Directionality.of(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final below =
            widget.below?.call(slot * (widget.openAt ?? selected) + slot / 2);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[drawing, if (below != null) below],
        );
      },
    );
  }

  /// Lo que ocupan las cifras del eje, a la derecha.
  static double _gutter(
    BuildContext context,
    AssistantDrawingLook look,
    AssistantDrawingScale scale,
    String unit,
  ) {
    var widest = 0.0;
    for (final value in scale.ticks) {
      final text = TextPainter(
        text: TextSpan(text: cutTick(value, unit), style: look.tick),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, text.width);
      text.dispose();
    }
    return widest.ceilToDouble() + 9;
  }
}

class _PlotPainter extends CustomPainter {
  const _PlotPainter({
    required this.plot,
    required this.look,
    required this.scale,
    required this.width,
    required this.selected,
    required this.grown,
    required this.focused,
    required this.scaler,
    required this.direction,
  });

  final AssistantPlot plot;
  final AssistantDrawingLook look;
  final AssistantDrawingScale scale;
  final double width;
  final int selected;
  final double grown;
  final bool focused;
  final TextScaler scaler;
  final TextDirection direction;

  static const double _top = 6;
  static const double _height = AssistantPlotView.height;

  double get _slot => width / plot.length;
  double _y(double value) => _top + scale.at(value, _height);

  @override
  void paint(Canvas canvas, Size size) {
    for (final value in scale.ticks) {
      final y = _y(value).roundToDouble() + 0.5;
      canvas.drawLine(
        Offset(0, y),
        Offset(width, y),
        Paint()
          ..color = value == 0 ? look.axis : look.line
          ..strokeWidth = 1,
      );
      final tick = _text(cutTick(value, plot.unit), look.tick);
      tick
        ..paint(canvas, Offset(size.width - tick.width, y - tick.height / 2))
        ..dispose();
    }
    if (plot.lines) {
      _paintLines(canvas);
    } else if (plot.stacked) {
      _paintStacks(canvas);
    } else {
      _paintBars(canvas);
    }
    _paintBefore(canvas);
    _paintLabels(canvas);
    if (focused) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(_slot * selected, _top - 4, _slot, _height + 4)
              .inflate(1),
          const Radius.circular(6),
        ),
        Paint()
          ..color = look.strong
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  void _paintBars(Canvas canvas) {
    final count = plot.series.length;
    // Barras con aire entre ellas; las de una misma fecha, juntas.
    final group = math.min(_slot * (count > 1 ? 0.78 : 0.64), count * 32.0);
    final wide = math.max((group - (count - 1) * 2) / count, 1.0);
    final zero = _y(0);
    for (var at = 0; at < plot.length; at++) {
      for (final (index, one) in plot.series.indexed) {
        final value = one.values[at];
        if (value == null || value == 0) continue;
        final left = _slot * at + (_slot - group) / 2 + index * (wide + 2);
        final top = zero + (_y(value) - zero) * grown;
        _bar(
          canvas,
          Rect.fromLTRB(
            left,
            math.min(zero, top),
            left + wide,
            math.max(zero, top),
          ),
          color: count > 1
              ? Color.lerp(
                  look.surface,
                  look.series(index),
                  at == selected ? 1 : 0.5,
                )!
              : look.bar(negative: value < 0, selected: at == selected),
          down: value < 0,
          partial: plot.isPartial(at),
        );
      }
    }
  }

  void _paintStacks(Canvas canvas) {
    final wide = math.min(_slot * 0.64, 32.0);
    final left = _slot * selected;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left + 1, _top - 4, _slot - 2, _height + 4),
        const Radius.circular(6),
      ),
      Paint()..color = look.panel,
    );
    for (var at = 0; at < plot.length; at++) {
      var bottom = _y(0);
      final x = _slot * at + (_slot - wide) / 2;
      final filled = <(int, double)>[
        for (final (index, one) in plot.series.indexed)
          if (one.values[at] case final value? when value > 0) (index, value),
      ];
      for (final (order, (index, value)) in filled.indexed) {
        final tall = (_y(0) - _y(value)) * grown;
        final rect = Rect.fromLTRB(x, bottom - tall, x + wide, bottom);
        bottom -= tall;
        _bar(
          canvas,
          // Un pelo de aire entre una parte y la otra.
          Rect.fromLTRB(
            rect.left,
            rect.top,
            rect.right,
            order == 0 ? rect.bottom : rect.bottom - 1.5,
          ),
          color: look.series(index),
          square: order < filled.length - 1,
          partial: plot.isPartial(at),
        );
      }
    }
  }

  void _bar(
    Canvas canvas,
    Rect rect, {
    required Color color,
    bool down = false,
    bool partial = false,
    bool square = false,
  }) {
    if (rect.height <= 0) return;
    final radius = Radius.circular(
      square ? 0 : math.min(math.min(5, rect.width / 3), rect.height),
    );
    final shape = down
        ? RRect.fromRectAndCorners(rect,
            bottomLeft: radius, bottomRight: radius)
        : RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius);
    if (!partial) {
      canvas.drawRRect(shape, Paint()..color = color);
      return;
    }
    // Lo que va a medias se dibuja rayado.
    canvas
      ..save()
      ..clipRRect(shape);
    final stripes = Paint()
      ..color = color
      ..strokeWidth = 2.6;
    for (var x = rect.left - rect.height; x < rect.right + 6; x += 5.2) {
      canvas.drawLine(
        Offset(x, rect.bottom),
        Offset(x + rect.height, rect.top),
        stripes,
      );
    }
    canvas
      ..restore()
      ..drawRRect(
        shape.deflate(0.75),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
  }

  /// Hasta dónde había llegado antes, sobre cada barra.
  void _paintBefore(Canvas canvas) {
    final before = plot.before;
    if (before == null) return;
    final half = math.min(_slot * 0.42, 20.0);
    final paint = Paint()
      ..color = look.ink
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (final (at, value) in before.indexed) {
      if (value == null || value == 0) continue;
      final x = _slot * at + _slot / 2;
      canvas.drawLine(
        Offset(x - half, _y(value)),
        Offset(x + half, _y(value)),
        paint,
      );
    }
  }

  void _paintLines(Canvas canvas) {
    final x = _slot * selected + _slot / 2;
    canvas
      ..drawLine(
        Offset(x, _top - 4),
        Offset(x, _top + _height),
        Paint()
          ..color = look.axis
          ..strokeWidth = 1,
      )
      ..save()
      ..clipRect(Rect.fromLTWH(0, -8, width * grown, _height + 24));
    // La primera es de la que se habla: va encima.
    for (var index = plot.series.length - 1; index >= 0; index--) {
      final values = plot.series[index].values;
      final paint = Paint()
        ..color = look.series(index)
        ..style = PaintingStyle.stroke
        ..strokeWidth = index == 0 ? 3 : 2.2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      Offset? last;
      final path = Path();
      for (final (at, value) in values.indexed) {
        if (value == null) {
          last = null;
          continue;
        }
        final point = Offset(_slot * at + _slot / 2, _y(value));
        if (last == null) {
          path.moveTo(point.dx, point.dy);
        } else if (plot.isPartial(at)) {
          // El último tramo va a medias: todavía no es un dato cerrado.
          _dots(canvas, last, point, paint);
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
        last = point;
      }
      canvas.drawPath(path, paint);
      final value = values[selected];
      if (value == null) continue;
      final point = Offset(x, _y(value));
      canvas
        ..drawCircle(point, 7, Paint()..color = look.surface)
        ..drawCircle(point, 4.6, Paint()..color = look.series(index));
    }
    canvas.restore();
  }

  static void _dots(Canvas canvas, Offset from, Offset to, Paint paint) {
    final length = (to - from).distance;
    final step = paint.strokeWidth + 3.6;
    for (var at = step; at < length; at += step) {
      canvas.drawCircle(
        Offset.lerp(from, to, at / length)!,
        paint.strokeWidth / 2,
        Paint()..color = paint.color,
      );
    }
  }

  /// La elegida siempre lleva su etiqueta; las demás, a pasos iguales contados
  /// desde la última, y ninguna encima de otra.
  void _paintLabels(Canvas canvas) {
    final chosen = look.tick.copyWith(
      color: look.ink,
      fontWeight: FontWeight.w700,
    );
    final texts = <TextPainter>[
      for (final (at, label) in plot.labels.indexed)
        _text(label, at == selected ? chosen : look.tick),
    ];
    final widest = texts.fold(0.0, (most, one) => math.max(most, one.width));
    final every = math.max(1, ((widest + 9) / _slot).ceil());
    double left(int at) => (_slot * at + _slot / 2 - texts[at].width / 2)
        .clamp(0.0, math.max(0.0, width - texts[at].width))
        .toDouble();
    final from = left(selected) - 7;
    final to = left(selected) + texts[selected].width + 7;
    for (var at = texts.length - 1; at >= 0; at--) {
      final x = left(at);
      final regular = (texts.length - 1 - at) % every == 0;
      final clear = x + texts[at].width <= from || x >= to;
      if (at == selected || regular && clear) {
        texts[at].paint(canvas, Offset(x, _top + _height + 8));
      }
    }
    for (final one in texts) {
      one.dispose();
    }
  }

  TextPainter _text(String text, TextStyle style) => TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();

  @override
  bool shouldRepaint(_PlotPainter old) =>
      old.plot != plot ||
      old.selected != selected ||
      old.grown != grown ||
      old.focused != focused ||
      old.width != width ||
      old.scaler != scaler ||
      old.look.strong != look.strong ||
      old.look.surface != look.surface;
}

/// Un cuadro por cruce: qué día y a qué hora. Más oscuro es más.
class AssistantHeatMap extends StatefulWidget {
  const AssistantHeatMap({
    super.key,
    required this.columns,
    required this.rows,
    required this.values,
    required this.unit,
    required this.selected,
    required this.onSelect,
    required this.semanticLabel,
    required this.spoken,
    this.onOpen,
    this.onClose,
    this.openAt,
    this.below,
  });

  final List<String> columns;
  final List<String> rows;

  /// Por fila y después por columna.
  final List<List<double>> values;
  final String unit;

  /// Fila y columna.
  final (int, int) selected;
  final ValueChanged<(int, int)?> onSelect;
  final String semanticLabel;
  final String Function((int, int) at) spoken;
  final ValueChanged<(int, int)>? onOpen;
  final VoidCallback? onClose;
  final (int, int)? openAt;
  final Widget Function(double caret)? below;

  @override
  State<AssistantHeatMap> createState() => _AssistantHeatMapState();
}

class _AssistantHeatMapState extends State<AssistantHeatMap> {
  bool _focused = false;
  late (int, int) _last = widget.selected;

  @override
  void didUpdateWidget(AssistantHeatMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _last = widget.selected;
  }

  void _move(int down, int right) {
    _last = (
      (_last.$1 + down).clamp(0, widget.rows.length - 1),
      (_last.$2 + right).clamp(0, widget.columns.length - 1),
    );
    widget.onSelect(_last);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _move(0, -1);
      case LogicalKeyboardKey.arrowRight:
        _move(0, 1);
      case LogicalKeyboardKey.arrowUp:
        _move(-1, 0);
      case LogicalKeyboardKey.arrowDown:
        _move(1, 0);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.space
          when widget.onOpen != null:
        widget.onOpen!(_last);
      case LogicalKeyboardKey.escape when widget.openAt != null:
        widget.onClose?.call();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// El siguiente cuadro, leyendo de izquierda a derecha y de arriba abajo.
  (int, int)? _step(int by) {
    final across = widget.columns.length;
    final at = widget.selected.$1 * across + widget.selected.$2 + by;
    return at < 0 || at >= across * widget.rows.length
        ? null
        : (at ~/ across, at % across);
  }

  @override
  Widget build(BuildContext context) {
    final look = AssistantDrawingLook.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final open = widget.onOpen;
    final next = _step(1);
    final previous = _step(-1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final grid = _HeatGrid.measure(
          map: widget,
          look: look,
          width: constraints.maxWidth,
          scaler: scaler,
          direction: direction,
        );
        final drawing = Semantics(
          container: true,
          label: widget.semanticLabel,
          value: widget.spoken(widget.selected),
          increasedValue: next == null ? null : widget.spoken(next),
          decreasedValue: previous == null ? null : widget.spoken(previous),
          onIncrease: next == null ? null : () => widget.onSelect(next),
          onDecrease: previous == null ? null : () => widget.onSelect(previous),
          button: open != null,
          expanded: open == null ? null : widget.openAt == widget.selected,
          onTap: open == null ? null : () => open(widget.selected),
          child: Focus(
            onKeyEvent: _onKey,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: MouseRegion(
              cursor:
                  open == null ? MouseCursor.defer : SystemMouseCursors.click,
              onHover: (event) {
                final at = grid.cellAt(event.localPosition);
                if (at != null) widget.onSelect(at);
              },
              onExit: (_) => widget.onSelect(null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (details) {
                  final at = grid.cellAt(details.localPosition);
                  if (at == null) return;
                  widget.onSelect(at);
                  open?.call(at);
                },
                child: CustomPaint(
                  size: Size(constraints.maxWidth, grid.height),
                  painter: _HeatPainter(
                    map: widget,
                    grid: grid,
                    look: look,
                    selected: widget.selected,
                    focused: _focused,
                    scaler: scaler,
                    direction: direction,
                  ),
                ),
              ),
            ),
          ),
        );
        final (_, column) = widget.openAt ?? widget.selected;
        final below = widget.below?.call(grid.cell(0, column).center.dx);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[drawing, if (below != null) below],
        );
      },
    );
  }
}

@immutable
class _HeatGrid {
  const _HeatGrid({
    required this.left,
    required this.top,
    required this.across,
    required this.down,
    required this.columns,
    required this.rows,
  });

  factory _HeatGrid.measure({
    required AssistantHeatMap map,
    required AssistantDrawingLook look,
    required double width,
    required TextScaler scaler,
    required TextDirection direction,
  }) {
    double widest(List<String> labels) {
      var most = 0.0;
      for (final label in labels) {
        final text = TextPainter(
          text: TextSpan(text: label, style: look.tick),
          textDirection: direction,
          textScaler: scaler,
        )..layout();
        most = math.max(most, text.width);
        text.dispose();
      }
      return most.ceilToDouble();
    }

    final left = math.min(widest(map.rows) + 9, width * 0.42);
    return _HeatGrid(
      left: left,
      top: scaler.scale(look.tick.fontSize!) * 1.2 + 7,
      across: (width - left) / map.columns.length,
      down: look.touch ? 48 : 34,
      columns: map.columns.length,
      rows: map.rows.length,
    );
  }

  static const double _air = 3;

  final double left;
  final double top;
  final double across;
  final double down;
  final int columns;
  final int rows;

  double get height => top + down * rows;

  Rect cell(int row, int column) => Rect.fromLTWH(
        left + across * column + _air / 2,
        top + down * row + _air / 2,
        across - _air,
        down - _air,
      );

  (int, int)? cellAt(Offset at) {
    final row = ((at.dy - top) / down).floor();
    final column = ((at.dx - left) / across).floor();
    return row < 0 || row >= rows || column < 0 || column >= columns
        ? null
        : (row, column);
  }
}

class _HeatPainter extends CustomPainter {
  const _HeatPainter({
    required this.map,
    required this.grid,
    required this.look,
    required this.selected,
    required this.focused,
    required this.scaler,
    required this.direction,
  });

  final AssistantHeatMap map;
  final _HeatGrid grid;
  final AssistantDrawingLook look;
  final (int, int) selected;
  final bool focused;
  final TextScaler scaler;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final most = map.values
        .expand((row) => row)
        .fold<double>(0, (most, value) => math.max(most, value));
    for (final (column, label) in map.columns.indexed) {
      final text = _text(label, look.tick, grid.across - 4);
      text
        ..paint(
          canvas,
          Offset(grid.cell(0, column).center.dx - text.width / 2, 0),
        )
        ..dispose();
    }
    for (final (row, label) in map.rows.indexed) {
      final text = _text(label, look.tick, grid.left - 6);
      text
        ..paint(
          canvas,
          Offset(0, grid.cell(row, 0).center.dy - text.height / 2),
        )
        ..dispose();
      for (final (column, value) in map.values[row].indexed) {
        final rect = grid.cell(row, column);
        final step = value <= 0 || most == 0
            ? 0
            : math.min(5, 1 + (value / most * 5 - 1e-6).floor());
        final color = look.heat[step];
        final shape = RRect.fromRectAndRadius(rect, const Radius.circular(6));
        canvas.drawRRect(shape, Paint()..color = color);
        if (value > 0) {
          final figure = _text(
            cutTick(value, map.unit),
            look.tick.copyWith(
              fontSize: 12.2,
              fontWeight: FontWeight.w600,
              color: look.inkOn(color),
            ),
            double.infinity,
          );
          // En un cuadro angosto la cifra se lee arriba, al elegirlo.
          if (figure.width <= rect.width - 4) {
            figure.paint(
              canvas,
              rect.center - Offset(figure.width / 2, figure.height / 2),
            );
          }
          figure.dispose();
        }
        if ((row, column) == selected) {
          canvas.drawRRect(
            shape.inflate(1),
            Paint()
              ..color = focused ? look.strong : look.ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = focused ? 3 : 2,
          );
        }
      }
    }
  }

  TextPainter _text(String text, TextStyle style, double width) => TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(width, 1));

  @override
  bool shouldRepaint(_HeatPainter old) =>
      old.map.values != map.values ||
      old.selected != selected ||
      old.focused != focused ||
      old.grid.across != grid.across ||
      old.scaler != scaler ||
      old.look.surface != look.surface ||
      old.look.strong != look.strong;
}
