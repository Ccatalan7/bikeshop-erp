import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';

/// Actualizar no cuesta lo que se tenía abierto.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<WorkspaceManager> open([String identity = 'persona']) async {
    final manager = WorkspaceManager(sessionIdentity: identity);
    await manager.browserSessionReady;
    return manager;
  }

  List<String> routes(WorkspaceManager manager) =>
      [for (final workspace in manager.workspaces) workspace.currentRoute];

  test('vuelven las mismas pestañas, en orden y en la que estaba', () async {
    final before = await open();
    before
      ..addWorkspace(title: 'Trabajos', initialRoute: '/taller/pegas')
      ..addWorkspace(title: 'Cliente', initialRoute: '/clientes/abc?tab=bicis')
      ..switchToWorkspace(1);
    await before.rememberForUpdate();

    final after = await open();

    expect(routes(after), routes(before));
    expect(after.activeWorkspace!.currentRoute, '/taller/pegas');
    expect(after.activeWorkspace!.title, 'Trabajos');
    // Sólo carga la que se mira; las otras, cuando se abran.
    expect(
      [for (final workspace in after.workspaces) workspace.isHydrated],
      [false, true, false],
    );
    expect(after.activeStackIndex, 1);
  });

  test('una página del navegador también vuelve', () async {
    final before = await open();
    before.openBrowserWorkspace('https://example.com/pedido', title: 'Pedido');
    await before.rememberForUpdate();

    final after = await open();

    expect(after.workspaces, hasLength(2));
    expect(after.activeWorkspace!.isBrowserWorkspace, isTrue);
    expect(after.activeWorkspace!.browserUrl, 'https://example.com/pedido');
  });

  test('es una sola vez: si algo no abre, la próxima parte limpia', () async {
    final before = await open();
    before.addWorkspace(title: 'Trabajos', initialRoute: '/taller/pegas');
    await before.rememberForUpdate();

    await open();

    expect(routes(await open()), ['/dashboard']);
  });

  test('no vuelve lo de otra persona ni lo de otro día', () async {
    final before = await open();
    before.addWorkspace(title: 'Trabajos', initialRoute: '/taller/pegas');
    await before.rememberForUpdate();
    expect(routes(await open('otra')), ['/dashboard']);

    await before.rememberForUpdate(
      now: DateTime.now().subtract(const Duration(hours: 2)),
    );
    expect(routes(await open()), ['/dashboard']);
  });

  test('con las diez pestañas abiertas vuelven las diez', () async {
    final before = await open();
    for (var i = 1; i < WorkspaceManager.maxWorkspaces; i += 1) {
      before.addWorkspace(title: 'Cliente $i', initialRoute: '/clientes/$i');
    }
    await before.rememberForUpdate();

    final after = await open();

    expect(routes(after), routes(before));
    expect(after.activeWorkspace!.currentRoute, '/clientes/9');
  });
}
