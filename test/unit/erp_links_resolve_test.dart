import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/shop_private_gate.dart';
import 'package:vinabike_erp/shared/routes/app_router.dart';
import 'package:vinabike_erp/shared/services/auth_service.dart';
import 'package:vinabike_erp/shared/services/program_part.dart';
import 'package:vinabike_erp/shared/widgets/copyable_text_scope.dart';
import 'package:vinabike_erp/shared/widgets/erp_authorization_gate.dart';
import 'package:vinabike_erp/shared/widgets/erp_notice.dart';
import 'package:vinabike_erp/shared/widgets/program_part_view.dart';

class _NoSession extends ChangeNotifier implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Una dirección que el ERP no tiene mostraba «Page Not Found / GoException»,
/// en inglés y sin el menú (2026-12-28).
void main() {
  late GoRouter router;
  setUp(() => router = AppRouter.createRouter(_NoSession()));
  tearDown(() => router.dispose());

  String matched(String address) {
    final found = router.configuration.findMatch(Uri.parse(address));
    return found.isError ? 'error' : found.last.route.path;
  }

  test('una dirección inventada cae en la página del ERP', () {
    expect((router.configuration.routes.last as GoRoute).path,
        AppRouter.missingPath);
    for (final address in ['/website/catalog', '/taller', '/no/existe/x']) {
      expect(matched(address), AppRouter.missingPath, reason: address);
    }
    expect(matched('/taller/pegas'), '/taller/pegas');
    expect(matched('/inventory/products/x1/edit'), ':id/edit');
  });

  test('una pestaña parte en lo suyo, no en el enlace que abrió la app', () {
    // El enlace de un aviso (`vinabike://app/open?route=…`) no es una página: con
    // él de primera dirección, el teléfono decía «Página no encontrada».
    final platform =
        TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher;
    platform.defaultRouteNameTestValue = 'vinabike://app/open?route=%2Fchat';
    addTearDown(platform.clearDefaultRouteNameTestValue);
    final tab = AppRouter.createRouter(_NoSession(),
        initialLocationOverride: '/taller/pegas');
    addTearDown(tab.dispose);
    expect(tab.routeInformationProvider.value.uri.path, '/taller/pegas');
  });

  // Lo que el código abre con `go`, `push` o `route:`. Un `$id` cuenta como
  // cualquier identificador.
  test('todo enlace que escribe el ERP abre una pantalla', () {
    final opens = RegExp(
      r"(?:\.(?:go|push|replace|pushReplacement)(?:<[^>(]*>)?\(\s*|\broute:\s*)"
      r"'(/[^'\n]*)'",
    );
    // Apagadas en el menú: se ven en gris y no abren nada.
    const off = {'/maintenance', '/analytics'};
    final lost = <String>[];
    var checked = 0;
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (file.path.startsWith('lib/public_store')) continue;
      final code = file
          .readAsStringSync()
          .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
      for (final open in opens.allMatches(code)) {
        final address = open
            .group(1)!
            .replaceAll(RegExp(r'\$\{[^}]*\}'), 'x1')
            .replaceAll(RegExp(r'\$[a-zA-Z_]\w*'), 'x1');
        // Una comilla dentro del `${…}` corta la dirección a medias.
        if (address.contains(r'${')) continue;
        checked++;
        if (matched(address) == AppRouter.missingPath &&
            !off.contains(address)) {
          lost.add('${file.path}: ${open.group(1)}');
        }
      }
    }
    expect(checked, greaterThan(200));
    expect(lost, isEmpty);
  });

  // En el Mac y en Android el programa viene entero: ninguna espera su pedazo.
  testWidgets('cada dirección construye su pantalla', (tester) async {
    await tester.runAsync(() => ProgramPart.loadBundled(AppRouter.parts));
    late BuildContext context;
    await tester.pumpWidget(Builder(builder: (found) {
      context = found;
      return const SizedBox();
    }));

    /// La pantalla que queda detrás de la espera y de los permisos.
    Widget? screen(Widget? widget) => switch (widget) {
          CopyableTextScope(:final child) => screen(child),
          ProgramPartView(:final part, :final builder) when part.isLoaded =>
            screen(builder(context)),
          ErpRouteGate(:final builder) => screen(builder(context)),
          ShopPrivateGate(:final builder) => screen(builder(context)),
          _ => widget,
        };

    final failed = <String>[];
    var built = 0;
    void walk(List<RouteBase> routes, String parent) {
      for (final route in routes) {
        if (route is! GoRoute) {
          walk(route.routes, parent);
          continue;
        }
        final path =
            route.path.startsWith('/') ? route.path : '$parent/${route.path}';
        final address = path.replaceAll(RegExp(r':\w+(\(.*\))?'), 'x1');
        final state = GoRouterState(
          router.configuration,
          uri: Uri.parse(address),
          matchedLocation: address,
          fullPath: path,
          pathParameters: {
            for (final name in RegExp(r':(\w+)').allMatches(path))
              name[1]!: 'x1',
          },
          pageKey: ValueKey(address),
        );
        try {
          final page = route.pageBuilder?.call(context, state);
          final widget = page is CustomTransitionPage
              ? page.child
              : route.builder?.call(context, state);
          if (widget != null) {
            built++;
            if (screen(widget) is ProgramPartView) failed.add('$path espera');
          }
        } catch (error) {
          failed.add('$path: $error');
        }
        walk(route.routes, path);
      }
    }

    walk(router.configuration.routes, '');
    expect(built, greaterThan(200));
    expect(failed, isEmpty);
  });

  testWidgets('dice qué dirección era y lleva al Inicio', (tester) async {
    final app = GoRouter(
      initialLocation: '/website/catalog',
      routes: [
        GoRoute(
            path: '/dashboard', builder: (_, __) => const Text('Inicio ok')),
        GoRoute(
          path: AppRouter.missingPath,
          builder: (_, state) => Material(child: ErpNotice.missing(state.uri)),
        ),
      ],
    );
    addTearDown(app.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: app));
    await tester.pumpAndSettle();
    expect(find.text('Página no encontrada'), findsOneWidget);
    expect(find.text('/website/catalog'), findsOneWidget);
    await tester.tap(find.text('Inicio'));
    await tester.pumpAndSettle();
    expect(find.text('Inicio ok'), findsOneWidget);
  });
}
