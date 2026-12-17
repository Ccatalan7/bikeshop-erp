import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/ai_assistant_destination.dart';
import '../models/assistant_drawing.dart';
import '../models/assistant_figures.dart';
import '../models/business_cut.dart';
import '../services/assistant_drawing_controller.dart';
import '../services/business_cut_service.dart';
import 'assistant_drawing_controls.dart';
import 'assistant_drawing_look.dart';
import 'assistant_drawing_panel.dart';
import 'assistant_drawing_plot.dart';
import 'assistant_drawing_rows.dart';

/// Un dibujo del asistente, para tocarlo (dueño, 2026-12-16: «que las barras son
/// cliqueables y te muestran detalles… piensa más allá»).
///
/// Arriba va lo que concluyó el asistente y siempre la cifra de lo elegido: se
/// entiende sin tocar nada. Cada barra se abre hasta llegar al documento, lo
/// mismo se puede mirar por otro lado o en otras fechas, y «Volver» deja lo que
/// él mostró.
class AssistantDrawingView extends StatefulWidget {
  const AssistantDrawingView({
    super.key,
    required this.drawing,
    this.onAsk,
    this.onOpen,
    this.service = const BusinessCutService(),
  });

  final AssistantDrawing drawing;

  /// Deja el comienzo de una pregunta donde se escribe.
  final ValueChanged<String>? onAsk;

  /// Abre un documento en su pantalla.
  final ValueChanged<AIAssistantEntityRef>? onOpen;
  final BusinessCutService service;

  @override
  State<AssistantDrawingView> createState() => _AssistantDrawingViewState();
}

