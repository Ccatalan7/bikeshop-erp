import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/assistant_drawing.dart';
import '../models/assistant_figures.dart';
import 'assistant_drawing_look.dart';
import 'assistant_drawing_panel.dart';

/// «¿Y si…?»: los supuestos se mueven y la cuenta se rehace al instante, sin
/// volver a preguntar. Arriba va lo que quedaría y cuánto cambia contra hoy.
class AssistantSimulatorView extends StatefulWidget {
  const AssistantSimulatorView({
    super.key,
    required this.simulator,
    this.onAsk,
  });

  final AssistantSimulator simulator;

  /// Deja el comienzo de una pregunta donde se escribe.
  final ValueChanged<String>? onAsk;

  @override
  State<AssistantSimulatorView> createState() => _AssistantSimulatorViewState();
}

class _AssistantSimulatorViewState extends State<AssistantSimulatorView>
    with AutomaticKeepAliveClientMixin {
  late Map<String, double> _values = _start();

  Map<String, double> _start() => <String, double>{
        for (final control in widget.simulator.controls)
          control.id: control.value,
      };

  bool get _moved => widget.simulator.controls
      .any((control) => _values[control.id] != control.value);

  @override
  bool get wantKeepAlive => _moved;

  @override
  void didUpdateWidget(AssistantSimulatorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.simulator, widget.simulator)) _values = _start();
  }

  void _move(AssistantSimulatorControl control, double value) {
    // El deslizador entrega fracciones del paso: se deja en el paso.
    final steps = ((value - control.min) / control.step).round();
    final at = (control.min + steps * control.step)
        .clamp(control.min, control.max)
        .toDouble();
    final clean = (at * 1e6).roundToDouble() / 1e6;
    if (clean == _values[control.id]) return;
    setState(() => _values = <String, double>{..._values, control.id: clean});
    updateKeepAlive();
  }

  void _reset() {
    setState(() => _values = _start());
    updateKeepAlive();
  }

  String _shown(AssistantSimulatorResult result) {
    final value = result.formula.evaluate(_values);
    return value.isFinite ? cutAmount(value, result.unit) : '—';
  }

  String get _reference {
    final assumed = <String>[
      for (final control in widget.simulator.controls)
        '${control.name} ${cutAmount(_values[control.id]!, control.unit)}',
    ].join(', ');
    return '$assumed (${_shown(widget.simulator.results.first)}): ';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final look = AssistantDrawingLook.of(context);
    final simulator = widget.simulator;
    final main = simulator.results.first;
    final ask = widget.onAsk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(simulator.title, style: look.title),
        ),
        const SizedBox(height: 10),
        _Outcome(
          look: look,
          result: main,
          value: main.formula.evaluate(_values),
        ),
        const SizedBox(height: 4),
        for (final (index, control) in simulator.controls.indexed)
          _Control(
            look: look,
            control: control,
            value: _values[control.id]!,
            first: index == 0,
            onChanged: (value) => _move(control, value),
          ),
        for (final result in simulator.results.skip(1))
          _Extra(
            look: look,
            name: result.name,
            amount: _shown(result),
            before: result.before == null
                ? null
                : cutAmount(result.before!, result.unit),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            if (ask != null)
              AssistantAskButton(
                look: look,
                onPressed: () => ask(_reference),
              )
            else
              const SizedBox.shrink(),
            if (_moved)
              Flexible(
                child: Transform.translate(
                  offset: const Offset(16, 0),
                  child: AssistantDrawingLink(
                    look: look,
                    label: 'Volver al inicio',
                    onPressed: _reset,
                  ),
                ),
              )
            // El alto no cambia al aparecer.
            else
              SizedBox(height: look.touch ? 48 : 40),
          ],
        ),
      ],
    );
  }
}

/// Lo que quedaría, en grande, y las dos barras: antes y así.
class _Outcome extends StatelessWidget {
  const _Outcome({
    required this.look,
    required this.result,
    required this.value,
  });

  final AssistantDrawingLook look;
  final AssistantSimulatorResult result;
  final double value;

