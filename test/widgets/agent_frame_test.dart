import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/dev/agent_frame.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';

void main() {
  tearDown(() {
    AgentFrame.size.value = null;
    AppearanceService.debugThemeMode.value = null;
  });

  testWidgets('la app se dibuja a otro tamaño y sigue en la misma página',
      (tester) async {
    tester.view
      ..physicalSize = const Size(800, 600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const AgentFrame(child: _App()));
    expect(find.text('800x600 · 0'), findsOneWidget);
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.text('800x600 · 1'), findsOneWidget);

    // Un teléfono más alto que la ventana: entra achicado, arriba a la izquierda.
    AgentFrame.size.value = const Size(412, 915);
    await tester.pumpAndSettle();
    expect(find.text('412x915 · 1'), findsOneWidget);
    expect(AgentFrame.scaleIn(const Size(800, 600)), closeTo(600 / 915, .001));
    final drawn = tester.getRect(find.byType(Scaffold));
    expect(drawn.topLeft, Offset.zero);
    expect(drawn.height, moreOrLessEquals(600));
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.text('412x915 · 2'), findsOneWidget);

    // Uno que cabe no se agranda.
    AgentFrame.size.value = const Size(400, 300);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(Scaffold)), const Size(400, 300));
    expect(tester.getRect(find.byType(Scaffold)).width, 400);

    AgentFrame.size.value = null;
    await tester.pumpAndSettle();
    expect(find.text('800x600 · 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('mirarla en oscuro avisa a la app y no guarda la preferencia', () {
    final appearance = AppearanceService();
    addTearDown(appearance.dispose);
    var told = 0;
    appearance.addListener(() => told++);
    AppearanceService.debugThemeMode.value = ThemeMode.dark;
    expect(appearance.themeMode, ThemeMode.dark);
    expect(told, 1);
    AppearanceService.debugThemeMode.value = null;
    expect(appearance.themeMode, ThemeMode.light);
  });
}

class _App extends StatefulWidget {
  const _App();

  @override
  State<_App> createState() => _AppState();
}

class _AppState extends State<_App> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Builder(builder: (context) {
          final size = MediaQuery.sizeOf(context);
          return Scaffold(
            body: Align(
              alignment: Alignment.bottomRight,
              child: TextButton(
                onPressed: () => setState(() => _taps++),
                child: Text('${size.width.round()}x${size.height.round()}'
                    ' · $_taps'),
              ),
            ),
          );
        }),
      );
}