class _AssistantDrawingViewState extends State<AssistantDrawingView>
    with AutomaticKeepAliveClientMixin {
  late AssistantDrawingController _controller = _start();
  final GlobalKey _panelKey = GlobalKey();

  /// Lo que se está mirando con el mouse, el dedo o las flechas.
  int? _pointed;
  (int, int)? _cell;
  BusinessCut? _seenCut;
  BusinessCut? _seenInside;

  AssistantDrawingController _start() =>
      AssistantDrawingController(widget.drawing, service: widget.service)
        ..addListener(_changed);

  @override
  void didUpdateWidget(AssistantDrawingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.drawing, widget.drawing)) return;
    _controller.dispose();
    _controller = _start();
    _pointed = null;
    _cell = null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Lo que alguien abrió sigue abierto aunque la conversación se deslice.
  @override
  bool get wantKeepAlive => _controller.isChanged || _controller.level != null;

  void _changed() {
    final cut = _controller.cut;
    if (!identical(cut, _seenCut)) {
      _seenCut = cut;
      _pointed = null;
      _cell = null;
    }
    final inside = _controller.level?.cut;
    if (inside != null && !identical(inside, _seenInside)) _showPanel();
    _seenInside = inside;
    setState(() {});
    updateKeepAlive();
  }

  /// Lo que se abre queda a la vista: entero si cabe, desde arriba si no.
  void _showPanel() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final panel = _panelKey.currentContext;
        if (!mounted || panel == null || !panel.mounted) return;
        final tall = panel.size?.height ?? 0;
        final room = Scrollable.maybeOf(panel)?.position.viewportDimension;
        if (room == null) return;
        final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        unawaited(Scrollable.ensureVisible(
          panel,
          duration: still ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignmentPolicy: tall < room * 0.9
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ));
      });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final look = AssistantDrawingLook.of(context);
    final controller = _controller;
    final cut = controller.cut;
    final failure = controller.failure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AssistantDrawingTitle(
          look: look,
          title: controller.title,
          onBack: controller.isChanged ? controller.reset : null,
        ),
        if (widget.drawing.note case final note? when !controller.isChanged)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(note, style: look.quiet),
          ),
        if (cut.isLive)
          AssistantDrawingControls(look: look, controller: controller),
        SizedBox(
          height: 2,
          child: controller.isReading
              ? const LinearProgressIndicator(minHeight: 2)
              : null,
        ),
        if (failure != null)
          AssistantDrawingFailure(
            look: look,
            message: failure,
            onRetry: () => unawaited(controller.retry()),
          ),
        if (cut.rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('Nada anotado en esas fechas', style: look.quiet),
          )
        else
          switch (controller.kind) {
            AssistantDrawingKind.bars ||
            AssistantDrawingKind.lines =>
              _plot(look),
            AssistantDrawingKind.map => _map(look),
            AssistantDrawingKind.parts => _parts(look),
            AssistantDrawingKind.waterfall => _rows(look, waterfall: true),
            AssistantDrawingKind.ranking => _rows(look, waterfall: false),
          },
      ],
    );
  }

  Widget _panel({double? caret}) => _controller.level == null
      ? const SizedBox.shrink()
      : AssistantDrawingPanel(
          key: _panelKey,
          controller: _controller,
          caret: caret,
          onAsk: widget.onAsk,
          onOpen: widget.onOpen,
        );

  // -------------------------------------------------------------------------
  // Barras y líneas
  // -------------------------------------------------------------------------

  Widget _plot(AssistantDrawingLook look) {
    final cut = _controller.cut;
    final plot = _plotOf(cut);
    final open = _opened(cut);
    final at = _pointed ?? open ?? _first(plot, cut);
    final several = plot.series.length > 1;
    final when = capitalized(
      _controller.cumulative && cut.isByTime
          ? 'al ${cut.rows[at].label}'
          : cut.longLabel(cut.rows[at]),
    );
    final opens = cut.isLive && cut.rows.any((row) => row.opens);
    final tap = cut.isLive && cut.rows[at].opens
        ? () => _controller.toggle(cut.rows[at])
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 8),
        if (several)
          _Legend(
            look: look,
            plot: plot,
            at: at,
            when: when,
            onTap: tap,
            open: open == at,
          )
        else
          _Reading(
            look: look,
            amount: switch (plot.series.first.values[at]) {
              final value? => cut.counted(value),
              null => '—',
            },
            when: when,
            negative: (plot.series.first.values[at] ?? 0) < 0,
            before: switch (plot.before?[at]) {
              final before? when before != 0 => '${cut.amount(before)} antes',
              _ => null,
            },
            onTap: tap,
            open: open == at,
          ),
        const SizedBox(height: 10),
        AssistantPlotView(
          plot: plot,
          selected: at,
          onSelect: (at) => setState(() => _pointed = at),
          semanticLabel: _controller.title,
          spoken: (at) => <String>[
            cut.longLabel(cut.rows[at]),
            for (final one in plot.series)
              if (one.values[at] case final value?)
                several
                    ? '${one.name}, ${cut.amount(value)}'
                    : cut.counted(value),
          ].join(': '),
          onOpen: opens ? (at) => _controller.toggle(cut.rows[at]) : null,
          onClose: _controller.close,
          openAt: open,
          below: (caret) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (plot.before != null) _BeforeKey(look: look, cut: cut),
              if (cut.by == 'hour' && cut.restValue != 0)
                _Elsewhere(look: look, cut: cut),
              _panel(caret: caret),
            ],
          ),
        ),
      ],
    );
  }

  int? _opened(BusinessCut cut) {
    final at = cut.rows.indexWhere(_controller.isOpen);
    return at < 0 ? null : at;
  }

  AssistantPlot _plotOf(BusinessCut cut) {
    final lines = _controller.kind == AssistantDrawingKind.lines;
    final cumulative = _controller.cumulative;
    final chosen = _controller.series;
    List<double?> added(Iterable<double?> values) {
      if (!cumulative) return values.toList(growable: false);
      var sum = 0.0;
      return <double?>[for (final value in values) sum += value ?? 0];
    }

    final compared = cut.rows.any((row) => row.previous != null);
    final series = <AssistantPlotSeries>[
      if (cut.series.isNotEmpty)
        for (final index in chosen)
          AssistantPlotSeries(
            name: cut.series[index].label,
            values: added(cut.rows.map((row) => row.parts[index])),
          )
      else ...<AssistantPlotSeries>[
        AssistantPlotSeries(
          name: capitalized(cut.period),
          values: added(cut.rows.map((row) => row.value)),
        ),
        if (lines && compared)
          AssistantPlotSeries(
            name: capitalized(cut.previousPeriod ?? 'Antes'),
            values: added(cut.rows.map((row) => row.previous)),
          ),
      ],
    ];
    final whole = cut.isLive &&
        cut.series.isNotEmpty &&
        chosen.length == cut.series.length &&
        cut.rows.every((row) => row.parts.every((part) => (part ?? 0) >= 0));
    return AssistantPlot(
      labels: <String>[
        for (final row in cut.rows)
          cut.by == 'weekday' ? row.label.substring(0, 3) : row.label,
      ],
      series: series,
      unit: cut.unit,
      lines: lines,
      stacked: !lines && (whole || series.length > 3),
      before: !lines && cut.series.isEmpty && compared
          ? <double?>[for (final row in cut.rows) row.previous]
          : null,
      // Un total que se va sumando siempre va a medias: no se marca.
      partial: cumulative
          ? const <bool>[]
          : <bool>[for (final row in cut.rows) row.partial],
    );
  }

  /// Donde parte la lectura: la que dijo el asistente, la última fecha que
  /// trae algo, o la más alta.
  int _first(AssistantPlot plot, BusinessCut cut) {
    final highlight = widget.drawing.highlight;
    if (!_controller.isChanged && highlight != null) {
      final at = cut.rows.indexWhere((row) => row.key == highlight);
      if (at >= 0) return at;
    }
    final main = plot.series.first.values;
    if (plot.lines || cut.isByTime) {
      // Entre varias, el último punto que tienen todas y que ya está cerrado.
      for (final closed in <bool>[if (plot.lines) true, false]) {
        for (var at = main.length - 1; at >= 0; at--) {
          if (closed && plot.isPartial(at)) continue;
          final values = plot.series.map((one) => one.values[at]);
          if (values.every((value) => value != null) &&
              values.any((value) => value != 0)) {
            return at;
          }
        }
      }
      return main.length - 1;
    }
    var best = 0;
    for (final (at, value) in main.indexed) {
      if ((value ?? double.negativeInfinity) >
          (main[best] ?? double.negativeInfinity)) {
        best = at;
      }
    }
    return best;
  }

  // -------------------------------------------------------------------------
  // Mapa de días y horas
  // -------------------------------------------------------------------------

  Widget _map(AssistantDrawingLook look) {
    final cut = _controller.cut;
    // Los días de la semana van arriba; otros nombres son más largos que una
    // columna, y van al lado.
    final upright = cut.split == 'weekday';
    final rows = upright ? cut.rows.length : cut.series.length;
    final columns = upright ? cut.series.length : cut.rows.length;
    BusinessCutRow rowAt((int, int) at) => cut.rows[upright ? at.$1 : at.$2];
    int partAt((int, int) at) => upright ? at.$2 : at.$1;
    double valueAt((int, int) at) => rowAt(at).parts[partAt(at)] ?? 0;
    (int, int) clamped((int, int) at) =>
        (math.min(at.$1, rows - 1), math.min(at.$2, columns - 1));

    (int, int)? open;
    var most = (0, 0);
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final at = (row, column);
        if (valueAt(at) > valueAt(most)) most = at;
        if (_controller.isOpen(rowAt(at), part: cut.series[partAt(at)])) {
          open = at;
        }
      }
    }
    final at = clamped(_cell ?? open ?? most);
    // Un cuadro en cero no tiene nada adentro.
    void toggle((int, int) at) {
      if (valueAt(at) == 0) return;
      _controller.toggle(rowAt(at), part: cut.series[partAt(at)]);
    }

    String name((int, int) at) =>
        '${cut.series[partAt(at)].label}, ${cut.longLabel(rowAt(at))}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 8),
        _Reading(
          look: look,
          amount: cut.counted(valueAt(at)),
          when: capitalized(name(at)),
          onTap: cut.isLive && valueAt(at) != 0 ? () => toggle(at) : null,
          open: open == at,
        ),
        const SizedBox(height: 10),
        AssistantHeatMap(
          columns: <String>[
            if (upright)
              for (final one in cut.series)
                one.label.substring(0, math.min(3, one.label.length))
            else
              for (final row in cut.rows) row.label,
          ],
          rows: <String>[
            if (upright)
              for (final row in cut.rows) row.label
            else
              for (final one in cut.series) one.label,
          ],
          values: <List<double>>[
            for (var row = 0; row < rows; row++)
              <double>[
                for (var column = 0; column < columns; column++)
                  valueAt((row, column)),
              ],
          ],
          unit: cut.unit,
          selected: at,
          onSelect: (at) => setState(() => _cell = at),
          semanticLabel: _controller.title,
          spoken: (at) => '${name(at)}: ${cut.counted(valueAt(at))}',
          onOpen: cut.isLive ? toggle : null,
          onClose: _controller.close,
          openAt: open,
          below: (caret) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (cut.by == 'hour' && cut.restValue != 0)
                _Elsewhere(look: look, cut: cut),
              _panel(caret: caret),
            ],
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // Filas
  // -------------------------------------------------------------------------

  Widget _rows(AssistantDrawingLook look, {required bool waterfall}) {
    final cut = _controller.cut;
    final compared = !waterfall && cut.rows.any((row) => row.previous != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 4),
        // Arriba: en una lista larga, abajo no se alcanzaba a leer.
        if (compared) _ComparedTotals(look: look, cut: cut),
        AssistantCutRows(
          cut: cut,
          waterfall: waterfall,
          highlight: _controller.isChanged ? null : widget.drawing.highlight,
          onTap: cut.isLive ? _controller.toggle : null,
          isOpen: _controller.isOpen,
          inside: (_) => _panel(caret: 20),
        ),
        if (cut.restGroups > 0)
          AssistantMoreRow(
            look: look,
            count: cut.restGroups,
            amount: cut.amount(cut.restValue),
            busy: _controller.isReading,
            onTap: () => unawaited(_controller.moreRows()),
          ),
      ],
    );
  }

  /// De qué se compone un total: una barra entera y sus partes, de mayor a
  /// menor. La elegida es la única con color.
  Widget _parts(AssistantDrawingLook look) {
    final cut = _controller.cut;
    // Un mes en partes reparte lo vendido: en qué se fue y, si algo quedó, lo
    // que quedó. Repartir sólo lo gastado daba otro porcentaje que el de la
    // respuesta, que habla de lo vendido.
    final spent = cut.isResultInParts;
    final rows = <BusinessCutRow>[
      for (final row in cut.rows)
        if (spent ? row.value < 0 : row.value > 0) row,
    ]..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
    final rest = spent ? 0.0 : math.max(cut.restValue, 0.0);
    final left = spent
        ? math.max(cut.rows.fold<double>(0, (sum, row) => sum + row.value), 0.0)
        : 0.0;
    final total =
        rows.fold<double>(rest + left, (sum, row) => sum + row.value.abs());
    if (rows.isEmpty || total <= 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text('Nada anotado en esas fechas', style: look.quiet),
      );
    }
    final open = rows.indexWhere(_controller.isOpen);
    final named = rows.indexWhere((row) => row.key == widget.drawing.highlight);
    final chosen = open >= 0 ? open : math.max(named, 0);
    Color color(int at) =>
        at == chosen ? look.strong : look.part(at, rows.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 12),
        ExcludeSemantics(
          child: SizedBox(
            height: 22,
            child: CustomPaint(
              painter: _StripPainter(
                values: <double>[
                  for (final row in rows) row.value.abs(),
                  if (rest > 0) rest,
                  if (left > 0) left,
                ],
                colors: <Color>[
                  for (var at = 0; at < rows.length; at++) color(at),
                  if (rest > 0) look.track,
                  if (left > 0) look.good,
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final (at, row) in rows.indexed) ...<Widget>[
          _PartRow(
            look: look,
            name: row.label,
            estimated: row.estimated,
            color: color(at),
            share: cutShare(row.value.abs() / total),
            amount: cut.amount(row.value.abs()),
            open: open == at,
            first: at == 0,
            onTap:
                cut.isLive && row.opens ? () => _controller.toggle(row) : null,
          ),
          if (open == at) _panel(caret: 20),
        ],
        if (left > 0)
          _PartRow(
            look: look,
            name: 'Quedó',
            color: look.good,
            share: cutShare(left / total),
            amount: cut.amount(left),
          ),
        if (cut.restGroups > 0)
          AssistantMoreRow(
            look: look,
            count: cut.restGroups,
            amount: cut.amount(cut.restValue),
            busy: _controller.isReading,
            onTap: () => unawaited(_controller.moreRows()),
          ),
      ],
    );
  }
}

