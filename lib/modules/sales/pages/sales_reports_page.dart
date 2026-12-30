import 'package:flutter/material.dart';

import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/report_row.dart';

class SalesReportsPage extends StatelessWidget {
  const SalesReportsPage({super.key});

  @override
  Widget build(BuildContext context) => MainLayout(
        title: 'Informes de ventas',
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            ReportRow(
              title: 'Ventas por artículo',
              icon: Icons.inventory_2_outlined,
              route: '/sales/reports/by-product',
            ),
            SizedBox(height: 12),
            ReportRow(
              title: 'Ventas por cliente',
              icon: Icons.people_outline,
              route: '/sales/reports/by-customer',
            ),
          ],
        ),
      );
}
