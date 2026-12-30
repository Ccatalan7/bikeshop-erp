import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/widgets/page_tools.dart';

const _search = ValueKey('buscar');
const _filters = ValueKey('filtros');
const _add = ValueKey('nueva');

Future<void> _pump(WidgetTester tester, double width) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 700);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Column(
          children: [
            PageTools(
              search: const SizedBox(
                key: _search,
                height: 48,
                child: TextField(),
              ),
              tools: [
                OutlinedButton.icon(
                  key: _filters,
                  onPressed: () {},
                  icon: const Icon(Icons.filter_list),
                  label: const Text('Filtros'),
                ),
                FilledButton.icon(
                  key: _add,
                  onPressed: () {},
                  icon: const Icon(Icons.add),
                  label: const Text('Nueva licencia'),
                ),
              ],
            ),
            const Expanded(child: SizedBox()),
          ],
        ),
      ),
    ),
  );
}

void main() {
  for (final width in const [320.0, 384.0, 412.0]) {
    testWidgets('en ${width.toInt()} px el buscador toma su línea entera',
        (tester) async {
      await _pump(tester, width);

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(_search)).width, width - 32);
      final search = tester.getRect(find.byKey(_search));
      for (final tool in const [_filters, _add]) {
        final box = tester.getRect(find.byKey(tool));
        expect(box.top, greaterThan(search.bottom));
        expect(box.right, lessThanOrEqualTo(width - 16));
      }
    });
  }

  testWidgets('en escritorio va todo en una línea', (tester) async {
    await _pump(tester, 1100);

    expect(tester.takeException(), isNull);
    final line = tester.getCenter(find.byKey(_search)).dy;
    expect(tester.getCenter(find.byKey(_filters)).dy, line);
    expect(tester.getCenter(find.byKey(_add)).dy, line);
    expect(tester.getSize(find.byKey(_search)).width, greaterThan(600));
  });
}
