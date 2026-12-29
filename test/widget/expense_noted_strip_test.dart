import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vinabike_erp/modules/accounting/models/expense_entry_check.dart';
import 'package:vinabike_erp/modules/accounting/widgets/expense_noted_strip.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';

final _noted = NotedExpense(
  id: 'g1',
  number: 'GTO-09166',
  total: 13150,
  day: DateTime(2026, 12, 16),
  supplier: 'Fletes Prueba',
  text: 'Entrega / transporte · pedido 214582 de Distribuidora Ejemplo',
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await prepareFrameCapture();
  });

  for (final brightness in Brightness.values) {
    testWidgets('dice cuál es y lo abre, ${brightness.name}', (tester) async {
      tester.view
        ..physicalSize = const Size(380, 160)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var opened = 0;
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.all.first,
          brightness: brightness,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ExpenseNotedStrip(noted: _noted, onOpen: () => opened++),
          ),
        ),
      ));
      expect(find.text('Ya está anotado'), findsOneWidget);
      expect(
        find.textContaining(
            RegExp(r'^GTO-09166 · Fletes Prueba · \$\s?13\.150 · 16 dic$')),
        findsOneWidget,
      );
      expect(tester.getSize(find.byType(TextButton)).height,
          greaterThanOrEqualTo(48));
      await tester.tap(find.text('Ver ›'));
      expect(opened, 1);
      if (frameCaptureDir != null) {
        await captureFrame('gasto_anotado_${brightness.name}');
      }
    });
  }
}