/// La cifra de lo elegido, siempre a la vista. Si se abre, lo dice su flecha,
/// la misma de las filas.
class _Reading extends StatelessWidget {
  const _Reading({
    required this.look,
    required this.amount,
    required this.when,
    this.negative = false,
    this.before,
    this.onTap,
    this.open = false,
  });

  final AssistantDrawingLook look;
  final String amount;
  final String when;
  final bool negative;
  final String? before;
  final VoidCallback? onTap;
  final bool open;

  @override
  Widget build(BuildContext context) => _ReadingTap(
        look: look,
        onTap: onTap,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 9,
          runSpacing: 2,
          children: <Widget>[
            Text(
              amount,
              style: negative
                  ? look.figure.copyWith(color: look.bad)
                  : look.figure,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      before == null ? when : '$when · $before',
                      style: look.quiet,
                    ),
                  ),
                  if (onTap != null)
                    AssistantRowChevron(look: look, open: open),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Arriba del dibujo se toca lo mismo que en el dibujo. Para un lector de
/// pantalla y para el teclado es una sola cosa: la lleva el dibujo.
class _ReadingTap extends StatelessWidget {
  const _ReadingTap({
    required this.look,
    required this.onTap,
    required this.child,
  });

  final AssistantDrawingLook look;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    if (tap == null) return ExcludeSemantics(child: child);
    return ExcludeSemantics(
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: tap,
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: look.touch ? 48 : 0),
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Qué es cada serie y cuánto lleva en lo elegido.
class _Legend extends StatelessWidget {
  const _Legend({
    required this.look,
    required this.plot,
    required this.at,
    required this.when,
    required this.onTap,
    required this.open,
  });

  final AssistantDrawingLook look;
  final AssistantPlot plot;
  final int at;
  final String when;
  final VoidCallback? onTap;
  final bool open;

  @override
  Widget build(BuildContext context) => _ReadingTap(
        look: look,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(when, style: look.quiet),
                if (onTap != null) AssistantRowChevron(look: look, open: open),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 26,
              runSpacing: 8,
              children: <Widget>[
                for (final (index, one) in plot.series.indexed)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 14,
                            height: plot.lines ? 3 : 10,
                            decoration: BoxDecoration(
                              color: look.series(index),
                              borderRadius: BorderRadius.circular(2.5),
                            ),
                          ),
                          const SizedBox(width: 7),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 190),
                            child: Text(
                              one.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: look.quiet,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        switch (one.values[at]) {
                          final value? => cutAmount(value, plot.unit),
                          null => '—',
                        },
                        style: look.figure.copyWith(
                          fontSize: 18.4,
                          letterSpacing: -0.35,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      );
}

/// Qué es la marca de cada barra.
class _BeforeKey extends StatelessWidget {
  const _BeforeKey({required this.look, required this.cut});

  final AssistantDrawingLook look;
  final BusinessCut cut;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 2),
        child: Row(
          children: <Widget>[
            Container(
              width: 16,
              height: 2.5,
              decoration: BoxDecoration(
                color: look.ink,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                capitalized(cut.previousPeriod ?? 'Antes'),
                style: look.quiet.copyWith(fontSize: 12.6),
              ),
            ),
            if (cut.previousTotal case final before?) ...<Widget>[
              const SizedBox(width: 8),
              Text(
                cut.amount(before),
                style: look.quiet.copyWith(
                  fontSize: 12.6,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      );
}

/// Los dos totales que compara una lista, cada uno con la forma que tiene en
/// las barras: la barra de ahora y la marca de antes.
class _ComparedTotals extends StatelessWidget {
  const _ComparedTotals({required this.look, required this.cut});

  final AssistantDrawingLook look;
  final BusinessCut cut;

  @override
  Widget build(BuildContext context) {
    final before = cut.previousTotal;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Wrap(
        spacing: 18,
        runSpacing: 4,
        children: <Widget>[
          _one(
            width: 16,
            height: 6,
            color: look.rest,
            name: cut.period,
            amount: cut.amount(cut.total),
          ),
          _one(
            width: 2.5,
            height: 12,
            color: look.ink,
            name: cut.previousPeriod ?? 'Antes',
            amount: before == null ? null : cut.amount(before),
          ),
        ],
      ),
    );
  }

  Widget _one({
    required double width,
    required double height,
    required Color color,
    required String name,
    required String? amount,
  }) {
    final quiet = look.quiet.copyWith(fontSize: 12.6);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 7),
        Flexible(child: Text(capitalized(name), style: quiet)),
        if (amount != null) ...<Widget>[
          const SizedBox(width: 6),
          Text(
            amount,
            style: quiet.copyWith(
              fontWeight: FontWeight.w700,
              color: look.ink,
            ),
          ),
        ],
      ],
    );
  }
}

/// Lo que no entra en un dibujo por hora: no tiene la suya anotada, o fue de
/// madrugada.
class _Elsewhere extends StatelessWidget {
  const _Elsewhere({required this.look, required this.cut});

  final AssistantDrawingLook look;
  final BusinessCut cut;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Sin hora o fuera de horario',
                style: look.quiet.copyWith(fontSize: 12.6),
              ),
            ),
            Text(
              cut.amount(cut.restValue),
              style: look.quiet.copyWith(
                fontSize: 12.6,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
}

class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.look,
    required this.name,
    required this.color,
    required this.share,
    required this.amount,
    this.estimated = false,
    this.open = false,
    this.first = false,
    this.onTap,
  });

