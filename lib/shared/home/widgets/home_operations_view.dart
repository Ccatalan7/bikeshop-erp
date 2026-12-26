import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/strategic_dashboard_metrics.dart';
import '../../themes/vinabike_theme_roles.dart';
import '../home_deliveries.dart';
import '../home_operations_controller.dart';
import '../home_queues.dart';
import '../home_range.dart';
import 'home_finance_view.dart' show HomeLayout;
import 'home_ui.dart';

/// «Últimos 31 días · 17 nov – 17 dic», junto a las pestañas.
class HomeOperationsPeriod extends StatelessWidget {
  const HomeOperationsPeriod({super.key, required this.controller});

  final HomeOperationsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final window = controller.window;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.calendar_today_outlined,
            size: 15, color: scheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Text(
          'Últimos ${HomeOperationsController.days} días · '
          '${homeDateSpan(window.startDate, window.endDate)}',
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 14,
            color: scheme.onSurfaceVariant,
            fontFeatures: homeTabular,
          ),
        ),
      ],
    );
  }
}

/// Dos tarjetas lado a lado en lo ancho; una debajo de otra en lo angosto.
class _Pair extends StatelessWidget {
  const _Pair({required this.wide, required this.left, required this.right});

  final bool wide;
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [left, const SizedBox(height: 14), right],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: 18),
          Expanded(child: right),
        ],
      ),
    );
  }
}

class _OperationsState extends StatelessWidget {
  const _OperationsState({required this.controller, required this.child});

  final HomeOperationsController controller;
  final Widget Function(StrategicDashboardMetrics metrics) child;

  @override
  Widget build(BuildContext context) {
    final metrics = controller.metrics;
    if (metrics == null) {
      return HomeCard(
        child: SizedBox(
          height: 200,
          child: Center(
            child: controller.failed
                ? TextButton.icon(
                    onPressed: controller.load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('No cargó · Reintentar'),
                    style:
                        TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  )
                : const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
          ),
        ),
      );
    }
    return AnimatedOpacity(
      opacity: controller.loading ? 0.7 : 1,
      duration: const Duration(milliseconds: 160),
      child: child(metrics),
    );
  }
}

/// La pestaña Taller.
class HomeWorkshopView extends StatelessWidget {
  const HomeWorkshopView({
    super.key,
    required this.controller,
    required this.queues,
    required this.layout,
  });

  final HomeOperationsController controller;

  /// Lo que está en el taller por antigüedad sale de la misma lectura que la
  /// franja (`home_queues_v1`): sin las terminadas que esperan retiro.
  final HomeQueues? queues;
  final HomeLayout layout;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final wide = layout != HomeLayout.phone;
        final pairs = layout == HomeLayout.wide;
        final phone = layout == HomeLayout.phone;
        return _OperationsState(
          controller: controller,
          child: (metrics) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Pair(
                wide: pairs,
                left: _AgesCard(queues: queues),
                right: _FlowCard(metrics: metrics, phone: phone),
              ),
              const SizedBox(height: 18),
              _Pair(
                wide: pairs,
                left: _DeliveriesCard(
                  deliveries: controller.deliveries,
                  phone: phone,
                ),
                right: _StageTimesCard(metrics: metrics, phone: phone),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(2, wide ? 24 : 20, 0, 12),
                child: Semantics(
                  header: true,
                  child: Text(
                    'Capacidad y servicio',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                  ),
                ),
              ),
              if (metrics.value.hasMechanicCost)
                _Pair(
                  wide: pairs,
                  left: _CapacityCard(metrics: metrics),
                  right: _ServiceCard(metrics: metrics),
                )
              else
                _CapacityCard(metrics: metrics),
            ],
          ),
        );
      },
    );
  }
}

String _ageLabel(String label) =>
    label.startsWith('11') ? '11 días o más' : label;

class _AgesCard extends StatelessWidget {
  const _AgesCard({required this.queues});

