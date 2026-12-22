import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../themes/vinabike_theme_roles.dart';
import '../home_finance_controller.dart';
import '../home_range.dart';
import 'home_choices.dart';
import 'home_detail_sheet.dart';
import 'home_finance_charts.dart';
import 'home_money_chart.dart';
import 'home_spending.dart';
import 'home_ui.dart';

/// Cómo se acomoda el Inicio según el ancho que tiene.
enum HomeLayout { wide, medium, phone }

/// Los dos selectores de Finanzas, cada uno con su estrella: el tramo y la
/// base contable. Van arriba a la derecha de la tarjeta del gráfico, que es lo
/// que cambian; en el teléfono, más chicos.
class HomeFinanceControls extends StatelessWidget {
  const HomeFinanceControls({
    super.key,
    required this.controller,
    required this.phone,
  });

  final HomeFinanceController controller;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final today = controller.today;
        final range = controller.range;
        final rangeText = phone
            ? range.shortLabel(today)
            : range == HomeChartRange.custom
                ? controller.window.label
                : range.label;
        final basis = controller.basis.label;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HomeChoiceButton(
              label: rangeText,
              semanticsLabel: 'Tramo · ${range.label}',
              accent: true,
              compact: phone,
              onPressed: (anchor) => _openRanges(anchor),
            ),
            SizedBox(width: phone ? 4 : 8),
            HomeChoiceButton(
              label: basis,
              semanticsLabel: 'Base contable · $basis',
              icon: phone ? null : Icons.tune_rounded,
              compact: phone,
              onPressed: (anchor) => _openBasis(anchor),
            ),
          ],
        );
      },
    );
  }

  void _openRanges(BuildContext anchor) {
    final today = controller.today;
    unawaited(showHomePanel<void>(
      anchorContext: anchor,
      phone: phone,
      builder: (context) => HomeRangeOptions(
        range: controller.range,
        customFrom: controller.customFrom,
        customTo: controller.customTo,
        favorite: controller.favorites.range,
        today: today,
        firstDate: DateTime(today.year - 3, 1, 1),
        onChoose: (range, from, to) =>
            controller.chooseRange(range, from: from, to: to),
        onPin: (preference) => _pin(
          anchor,
          () => controller.pinRange(preference),
          failed: 'No se guardó el tramo por defecto',
        ),
      ),
    ));
  }

  void _openBasis(BuildContext anchor) {
    unawaited(showHomePanel<void>(
      anchorContext: anchor,
      phone: phone,
      builder: (context) => HomeBasisOptions(
        basis: controller.basis,
        favorite: controller.favorites.basis,
        onChoose: controller.chooseBasis,
        onPin: (basis) => _pin(
          anchor,
          () => controller.pinBasis(basis),
          failed: 'No se guardó la base por defecto',
        ),
      ),
    ));
  }

  /// Guarda una estrella; si no se pudo, lo dice y el menú vuelve a la de
  /// antes.
  Future<void> _pin(
    BuildContext anchor,
    Future<void> Function() save, {
    required String failed,
  }) async {
    try {
      await save();
    } catch (_) {
      if (anchor.mounted) {
        ScaffoldMessenger.maybeOf(anchor)
            ?.showSnackBar(SnackBar(content: Text(failed)));
      }
      rethrow;
    }
  }
}

/// La pestaña Finanzas: el gráfico del tramo, las cifras del mes elegido y sus
/// gastos por categoría.
class HomeFinanceView extends StatelessWidget {
  const HomeFinanceView({
    super.key,
    required this.controller,
    required this.layout,
    required this.viewportHeight,
    this.userId,
  });

  final String? userId;
  final HomeFinanceController controller;
  final HomeLayout layout;

