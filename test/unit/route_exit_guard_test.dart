import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/routes/route_exit_guard.dart';

/// La pregunta de salida de una ruta (2026-11-30): una pega nueva se botaba
/// sin decir nada al salir por la barra lateral, porque sólo «atrás» y
/// «Cancelar» preguntaban.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sin pregunta registrada se puede salir', () async {
    expect(await RouteExitGuard.canExit(Object()), isTrue);
  });

  test('la respuesta de la página decide, y al soltarla vuelve a salir',
      () async {
    final scope = Object();
    final owner = Object();
    var answer = false;
    RouteExitGuard.register(scope, owner, () async => answer);
    addTearDown(() => RouteExitGuard.unregister(scope, owner));

    expect(await RouteExitGuard.canExit(scope), isFalse);
    answer = true;
    expect(await RouteExitGuard.canExit(scope), isTrue);

    RouteExitGuard.unregister(scope, owner);
    expect(RouteExitGuard.isRegistered(scope), isFalse);
    expect(await RouteExitGuard.canExit(scope), isTrue);
  });

  test('otra página no suelta la pregunta de la que la reemplazó', () async {
    final scope = Object();
    final previous = Object();
    final current = Object();
    RouteExitGuard.register(scope, previous, () async => true);
    RouteExitGuard.register(scope, current, () async => false);
    addTearDown(() => RouteExitGuard.unregister(scope, current));

    RouteExitGuard.unregister(scope, previous);
    expect(await RouteExitGuard.canExit(scope), isFalse);
  });

  test('si la pregunta falla no se sale: perder lo escrito es peor', () async {
    final scope = Object();
    final owner = Object();
    RouteExitGuard.register(scope, owner, () async => throw StateError('x'));
    addTearDown(() => RouteExitGuard.unregister(scope, owner));

    expect(await RouteExitGuard.canExit(scope), isFalse);
  });

  test('cada ruta tiene su propia pregunta', () async {
    final first = Object();
    final second = Object();
    final owner = Object();
    RouteExitGuard.register(first, owner, () async => false);
    addTearDown(() => RouteExitGuard.unregister(first, owner));

    expect(await RouteExitGuard.canExit(first), isFalse);
    expect(await RouteExitGuard.canExit(second), isTrue);
  });
}
