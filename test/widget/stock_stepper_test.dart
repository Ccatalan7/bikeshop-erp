import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/widgets/stock_controls.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

Future<List<int>> _typeable(WidgetTester tester, int value,
    {int step = 1, int? limit, bool touch = false}) async {
  final sent = <int>[];
  await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: Brightness.light),
      home: Scaffold(
          body: Column(children: [
        StatefulBuilder(
            builder: (_, set) => StockStepper(
                value: value,
                label: 'Piola de freno',
                stepSize: step,
                limit: limit,
                touch: touch,
                onChanged: (next) => set(() => sent.add(value = next)))),
        const SizedBox(height: 200, child: Text('Otra cosa')),
      ]))));
  return sent;
}

void main() {
  // Vicente dejó 70 piolas en un pedido tocando «más» cuarenta y tantas veces
  // (2026-12-28): la cifra se escribe.
  testWidgets('tocar la cifra deja escribirla y se guarda una vez',
      (tester) async {
    final sent = await _typeable(tester, 26, limit: 500);
    await tester.tap(find.text('26'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '70');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(sent, [70]);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('70'), findsOneWidget);
  });

  testWidgets('tocar fuera también la guarda, y Escape la deja como estaba',
      (tester) async {
    final sent = await _typeable(tester, 26);
    await tester.tap(find.text('26'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.text('Otra cosa'));
    await tester.pump();
    expect(sent, [12]);

    await tester.tap(find.text('12'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '99');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(sent, [12]);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('escrita también va por paquetes y no pasa del límite',
      (tester) async {
    final sent = await _typeable(tester, 4, step: 4, limit: 10);
    for (final (typed, saved) in [('7', 8), ('30', 8), ('', 8), ('0', 0)]) {
      await tester.tap(find.text('${sent.lastOrNull ?? 4}'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), typed);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(sent.last, saved, reason: 'escribió «$typed»');
    }
    expect(sent, [8, 0], reason: 'lo que no cambia no se manda');
  });

  testWidgets('en el teléfono la cifra se toca con el dedo', (tester) async {
    await _typeable(tester, 3, touch: true);
    final box = tester.getSize(
        find.ancestor(of: find.text('3'), matching: find.byType(InkWell)));
    expect(box.width, greaterThanOrEqualTo(48));
    expect(box.height, greaterThanOrEqualTo(48));
  });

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
