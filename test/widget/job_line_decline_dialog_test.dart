import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_line_decline_dialog.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

// «No aceptó…» de una línea del trabajo (B3.1): el motivo es opcional.

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 800,
}) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.resolve(
      preset: AppearancePresets.all.first,
      brightness: brightness,
    ),
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  ));
}

void main() {
  testWidgets('el diálogo devuelve el motivo, o nada si se cancela',
      (tester) async {
    String? result = 'sin abrir';
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result = await showJobLineDeclineDialog(
              context,
              lineName: 'Eje trasero',
              quantity: 1,
              unitPrice: 12000,
            );
          },
          child: const Text('abrir'),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('No aceptó · Eje trasero'), findsOneWidget);
    expect(find.text(r'1 × $12.000 · $12.000'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('job-line-decline-note')),
      '  Lo cambia después  ',
    );
    await tester.tap(find.byKey(const ValueKey('job-line-decline-confirm')));
    await tester.pumpAndSettle();
    expect(result, 'Lo cambia después');

    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