  final HomeQueues? queues;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final queues = this.queues;
    final ages = queues?.inShopAges ?? const <HomeAgeBucket>[];
    final top = ages.fold<int>(1, (max, b) => math.max(max, b.count));
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeCardHead(
            title: 'Antigüedad',
            subtitle: 'Días desde la llegada',
            trailing: queues == null
                ? null
                : HomeTag('${queues.inShopCount} en el taller'),
          ),
          const SizedBox(height: 18),
          if (queues == null)
            const SizedBox(
              height: 100,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            for (final bucket in ages)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: MergeSemantics(
                  child: Row(
                    children: [
                      SizedBox(
                        width: 104,
                        child: Text(
                          _ageLabel(bucket.label),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: HomeTrack(
                          fraction: bucket.count / top,
                          color: roles.chart.sales,
                        ),
                      ),
                      SizedBox(
                        width: 34,
                        child: Text(
                          '${bucket.count}',
                          textAlign: TextAlign.right,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: homeTabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _FlowCard extends StatelessWidget {
  const _FlowCard({required this.metrics, required this.phone});

  final StrategicDashboardMetrics metrics;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flow = metrics.flow;
    final onTimeRate = flow.onTimeRate;
    final onTime = onTimeRate == null || flow.onTimeSamples == 0
        ? '—'
        : '${(onTimeRate * flow.onTimeSamples).round()} de ${flow.onTimeSamples}';
    final approvalRate = flow.approvalRate;
    final approved =
        approvalRate == null ? '—' : homePercent(approvalRate, decimals: 0);
    final approvedCount = approvalRate == null || flow.decisionSamples == 0
        ? 'Sin presupuestos respondidos'
        : '${(approvalRate * flow.decisionSamples).round()} de ${flow.decisionSamples}';
    const head = HomeCardHead(
      title: 'Flujo del taller',
      subtitle: 'Últimos ${HomeOperationsController.days} días',
    );
    if (phone) {
      return HomeCard(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            const SizedBox(height: 6),
            HomeDataRow(
              label: const Text('A tiempo · Con fecha comprometida'),
              value: Text(onTime),
            ),
            HomeDataRow(
              label: Text('Presupuestos aprobados · $approvedCount'),
              value: Text(approved),
              last: true,
            ),
          ],
        ),
      );
    }
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          const SizedBox(height: 18),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: HomeFigure(
                    label: 'A tiempo',
                    value: onTime,
                    caption: 'Con fecha comprometida',
                  ),
                ),
                VerticalDivider(
                  width: 34,
                  color: theme.colorScheme.outlineVariant,
                ),
                Expanded(
                  child: HomeFigure(
                    label: 'Presupuestos aprobados',
                    value: approved,
                    caption: approvedCount,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DeliveriesCard extends StatefulWidget {
  const _DeliveriesCard({required this.deliveries, required this.phone});

  final HomeDeliveries? deliveries;
  final bool phone;

  @override
  State<_DeliveriesCard> createState() => _DeliveriesCardState();
}

class _DeliveriesCardState extends State<_DeliveriesCard> {
  bool _weeks = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final deliveries = widget.deliveries;
    final chunks = deliveries == null
        ? const <HomeDeliveryChunk>[]
        : _weeks
            ? deliveries.lastWeeks()
            : deliveries.lastDays(days: HomeOperationsController.days);
    final total = chunks.fold<int>(0, (sum, c) => sum + c.count);
    final top = chunks.fold<int>(1, (max, c) => math.max(max, c.count));
    final chartHeight = widget.phone ? 160.0 : 176.0;
    final barMax = chartHeight - 48;
    final toggle = HomeSegmented<bool>(
      options: const {false: '31 días', true: '8 semanas'},
      selected: _weeks,
      onSelect: (value) => setState(() => _weeks = value),
    );
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeCardHead(
            title: 'Entregas',
            subtitle: 'Por semana',
            trailing: toggle,
          ),
          const SizedBox(height: 12),
          if (deliveries == null)
            const SizedBox(
              height: 200,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  '$total',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    fontFeatures: homeTabular,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    chunks.isEmpty
                        ? ''
                        : homeDateSpan(chunks.first.from, chunks.last.to),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: roles.faintForeground,
                      fontFeatures: homeTabular,
                    ),
                  ),
                ),
                const HomeTag('Semana en curso'),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: chartHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final chunk in chunks)
                    Expanded(
                      child: Semantics(
                        label:
                            '${homeDateSpan(chunk.from, chunk.to)}, ${chunk.count} entregas',
                        excludeSemantics: true,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '${chunk.count}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                fontFeatures: homeTabular,
                              ),
                            ),
                            const SizedBox(height: 6),
                            FractionallySizedBox(
                              widthFactor: 0.62,
                              child: Center(
                                child: SizedBox(
                                  width: 43,
                                  height: math.max(
                                    chunk.count == 0 ? 0 : 3,
                                    barMax * chunk.count / top,
                                  ),
                                  child: chunk.count == 0
                                      ? null
                                      : HomeBar(
                                          top: roles.chart.sales,
                                          deep: roles.chart.salesDeep,
                                          running: chunk.running,
                                          radius: const BorderRadius.vertical(
                                            top: Radius.circular(5),
                                          ),
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              chunk.label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.visible,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: widget.phone ? 10.5 : 12,
                                color: scheme.onSurfaceVariant,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// «3,6 h», «45 min»; el total, en días corridos («3,2 días»).
String _hours(double? hours) {
  if (hours == null || hours.isNaN || hours.isInfinite) return '—';
  if (hours < 1) return '${math.max(1, (hours * 60).round())} min';
  return '${homeDecimal(hours)} h';
}

String _stay(double? hours) {
  if (hours == null || hours.isNaN || hours.isInfinite) return '—';
  if (hours < 24) return _hours(hours);
  final days = hours / 24;
  return '${homeDecimal(days)} días';
}

class _StageTimesCard extends StatelessWidget {
  const _StageTimesCard({required this.metrics, required this.phone});

  final StrategicDashboardMetrics metrics;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final flow = metrics.flow;
    final stages = [
      ('Decisión del cliente', flow.approvalMedianHours),
      ('Espera para iniciar', flow.startMedianHours),
      ('Trabajo', flow.executionMedianHours),
    ];
    final top = stages.fold<double>(
      0.0001,
      (max, s) => math.max(max, s.$2 ?? 0),
    );
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HomeCardHead(
            title: 'Tiempo por etapa',
            subtitle: 'Mediana · horas con el taller abierto',
          ),
          const SizedBox(height: 4),
          for (final stage in stages)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: MergeSemantics(
                child: Row(
                  children: [
                    SizedBox(
                      width: phone ? 128 : 160,
                      child: Text(
                        stage.$1,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: phone ? 13.5 : 14,
                        ),
                      ),
                    ),
                    Expanded(
                      child: HomeTrack(
                        fraction: (stage.$2 ?? 0) / top,
                        color: roles.chart.category(0),
                      ),
                    ),
                    SizedBox(
                      width: 62,
                      child: Text(
                        _hours(stage.$2),
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: homeTabular,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 22),
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
          const SizedBox(height: 16),
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Ciclo total · de la llegada a la entrega',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Text(
                  _stay(flow.totalMedianHours),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    fontFeatures: homeTabular,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CapacityCard extends StatelessWidget {
  const _CapacityCard({required this.metrics});

  final StrategicDashboardMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final value = metrics.value;
    String hours(double h) => '${h.round()} h';
    final coverage = value.mechanicEquivalentCoverage;
    final mechanics = value.mechanicCount == 1
        ? '1 mecánico'
        : '${value.mechanicCount} mecánicos';
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HomeCardHead(title: 'Capacidad'),
          const SizedBox(height: 4),
          HomeDataRow(
            label: const Text('Negocio abierto'),
            value: Text(hours(value.businessOpenHours)),
          ),
          HomeDataRow(
            label: Text('Asistencia · $mechanics'),
            value: Text(hours(value.mechanicAttendanceHours)),
          ),
          HomeDataRow(
            label: const Text('Cobertura'),
            value: Text(
                coverage == null ? '—' : homeDecimal(coverage, decimals: 2)),
          ),
          HomeDataRow(
            label: const Text('Horas imputadas a trabajos'),
            value: value.actualHours > 0
                ? Text(hours(value.actualHours))
                : const HomeTag('Sin registro', flat: true),
          ),
          HomeDataRow(
            label: const Text('Servicio por hora asistida'),
            value: Text(value.serviceSalesPerAttendanceHour == null
                ? '—'
                : homeMoney(value.serviceSalesPerAttendanceHour!)),
          ),
          HomeDataRow(
            label: const Text('Venta por hora asistida'),
            value: Text(value.netSalesPerAttendanceHour == null
                ? '—'
                : homeMoney(value.netSalesPerAttendanceHour!)),
            last: true,
          ),
        ],
      ),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({required this.metrics});

  final StrategicDashboardMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final value = metrics.value;
    final sold = value.workshopServiceSales;
    final cost = value.mechanicCostUsed;
    final contribution = value.laborContribution;
    final base = math.max(1.0, sold);
    final contributionShare = (contribution / base).clamp(0.0, 1.0);
    final costShare = (cost / base).clamp(0.0, 1.0);
    final costColor = roles.chart.category(7);
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HomeCardHead(title: 'Servicios del taller'),
          const SizedBox(height: 4),
          HomeDataRow(
            label: const Text('Servicios vendidos'),
            value: Text(homeMoney(sold)),
          ),
          HomeDataRow(
            label: const Text('Costo de mecánicos'),
            value: Text(homeMoney(cost)),
          ),
          HomeDataRow(
            label: const Text('Contribución'),
            value: Text(homeSigned(contribution)),
            prominent: true,
            valueColor: contribution < 0 ? roles.danger.accent : scheme.primary,
            last: true,
          ),
          const SizedBox(height: 14),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 19,
                child: Row(
                  // Sin estirar, un tramo sin hijo mide cero de alto.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (contributionShare > 0)
                      Expanded(
                        flex: math.max(1, (contributionShare * 1000).round()),
                        child: ColoredBox(color: roles.chart.sales),
                      ),
                    if (contributionShare > 0 && costShare > 0)
                      const SizedBox(width: 3),
                    if (costShare > 0)
                      Expanded(
                        flex: math.max(1, (costShare * 1000).round()),
                        child: ColoredBox(color: costColor),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              HomeSwatch(color: roles.chart.sales, round: true),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Contribución ${homePercent(contributionShare, decimals: 0)}',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                ),
              ),
              HomeSwatch(color: costColor),
              const SizedBox(width: 7),
              Text(
                'Costo ${homePercent(costShare, decimals: 0)}',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Sólo mano de obra: sin repuestos, IVA ni gastos generales.',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: roles.faintForeground,
            ),
          ),
        ],
      ),
    );
  }
}

/// La pestaña Productos.
class HomeProductsView extends StatelessWidget {
  const HomeProductsView({
    super.key,
    required this.controller,
    required this.layout,
  });

  final HomeOperationsController controller;
  final HomeLayout layout;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final pairs = layout == HomeLayout.wide;
        final window = controller.window;
        return _OperationsState(
          controller: controller,
          child: (metrics) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Pair(
                wide: pairs,
                left: _SalesMixCard(
                  metrics: metrics,
                  span: homeDateSpan(window.startDate, window.endDate),
                ),
                right: _RotationCard(metrics: metrics),
              ),
              const SizedBox(height: 18),
              _TopProductsCard(
                metrics: metrics,
                phone: layout == HomeLayout.phone,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SalesMixCard extends StatelessWidget {
  const _SalesMixCard({required this.metrics, required this.span});

  final StrategicDashboardMetrics metrics;
  final String span;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final value = metrics.value;
    final total =
        value.productSales + value.serviceSales + value.unclassifiedSales;
    final productColor = roles.chart.sales;
    final serviceColor = roles.chart.category(2);
    final otherColor = roles.chart.category(7);
    final margin = value.productGrossMarginRate;
    String share(double? s) => s == null ? '—' : homePercent(s, decimals: 0);
    Widget legend(Color color, bool round, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HomeSwatch(color: color, round: round),
            const SizedBox(width: 8),
            Flexible(child: Text(text)),
          ],
        );
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeCardHead(
            title: 'Composición de ventas',
            subtitle: span,
          ),
          const SizedBox(height: 16),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 19,
                child: total <= 0
                    ? ColoredBox(color: theme.colorScheme.surfaceContainerHigh)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (value.productSales > 0)
                            Expanded(
                              flex: math.max(1,
                                  (value.productSales / total * 1000).round()),
                              child: ColoredBox(color: productColor),
                            ),
                          if (value.serviceSales > 0) ...[
                            const SizedBox(width: 3),
                            Expanded(
                              flex: math.max(1,
                                  (value.serviceSales / total * 1000).round()),
                              child: ColoredBox(color: serviceColor),
                            ),
                          ],
                          if (value.unclassifiedSales > 0) ...[
                            const SizedBox(width: 3),
                            Expanded(
                              flex: math.max(
                                  1,
                                  (value.unclassifiedSales / total * 1000)
                                      .round()),
                              child: ColoredBox(color: otherColor),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          HomeDataRow(
            label: legend(productColor, true,
                'Productos · ${share(value.productSalesShare)}'),
            value: Text(homeMoney(value.productSales)),
          ),
          HomeDataRow(
            label: legend(serviceColor, false,
                'Servicios · ${share(value.serviceSalesShare)}'),
            value: Text(homeMoney(value.serviceSales)),
          ),
          if (value.unclassifiedSales > 0)
            HomeDataRow(
              label: legend(otherColor, false,
                  'Sin clasificar · ${share(value.unclassifiedSalesShare)}'),
              value: Text(homeMoney(value.unclassifiedSales)),
            ),
          HomeDataRow(
            label: const Text('Margen bruto de productos'),
            value: Text(share(margin)),
            prominent: true,
            last: true,
          ),
        ],
      ),
    );
  }
}

class _RotationCard extends StatelessWidget {
  const _RotationCard({required this.metrics});

  final StrategicDashboardMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final inventory = metrics.inventory;
    final cover = inventory.stockCoverDays;
    Widget stat(String number, String label) => MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                number,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontSize: 26,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -1,
                  fontFeatures: homeTabular,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 14,
                  color: roles.faintForeground,
                ),
              ),
            ],
          ),
        );
    return HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeCardHead(
            title: 'Rotación de stock',
            trailing: cover == null
                ? null
                : HomeTag('${cover.round()} días de cobertura'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: stat(
                  inventory.unitsSold.toStringAsFixed(0),
                  'Unidades vendidas',
                ),
              ),
              Expanded(
                child: stat('${inventory.soldProducts}', 'Productos vendidos'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          HomeDataRow(
            label: const Text('Productos sin salida'),
            value: Text('${inventory.stagnantProductCount}'),
          ),
          HomeDataRow(
            label: const Text('Valor sin salida'),
            value: Text(homeMoney(inventory.stagnantStockValue)),
            prominent: true,
            last: true,
          ),
        ],
      ),
    );
  }
}

enum _ProductSort { units, sales }

class _TopProductsCard extends StatefulWidget {
  const _TopProductsCard({required this.metrics, required this.phone});

  final StrategicDashboardMetrics metrics;
  final bool phone;

  @override
  State<_TopProductsCard> createState() => _TopProductsCardState();
}

class _TopProductsCardState extends State<_TopProductsCard> {
  _ProductSort _sort = _ProductSort.units;
  bool _descending = true;

  void _sortBy(_ProductSort sort) {
    setState(() {
      if (_sort == sort) {
        _descending = !_descending;
      } else {
        _sort = sort;
        _descending = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final phone = widget.phone;
    final products = [...widget.metrics.inventory.topProducts]..sort((a, b) {
        final byValue = _sort == _ProductSort.units
            ? a.units.compareTo(b.units)
            : a.sales.compareTo(b.sales);
        final ordered = _descending ? -byValue : byValue;
        return ordered != 0 ? ordered : b.sales.compareTo(a.sales);
      });

    Widget header(String text, _ProductSort sort) {
      final active = _sort == sort;
      return Semantics(
        button: true,
        label: 'Ordenar por ${text.toLowerCase()}',
        excludeSemantics: true,
        onTap: () => _sortBy(sort),
        child: InkWell(
          onTap: () => _sortBy(sort),
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    text,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: active ? scheme.primary : roles.faintForeground,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    active && !_descending
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: active ? scheme.primary : roles.faintForeground,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final unitsWidth = phone ? 84.0 : 110.0;
    final salesWidth = phone ? 92.0 : 130.0;
    return HomeCard(
      padding: EdgeInsets.fromLTRB(phone ? 16 : 20, 18, phone ? 16 : 20, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HomeCardHead(
            title: 'Más vendidos',
            subtitle: 'Últimos ${HomeOperationsController.days} días',
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: roles.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Producto',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: roles.faintForeground,
                    ),
                  ),
                ),
                SizedBox(
                  width: unitsWidth,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: header('Unidades', _ProductSort.units),
                  ),
                ),
                SizedBox(
                  width: salesWidth,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: header('Venta', _ProductSort.sales),
                  ),
                ),
              ],
            ),
          ),
          if (products.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Sin productos vendidos en el tramo',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var i = 0; i < products.length; i++)
              MergeSemantics(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 60),
                  decoration: BoxDecoration(
                    border: i == products.length - 1
                        ? null
                        : Border(bottom: BorderSide(color: roles.hairline)),
                  ),
                  child: Row(
                    children: [
                      if (!phone) ...[
                        SizedBox(
                          width: 30,
                          child: Text(
                            (i + 1).toString().padLeft(2, '0'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 13,
                              color: roles.faintForeground,
                              fontFeatures: homeTabular,
                            ),
                          ),
                        ),
                        Container(
                          width: 38,
                          height: 38,
                          margin: const EdgeInsets.only(right: 14),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.inventory_2_outlined,
                              size: 19, color: scheme.onSurfaceVariant),
                        ),
                      ],
                      Expanded(
                        child: Text(
                          // Hay fichas con saltos de línea dentro del nombre.
                          products[i].name.replaceAll(RegExp(r'\s+'), ' ').trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: phone ? 13.5 : 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: unitsWidth,
                        child: Text(
                          '${products[i].units.toStringAsFixed(products[i].units == products[i].units.roundToDouble() ? 0 : 1)} u',
                          textAlign: TextAlign.right,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: phone ? 13.5 : 14,
                            fontWeight: FontWeight.w500,
                            fontFeatures: homeTabular,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: salesWidth,
                        child: Text(
                          homeMoney(products[i].sales),
                          textAlign: TextAlign.right,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: phone ? 13.5 : 14,
                            fontWeight: FontWeight.w500,
                            fontFeatures: homeTabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
