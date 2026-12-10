import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/navigation/open_over_app_watch.dart';

void main() {
  testWidgets(
      'a dialog, a sheet or a menu on the outer navigator is open over the '
      'app; a page pushed there is not (R-50)', (tester) async {
    final watch = OpenOverAppWatch.instance;
    late BuildContext home;
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [watch],
        home: Builder(
          builder: (context) {
            home = context;
            return const Scaffold(body: Text('Espacio de trabajo'));
          },
        ),
      ),
    );
    expect(watch.open.value, isFalse);

    final seen = <bool>[];
    void listen() => seen.add(watch.open.value);
    watch.open.addListener(listen);
    addTearDown(() => watch.open.removeListener(listen));

    showDialog<void>(
      context: home,
      builder: (_) => const AlertDialog(title: Text('Ir a página')),
    );
    await tester.pumpAndSettle();
    expect(watch.open.value, isTrue);
    Navigator.of(home).pop();
    await tester.pumpAndSettle();
    expect(watch.open.value, isFalse);

    showModalBottomSheet<void>(
      context: home,
      builder: (_) => const SizedBox(height: 120, child: Text('Hoja')),
    );
    await tester.pumpAndSettle();
    expect(watch.open.value, isTrue);
    Navigator.of(home).pop();
    await tester.pumpAndSettle();
    expect(watch.open.value, isFalse);

    Navigator.of(home).push(
      MaterialPageRoute<void>(builder: (_) => const Text('Otra página')),
    );
    await tester.pumpAndSettle();
    expect(watch.open.value, isFalse);
    expect(seen, [true, false, true, false]);
  });
}
