import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/workshop_operation_metrics.dart';
import '../services/workshop_metrics_service.dart';
import '../widgets/workshop_time_marks.dart';

/// Taller › Métricas (lienzo «Métricas del taller», 2026-12-09): dónde se va
/// el tiempo de cada bici y de quién es. Lo interno va en horas de taller
/// abierto; lo que vive el cliente, en días calendario. Cada cifra dice con
/// cuántos trabajos se midió y de dónde sale
/// (`docs/architecture/metricas-de-operacion-del-taller.md`).
class WorkshopMetricsPage extends StatelessWidget {
  const WorkshopMetricsPage({super.key, this.service});

  /// Costura de pruebas; en la app es el servicio real.
  final WorkshopMetricsService? service;

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      title: 'Métricas del taller',
      child: WorkshopMetricsView(service: service),
    );
  }
}

/// La ventana que mira la sección.
enum WorkshopMetricsWindow {
  /// Las 8 semanas completas anteriores y la que va.
  eightWeeks,

  /// Desde que el taller registra cada cambio de estado.
  sinceRegistry,

  /// Los últimos 30 días.
  month,
}

class WorkshopMetricsView extends StatefulWidget {
  const WorkshopMetricsView({super.key, this.service, this.now});

  final WorkshopMetricsService? service;

  /// Costura de pruebas: el reloj con que se arma la ventana.
  final DateTime Function()? now;

  @override
  State<WorkshopMetricsView> createState() => _WorkshopMetricsViewState();
}

class _WorkshopMetricsViewState extends State<WorkshopMetricsView> {
  late final WorkshopMetricsService _service =
      widget.service ?? WorkshopMetricsService();