  @override
  Widget build(BuildContext context) {
    final before = result.before;
    final known = value.isFinite;
    final change = before == null || !known ? null : value - before;
    final amount = known ? cutAmount(value, result.unit) : '—';
    final most = math.max((before ?? 0).abs(), known ? value.abs() : 0.0);
    Widget bar(String name, double size, Color color) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 52,
                child: Text(name, style: look.quiet),
              ),
              Expanded(
                child: Container(
                  height: 14,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: look.track,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor:
                        most == 0 ? 0 : (size.abs() / most).clamp(0.01, 1.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
    return Semantics(
      container: true,
      liveRegion: true,
      label: '${result.name}: $amount'
          '${before == null ? '' : ', antes ${cutAmount(before, result.unit)}'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(result.name, style: look.quiet),
          const SizedBox(height: 1),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            children: <Widget>[
              Text(
                amount,
                style: look.figure.copyWith(
                  fontSize: 29,
                  letterSpacing: -0.9,
                  color: known && value < 0 ? look.bad : look.ink,
                ),
              ),
              if (change != null && change != 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${change > 0 ? '+' : ''}${cutAmount(change, result.unit)}',
                    style: look.strongBody.copyWith(
                      color: change > 0 ? look.good : look.bad,
                    ),
                  ),
                ),
            ],
          ),
          if (before != null) ...<Widget>[
            const SizedBox(height: 4),
            bar('Antes', before, before < 0 ? look.badRest : look.rest),
            bar(
              'Así',
              known ? value : 0,
              known && value < 0 ? look.bad : look.strong,
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _Control extends StatelessWidget {
  const _Control({
    required this.look,
    required this.control,
    required this.value,
    required this.first,
    required this.onChanged,
  });

  final AssistantDrawingLook look;
  final AssistantSimulatorControl control;
  final double value;
  final bool first;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.only(top: 11),
        decoration: first
            ? BoxDecoration(border: Border(top: BorderSide(color: look.line)))
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ExcludeSemantics(
              child: Row(
                children: <Widget>[
                  Expanded(child: Text(control.name, style: look.body)),
                  const SizedBox(width: 12),
                  Text(
                    cutAmount(value, control.unit),
                    style: look.strongBody,
                  ),
                ],
              ),
            ),
            SizedBox(
              height: look.touch ? 48 : 38,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 7,
                  activeTrackColor: look.strong,
                  inactiveTrackColor: look.track,
                  thumbColor: look.strong,
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 20),
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 10.5),
                  trackShape: const _FullTrackShape(),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: Semantics(
                  label: control.name,
                  child: Slider(
                    value: value,
                    min: control.min,
                    max: control.max,
                    divisions: control.divisions,
                    semanticFormatterCallback: (value) =>
                        cutAmount(value, control.unit),
                    onChanged: onChanged,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

/// El carril ocupa todo el ancho, en la línea del texto, y la perilla nunca se
/// sale de él.
class _FullTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const _FullTrackShape();

  static const double _thumb = 10.5;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final height = sliderTheme.trackHeight!;
    return Rect.fromLTWH(
      offset.dx + _thumb,
      offset.dy + (parentBox.size.height - height) / 2,
      parentBox.size.width - 2 * _thumb,
      height,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final travel = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final rail = RRect.fromLTRBR(
      travel.left - _thumb,
      travel.top,
      travel.right + _thumb,
      travel.bottom,
      Radius.circular(travel.height / 2),
    );
    context.canvas
      ..drawRRect(rail, Paint()..color = sliderTheme.inactiveTrackColor!)
      ..save()
      ..clipRRect(rail)
      ..drawRect(
        Rect.fromLTRB(rail.left, rail.top, thumbCenter.dx, rail.bottom),
        Paint()..color = sliderTheme.activeTrackColor!,
      )
      ..restore();
  }
}

/// Lo demás que sale de la misma cuenta.
class _Extra extends StatelessWidget {
  const _Extra({
    required this.look,
    required this.name,
    required this.amount,
    required this.before,
  });

  final AssistantDrawingLook look;
  final String name;
  final String amount;
  final String? before;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: look.line)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(child: Text(name, style: look.body)),
            const SizedBox(width: 12),
            if (before case final before? when before != amount) ...<Widget>[
              Text('$before antes', style: look.quiet),
              const SizedBox(width: 10),
            ],
            Text(amount, style: look.strongBody),
          ],
        ),
      );
}
