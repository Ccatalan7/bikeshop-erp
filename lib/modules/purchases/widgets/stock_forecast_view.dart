import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_overlay_surfaces.dart';
import '../models/stock_forecast.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import '../services/stock_needs_controller.dart';
import 'ali_need_search.dart';
import 'stock_events.dart';

/// Sólo para la fila abierta. Los cambios del carro mantienen la curva
/// mientras no cambien los datos del pronóstico.
class StockForecastView extends StatefulWidget {
  const StockForecastView({
    super.key,
    required this.controller,
    required this.need,
    required this.now,
  });

  final StockNeedsController controller;
  final StockNeed need;
  final DateTime now;

  @override
  State<StockForecastView> createState() => _StockForecastViewState();
}

class _StockForecastViewState extends State<StockForecastView> {
  late Future<StockForecast> _read = widget.controller.detail(widget.need.key);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return FutureBuilder<StockForecast>(
      future: _read,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Reintentar pronóstico'),
              onPressed: () => setState(() {
                _read = widget.controller.detail(widget.need.key);
              }),
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(minHeight: 2));
        }
        final supplier = data.supplierId;
        final period =
            'Cada ${_span(data.everyDays)} · demora ${_span(data.leadDays)}';
        final name = supplier == null ? null : widget.need.buy?.supplier;
        return Container(
          margin: const EdgeInsets.only(top: 4, bottom: 15),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border.all(color: roles.hairline),
            borderRadius: BorderRadius.circular(14),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 5, 10, 5),
              child: Row(children: [
                Expanded(
                    child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        children: [
                      Text('Ventas por semana',
                          style: TextStyle(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700,
                              fontSize: 14)),
                      if (name != null)
                        Text(name,
                            style: TextStyle(
                                color: scheme.onSurfaceVariant,
                                fontSize: 12.6)),
                      Text(period,
                          style: TextStyle(
                              color: scheme.onSurfaceVariant, fontSize: 12.6)),
                    ])),
                if (supplier != null)
                  Builder(
                      builder: (anchor) => IconButton(
                            tooltip: 'Plazos del proveedor',
                            constraints: const BoxConstraints.tightFor(
                                width: 48, height: 48),
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            onPressed: () => showVbSurface<void>(
                              anchorContext: anchor,
                              title: 'Plazos del proveedor',
                              maxWidth: 330,
                              builder: (_) => StockCycleForm(
                                supplier: name,
                                every: data.everyDays,
                                lead: data.leadDays,
                                onSave: (every, lead) => widget.controller
                                    .saveCycle(supplier, every, lead),
                              ),
                            ),
                          ))
                else
                  const SizedBox(height: 48),
              ]),
            ),
            Divider(height: 1, color: roles.hairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: _Weeks(weeks: data.weeks, now: widget.now),
            ),
            _Summary(
                data: data,
                need: widget.need,
                tightMoney: widget.controller.tightMoney),
            for (final event in data.events)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Wrap(spacing: 14, runSpacing: 3, children: [
                  Text(
                      '${event.name} · ${stockDay(event.day, now: widget.now)}',
                      style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w700)),
                  Text(
                      event.units == 0
                          ? 'Pedir 0'
                          : 'Pedir ${event.units} · hasta ${stockDay(event.orderBy, now: widget.now)}',
                      style: TextStyle(
                          fontSize: 13,
                          color: roles.warning.accent,
                          fontWeight: FontWeight.w700)),
                ]),
              ),
            _Fit(fit: data.fit),
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: AliNeedSearch(need: widget.need, fit: data.fit))),
          ]),
        );
      },
    );
  }
}

String _span(int days) => switch (days) {
      0 => '0 días',
      1 => '1 día',
      7 => '1 semana',
      _ when days % 7 == 0 => '${days ~/ 7} semanas',
      _ => '$days días',
    };

