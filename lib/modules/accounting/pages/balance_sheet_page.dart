import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';

import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/financial_report.dart';
import '../models/balance_sheet.dart';
import '../services/financial_reports_service.dart';
import '../widgets/report_bar.dart';
import '../widgets/report_line_widget.dart';
import '../../../shared/utils/error_words.dart';

/// El balance a una fecha.
class BalanceSheetPage extends StatefulWidget {
  const BalanceSheetPage({super.key});

  @override
  State<BalanceSheetPage> createState() => _BalanceSheetPageState();
}

class _BalanceSheetPageState extends State<BalanceSheetPage> {
  BalanceSheet? _balanceSheet;
  bool _isLoading = false;
  String? _errorMessage;

  late DateTime _asOfDate;
  late ReportPeriod _selectedPeriod;
  final NumberFormat _currencyFormat = ChileanUtils.currencyFormat;

  @override
  void initState() {
    super.initState();
    // Default to end of current month
    _selectedPeriod = ReportPeriod.currentMonth;
    final range = _selectedPeriod.getDateRange();
    _asOfDate = range.end;
    _loadBalanceSheet();
  }

  Future<void> _loadBalanceSheet() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final service = context.read<FinancialReportsService>();

      // Calculate period start for ROE/ROA (beginning of year)
      final periodStart = DateTime(_asOfDate.year, 1, 1);

      final balanceSheet = await service.generateBalanceSheet(
        asOfDate: _asOfDate,
        periodStartDate: periodStart,
      );

      setState(() {
        _balanceSheet = balanceSheet;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'No se pudo armar el reporte: ${errorWords(e)}';
        _isLoading = false;
      });
    }
  }

  void _onDateRangeChanged(DateRange range, ReportPeriod period) {
    setState(() {
      _asOfDate = range.end; // Balance sheet is as of end date
      _selectedPeriod = period;
    });
    _loadBalanceSheet();
  }

  @override
  Widget build(BuildContext context) => MainLayout(
        title: 'Balance general',
        child: Column(
          children: [
            ReportBar(
              period: _selectedPeriod,
              onPeriod: _onDateRangeChanged,
              dates: 'Al ${reportDate(_asOfDate)}',
              onRefresh: _isLoading ? null : _loadBalanceSheet,
            ),
            Expanded(child: _buildContent()),
          ],
        ),
      );

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            BrandedLoading(),
            SizedBox(height: 16),
            Text('Generando reporte...'),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadBalanceSheet,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    if (_balanceSheet == null) {
      return const Center(
        child: Text('No hay datos para mostrar'),
      );
    }

    final sheet = _balanceSheet!;
    final theme = Theme.of(context);
    final tone = sheet.isBalanced
        ? VinabikeThemeRoles.of(context).success
        : VinabikeThemeRoles.of(context).danger;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: tone.container,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                sheet.isBalanced ? Icons.check_circle : Icons.error,
                color: tone.onContainer,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  sheet.isBalanced
                      ? 'Cuadra: activos = pasivos + patrimonio'
                      : 'No cuadra por '
                          '${_currencyFormat.format(sheet.accountingEquationDifference)}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tone.onContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ReportFigures(figures: [
          ReportFigure(
            title: 'Capital de trabajo',
            value: _currencyFormat.format(sheet.workingCapital),
            detail: 'Activos menos pasivos circulantes',
          ),
          ReportFigure(
            title: 'Razón corriente',
            value: reportRatio(sheet.currentRatio),
            detail: 'Activos sobre pasivos circulantes',
          ),
          ReportFigure(
            title: 'Endeudamiento',
            value: reportPercent(sheet.debtRatio * 100),
            detail: 'Pasivos sobre activos',
          ),
          ReportFigure(
            title: 'Deuda sobre patrimonio',
            value: reportRatio(sheet.debtToEquityRatio),
            detail: 'Pasivos sobre patrimonio',
          ),
          if (sheet.periodNetIncome != 0) ...[
            ReportFigure(
              title: 'Rentabilidad del patrimonio',
              value: reportPercent(sheet.returnOnEquity),
              detail: 'Utilidad neta sobre patrimonio',
            ),
            ReportFigure(
              title: 'Rentabilidad de los activos',
              value: reportPercent(sheet.returnOnAssets),
              detail: 'Utilidad neta sobre activos',
            ),
          ],
        ]),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final line in sheet.allLines)
                ReportLineWidget(line: line, currencyFormat: _currencyFormat),
            ],
          ),
        ),
      ],
    );
  }
}