  /// El alto de la ventana: en el teléfono el gráfico se mide con él.
  final double viewportHeight;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.accessDenied) return const _NoAccess();
        final labels = HomeMoneyLabels(cash: controller.cash);
        final phone = layout == HomeLayout.phone;
        final month = controller.selectedMonth;
        final monthText = controller.showingCurrentMonth
            ? '${homeDateSpan(month, controller.today)} ${month.year}'
            : homeMonthLong(month);
        final spendingCard = HomeSpendingCard(
          title: labels.spending,
          subtitle: '$monthText · ${controller.cash ? 'lo pagado' : 'sin IVA'}',
          spending: controller.spending,
          loading: controller.loadingSpending,
          failed: controller.spendingFailed,
          onRetry: controller.retry,
          layout: switch (layout) {
            HomeLayout.wide => HomeSpendingLayout.column,
            HomeLayout.medium => HomeSpendingLayout.row,
            HomeLayout.phone => HomeSpendingLayout.phone,
          },
          onOpen: (bucket) => _openMonth(
            context,
            income: false,
            bucketKey: bucket,
          ),
        );
        Widget chartCard() => _ChartCard(
              controller: controller,
              labels: labels,
              onOpenMonth: (income) => _openMonth(context, income: income),
              onOpenPoint: (i, income) => _openPoint(context, i, income),
            );
        switch (layout) {
          case HomeLayout.wide:
          case HomeLayout.medium:
            return LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              if (layout == HomeLayout.wide && width >= 1040) {
                return HomeFinanceCharts(
                  userId: userId,
                  width: width,
                  chart: chartCard(),
                  spending: spendingCard,
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                      height: homeChartCardHeight(width), child: chartCard()),
                  const SizedBox(height: 16),
                  HomeSpendingCard(
                    title: spendingCard.title,
                    subtitle: spendingCard.subtitle,
                    spending: spendingCard.spending,
                    loading: spendingCard.loading,
                    failed: spendingCard.failed,
                    onRetry: spendingCard.onRetry,
                    onOpen: spendingCard.onOpen,
                    layout: HomeSpendingLayout.row,
                  ),
                ],
              );
            });
          case HomeLayout.phone:
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PhoneChartCard(
                  controller: controller,
                  labels: labels,
                  viewportHeight: viewportHeight,
                  onOpenMonth: (income) => _openMonth(context, income: income),
                  onOpenPoint: (i, income) => _openPoint(context, i, income),
                ),
                SizedBox(height: phone ? 20 : 16),
                spendingCard,
              ],
            );
        }
      },
    );
  }

  bool get _phone => layout == HomeLayout.phone;

  /// El detalle del mes elegido: sus ventas (o cobros) o sus gastos (o pagos).
  void _openMonth(
    BuildContext context, {
    required bool income,
    String? bucketKey,
  }) {
    final month = controller.selectedMonth;
    final today = controller.today;
    final last = DateTime(month.year, month.month + 1, 0);
    unawaited(showHomePeriodDetail(
      context,
      phone: _phone,
      range: DateTimeRange(
        start: month,
        end: last.isAfter(today) ? today : last,
      ),
      income: income,
      cash: controller.cash,
      bucketKey: bucketKey,
      maxBuckets: bucketKey == null ? 5 : homeSpendingSlices,
    ));
  }

  /// Tocar la barra de un mes lo elige, y el Inicio muestra sus cifras. El
  /// detalle se abre al tocarla ya elegida (dueño, 2026-12-21: «a veces
  /// simplemente quiero seleccionar un mes»). Por día u hora no hay mes que
  /// elegir: abre directo.
  void _openPoint(BuildContext context, int index, bool income) {
    final points = controller.points;
    if (points == null || index >= points.length) return;
    final point = points[index];
    final chosen = point.month == controller.selectedMonth;
    controller.selectMonth(point.month);
    if (point.unit == HomeChartUnit.month && !chosen) {
      return;
    }
    unawaited(showHomePeriodDetail(
      context,
      phone: _phone,
      range: DateTimeRange(start: point.from, end: point.to),
      income: income,
      cash: controller.cash,
    ));
  }
}