class _Weeks extends StatelessWidget {
  const _Weeks({required this.weeks, required this.now});
  final List<StockWeek> weeks;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final normal = roles.info.accent;
    final eventColor = roles.warning.accent;
    final events = weeks.map((w) => w.event).whereType<String>().toSet();
    final peak = weeks.fold(0.0, (max, w) => math.max(max, w.units));
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final text = TextStyle(
        fontFeatures: const [FontFeature.tabularFigures()],
        color: scheme.onSurfaceVariant,
        fontSize: 12,
        fontWeight: FontWeight.w600);
    Widget legend(String name, IconData icon, Color color) => Text.rich(
        TextSpan(children: [
          WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(icon, size: 13, color: color)),
          TextSpan(text: ' $name'),
        ]),
        style: text);
    if (weeks.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final step = width / weeks.length;
      final chartHeight = width > 600 ? 122.0 : 90.0;
      final bar = math.min(14.0, step * .66);
      final baseline = 24 * scale;
      final marks = <Widget>[];
      var lastMonth = -100.0;
      final labels = <Rect>[];
      // Combina semanas vecinas en una sola etiqueta de mes, nunca sus ventas.
      for (final (i, w) in weeks.indexed) {
        final center = (i + .5) * step;
        final x = math.max(0.0, center - 9 * scale);
        if ((i == 0 || w.from.month != weeks[i - 1].from.month) &&
            x - lastMonth > 32 * scale &&
            x + 25 * scale <= width) {
          marks.add(Positioned(
              left: x,
              bottom: 0,
              child: Text(stockMonth(w.from), style: text)));
          lastMonth = x;
        }
        final height = w.units > 0 && peak > 0
            ? math.max(2.0, chartHeight * w.units / peak)
            : 0.0;
        final count = stockNumber(w.units);
        final label = [
          stockDay(w.from, now: now),
          count,
          if (w.event != null) w.event!,
          if (w.stockout) 'Sin stock'
        ].join(' · ');
        final marked = w.event != null;
        marks.add(Positioned(
          bottom: baseline,
          left: i * step,
          width: step,
          height: chartHeight + 2,
          child: Semantics(
              label: label,
              child: Tooltip(
                message: label,
                excludeFromSemantics: true,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: bar,
                    height: height > 0
                        ? height
                        : w.stockout
                            ? 4
                            : 0,
                    decoration: BoxDecoration(
                      color: w.stockout && height == 0
                          ? scheme.onSurfaceVariant
                          : marked
                              ? eventColor
                              : normal,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(3)),
                    ),
                  ),
                ),
              )),
        ));
        if (marked) {
          final labelWidth = math.min(width, (7.8 * count.length + 2) * scale);
          final left = (center - labelWidth / 2).clamp(0.0, width - labelWidth);
          var bounds = Rect.fromLTWH(left, height + 1, labelWidth, 17 * scale);
          while (labels.any(bounds.overlaps)) {
            bounds = bounds.translate(0, bounds.height);
          }
          labels.add(bounds);
          marks.add(Positioned(
              left: left,
              bottom: baseline + bounds.top,
              width: labelWidth,
              child: ExcludeSemantics(
                child: Text(count,
                    textAlign: TextAlign.center,
                    style: text.copyWith(
                        fontWeight: FontWeight.w800, color: eventColor)),
              )));
        }
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
            height: baseline +
                labels.fold(chartHeight + (events.isEmpty ? 8 : 24 * scale),
                    (peak, rect) => math.max(peak, rect.bottom)),
            child: Stack(children: [
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: baseline - 1,
                  child: Divider(height: 1, color: roles.hairline)),
              ...marks,
            ])),
        const SizedBox(height: 8),
        Wrap(spacing: 16, runSpacing: 4, children: [
          legend('Semana normal', Icons.square_rounded, normal),
          for (final event in events)
            legend(event, Icons.square_rounded, eventColor),
          if (weeks.any((w) => w.stockout))
            legend('Sin stock', Icons.remove, scheme.onSurfaceVariant),
        ]),
      ]);
    });
  }
}