  WorkshopMetricsWindow _window = WorkshopMetricsWindow.sinceRegistry;
  WorkshopOperationMetrics? _metrics;
  Object? _error;
  bool _loading = false;
  int _generation = 0;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    final today = shopTime(_now);
    final day = DateTime(today.year, today.month, today.day);
    // Por días del calendario: restar horas cruzaría un cambio de horario.
    final DateTime? from = switch (_window) {
      // El lunes de hace 8 semanas: 8 semanas completas y la que va.
      WorkshopMetricsWindow.eightWeeks =>
        DateTime(day.year, day.month, day.day - (day.weekday - 1) - 56),
      WorkshopMetricsWindow.sinceRegistry => null,
      WorkshopMetricsWindow.month =>
        DateTime(day.year, day.month, day.day - 29),
    };
    try {
      final metrics = await _service.loadMetrics(from: from);
      if (!mounted || generation != _generation) return;
      setState(() {
        _metrics = metrics;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _setWindow(WorkshopMetricsWindow window) {
    if (window == _window) return;
    setState(() => _window = window);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = _metrics;
    if (metrics == null) {
      if (_error != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: VbNotice(
                title: 'Las métricas no cargaron',
                body: WorkshopMetricsService.describeError(_error!),
                tone: VbNoticeTone.danger,
                action: VbButton(
                  label: 'Reintentar',
                  variant: VbButtonVariant.secondary,
                  onPressed: _load,
                ),
              ),
            ),
          ),
        );
      }
      return const Center(child: BrandedLoading());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final phone = width < 700;
        final gutter = phone ? 12.0 : 28.0;
        final twoColumns = width >= 1100;
        final windowText = _windowText(metrics);
        final cardGap = phone ? 12.0 : 24.0;
        final content = math.min(width, 1700.0) - 2 * gutter;
        final cardPadding = phone ? 16.0 : 24.0;
        // El ancho del gráfico de una tarjeta de un par: se calcula aquí para
        // que el par mida su alto sin LayoutBuilder (IntrinsicHeight).
        final pairChartWidth =
            (twoColumns ? (content - cardGap) / 2 : content) -
                2 * cardPadding -
                2;

        Widget pair(Widget left, Widget right) {
          if (!twoColumns) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [left, SizedBox(height: cardGap), right],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: left),
                SizedBox(width: cardGap),
                Expanded(child: right),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            key: const ValueKey('workshop-metrics-list'),
            padding: EdgeInsets.fromLTRB(gutter, phone ? 12 : 24, gutter, 40),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1700),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Header(
                        metrics: metrics,
                        window: _window,
                        loading: _loading,
                        phone: phone,
                        onWindowChanged: _setWindow,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        VbNotice(
                          title: 'No se pudo actualizar',
                          body: WorkshopMetricsService.describeError(_error!),
                          tone: VbNoticeTone.warning,
                          action: VbButton(
                            label: 'Reintentar',
                            variant: VbButtonVariant.secondary,
                            onPressed: _load,
                          ),
                        ),
                      ],
                      SizedBox(height: phone ? 12 : 24),
                      _PathCard(
                        metrics: metrics,
                        window: _window,
                        phone: phone,
                      ),
                      SizedBox(height: cardGap),
                      pair(
                        _DeliveriesCard(
                          metrics: metrics,
                          windowText: windowText,
                          phone: phone,
                          today: shopTime(_now),
                          chartWidth: pairChartWidth,
                        ),
                        _StayCard(
                          metrics: metrics,
                          windowText: windowText,
                          phone: phone,
                          chartWidth: pairChartWidth,
                        ),
                      ),
                      SizedBox(height: cardGap),
                      pair(
                        _QuotesCard(
                          metrics: metrics,
                          phone: phone,
                          chartWidth: pairChartWidth,
                        ),
                        _QuoteResponseCard(
                          metrics: metrics,
                          phone: phone,
                          chartWidth: pairChartWidth,
                        ),
                      ),
                      SizedBox(height: cardGap),
                      _CoverageCard(
                        metrics: metrics,
                        window: _window,
                        phone: phone,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _windowText(WorkshopOperationMetrics metrics) {
    return switch (_window) {
      WorkshopMetricsWindow.eightWeeks => 'últimas 8 semanas',
      WorkshopMetricsWindow.month => 'últimos 30 días',
      WorkshopMetricsWindow.sinceRegistry => metrics.from == null
          ? 'desde el registro'
          : 'desde el ${formatShopDayShort(metrics.from!)}',
    };
  }
}

// ---------------------------------------------------------------------------
// Encabezado
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({
    required this.metrics,
    required this.window,
    required this.loading,
    required this.phone,
    required this.onWindowChanged,
  });

  final WorkshopOperationMetrics metrics;
  final WorkshopMetricsWindow window;
  final bool loading;
  final bool phone;
  final ValueChanged<WorkshopMetricsWindow> onWindowChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final registry = metrics.registrySince;
    final selector = VbSegmented<WorkshopMetricsWindow>(
      key: const ValueKey('workshop-metrics-window'),
      value: window,
      onChanged: loading ? null : onWindowChanged,
      options: [
        const VbSegmentedOption(
          value: WorkshopMetricsWindow.eightWeeks,
          label: '8 semanas',
        ),
        VbSegmentedOption(
          value: WorkshopMetricsWindow.sinceRegistry,
          label:
              registry == null ? 'Todo' : 'Desde ${formatMonthName(registry)}',
        ),
        const VbSegmentedOption(
          value: WorkshopMetricsWindow.month,
          label: 'Mes',
        ),
      ],
    );
    final hours = Text(
      'Horas de taller abierto: ${formatWeekHours(metrics.weekHours)} · sin feriados',
      style: theme.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
        fontSize: phone ? 12.5 : 14,
      ),
    );
    final asOf = Text(
      'Al ${formatShopAsOf(metrics.asOf)}',
      key: const ValueKey('workshop-metrics-as-of'),
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
        fontSize: 13.5,
      ),
    );
    final progress = SizedBox(
      height: 2,
      child: loading
          ? const LinearProgressIndicator(minHeight: 2)
          : const SizedBox.shrink(),
    );

    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          hours,
          const SizedBox(height: 10),
          selector,
          const SizedBox(height: 8),
          asOf,
          const SizedBox(height: 6),
          progress,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Métricas del taller',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  hours,
                ],
              ),
            ),
            const SizedBox(width: 16),
            // El segmentado reparte su ancho en partes iguales: aquí lo mide
            // su contenido.
            IntrinsicWidth(child: selector),
            const SizedBox(width: 16),
            asOf,
          ],
        ),
        const SizedBox(height: 8),
        progress,
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Tarjeta
// ---------------------------------------------------------------------------

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.subtitle,
    required this.child,
    required this.phone,
    this.figure,
    this.legend,
    this.cardKey,
    this.figureMaxWidth,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final bool phone;
  final Widget? figure;
  final Widget? legend;
  final Key? cardKey;

  /// Con ancho conocido (las tarjetas de un par), la cifra toma lo que
  /// necesita hasta este ancho y el título el resto: así se corta entre el
  /// número y su texto, no en medio del texto.
  final double? figureMaxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: phone ? 17 : 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 13.5,
            height: 1.4,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return Container(
      key: cardKey,
      padding: EdgeInsets.all(phone ? 16 : 24),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: roles.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (figure == null || phone) ...[
            heading,
            if (figure != null) ...[const SizedBox(height: 10), figure!],
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (figureMaxWidth == null) ...[
                  Expanded(flex: 3, child: heading),
                  const SizedBox(width: 16),
                  Flexible(
                    flex: 2,
                    child: Align(alignment: Alignment.topRight, child: figure),
                  ),
                ] else ...[
                  Expanded(child: heading),
                  const SizedBox(width: 16),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: figureMaxWidth!),
                    child: figure,
                  ),
                ],
              ],
            ),
          if (legend != null) ...[const SizedBox(height: 14), legend!],
          SizedBox(height: phone ? 14 : 18),
          child,
        ],
      ),
    );
  }
}

/// «<b>13,4</b> por semana · promedio de 8».
class _Figure extends StatelessWidget {
  const _Figure({
    required this.value,
    required this.caption,
    required this.phone,
  });

  final String value;
  final String caption;

  /// En el teléfono va bajo el título, alineada con él.
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text.rich(
      textAlign: phone ? TextAlign.start : TextAlign.end,
      TextSpan(
        children: [
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: scheme.onSurface,
            ),
          ),
          // Sin cortes dentro del texto: si no cabe en la línea del número,
          // baja entero a la siguiente.
          TextSpan(
            text: ' ${caption.replaceAll(' ', '\u00a0')}',
            style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
      style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
    );
  }
}

// ---------------------------------------------------------------------------
// El camino de una bici
// ---------------------------------------------------------------------------

class _PathRowSpec {
  const _PathRowSpec({
    required this.key,
    required this.title,
    required this.route,
    required this.owner,
    required this.quality,
    required this.note,
  });

  final String key;
  final String title;
  final String route;
  final WorkshopTimeOwner owner;
  final WorkshopDataQuality quality;
  final String note;
}

class _PathCard extends StatelessWidget {
  const _PathCard({
    required this.metrics,
    required this.window,
    required this.phone,
  });