/// El tramo escrito para la bajada del gráfico: «ene – dic 2026»,
/// «dic 2025 – nov 2026» o, por día, «12–18 dic 2026».
String homeWindowSpan(HomeChartWindow window) {
  final from = window.from;
  final to = window.to;
  if (window.unit == HomeChartUnit.month) {
    final first = homeMonthShort(from.month).toLowerCase();
    final last = homeMonthShort(to.month).toLowerCase();
    if (from.year == to.year && from.month == to.month)
      return '$last ${to.year}';
    return from.year == to.year
        ? '$first – $last ${to.year}'
        : '$first ${from.year} – $last ${to.year}';
  }
  return '${homeDateSpan(from, to)} ${to.year}';
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.controller,
    required this.labels,
    required this.onOpenMonth,
    required this.onOpenPoint,
  });

  final HomeFinanceController controller;
  final HomeMoneyLabels labels;
  final ValueChanged<bool> onOpenMonth;
  final HomeOpenPoint onOpenPoint;

  @override
  Widget build(BuildContext context) {
    final points = controller.points;
    final window = controller.window;
    return HomeCard(
      semanticsLabel: '${labels.title} · ${window.label}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 40,
            child: HomeCardHead(
              title: labels.title,
              subtitle:
                  '${homeWindowSpan(window)} · ${controller.cash ? 'cobrado y pagado' : 'sin IVA'}',
              trailing:
                  HomeFinanceControls(controller: controller, phone: false),
            ),
          ),
          const SizedBox(height: 14),
          _MonthStrip(
            controller: controller,
            labels: labels,
            onOpenMonth: onOpenMonth,
          ),
          // Aire entre el resumen del mes y el tope del gráfico.
          const SizedBox(height: 22),
          Expanded(
            child: points == null
                ? _ChartPlaceholder(
                    failed: controller.pointsFailed || controller.monthsFailed,
                    onRetry: controller.retry,
                  )
                : AnimatedOpacity(
                    opacity: controller.loadingPoints ? 0.55 : 1,
                    duration: const Duration(milliseconds: 160),
                    child: points.isEmpty
                        ? const _NoMovements()
                        : HomePairedChart(
                            model: HomeChartModel(
                              points: points,
                              today: controller.today,
                              selectedMonth: controller.selectedMonth,
                              labels: labels,
                            ),
                            onOpen: onOpenPoint,
                            onSelect: (i) =>
                                controller.selectMonth(points[i].month),
                          ),
                  ),
          ),
          _ChartFoot(controller: controller, labels: labels),
        ],
      ),
    );
  }
}

/// El mes elegido en una franja gris: su nombre, sus dos cifras con su
/// «Ver ›» y el resultado a la derecha.
class _MonthStrip extends StatelessWidget {
  const _MonthStrip({
    required this.controller,
    required this.labels,
    required this.onOpenMonth,
  });

  final HomeFinanceController controller;
  final HomeMoneyLabels labels;
  final ValueChanged<bool> onOpenMonth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final month = controller.selectedMonth;
    final figures = controller.figures;
    final result = figures?.result;
    final faint = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      color: roles.faintForeground,
      fontFeatures: homeTabular,
    );
    final label = theme.textTheme.bodySmall?.copyWith(
      fontSize: 13,
      color: scheme.onSurfaceVariant,
    );
    final amount = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      fontFeatures: homeTabular,
    );

    final name = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          homeMonthLong(month),
          style: theme.textTheme.titleSmall?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(width: 8),
        if (controller.showingCurrentMonth)
          Text('en curso', style: faint)
        else
          HomeLink(
            label: 'Mes actual',
            semanticsLabel: 'Volver al mes actual',
            onTap: controller.backToCurrentMonth,
          ),
        if (controller.loadingAny) ...[
          const SizedBox(width: 8),
          const SizedBox(
            width: 11,
            height: 11,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          ),
        ],
      ],
    );

    Widget series(bool income) {
      final value = figures == null
          ? '—'
          : homeMoney(income ? figures.income : figures.expense);
      final text = income ? labels.income : labels.expense;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HomeSwatch(
            color: income ? roles.chart.sales : roles.chart.spend,
            round: income,
          ),
          const SizedBox(width: 7),
          Text(text, style: label),
          const SizedBox(width: 7),
          Text(value, style: amount),
          const SizedBox(width: 4),
          HomeLink(
            label: 'Ver',
            semanticsLabel:
                '$text de ${homeMonthLong(month)}, $value. Ver detalle',
            onTap: () => onOpenMonth(income),
          ),
        ],
      );
    }

    final resultBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(labels.result, style: label),
        const SizedBox(width: 8),
        Text(
          result == null ? '—' : homeSigned(result),
          style: amount?.copyWith(
            fontSize: 15,
            color: result == null
                ? null
                : result < 0
                    ? roles.danger.accent
                    : result > 0
                        ? scheme.primary
                        : null,
          ),
        ),
      ],
    );

    final hourNote = controller.window.unit == HomeChartUnit.hour
        ? const HomeTag('Ventas cada 2 h', flat: true)
        : null;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: LayoutBuilder(builder: (context, constraints) {
          // En una línea sólo si cabe holgado; si no, en dos.
          if (constraints.maxWidth >= 880) {
            return SizedBox(
              height: 34,
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          name,
                          const SizedBox(width: 22),
                          series(true),
                          const SizedBox(width: 18),
                          series(false),
                          if (hourNote != null) ...[
                            const SizedBox(width: 12),
                            hourNote,
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  resultBlock,
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 30,
                child: Row(children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: name,
                    ),
                  ),
                  const SizedBox(width: 8),
                  resultBlock,
                ]),
              ),
              SizedBox(
                height: 32,
                child: Row(children: [
                  Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: series(true))),
                  const SizedBox(width: 14),
                  Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: series(false))),
                ]),
              ),
            ],
          );
        }),
      ),
    );
  }
}

