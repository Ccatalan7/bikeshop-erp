import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../widgets/window_zoom_scope.dart';

/// El alto de fábrica depende del ancho inicial, no de la posición del tirador.
double homeChartCardHeight(double cardWidth) {
  final chart = (cardWidth * 0.3).clamp(250.0, 330.0);
  final strip = cardWidth >= 948 ? 46.0 : 74.0;
  return 32 + 40 + 14 + strip + 8 + chart + 44;
}

/// Sólo para las dos tarjetas contiguas. El ajuste es local a la persona,
/// independiente de las estrellas del tramo y de la base contable.
class HomeFinanceCharts extends StatefulWidget {
  HomeFinanceCharts({
    required this.userId,
    required this.width,
    required this.chart,
    required this.spending,
  }) : super(key: ValueKey(userId));

  final String? userId;
  final double width;
  final Widget chart;
  final Widget spending;

  @override
  State<HomeFinanceCharts> createState() => _HomeFinanceChartsState();
}

class _HomeFinanceChartsState extends State<HomeFinanceCharts> {
  static const _minChart = 560.0;
  static const _minSpending = 360.0;
  static const _minHeight = 424.0;
  static const _maxHeight = 800.0;

  double? _share;
  double? _height;
  String get _prefix => 'home.finance.charts.${widget.userId}';

  @override
  void initState() {
    super.initState();
    if (widget.userId?.isNotEmpty == true) unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final share = prefs.get('$_prefix.share');
      final height = prefs.get('$_prefix.height');
      setState(() {
        if (share is double && share.isFinite) _share ??= share;
        if (height is double && height.isFinite) _height ??= height;
      });
    } catch (_) {
      // Sin almacenamiento local se puede ajustar igual durante la sesión.
    }
  }

  Future<void> _save(String field, double? value) async {
    if (widget.userId?.isNotEmpty != true) return;
    final key = '$_prefix.$field';
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = value == null
          ? await prefs.remove(key)
          : await prefs.setDouble(key, value);
      if (saved) return;
    } catch (_) {
      // Se mantiene en pantalla el tamaño elegido.
    }
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('No se guardó el tamaño de los gráficos')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // El ERP puede dibujar el escritorio a escala reducida. Compensar el
    // zoom y usar sólo los 20 px de relleno de cada tarjeta para el toque.
    final scale = WindowViewportMetrics.maybeOf(context)?.appliedScale ?? 1;
    final target = kMinInteractiveDimension / math.min(1.0, scale);
    final gap = math.max(16.0, target - 40);
    final available = widget.width - gap;
    final initial = available - (widget.width * 0.38).clamp(440.0, 600.0);
    final maxChart = available - _minSpending;
    final width = _share == null
        ? initial.clamp(_minChart, maxChart)
        : (_share! * available).clamp(_minChart, maxChart);
    final height =
        (_height ?? homeChartCardHeight(initial)).clamp(_minHeight, _maxHeight);

    return Column(
      children: [
        SizedBox(
          height: height,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: width, child: widget.chart),
                  SizedBox(width: gap),
                  Expanded(child: widget.spending),
                ],
              ),
              Positioned(
                left: width + (gap - target) / 2,
                width: target,
                top: 0,
                bottom: 0,
                child: _Handle(
                  key: const ValueKey('home-finance-split'),
                  axis: Axis.horizontal,
                  value: width,
                  min: _minChart,
                  max: maxChart,
                  onChange: (v) =>
                      setState(() => _share = v == null ? null : v / available),
                  onSave: () => _save('share', _share),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: target,
          child: _Handle(
            key: const ValueKey('home-finance-height'),
            axis: Axis.vertical,
            value: height,
            min: _minHeight,
            max: _maxHeight,
            onChange: (v) => setState(() => _height = v),
            onSave: () => _save('height', _height),
          ),
        ),
      ],
    );
  }
}

class _Handle extends StatefulWidget {
  const _Handle({
    super.key,
    required this.axis,
    required this.value,
    required this.min,
    required this.max,
    required this.onChange,
    required this.onSave,
  });

