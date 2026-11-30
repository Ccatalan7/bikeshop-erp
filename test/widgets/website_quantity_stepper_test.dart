import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/widgets/website_quantity_stepper.dart';

/// The quantity of a product in a price read from the catalog: one tap is
/// one more or one less, never under 1 nor over the most it counts.
void main() {
  Future<List<int>> pump(WidgetTester tester, int quantity) async {
    final changes = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF1E1E1E),
          body: Center(
            child: WebsiteQuantityStepper(
              quantity: quantity,
              max: 99,
              onChanged: changes.add,
            ),
          ),
        ),
      ),
    );
    return changes;
  }

  testWidgets('one more and one less', (tester) async {
    final changes = await pump(tester, 2);
    expect(find.text('×2'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Uno más'));
    await tester.tap(find.bySemanticsLabel('Uno menos'));
    expect(changes, [3, 1]);
  });

  testWidgets('never under one', (tester) async {
    final changes = await pump(tester, 1);
    await tester.tap(find.bySemanticsLabel('Uno menos'));
    expect(changes, isEmpty);
    await tester.tap(find.bySemanticsLabel('Uno más'));
    expect(changes, [2]);
  });

  testWidgets('never over the most it counts', (tester) async {
    final changes = await pump(tester, 99);
    await tester.tap(find.bySemanticsLabel('Uno más'));
    expect(changes, isEmpty);
  });

  testWidgets('each step is a target of 32 by 32', (tester) async {
    await pump(tester, 2);
    for (final label in ['Uno más', 'Uno menos']) {
      final size = tester.getSize(find.bySemanticsLabel(label));
      expect(size.width, greaterThanOrEqualTo(32), reason: label);
      expect(size.height, greaterThanOrEqualTo(32), reason: label);
    }
  });
}