  final WorkshopOperationMetrics metrics;
  final WorkshopMetricsWindow window;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final quotesSince = metrics.quotesSince;
    final since =
        window == WorkshopMetricsWindow.sinceRegistry && quotesSince != null
            ? ' · desde el ${formatShopDayShort(quotesSince)}'
            : '';
    final coverage = metrics.coverage;
    final paso = metrics.segment('paso');
    final rows = [
      _PathRowSpec(
        key: 'respuesta',
        title: 'Respuesta del presupuesto',
        route: 'Recibida → presupuesto enviado',
        owner: WorkshopTimeOwner.workshop,
        quality: WorkshopDataQuality.measured,
        note: '${metrics.segment('respuesta').n} trabajos$since',
      ),
      _PathRowSpec(
        key: 'decision',
        title: 'Decisión del cliente',
        route: 'Presupuesto enviado → aprobado',
        owner: WorkshopTimeOwner.customer,
        quality: WorkshopDataQuality.measured,
        note: '${metrics.segment('decision').n} aprobaciones$since',
      ),
      _PathRowSpec(
        key: 'cola',
        title: 'Cola',
        route: 'Aprobada → primer «En curso»',
        owner: WorkshopTimeOwner.workshop,
        quality: WorkshopDataQuality.partial,
        note: '${metrics.segment('cola').n} con «En curso» marcado',
      ),
      _PathRowSpec(
        key: 'paso',
        title: 'Paso en taller',
        route: 'Primer «En curso» → lista',
        owner: WorkshopTimeOwner.workshop,
        quality: WorkshopDataQuality.partial,
        note: '${paso.n} de ${coverage.readyJobs} terminados '
            '(${formatPercent(paso.n, coverage.readyJobs)})',
      ),
      _PathRowSpec(
        key: 'retiro',
        title: 'Espera de retiro',
        route: 'Lista → entregada',
        owner: WorkshopTimeOwner.customer,
        quality: WorkshopDataQuality.measured,
        note: '${metrics.segment('retiro').n} trabajos',
      ),
    ];

    final day = metrics.dayHours <= 0 ? 8.5 : metrics.dayHours;
    var maxHours = 0.0;
    for (final row in rows) {
      final segment = metrics.segment(row.key);
      maxHours = math.max(maxHours, segment.p75 ?? segment.median ?? 0);
    }
    final days = math.max(1, (maxHours / day).ceil());
    final axisMax = days * day / 0.85;

    const legend = Wrap(
      spacing: 20,
      runSpacing: 6,
      children: [
        WorkshopOwnerTag(
          owner: WorkshopTimeOwner.workshop,
          label: 'Tiempo del taller',
        ),
        WorkshopOwnerTag(
          owner: WorkshopTimeOwner.customer,
          label: 'Tiempo del cliente',
        ),
      ],
    );