  final AssistantDrawingLook look;
  final String name;
  final bool estimated;
  final Color color;
  final String share;
  final String amount;
  final bool open;
  final bool first;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final row = Container(
      constraints: BoxConstraints(minHeight: look.touch ? 48 : 42),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: first
          ? null
          : BoxDecoration(border: Border(top: BorderSide(color: look.line))),
      child: Row(
        children: <Widget>[
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3.5),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Row(
              children: <Widget>[
                Flexible(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    // En dos líneas, la flecha igual va al lado del texto.
                    textWidthBasis: TextWidthBasis.longestLine,
                    style: open ? look.strongBody : look.body,
                  ),
                ),
                if (estimated)
                  Padding(
                    padding: const EdgeInsets.only(left: 7),
                    child: Text('aprox.', style: look.quiet),
                  ),
                if (tap != null) AssistantRowChevron(look: look, open: open),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(share, style: look.quiet),
          // Las cifras en su columna, para compararlas de arriba abajo.
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 98),
            child: Text(
              amount,
              textAlign: TextAlign.end,
              style: look.strongBody,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: tap != null,
      expanded: tap == null ? null : open,
      label: '$name, $share, $amount${estimated ? ', aproximado' : ''}',
      onTap: tap,
      excludeSemantics: true,
      child: tap == null ? row : AssistantRowTap(onTap: tap, child: row),
    );
  }
}

/// Un total, repartido.
class _StripPainter extends CustomPainter {
  const _StripPainter({required this.values, required this.colors});

  final List<double> values;
  final List<Color> colors;

  static const double _air = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (sum, value) => sum + value);
    final room = size.width - _air * (values.length - 1);
    // Lo más chico igual se ve; lo que ocupa de más lo ceden las demás.
    final least = math.min(3.0, room / values.length);
    final wide = <double>[
      for (final value in values) math.max(value / total * room, least),
    ];
    final excess = wide.fold<double>(-room, (sum, one) => sum + one);
    final roomy = wide.where((one) => one > least * 2);
    final slack = roomy.fold<double>(0, (sum, one) => sum + one);
    var x = 0.0;
    for (final (at, one) in wide.indexed) {
      final width =
          excess > 0 && one > least * 2 ? one - excess * one / slack : one;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, width, size.height),
          Radius.circular(math.min(4, width / 2)),
        ),
        Paint()..color = colors[at],
      );
      x += width + _air;
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => true;
}
