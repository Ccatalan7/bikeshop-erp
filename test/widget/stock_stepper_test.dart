import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_controls.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

void main() {
  testWidgets('se suma y se resta hasta completar el paquete', (tester) async {
    late int value;
    Future<void> show(int start, {int step = 1, int? limit}) async {
      value = start;
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(
              preset: AppearancePresets.pacific, brightness: Brightness.light),
          home: Scaffold(
              body: StatefulBuilder(
                  builder: (_, set) => StockStepper(
                      value: value,
                      label: 'Pastilla',
                      stepSize: step,
                      limit: limit,
                      onChanged: (next) => set(() => value = next))))));
    }

    Future<int> press(String name) async {
      await tester.tap(find.byIcon(name == 'Más' ? Icons.add : Icons.remove));
      await tester.pump();
      return value;
    }

    await show(7, step: 4);
    expect(await press('Más'), 8);
    expect(await press('Más'), 12);
    expect(await press('Menos'), 8);
    await show(7, step: 4);
    expect(await press('Menos'), 4);
    expect(await press('Menos'), 0);
    expect(await press('Menos'), 0, reason: 'No baja de cero');

    await show(2);
    expect(await press('Más'), 3);
    expect(await press('Menos'), 2);

    await show(6, step: 4, limit: 10);
    expect(await press('Más'), 8);
    expect(await press('Más'), 8, reason: 'Otro paquete pasa del límite');
  });
}