class _Summary extends StatelessWidget {
  const _Summary(
      {required this.data, required this.need, required this.tightMoney});
  final StockForecast data;
  final StockNeed need;
  final double? tightMoney;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final topup = !need.byEye && need.suggest == 0 && need.topup > 0;
    final units = topup ? need.topup : need.suggest;
    final action = need.waits
        ? 'Después'
        : topup
            ? 'De paso'
            : 'Llevar';
    final pace = stockPace(data.perMonth), raw = stockPace(data.rawPerMonth);
    final metrics = [
      ('Se vende', pace),
      if (raw != pace) ('Con eventos', raw),
      ('Hay', need.byEye ? need.seen?.label ?? 'Sin mirar' : '${need.have}'),
      if (!need.byEye) ('Alcanza', stockLasts(need.months) ?? '—'),
      if (stockLasts(need.returnsIn(units)) case final back?)
        ('La plata vuelve en', back.toLowerCase()),
      (action, '$units'),
    ];
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >=
          124 *
              metrics.length *
              MediaQuery.textScalerOf(context).scale(13) /
              13;
      Widget metric(String label, String value) {
        final take = label == action;
        final labelWidget = Text(label,
            style: TextStyle(
                fontSize: 12.6,
                fontWeight: FontWeight.w600,
                color:
                    take ? scheme.onInverseSurface : scheme.onSurfaceVariant));
        final number = Text(value,
            textAlign: wide ? TextAlign.start : TextAlign.end,
            style: TextStyle(
              fontSize: wide ? 18 : 14,
              fontWeight: FontWeight.w800,
              color: take
                  ? scheme.onInverseSurface
                  : label == 'Con eventos'
                      ? roles.warning.accent
                      : scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ));
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: take
              ? BoxDecoration(
                  color: scheme.inverseSurface,
                  borderRadius: BorderRadius.circular(9))
              : null,
          child: wide
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [labelWidget, number])
              : Row(children: [
                  Expanded(child: labelWidget),
                  Expanded(child: number)
                ]),
        );
      }

      return ColoredBox(
          color: scheme.surfaceContainerLow,
          child: Padding(
              padding: const EdgeInsets.all(6),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wide)
                      Row(children: [
                        for (final (label, value) in metrics)
                          Expanded(child: metric(label, value))
                      ])
                    else
                      for (final (label, value) in metrics)
                        metric(label, value),
                    if (need.waits)
                      Padding(
                          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                          child: Text(stockWaits(need, tightMoney),
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface))),
                  ])));
    });
  }
}

class _Fit extends StatelessWidget {
  const _Fit({required this.fit});
  final StockFit fit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final small = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    return Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
            spacing: 16,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Tiene que calzar',
                  style: small.copyWith(
                      color: scheme.onSurface, fontWeight: FontWeight.w700)),
              if (fit.facts.isEmpty) Text('Sin medidas comunes', style: small),
              for (final fact in fit.facts)
                Text.rich(
                    TextSpan(children: [
                      WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Icon(
                              fact.decisive
                                  ? Icons.check_circle_rounded
                                  : Icons.info_outline,
                              semanticLabel:
                                  fact.decisive ? 'Decisivo' : 'Referencia',
                              size: 15,
                              color: fact.decisive
                                  ? roles.success.accent
                                  : scheme.onSurfaceVariant)),
                      TextSpan(text: ' ${fact.label} '),
                      TextSpan(
                          text: [
                            fact.value,
                            if (fact.unit?.isNotEmpty ?? false) fact.unit
                          ].join(' '),
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface)),
                      TextSpan(text: ' · ${fact.matches} de ${fact.written}'),
                      if (fact.written < fit.products)
                        TextSpan(
                            text: ' · sin dato ${fit.products - fact.written}'),
                    ]),
                    style: small),
              for (final field in fit.differs)
                Text(field.description,
                    style: small.copyWith(
                        color: scheme.onSurface, fontWeight: FontWeight.w600)),
              for (final item in fit.missing)
                Text('Sin ficha técnica · ${stockProductName(item.name)}',
                    style: small),
            ]));
  }
}
