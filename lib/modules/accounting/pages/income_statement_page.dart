import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';

import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/financial_report.dart';
import '../models/income_statement.dart';
import '../services/financial_reports_service.dart';
import '../widgets/report_bar.dart';
import '../widgets/report_line_widget.dart';
import '../../../shared/utils/error_words.dart';

/// El estado de resultados de un período.
class IncomeStatementPage extends StatefulWidget {
  const IncomeStatementPage({super.key});

  @override
  State<IncomeStatementPage> createState() => _IncomeStatementPageState();
}

class _IncomeStatementPageState extends State<IncomeStatementPage> {
  IncomeStatement? _statement;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isCashFlow = true; // Default to Cash Flow (Efectivo)

  late DateRange _dateRange;
  late ReportPeriod _selectedPeriod;
  final NumberFormat _currencyFormat = ChileanUtils.currencyFormat;

  @override
  void initState() {
    super.initState();
    // Default to current month
    _selectedPeriod = ReportPeriod.currentMonth;
    _dateRange = _selectedPeriod.getDateRange();
    _loadStatement();
  }

  Future<void> _loadStatement() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final service = context.read<FinancialReportsService>();
      final statement = await service.generateIncomeStatement(
        startDate: _dateRange.start,
        endDate: _dateRange.end,
        isCashFlow: _isCashFlow,
      );

      setState(() {
        _statement = statement;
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
      _dateRange = range;
      _selectedPeriod = period;
    });
    _loadStatement();
  }

  @override
  Widget build(BuildContext context) => MainLayout(
        title: 'Estado de resultados',
        child: Column(
          children: [
            ReportBar(
              period: _selectedPeriod,
              onPeriod: _onDateRangeChanged,
              dates: '${reportDate(_dateRange.start)} – '
                  '${reportDate(_dateRange.end)}',
              onRefresh: _isLoading ? null : _loadStatement,
              basis: VbSegmented<bool>(
                groupLabel: 'Base',
                value: _isCashFlow,
                options: const [
                  VbSegmentedOption(value: true, label: 'Efectivo'),
                  VbSegmentedOption(value: false, label: 'Devengado'),
                ],
                onChanged: (cash) {
                  setState(() => _isCashFlow = cash);
                  _loadStatement();
                },
              ),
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
            SizedBox(height: 12),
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
            const SizedBox(height: 12),
            Text(
              _errorMessage!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _loadStatement,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    if (_statement == null) {
      return const Center(
        child: Text('No hay datos para mostrar'),
      );
    }

    final statement = _statement!;
    final roles = VinabikeThemeRoles.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ReportFigures(figures: [
          ReportFigure(
            title: 'Utilidad bruta',
            value: _currencyFormat.format(statement.grossProfit),
            detail: 'Margen ${reportPercent(statement.grossMargin)}',
          ),
          ReportFigure(
            title: 'Utilidad operacional',
            value: _currencyFormat.format(statement.operatingProfit),
            detail: 'Margen ${reportPercent(statement.operatingMargin)}',
          ),
          ReportFigure(
            title: 'Utilidad neta',
            value: _currencyFormat.format(statement.netIncome),
            detail: 'Margen ${reportPercent(statement.netMargin)}',
            valueColor: statement.isProfitable
                ? roles.success.accent
                : roles.danger.accent,
          ),
        ]),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final line in statement.allLines)
                ReportLineWidget(line: line, currencyFormat: _currencyFormat),
            ],
          ),
        ),
      ],
    );
  }
}