  final Axis axis;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double?> onChange;
  final VoidCallback onSave;

  @override
  State<_Handle> createState() => _HandleState();
}

class _HandleState extends State<_Handle> {
  final _focus = FocusNode();
  bool _hover = false;
  // El foco que dio el mouse no deja el tirador a la vista; el del teclado sí.
  bool _pointerFocus = false;
  double? _drag;

  bool get _horizontal => widget.axis == Axis.horizontal;
  double _limit(double v) => v.clamp(widget.min, widget.max);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  // El mouse no le da foco: si no, el tirador quedaría a la vista al soltarlo.
  void _focusByPointer() {
    _pointerFocus = true;
    _focus.requestFocus();
  }

  void _start(DragStartDetails _) {
    _focusByPointer();
    setState(() => _drag = widget.value);
  }

  void _move(DragUpdateDetails details) {
    // Varios eventos pueden llegar antes de que se dibuje el próximo frame.
    _drag = _limit(_drag! + details.primaryDelta!);
    widget.onChange(_drag);
  }

  void _end(DragEndDetails _) {
    setState(() => _drag = null);
    widget.onSave();
  }

  void _adjust(double? value) {
    widget.onChange(value);
    widget.onSave();
  }

  @override
  Widget build(BuildContext context) {
    // Se ve con el mouse en su franja, mientras se arrastra o con el foco del
    // teclado (Tab). En reposo no se ve.
    final keyboard = _focus.hasFocus && !_pointerFocus;
    final active = _hover || keyboard || _drag != null;
    final thickness = keyboard ? 4.0 : (active ? 3.0 : 2.0);
    final less = _limit(widget.value - 16);
    final more = _limit(widget.value + 16);
    final decrease =
        _horizontal ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowUp;
    final increase = _horizontal
        ? LogicalKeyboardKey.arrowRight
        : LogicalKeyboardKey.arrowDown;
    String pixels(double value) => '${value.round()} px';
    return Semantics(
      container: true,
      slider: true,
      label: _horizontal
          ? 'Repartir ancho de los gráficos'
          : 'Altura de los gráficos',
      hint: 'Doble clic para restablecer',
      value: pixels(widget.value),
      increasedValue: pixels(more),
      decreasedValue: pixels(less),
      onIncrease: more > widget.value ? () => _adjust(more) : null,
      onDecrease: less < widget.value ? () => _adjust(less) : null,
      onTap: () => _adjust(null),
      child: Focus(
        focusNode: _focus,
        onFocusChange: (has) => setState(() {
          if (!has) _pointerFocus = false;
        }),
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (key == decrease) {
            _adjust(less);
          } else if (key == increase) {
            _adjust(more);
          } else {
            return KeyEventResult.ignored;
          }
          // Con las flechas ya es uso de teclado: el tirador se ve.
          if (_pointerFocus) setState(() => _pointerFocus = false);
          return KeyEventResult.handled;
        },
        child: MouseRegion(
          cursor: _horizontal
              ? SystemMouseCursors.resizeColumn
              : SystemMouseCursors.resizeRow,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            dragStartBehavior: DragStartBehavior.down,
            onTap: _focusByPointer,
            onDoubleTap: () => _adjust(null),
            onHorizontalDragStart: _horizontal ? _start : null,
            onHorizontalDragUpdate: _horizontal ? _move : null,
            onHorizontalDragEnd: _horizontal ? _end : null,
            onVerticalDragStart: _horizontal ? null : _start,
            onVerticalDragUpdate: _horizontal ? null : _move,
            onVerticalDragEnd: _horizontal ? null : _end,
            child: SizedBox(
              // Toda la franja de separación o de abajo despierta el tirador.
              width: _horizontal ? null : double.infinity,
              height: _horizontal ? double.infinity : null,
              child: Center(
                child: Container(
                  width: _horizontal ? thickness : 96,
                  height: _horizontal ? 96 : thickness,
                  decoration: BoxDecoration(
                    // En reposo no se ve: aparece con el mouse en su franja,
                    // con foco de teclado o mientras se arrastra.
                    color: active
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
