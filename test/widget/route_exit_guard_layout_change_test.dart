import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/shared/routes/route_exit_guard.dart';

// Cambiar el ancho de la ventana, o girar una tableta, monta el Router en otra
// parte del árbol. go_router relee la misma ruta en pleno armado del cuadro y,
// para él, una página abierta con `push` sale y vuelve a entrar: preguntaba
// «¿Salir sin guardar?» sin que nadie se fuera, y en la app de prueba la página
// quedaba sin responder (2026-12-17).

const _scope = 'trabajo';

class _Editor extends StatefulWidget {
  const _Editor({required this.asked});

  final List<String> asked;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _text = TextEditingController(text: 'sin guardar');

  @override
  void initState() {
    super.initState();
    RouteExitGuard.register(_scope, this, () async {
      widget.asked.add('pregunta');
      return await showDialog<bool>(
            context: context,
            builder: (_) => const AlertDialog(title: Text('¿Salir?')),
          ) ??
          false;
    });
  }

  @override
  void dispose() {
    RouteExitGuard.unregister(_scope, this);
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: TextField(controller: _text));
}

void main() {
  testWidgets('cambiar de ancho no es salir', (tester) async {
    final asked = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(body: Text('Lista')),
          routes: [
            GoRoute(
              path: 'editar',
              onExit: (_, __) => RouteExitGuard.canExit(_scope),
              builder: (_, __) => _Editor(asked: asked),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    final page = GlobalKey();

    Future<void> pump({required bool wide}) => tester.pumpWidget(
          MaterialApp(
            home: Row(
              children: [
                if (wide) const SizedBox(width: 120, child: Text('Menú')),
                Expanded(
                  child: wide
                      ? ColoredBox(
                          color: Colors.white,
                          child: KeyedSubtree(
                            key: page,
                            child: Router<Object>.withConfig(config: router),
                          ),
                        )
                      : KeyedSubtree(
                          key: page,
                          child: Router<Object>.withConfig(config: router),
                        ),
                ),
              ],
            ),
          ),
        );

    await pump(wide: true);
    await tester.pumpAndSettle();
    router.push('/editar');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'lo que iba escribiendo');

    await pump(wide: false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(asked, isEmpty);
    expect(find.text('¿Salir?'), findsNothing);
    expect(find.text('lo que iba escribiendo'), findsOneWidget);

    // Irse de verdad sigue preguntando, y la pregunta responde.
    router.go('/');
    await tester.pumpAndSettle();
    expect(asked, ['pregunta']);
    expect(find.text('¿Salir?'), findsOneWidget);
    Navigator.of(tester.element(find.text('¿Salir?'))).pop(true);
    await tester.pumpAndSettle();
    expect(find.text('Lista'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });
}