    return _Card(
      cardKey: const ValueKey('workshop-metrics-path'),
      phone: phone,
      title: 'El camino de una bici',
      subtitle: 'Mediana en horas de taller abierto · línea fina: la mitad '
          'central de los trabajos',
      figure: phone ? null : legend,
      legend: phone ? legend : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final grid = constraints.maxWidth >= 1000;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final row in rows)
                grid
                    ? _PathGridRow(
                        spec: row,
                        segment: metrics.segment(row.key),
                        axisMax: axisMax,
                        day: day,
                        days: days,
                      )
                    : _PathStackedRow(
                        spec: row,
                        segment: metrics.segment(row.key),
                        axisMax: axisMax,
                        day: day,
                        days: days,
                      ),
              if (grid)
                Row(
                  children: [
                    const SizedBox(width: 268 + 20 + 96 + 20),
                    Expanded(
                        child: _Axis(axisMax: axisMax, day: day, days: days)),
                    const SizedBox(width: 20 + 112 + 20 + 232),
                  ],
                )
              else
                _Axis(axisMax: axisMax, day: day, days: days),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.only(top: 14),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: roles.hairline)),
                ),
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontSize: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                    children: [
                      const TextSpan(text: 'Recibida → lista: '),
                      TextSpan(
                        text: formatOpenHours(metrics.leadMedianOpenHours),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                      const TextSpan(text: ' de taller abierto · '),
                      TextSpan(
                        text: formatDays(metrics.leadMedianDays),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                      TextSpan(
                        text: ' calendario · ${metrics.leadCount} trabajos',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

String _semanticsOfSegment(_PathRowSpec spec, WorkshopDistribution segment) {
  if (segment.n == 0) return '${spec.title}: sin trabajos medidos';
  return '${spec.title}, ${workshopOwnerLabel(spec.owner).toLowerCase()}: '
      'mediana ${formatOpenHours(segment.median)}, mitad central de '
      '${formatOpenHours(segment.p25)} a ${formatOpenHours(segment.p75)}, '
      '${spec.note}';
}

class _PathGridRow extends StatelessWidget {
  const _PathGridRow({
    required this.spec,
    required this.segment,
    required this.axisMax,
    required this.day,
    required this.days,
  });

  final _PathRowSpec spec;
  final WorkshopDistribution segment;
  final double axisMax;
  final double day;
  final int days;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    return Semantics(
      container: true,
      label: _semanticsOfSegment(spec, segment),
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: roles.hairline)),
          ),
          child: Row(
            children: [
              SizedBox(width: 268, child: _PathTitle(spec: spec)),
              const SizedBox(width: 20),
              SizedBox(
                width: 96,
                child: WorkshopOwnerTag(
                  owner: spec.owner,
                  label: spec.owner == WorkshopTimeOwner.workshop
                      ? 'Taller'
                      : 'Cliente',
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: _Track(
                  segment: segment,
                  owner: spec.owner,
                  axisMax: axisMax,
                  day: day,
                  days: days,
                ),
              ),
              const SizedBox(width: 20),
              SizedBox(width: 112, child: _PathValue(segment: segment)),
              const SizedBox(width: 20),
              SizedBox(width: 232, child: _PathQuality(spec: spec)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PathStackedRow extends StatelessWidget {
  const _PathStackedRow({
    required this.spec,
    required this.segment,
    required this.axisMax,
    required this.day,
    required this.days,
  });

  final _PathRowSpec spec;
  final WorkshopDistribution segment;
  final double axisMax;
  final double day;
  final int days;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    return Semantics(
      container: true,
      label: _semanticsOfSegment(spec, segment),
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: roles.hairline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _PathTitle(spec: spec)),
                  const SizedBox(width: 12),
                  _PathValue(segment: segment, alignEnd: true),
                ],
              ),
              const SizedBox(height: 4),
              _Track(
                segment: segment,
                owner: spec.owner,
                axisMax: axisMax,
                day: day,
                days: days,
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  WorkshopOwnerTag(
                    owner: spec.owner,
                    fontSize: 12,
                    label: spec.owner == WorkshopTimeOwner.workshop
                        ? 'Taller'
                        : 'Cliente',
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: _PathQuality(spec: spec, inline: true)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PathTitle extends StatelessWidget {
  const _PathTitle({required this.spec});

  final _PathRowSpec spec;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          spec.title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          spec.route,
          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _PathValue extends StatelessWidget {
  const _PathValue({required this.segment, this.alignEnd = false});

  final WorkshopDistribution segment;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const tabular = [FontFeature.tabularFigures()];
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          segment.n == 0 ? '—' : formatOpenHours(segment.median),
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: scheme.onSurface,
            fontFeatures: tabular,
          ),
        ),
        if (segment.n > 0)
          Text(
            '${_hoursNumber(segment.p25)} – ${formatOpenHours(segment.p75)}',
            style: TextStyle(
              fontSize: 12.5,
              color: scheme.onSurfaceVariant,
              fontFeatures: tabular,
            ),
          ),
      ],
    );
  }
}

/// «6,1» (sin la unidad, para el rango «6,1 – 21,8 h»).
String _hoursNumber(double? hours) {
  final text = formatOpenHours(hours);
  return text.endsWith(' h') ? text.substring(0, text.length - 2) : text;
}

class _PathQuality extends StatelessWidget {
  const _PathQuality({required this.spec, this.inline = false});

  final _PathRowSpec spec;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = Text(
      spec.note,
      maxLines: inline ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
    );
    if (inline) {
      return Row(
        children: [
          WorkshopQualityLabel(quality: spec.quality, fontSize: 12),
          const SizedBox(width: 8),
          Expanded(child: note),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WorkshopQualityLabel(quality: spec.quality),
        const SizedBox(height: 3),
        note,
      ],
    );
  }
}

class _Track extends StatelessWidget {
  const _Track({
    required this.segment,
    required this.owner,
    required this.axisMax,
    required this.day,
    required this.days,
  });

  final WorkshopDistribution segment;
  final WorkshopTimeOwner owner;
  final double axisMax;
  final double day;
  final int days;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 40,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          double x(double? hours) =>
              ((hours ?? 0) / axisMax).clamp(0.0, 1.0) * width;
          final median = segment.median;
          final p25 = segment.p25;
          final p75 = segment.p75;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              for (var k = 0; k <= days; k++)
                Positioned(
                  left: x(k * day),
                  top: 0,
                  bottom: 0,
                  child: Container(width: 1, color: roles.hairline),
                ),
              if (segment.n > 0 && median != null)
                Positioned(
                  left: 0,
                  top: 8,
                  child: Container(
                    width: math.max(2, x(median)),
                    height: 14,
                    decoration: BoxDecoration(
                      color: workshopOwnerColor(roles, owner),
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(4),
                      ),
                    ),
                  ),
                ),
              if (segment.n > 0 && p25 != null && p75 != null)
                Positioned(
                  left: x(p25),
                  top: 25,
                  child: CustomPaint(
                    size: Size(math.max(2, x(p75) - x(p25)), 10),
                    painter: _WhiskerPainter(scheme.onSurfaceVariant),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _WhiskerPainter extends CustomPainter {
  const _WhiskerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), paint);
    canvas.drawLine(const Offset(1, 0), Offset(1, size.height), paint);
    canvas.drawLine(
      Offset(size.width - 1, 0),
      Offset(size.width - 1, size.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_WhiskerPainter oldDelegate) => oldDelegate.color != color;
}

class _Axis extends StatelessWidget {
  const _Axis({required this.axisMax, required this.day, required this.days});

  final double axisMax;
  final double day;
  final int days;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ExcludeSemantics(
      child: SizedBox(
        height: 30,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            // Con poco ancho, una etiqueta cada tanto.
            final every = math.max(1, (days * 120 / width).ceil());
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(left: 0, top: 4, child: Text('0 h', style: style)),
                for (var k = every; k <= days; k += every)
                  Positioned(
                    left: (k * day / axisMax) * width - 60,
                    width: 120,
                    top: 4,
                    child: Text(
                      '${_axisHours(k * day)} · $k ${k == 1 ? 'día' : 'días'}',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                      style: style,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// «8,5 h» o «17 h»: una marca del eje.
String _axisHours(double hours) {
  if ((hours - hours.roundToDouble()).abs() < 0.01) {
    return '${hours.round()} h';
  }
  return '${NumberFormat('#,##0.0', 'es_CL').format(hours)} h';
}

// ---------------------------------------------------------------------------
// Gráficos de columnas
// ---------------------------------------------------------------------------

/// Una columna: su valor, su etiqueta, si está a medias (rayada) y su color.
class _Column {
  const _Column({
    required this.label,
    required this.values,
    this.partial = false,
  });

  final String label;

  /// Uno o dos valores (un par: enviados y aprobados).
  final List<int> values;
  final bool partial;
}

/// Un paso redondo para el eje: 1, 2, 5, 10, 20, 50…
int _niceStep(int maxValue, {int lines = 4}) {
  if (maxValue <= lines) return 1;
  final raw = maxValue / lines;
  final magnitude = math.pow(10, (math.log(raw) / math.ln10).floor()).toInt();
  for (final factor in [1, 2, 5, 10]) {
    if (factor * magnitude >= raw) return factor * magnitude;
  }
  return 10 * magnitude;
}

class _ColumnChart extends StatelessWidget {
  const _ColumnChart({
    required this.width,
    required this.columns,
    required this.colors,
    required this.inks,
    required this.semanticsLabel,
    this.height = 220,
    this.average,
    this.maxBarWidth = 46,
    this.timeSeries = false,
  });

  /// El ancho del gráfico. Se recibe calculado para que la tarjeta pueda
  /// medir su alto intrínseco junto a su par.
  final double width;
  final List<_Column> columns;

  /// Un color por serie.
  final List<Color> colors;

  /// La tinta de la cifra de cada serie.
  final List<Color> inks;
  final String semanticsLabel;
  final double height;

  /// La línea punteada del promedio.
  final double? average;
  final double maxBarWidth;

  /// Semanas: con barras angostas se rotula una de cada tanto. Las clases de
  /// un histograma se rotulan todas.
  final bool timeSeries;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final series = colors.length;
    var maxValue = 0;
    for (final column in columns) {
      for (final value in column.values) {
        maxValue = math.max(maxValue, value);
      }
    }
    if (average != null) maxValue = math.max(maxValue, average!.ceil());
    final step = _niceStep(math.max(1, maxValue));
    final top = math.max(step, (maxValue / step).ceil() * step);
    const labelSpace = 28.0;
    const axisWidth = 34.0;
    const tabular = [FontFeature.tabularFigures()];
    final gridStyle = TextStyle(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
      fontFeatures: tabular,
    );

    return Semantics(
      container: true,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: Builder(
          builder: (context) {
            final plotWidth = math.max(40.0, width - axisWidth);
            final slot =
                columns.isEmpty ? plotWidth : plotWidth / columns.length;
            final gap = math.min(14.0, slot * 0.28);
            final barArea = math.max(4.0, slot - gap);
            final pairGap = series > 1 ? math.min(4.0, barArea * 0.08) : 0.0;
            final barWidth = math.min(
              series > 1 ? 34.0 : maxBarWidth,
              (barArea - pairGap * (series - 1)) / series,
            );
            final plotHeight = height - labelSpace;
            double y(num value) => plotHeight * (value / top);
            final everyLabel = timeSeries
                ? math.max(1, (columns.length * 44 / plotWidth).ceil())
                : 1;
            // Diecinueve semanas en un teléfono dejan barras de 11 px: la cifra
            // de cada una se amontona, y quedan el eje y la línea del promedio.
            final showValues = slot >= 24;
            // Una etiqueta de cada tanto usa el ancho de las que se saltan.
            final labelWidth = slot * everyLabel;
            final labeled = <int>[
              for (var i = 0; i < columns.length; i += everyLabel) i,
            ];
            final last = columns.length - 1;
            if (last >= 0 && columns[last].partial && !labeled.contains(last)) {
              if (labeled.isNotEmpty && last - labeled.last < everyLabel) {
                labeled.removeLast();
              }
              labeled.add(last);
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var v = 0; v <= top; v += step) ...[
                        Positioned(
                          left: axisWidth,
                          right: 0,
                          bottom: y(v),
                          child: Container(height: 1, color: roles.hairline),
                        ),
                        Positioned(
                          left: 0,
                          width: axisWidth - 8,
                          bottom: y(v) - 7,
                          child: Text(
                            '$v',
                            textAlign: TextAlign.right,
                            style: gridStyle,
                          ),
                        ),
                      ],
                      for (var i = 0; i < columns.length; i++)
                        Positioned(
                          left: axisWidth + slot * i + gap / 2,
                          width: barArea,
                          bottom: 0,
                          top: 0,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (var s = 0; s < series; s++) ...[
                                if (s > 0) SizedBox(width: pairGap),
                                SizedBox(
                                  width: barWidth,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (showValues) ...[
                                        Text(
                                          '${columns[i].values.length > s ? columns[i].values[s] : 0}',
                                          maxLines: 1,
                                          overflow: TextOverflow.visible,
                                          softWrap: false,
                                          style: TextStyle(
                                            fontSize: series > 1 ? 12.5 : 13,
                                            height: 1.2,
                                            fontWeight: FontWeight.w800,
                                            color: inks[s],
                                            fontFeatures: tabular,
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                      ],
                                      _Bar(
                                        height: y(columns[i].values.length > s
                                            ? columns[i].values[s]
                                            : 0),
                                        color: colors[s],
                                        partial: columns[i].partial,
                                        background: scheme.surface,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      if (average != null)
                        Positioned(
                          left: axisWidth,
                          right: 0,
                          bottom: y(average!),
                          child: CustomPaint(
                            size: const Size(double.infinity, 1.5),
                            painter: _DashPainter(scheme.onSurfaceVariant),
                          ),
                        ),
                      if (average != null)
                        Positioned(
                          right: 0,
                          bottom: y(average!) + 4,
                          child: Container(
                            color: scheme.surface,
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              NumberFormat('#,##0.0', 'es_CL').format(average),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: tabular,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 34,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final i in labeled)
                        Positioned(
                          left:
                              axisWidth + slot * i + slot / 2 - labelWidth / 2,
                          width: labelWidth,
                          top: 0,
                          child: Text(
                            columns[i].label,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.visible,
                            softWrap: true,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.3,
                              color: scheme.onSurfaceVariant,
                              fontFeatures: tabular,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.height,
    required this.color,
    required this.partial,
    required this.background,
  });

  final double height;
  final Color color;
  final bool partial;
  final Color background;

  @override
  Widget build(BuildContext context) {
    if (height <= 0) return const SizedBox(height: 0);
    if (partial) {
      return CustomPaint(
        size: Size(double.infinity, height),
        painter: WorkshopHatchPainter(color: color, background: background),
      );
    }
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawLine(
          Offset(x, 0), Offset(math.min(x + 5, size.width), 0), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => oldDelegate.color != color;
}

// ---------------------------------------------------------------------------
// Entregadas por semana y cuánto se queda una bici
// ---------------------------------------------------------------------------

class _DeliveriesCard extends StatelessWidget {
  const _DeliveriesCard({
    required this.metrics,
    required this.windowText,
    required this.phone,
    required this.today,
    required this.chartWidth,
  });

  final WorkshopOperationMetrics metrics;
  final String windowText;
  final bool phone;
  final DateTime today;
  final double chartWidth;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final weeks = metrics.deliveryWeeks;
    final todayDay = DateTime(today.year, today.month, today.day);
    final columns = [
      for (final week in weeks)
        _Column(
          label: !todayDay.isBefore(week.week) &&
                  todayDay.isBefore(week.week.add(const Duration(days: 7)))
              ? '${formatShopDay(week.week)}\nen curso'
              : formatShopDay(week.week),
          values: [week.count],
          partial: week.partial,
        ),
    ];
    final average = metrics.deliveryAverage;
    return _Card(
      cardKey: const ValueKey('workshop-metrics-deliveries'),
      phone: phone,
      figureMaxWidth: chartWidth * 0.5,
      title: 'Entregadas por semana',
      subtitle: 'Bicis entregadas al cliente · $windowText',
      figure: average == null
          ? null
          : _Figure(
              phone: phone,
              value: NumberFormat('#,##0.0', 'es_CL').format(average),
              caption: 'por semana · promedio de '
                  '${metrics.completeDeliveryWeeks}',
            ),
      child: columns.isEmpty
          ? const _EmptyChart()
          : _ColumnChart(
              width: chartWidth,
              columns: columns,
              colors: [roles.chart.neutral],
              inks: [Theme.of(context).colorScheme.onSurface],
              average: average,
              timeSeries: true,
              height: phone ? 190 : 220,
              semanticsLabel: 'Entregadas por semana: ${[
                for (final week in weeks)
                  '${formatShopDay(week.week)} ${week.count}',
              ].join(', ')}',
            ),
    );
  }
}

const _stayLabels = {
  'lt1': 'menos\nde 1',
  '1': '1',
  '2_3': '2 – 3',
  '4_7': '4 – 7',
  '8_14': '8 – 14',
  '15_30': '15 – 30',
  '31': '31 y más',
};

class _StayCard extends StatelessWidget {
  const _StayCard({
    required this.metrics,
    required this.windowText,
    required this.phone,
    required this.chartWidth,
  });

  final WorkshopOperationMetrics metrics;
  final String windowText;
  final bool phone;
  final double chartWidth;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final columns = [
      for (final bin in metrics.stayBins)
        _Column(label: _stayLabels[bin.key] ?? bin.key, values: [bin.count]),
    ];
    return _Card(
      cardKey: const ValueKey('workshop-metrics-stay'),
      phone: phone,
      figureMaxWidth: chartWidth * 0.5,
      title: 'Cuánto se queda una bici',
      subtitle: 'Recibida → entregada, en días · $windowText · '
          '${metrics.stayCount}',
      figure: metrics.stayCount == 0
          ? null
          : _Figure(
              phone: phone,
              value: formatDays(metrics.stayMedianDays),
              caption: 'mediana · 90 % antes de '
                  '${NumberFormat('#,##0.0', 'es_CL').format(metrics.stayP90Days ?? 0)}',
            ),
      child: metrics.stayCount == 0
          ? const _EmptyChart()
          : _ColumnChart(
              width: chartWidth,
              columns: columns,
              colors: [roles.chart.neutral],
              inks: [Theme.of(context).colorScheme.onSurface],
              height: phone ? 190 : 220,
              semanticsLabel: 'Cuánto se queda una bici, en días: ${[
                for (final bin in metrics.stayBins)
                  '${(_stayLabels[bin.key] ?? bin.key).replaceAll('\n', ' ')}: ${bin.count}',
              ].join(', ')}',
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Presupuestos
// ---------------------------------------------------------------------------

class _QuotesCard extends StatelessWidget {
  const _QuotesCard({
    required this.metrics,
    required this.phone,
    required this.chartWidth,
  });

  final WorkshopOperationMetrics metrics;
  final bool phone;
  final double chartWidth;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final since = metrics.quotesSince;
    final decided = metrics.quotesDecided;
    final columns = [
      for (final week in metrics.quoteWeeks)
        _Column(
          label: week.partial && week == metrics.quoteWeeks.last
              ? '${formatShopDay(week.week)}\nen curso'
              : formatShopDay(week.week),
          values: [week.sent, week.approved],
          partial: week.partial,
        ),
    ];
    final legend = Wrap(
      spacing: 20,
      runSpacing: 6,
      children: [
        WorkshopOwnerTag(
          owner: WorkshopTimeOwner.workshop,
          label: 'Enviados · ${metrics.quotesSent}',
        ),
        WorkshopOwnerTag(
          owner: WorkshopTimeOwner.customer,
          label: 'Aprobados · ${metrics.quotesApproved}',
        ),
        Text(
          'No aprobados · ${metrics.quotesRejected} · Esperando · '
          '${metrics.quotesWaiting}',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return _Card(
      cardKey: const ValueKey('workshop-metrics-quotes'),
      phone: phone,
      figureMaxWidth: chartWidth * 0.5,
      title: 'Presupuestos por semana',
      subtitle: since == null
          ? 'Los enviados cada semana y cuántos de esos se aprobaron'
          : 'Los enviados cada semana y cuántos de esos se aprobaron · desde '
              'el ${formatShopDayShort(since)}, cuando el aviso empezó a '
              'guardar su envío',
      figure: decided == 0
          ? null
          : _Figure(
              phone: phone,
              value: formatPercent(metrics.quotesApproved, decided),
              caption: 'aprobados · ${metrics.quotesApproved} de $decided '
                  'decididos',
            ),
      legend: legend,
      child: columns.isEmpty
          ? const _EmptyChart()
          : _ColumnChart(
              timeSeries: true,
              width: chartWidth,
              columns: columns,
              colors: [roles.chart.workshop, roles.chart.customer],
              inks: [roles.chart.workshopInk, roles.chart.customerInk],
              height: phone ? 180 : 200,
              semanticsLabel:
                  'Presupuestos por semana, enviados y aprobados: ${[
                for (final week in metrics.quoteWeeks)
                  '${formatShopDay(week.week)}: ${week.sent} enviados, ${week.approved} aprobados',
              ].join('; ')}',
            ),
    );
  }
}

const _responseLabels = {
  'le1h': 'hasta 1 h',
  'le1d': '1 h a 1 día',
  'le3d': '1 a 3 días',
  'gt3d': 'más de 3 días',
};

class _QuoteResponseCard extends StatelessWidget {
  const _QuoteResponseCard({
    required this.metrics,
    required this.phone,
    required this.chartWidth,
  });

  final WorkshopOperationMetrics metrics;
  final bool phone;
  final double chartWidth;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final columns = [
      for (final bin in metrics.quoteResponseBins)
        _Column(
            label: _responseLabels[bin.key] ?? bin.key, values: [bin.count]),
    ];
    return _Card(
      cardKey: const ValueKey('workshop-metrics-quote-response'),
      phone: phone,
      figureMaxWidth: chartWidth * 0.5,
      title: 'Hasta enviar el presupuesto',
      subtitle: 'Recibida → presupuesto enviado, en horas de taller abierto · '
          '${metrics.quoteResponseCount}',
      figure: metrics.quoteResponseCount == 0
          ? null
          : _Figure(
              phone: phone,
              value: formatOpenHours(metrics.quoteResponseMedian),
              caption: 'mediana · ${metrics.quotesSameDay} de '
                  '${metrics.quoteResponseCount} el mismo día',
            ),
      legend: const WorkshopOwnerTag(
        owner: WorkshopTimeOwner.workshop,
        label: 'Tiempo del taller',
      ),
      child: metrics.quoteResponseCount == 0
          ? const _EmptyChart()
          : _ColumnChart(
              width: chartWidth,
              columns: columns,
              colors: [roles.chart.workshop],
              inks: [Theme.of(context).colorScheme.onSurface],
              maxBarWidth: 88,
              height: phone ? 180 : 200,
              semanticsLabel: 'Hasta enviar el presupuesto: ${[
                for (final bin in metrics.quoteResponseBins)
                  '${_responseLabels[bin.key] ?? bin.key}: ${bin.count}',
              ].join(', ')}',
            ),
    );
  }
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 120,
      child: Center(
        child: Text(
          'Sin trabajos en la ventana',
          style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// De dónde sale cada hito
// ---------------------------------------------------------------------------

class _CoverageRow {
  const _CoverageRow({
    required this.milestone,
    required this.recordedWith,
    required this.coverage,
    required this.quality,
    required this.completion,
    this.recordedNote,
    this.coverageNote,
  });

  final String milestone;
  final String recordedWith;
  final String? recordedNote;
  final String coverage;
  final String? coverageNote;
  final WorkshopDataQuality quality;
  final String completion;
}

class _CoverageCard extends StatelessWidget {
  const _CoverageCard({
    required this.metrics,
    required this.window,
    required this.phone,
  });

  final WorkshopOperationMetrics metrics;
  final WorkshopMetricsWindow window;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final c = metrics.coverage;
    final since = metrics.quotesSince;
    final rows = [
      const _CoverageRow(
        milestone: 'Recibida',
        recordedWith: 'La creación del trabajo',
        coverage: 'Todos',
        quality: WorkshopDataQuality.measured,
        completion: '—',
      ),
      _CoverageRow(
        milestone: 'Presupuesto enviado',
        recordedWith: 'El aviso por WhatsApp o correo',
        coverage: since == null
            ? '${c.quotesSent} trabajos'
            : '${c.quotesSent} trabajos desde el ${formatShopDayShort(since)}',
        quality: WorkshopDataQuality.measured,
        completion: since == null
            ? '—'
            : 'Antes del ${formatShopDayShort(since)}: sin dato',
      ),
      _CoverageRow(
        milestone: 'Aprobada',
        recordedWith: 'El botón del cliente, o la hora que anota el taller',
        coverage: '${c.approvalsKnown} de ${c.approvalsTotal} · '
            '${c.approvalsWithChannel} con su canal',
        coverageNote: '${c.approvalStamps} eran el sello del cierre',
        quality: WorkshopDataQuality.partial,
        completion: 'El sello del cierre (a menos de 2 min de «lista» o la '
            'entrega) no cuenta',
      ),
      _CoverageRow(
        milestone: 'Inicio del trabajo',
        recordedWith: '«En curso»',
        recordedNote: '«Comenzar» es la cola del turno siguiente',
        coverage: '${c.startsMeasured} de ${c.readyJobs} '
            '(${formatPercent(c.startsMeasured, c.readyJobs)})',
        coverageNote: 'El guardado es el del término en ${c.startsInvented} '
            'de ${c.readyJobs}',
        quality: WorkshopDataQuality.partial,
        completion: 'Estimado: un «Comenzar» desde las 17:00 → la apertura '
            'siguiente (${c.startsEstimated}). Si no, sin dato',
      ),
      _CoverageRow(
        milestone: 'Lista',
        recordedWith: '«Terminado»',
        coverage: '${c.deliveredWithReady} de ${c.delivered} entregas '
            '(${formatPercent(c.deliveredWithReady, c.delivered)})',
        coverageNote: '${formatPercent(c.readyInBatch, c.readyJobs)} se marca '
            'en tandas, después del hecho',
        quality: WorkshopDataQuality.partial,
        completion: 'Sin «Terminado»: sin dato y fuera del tramo · cuenta como '
            'entrega directa',
      ),
      const _CoverageRow(
        milestone: 'Entregada',
        recordedWith: 'La entrega con su cobro',
        coverage: 'Todas',
        quality: WorkshopDataQuality.measured,
        completion: '—',
      ),
      _CoverageRow(
        milestone: 'Horas de mecánico',
        recordedWith: c.laborHours == 0 ? 'No se registran' : 'Las anotadas',
        coverage: c.laborHours == 0
            ? 'Ningún trabajo'
            : '${c.laborHours} de ${c.delivered} entregas',
        quality: c.laborHours == 0
            ? WorkshopDataQuality.missing
            : WorkshopDataQuality.partial,
        completion: 'Tiempo estándar por servicio del catálogo → rendimiento '
            'por hora de trabajo',
      ),
    ];
    return _Card(
      cardKey: const ValueKey('workshop-metrics-coverage'),
      phone: phone,
      title: 'De dónde sale cada hito',
      subtitle:
          window == WorkshopMetricsWindow.sinceRegistry && metrics.from != null
              ? 'Desde el ${formatShopDayShort(metrics.from!)}, salvo donde se '
                  'indica'
              : 'En la ventana elegida, salvo donde se indica',
      child: LayoutBuilder(
        builder: (context, constraints) {
          return constraints.maxWidth >= 900
              ? _CoverageTable(rows: rows)
              : _CoverageList(rows: rows);
        },
      ),
    );
  }
}

class _CoverageTable extends StatelessWidget {
  const _CoverageTable({required this.rows});

  final List<_CoverageRow> rows;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w800,
      letterSpacing: 1,
      color: scheme.onSurfaceVariant,
    );
    final body = TextStyle(fontSize: 14, height: 1.4, color: scheme.onSurface);
    final note = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);

    Widget cells(List<Widget> children) => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(flex: 20, child: children[0]),
            const SizedBox(width: 20),
            Expanded(flex: 30, child: children[1]),
            const SizedBox(width: 20),
            Expanded(flex: 33, child: children[2]),
            const SizedBox(width: 20),
            SizedBox(width: 120, child: children[3]),
            const SizedBox(width: 20),
            Expanded(flex: 34, child: children[4]),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          alignment: Alignment.centerLeft,
          child: cells([
            Text('HITO', style: head),
            Text('SE REGISTRA CON', style: head),
            Text('COBERTURA', style: head),
            Text('DATO', style: head),
            Text('CÓMO SE COMPLETA', style: head),
          ]),
        ),
        for (var i = 0; i < rows.length; i++)
          Container(
            constraints: const BoxConstraints(minHeight: 62),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            decoration: BoxDecoration(
              border: i == rows.length - 1
                  ? null
                  : Border(bottom: BorderSide(color: roles.hairline)),
            ),
            alignment: Alignment.centerLeft,
            child: cells([
              Text(rows[i].milestone,
                  style: body.copyWith(fontWeight: FontWeight.w800)),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(rows[i].recordedWith, style: body),
                  if (rows[i].recordedNote != null)
                    Text(rows[i].recordedNote!, style: note),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    rows[i].coverage,
                    style: body.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (rows[i].coverageNote != null)
                    Text(rows[i].coverageNote!, style: note),
                ],
              ),
              WorkshopQualityLabel(quality: rows[i].quality),
              Text(rows[i].completion, style: note),
            ]),
          ),
      ],
    );
  }
}

class _CoverageList extends StatelessWidget {
  const _CoverageList({required this.rows});

  final List<_CoverageRow> rows;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final note = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              border: i == 0
                  ? null
                  : Border(top: BorderSide(color: roles.hairline)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        rows[i].milestone,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    WorkshopQualityLabel(
                        quality: rows[i].quality, fontSize: 12),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  rows[i].coverage,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (rows[i].coverageNote != null)
                  Text(rows[i].coverageNote!, style: note),
                const SizedBox(height: 4),
                Text(
                  rows[i].recordedNote == null
                      ? rows[i].recordedWith
                      : '${rows[i].recordedWith} · ${rows[i].recordedNote}',
                  style: note,
                ),
                if (rows[i].completion != '—')
                  Text(rows[i].completion, style: note),
              ],
            ),
          ),
      ],
    );
  }
}
