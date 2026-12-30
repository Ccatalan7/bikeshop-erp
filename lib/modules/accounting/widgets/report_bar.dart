import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/widgets/vb_short_select.dart';
import '../models/financial_report.dart';

/// El período de un reporte y lo que lo acompaña. En un teléfono baja de línea
/// en vez de cortarse.
class ReportBar extends StatelessWidget {
  const ReportBar({
    super.key,
    required this.period,
    required this.onPeriod,
    required this.dates,
    required this.onRefresh,
    this.basis,
  });

  final ReportPeriod period;
  final void Function(DateRange range, ReportPeriod period) onPeriod;
  final String dates;

  /// Nulo mientras se arma.
  final VoidCallback? onRefresh;
  final Widget? basis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 180,
                  child: VbShortSelect<ReportPeriod>(
                    value: period,
                    sheetTitle: 'Período',
                    semanticLabel: 'Período',
                    options: [
                      for (final option in ReportPeriod.values)
                        if (option != ReportPeriod.custom)
                          VbShortSelectOption(
                            value: option,
                            label: option.displayName,
                          ),
                    ],
                    onChanged: (next) => onPeriod(next.getDateRange(), next),
                  ),
                ),
                if (basis != null) SizedBox(width: 230, child: basis),
                Text(
                  dates,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh, size: 20),
            tooltip: 'Actualizar',
          ),
        ],
      ),
    );
  }
}

/// Una cifra del reporte, con lo que la explica debajo.
class ReportFigure extends StatelessWidget {
  const ReportFigure({
    super.key,
    required this.title,
    required this.value,
    required this.detail,
    this.valueColor,
  });

  final String title;
  final String value;
  final String detail;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: quiet),
            const SizedBox(height: 4),
            Text(
              value,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700, color: valueColor),
            ),
            const SizedBox(height: 2),
            Text(detail, style: quiet),
          ],
        ),
      ),
    );
  }
}

/// Cifras parejas en filas de hasta [perRow], o de a una si el lugar es
/// angosto.
class ReportFigures extends StatelessWidget {
  const ReportFigures({super.key, required this.figures, this.perRow = 3});

  final List<Widget> figures;
  final int perRow;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          const gap = 12.0;
          final columns = box.maxWidth >= 200 * perRow + gap * (perRow - 1)
              ? perRow
              : box.maxWidth >= 340
                  ? 2
                  : 1;
          final width = (box.maxWidth - gap * (columns - 1)) / columns;
          // De a dos, la que sobra toma la fila entera.
          final alone = columns == 2 && figures.length.isOdd;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final (index, figure) in figures.indexed)
                SizedBox(
                  width: alone && index == figures.length - 1
                      ? box.maxWidth
                      : width.floorToDouble(),
                  child: figure,
                ),
            ],
          );
        },
      );
}

/// `12,5 %`.
String reportPercent(double value) =>
    '${NumberFormat('#,##0.0', 'es_CL').format(value)} %';

/// `11,80`.
String reportRatio(double value) =>
    NumberFormat('#,##0.00', 'es_CL').format(value);

/// `30/12/2026`.
String reportDate(DateTime date) => DateFormat('dd/MM/yyyy').format(date);
