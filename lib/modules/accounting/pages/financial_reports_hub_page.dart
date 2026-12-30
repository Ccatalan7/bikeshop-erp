import 'package:flutter/material.dart';

import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/report_row.dart';

/// Los reportes de la contabilidad.
class FinancialReportsHubPage extends StatelessWidget {
  const FinancialReportsHubPage({super.key});

  @override
  Widget build(BuildContext context) => MainLayout(
        title: 'Reportes financieros',
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            ReportRow(
              title: 'Estado de resultados',
              icon: Icons.trending_up,
              route: '/accounting/reports/income-statement',
            ),
            SizedBox(height: 12),
            ReportRow(
              title: 'Balance general',
              icon: Icons.account_balance_outlined,
              route: '/accounting/reports/balance-sheet',
            ),
            SizedBox(height: 12),
            ReportRow(
              title: 'Resultado del mes',
              icon: Icons.bar_chart,
              route: '/accounting/months',
            ),
            SizedBox(height: 12),
            ReportRow(
              title: 'Asientos contables',
              icon: Icons.receipt_long_outlined,
              route: '/accounting/journal-entries',
            ),
          ],
        ),
      );
}