/// El pie del gráfico: qué es cada color y cuánto dejó el tramo entero.
class _ChartFoot extends StatelessWidget {
  const _ChartFoot({required this.controller, required this.labels});

  final HomeFinanceController controller;
  final HomeMoneyLabels labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final points = controller.points;
    final style = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      color: scheme.onSurfaceVariant,
      fontFeatures: homeTabular,
    );
    Widget key(Widget swatch, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            swatch,
            const SizedBox(width: 6),
            Text(text, style: style)
          ],
        );

    String? total;
    Color? totalColor;
    if (points != null && points.isNotEmpty) {
      final unit = controller.window.unit;
      final income = points.fold<double>(0, (sum, p) => sum + p.income);
      if (unit == HomeChartUnit.hour) {
        total = '${labels.income}: ${homeMoney(income)}';
      } else {
        final result = points.fold<double>(
          0,
          (sum, p) => sum + p.income - (p.expense ?? 0),
        );
        final count = points.length;
        final noun = unit == HomeChartUnit.month
            ? (count == 1 ? 'mes' : 'meses')
            : (count == 1 ? 'día' : 'días');
        total = '$count $noun: ${homeSigned(result)}';
        totalColor = result < 0
            ? roles.danger.accent
            : result > 0
                ? scheme.primary
                : null;
      }
    }
    final hasExpense = points?.any((p) => p.expense != null) ?? true;

    return Container(
      height: 44,
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: roles.hairline)),
      ),
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                key(HomeSwatch(color: roles.chart.sales, round: true),
                    labels.income),
                if (hasExpense)
                  key(HomeSwatch(color: roles.chart.spend), labels.expense),
                key(
                  SizedBox(
                    width: 10,
                    height: 10,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: ColoredBox(
                        color: roles.chart.salesDeep,
                        child: const CustomPaint(painter: HomeHatchPainter()),
                      ),
                    ),
                  ),
                  'En curso',
                ),
              ],
            ),
          ),
          if (total != null)
            Text(
              total,
              style: style?.copyWith(
                fontWeight: FontWeight.w700,
                color: totalColor ?? scheme.onSurface,
              ),
            ),
        ],
      ),
    );
  }
}

class _PhoneChartCard extends StatelessWidget {
  const _PhoneChartCard({
    required this.controller,
    required this.labels,
    required this.viewportHeight,
    required this.onOpenMonth,
    required this.onOpenPoint,
  });

  final HomeFinanceController controller;
  final HomeMoneyLabels labels;
  final double viewportHeight;
  final ValueChanged<bool> onOpenMonth;
  final HomeOpenPoint onOpenPoint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = controller.points;
    // Lo de hoy, el gráfico y sus cifras caben en la primera pantalla.
    final half = ((viewportHeight - 470) / 2).clamp(70.0, 124.0);
    return HomeCard(
      semanticsLabel: '${labels.title} · ${controller.window.label}',
      padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 60,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      labels.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: (MediaQuery.sizeOf(context).width * 0.0442)
                            .clamp(15.0, 19.0),
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                      ),
                    ),
                  ),
                ),
                HomeFinanceControls(controller: controller, phone: true),
              ],
            ),
          ),
          if (points == null)
            SizedBox(
              height: half * 2 + 34,
              child: _ChartPlaceholder(
                failed: controller.pointsFailed || controller.monthsFailed,
                onRetry: controller.retry,
              ),
            )
          else
            AnimatedOpacity(
              opacity: controller.loadingPoints ? 0.55 : 1,
              duration: const Duration(milliseconds: 160),
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: points.isEmpty
                    ? SizedBox(
                        height: half * 2 + 34, child: const _NoMovements())
                    : HomeMirrorChart(
                        model: HomeChartModel(
                          points: points,
                          today: controller.today,
                          selectedMonth: controller.selectedMonth,
                          labels: labels,
                        ),
                        half: half,
                        onOpen: onOpenPoint,
                        onSelect: (i) =>
                            controller.selectMonth(points[i].month),
                      ),
              ),
            ),
          const SizedBox(height: 14),
          _PhoneFigures(
            controller: controller,
            labels: labels,
            onOpen: onOpenMonth,
          ),
        ],
      ),
    );
  }
}

