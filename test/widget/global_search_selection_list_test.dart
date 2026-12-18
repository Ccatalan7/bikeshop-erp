import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/widgets/global_search/global_search_result_views.dart';

/// La marca del buscador es una sola pieza que se desliza entre filas: no
/// una fila que se apaga mientras otra se enciende (dueño, 2026-12-18: «la
/// animación que hace al hacer hover entre filas es un poco brusca»).
void main() {
  Widget list({
    required int? selected,
    Object rowsKey = 'filas',
    bool reduceMotion = false,
    List<int>? hovered,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(600, 800),
          disableAnimations: reduceMotion,
        ),
        child: Scaffold(
          body: GlobalSearchSelectionList(
            selected: selected,
            rowsKey: rowsKey,
            children: [
              const GlobalSearchGroupHeader(title: 'Gastos', count: 3),
              for (var i = 0; i < 3; i++)
                GlobalSearchChoiceRow(
                  key: ValueKey('fila-$i'),
                  title: 'Fila $i',
                  leading: const GlobalSearchChoiceIcon(icon: Icons.receipt),
                  highlighted: selected == i + 1,
                  onTap: () {},
                  onHover: () => hovered?.add(i),
                ),
            ],
          ),
        ),
      ),
    );
  }

  GlobalSearchSelectionListState state(WidgetTester tester) =>
      tester.state(find.byType(GlobalSearchSelectionList));

  testWidgets('la marca viaja de una fila a otra en vez de saltar',
      (tester) async {
    await tester.pumpWidget(list(selected: 1));
    final from = state(tester).rowRect(1)!;
    final to = state(tester).rowRect(3)!;
    expect(state(tester).markRect, from);

    await tester.pumpWidget(list(selected: 3));
    await tester.pump(const Duration(milliseconds: 40));
    final midway = state(tester).markRect!;
    expect(midway.top, greaterThan(from.top));
    expect(midway.top, lessThan(to.top));

    await tester.pumpAndSettle();
    final settled = state(tester).markRect!;
    expect(settled.top, moreOrLessEquals(to.top, epsilon: 0.01));
    expect(settled.bottom, moreOrLessEquals(to.bottom, epsilon: 0.01));
  });

  testWidgets('si cambia de destino a medio camino, sigue desde donde va',
      (tester) async {
    await tester.pumpWidget(list(selected: 1));
    final first = state(tester).rowRect(1)!;
    await tester.pumpWidget(list(selected: 3));
    await tester.pump(const Duration(milliseconds: 30));
    final before = state(tester).markRect!;

    // De vuelta a la fila del medio: no reaparece en la de origen ni en la
    // de destino, parte de donde estaba.
    await tester.pumpWidget(list(selected: 2));
    await tester.pump();
    final after = state(tester).markRect!;
    expect((after.top - before.top).abs(), lessThan(first.height));
    await tester.pumpAndSettle();
    expect(
      state(tester).markRect!.top,
      moreOrLessEquals(state(tester).rowRect(2)!.top, epsilon: 0.01),
    );
  });

  testWidgets('con «reducir movimiento» la marca salta sin deslizarse',
      (tester) async {
    await tester.pumpWidget(list(selected: 1, reduceMotion: true));
    await tester.pumpWidget(list(selected: 3, reduceMotion: true));
    await tester.pump();
    expect(state(tester).markRect, state(tester).rowRect(3));
  });

  testWidgets('con otras filas la marca salta: no viene de ninguna parte',
      (tester) async {
    await tester.pumpWidget(list(selected: 1));
    await tester.pumpWidget(list(selected: 3, rowsKey: 'otra búsqueda'));
    await tester.pump();
    expect(state(tester).markRect, state(tester).rowRect(3));
  });

  testWidgets('sólo un movimiento del puntero elige la fila', (tester) async {
    final hovered = <int>[];
    await tester.pumpWidget(list(selected: 1, hovered: hovered));
    final middle = tester.getCenter(find.byKey(const ValueKey('fila-1')));

    // Un puntero que aparece (o una lista que se desplaza bajo él) no elige.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: middle);
    await tester.pump();
    expect(hovered, isEmpty);

    await mouse.moveTo(middle + const Offset(0, 2));
    await tester.pump();
    expect(hovered, [1]);
    await mouse.removePointer();
  });

  testWidgets('las filas no cambian de grosor al elegirse', (tester) async {
    await tester.pumpWidget(list(selected: 1));
    FontWeight? weightOf(String text) =>
        tester.widget<Text>(find.text(text)).style?.fontWeight;
    expect(weightOf('Fila 0'), weightOf('Fila 1'));
  });
}