/// Las cifras del mes en una sola fila y del mismo tamaño (dueño: «el número
/// del resultado está gigante»).
class _PhoneFigures extends StatelessWidget {
  const _PhoneFigures({
    required this.controller,
    required this.labels,
    required this.onOpen,
  });

  final HomeFinanceController controller;
  final HomeMoneyLabels labels;
  final ValueChanged<bool> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final figures = controller.figures;
    final month = controller.selectedMonth;
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final valueSize = (width * 0.0425).clamp(12.0, 17.0);
      final labelSize = (width * 0.0335).clamp(10.0, 14.0);
      final labelStyle = theme.textTheme.bodySmall?.copyWith(
        fontSize: labelSize,
        color: scheme.onSurfaceVariant,
        letterSpacing: -0.2,
      );
      final valueStyle = theme.textTheme.bodyMedium?.copyWith(
        fontSize: valueSize,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
        fontFeatures: homeTabular,
      );

      Widget series(bool income) {
        final amount = figures == null
            ? null
            : income
                ? figures.income
                : figures.expense;
        final label = income ? labels.income : labels.expense;
        return Semantics(
          button: true,
          label:
              '$label, ${amount == null ? '—' : homeMoney(amount)}. Ver detalle',
          excludeSemantics: true,
          onTap: () => onOpen(income),
          child: InkWell(
            onTap: () => onOpen(income),
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        HomeSwatch(
                          color: income ? roles.chart.sales : roles.chart.spend,
                          round: true,
                          size: 7,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: labelStyle),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(amount == null ? '—' : homeMoney(amount),
                        maxLines: 1, style: valueStyle),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      final result = figures?.result;
      final period = controller.showingCurrentMonth
          ? Semantics(
              label: '${homeMonthLong(month)}, en curso',
              excludeSemantics: true,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('En curso',
                      style: labelStyle?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      )),
                  const SizedBox(height: 5),
                  Text(homeDateSpan(month, controller.today),
                      style: labelStyle?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: homeTabular,
                      )),
                ],
              ),
            )
          : Semantics(
              button: true,
              label: '${homeMonthLong(month)}. Volver al mes actual',
              excludeSemantics: true,
              onTap: controller.backToCurrentMonth,
              child: InkWell(
                onTap: controller.backToCurrentMonth,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minHeight: 48, minWidth: 48),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${homeMonthShort(month.month)} ${month.year}',
                          style: labelStyle?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: homeTabular,
                          )),
                      const SizedBox(height: 5),
                      Text('Mes actual',
                          style: labelStyle?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                            decorationColor: scheme.primary,
                          )),
                    ],
                  ),
                ),
              ),
            );

      return Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Row(
          children: [
            period,
            const Spacer(),
            series(true),
            SizedBox(width: math.max(4, width * 0.02)),
            series(false),
            const Spacer(),
            Semantics(
              label:
                  '${labels.result}, ${result == null ? '—' : homeSigned(result)}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(labels.result, style: labelStyle),
                  const SizedBox(height: 5),
                  Text(
                    result == null ? '—' : homeSigned(result),
                    style: valueStyle?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: result == null
                          ? null
                          : result < 0
                              ? roles.danger.accent
                              : result > 0
                                  ? scheme.primary
                                  : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _ChartPlaceholder extends StatelessWidget {
  const _ChartPlaceholder({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: failed
          ? TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('No cargó · Reintentar'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            )
          : const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
    );
  }
}

class _NoMovements extends StatelessWidget {
  const _NoMovements();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Text(
        'Sin movimientos',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _NoAccess extends StatelessWidget {
  const _NoAccess();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return HomeCard(
      child: SizedBox(
        height: 160,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded,
                  size: 20, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Lo ve quien administra la contabilidad del taller',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
