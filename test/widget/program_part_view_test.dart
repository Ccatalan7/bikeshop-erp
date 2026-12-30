import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/services/program_part.dart';
import 'package:vinabike_erp/shared/widgets/deferred_load_notice.dart';
import 'package:vinabike_erp/shared/widgets/program_part_view.dart';

void main() {
  Widget page(ProgramPart part,
          {int generation = 0, VoidCallback? onDispose}) =>
      MaterialApp(
        home: ProgramPartView(
          part: part,
          frame: (_, body) => Scaffold(
            appBar: AppBar(title: const Text('marco')),
            body: body,
          ),
          builder: (_) => _Typed(
            generation: generation,
            onDispose: onDispose ?? () {},
          ),
        ),
      );

  testWidgets('espera en el marco y dibuja la pantalla cuando llega',
      (tester) async {
    final arrives = Completer<void>();
    var fetches = 0;
    final part = ProgramPart('x', () {
      fetches++;
      return arrives.future;
    });
    await tester.pumpWidget(page(part));
    expect(find.text('marco'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    arrives.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(_Typed), findsOneWidget);
    expect(find.text('marco'), findsNothing);
    expect(fetches, 1);
  });

  testWidgets('si ya está, la dibuja en el mismo cuadro', (tester) async {
    final part = ProgramPart('x', () async {});
    await part.load();
    await tester.pumpWidget(page(part));
    expect(find.byType(_Typed), findsOneWidget);
  });

  // El 2026-08-01, al cruzar los 900 px, la conciliación de una cartola volvía
  // al paso 1: cada reconstrucción pedía de nuevo el pedazo y la espera, que es
  // otro widget, botaba el estado de la pantalla.
  testWidgets('reconstruirla no bota lo que se lleva escrito', (tester) async {
    final part = ProgramPart('x', () async {});
    var disposed = 0;
    await tester.pumpWidget(page(part, onDispose: () => disposed++));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a medio escribir');

    for (var generation = 1; generation < 4; generation++) {
      await tester.pumpWidget(
        page(part, generation: generation, onDispose: () => disposed++),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
    }
    expect(find.text('generación 3'), findsOneWidget);
    expect(find.text('a medio escribir'), findsOneWidget);
    expect(disposed, 0);
  });

  testWidgets('si no se puede bajar lo dice, y al volver a abrirla lo intenta',
      (tester) async {
    var online = false;
    var fetches = 0;
    final part = ProgramPart('x', () async {
      fetches++;
      if (!online) throw StateError('sin conexión');
    });
    await tester.pumpWidget(page(part));
    await tester.pumpAndSettle();
    expect(find.text('marco'), findsOneWidget);
    expect(find.byType(DeferredLoadNotice), findsOneWidget);
    expect(find.text('Esta parte del ERP no se cargó'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    online = true;
    await tester.pumpWidget(page(part));
    await tester.pumpAndSettle();
    expect(find.byType(_Typed), findsOneWidget);
    expect(fetches, 2);
  });

  // Se corta la señal al tocar un área que no estaba. Recargar sin señal dejaba
  // a la persona sin ERP; al volver, basta pedir el pedazo de nuevo.
  testWidgets('«Reintentar» la trae sin recargar la página', (tester) async {
    var online = false;
    final part = ProgramPart('x', () async {
      if (!online) throw StateError('sin conexión');
    });
    await tester.pumpWidget(page(part));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.byType(DeferredLoadNotice), findsOneWidget);

    online = true;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.byType(_Typed), findsOneWidget);
  });

  // La salida de una compra y de una planilla esperaba su pedazo para preguntar.
  // Si no había bajado, ninguna navegación salía del aviso (2026-12-30).
  testWidgets('del aviso se sale aunque la pantalla pregunte al salir',
      (tester) async {
    var online = false;
    var asked = 0;
    final part = ProgramPart('x', () async {
      if (!online) throw StateError('sin conexión');
    });
    final router = GoRouter(
      initialLocation: '/otra',
      routes: [
        GoRoute(path: '/otra', builder: (_, __) => const Text('otra')),
        GoRoute(
          path: '/planilla',
          onExit: (_, __) => part.mayLeave(() async {
            asked++;
            return false;
          }),
          builder: (_, __) => ProgramPartView(
              part: part, builder: (_) => const Text('abierta')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    router.go('/planilla');
    await tester.pumpAndSettle();
    expect(find.byType(DeferredLoadNotice), findsOneWidget);
    router.go('/otra');
    await tester.pumpAndSettle();
    expect(find.text('otra'), findsOneWidget);
    expect(asked, 0);

    // Con la pantalla puesta, su pregunta manda.
    online = true;
    router.go('/planilla');
    await tester.pumpAndSettle();
    expect(find.text('abierta'), findsOneWidget);
    router.go('/otra');
    await tester.pumpAndSettle();
    expect(find.text('abierta'), findsOneWidget);
    expect(asked, 1);
  });

  test('una sola bajada aunque la pidan varios a la vez', () async {
    var fetches = 0;
    final part = ProgramPart('x', () async => fetches++);
    await Future.wait([part.load(), part.load(), part.load()]);
    expect(fetches, 1);
    expect(part.isLoaded, isTrue);
  });

  // La app espera los suyos antes de mostrarse: uno que falla o no llega nunca
  // no puede dejarla sin abrir.
  testWidgets('con un pedazo malo la app parte igual', (tester) async {
    final good = ProgramPart('good', () async {});
    final bad = ProgramPart('bad', () async => throw StateError('dañado'));
    final stuck = ProgramPart('stuck', () => Completer<void>().future);
    var started = false;
    unawaited(ProgramPart.loadBundled([good, bad]).then((_) => started = true));
    await tester.pump();
    expect(started, isTrue);

    started = false;
    unawaited(
        ProgramPart.loadBundled([stuck, good]).then((_) => started = true));
    await tester.pump(const Duration(seconds: 2));
    expect(started, isTrue);
    expect([good.isLoaded, bad.isLoaded, stuck.isLoaded], [true, false, false]);
  });

  group('lo que un equipo ya usó', () {
    late List<String> loaded;
    List<ProgramPart> parts({String? broken}) => [
          for (final name in ['home', 'workshop', 'money', 'store'])
            ProgramPart(name, () async {
              if (name == broken) throw StateError('sin conexión');
              loaded.add(name);
            }),
        ];
    setUp(() => loaded = []);

    test('baja solo, el último primero, y lo que nunca abrió no', () async {
      SharedPreferences.setMockInitialValues({
        'program_parts_used': ['money', 'home', 'ya_no_existe'],
      });
      await ProgramPart.loadUsed(parts(), always: ['workshop']);
      expect(loaded, ['money', 'home', 'workshop']);
    });

    test('un equipo nuevo baja lo que abren todos', () async {
      SharedPreferences.setMockInitialValues({});
      await ProgramPart.loadUsed(parts(), always: ['workshop']);
      expect(loaded, ['workshop']);
    });

    test('un navegador que no guarda nada baja igual lo de todos', () async {
      SharedPreferences.setMockInitialValues({'program_parts_used': 'dañado'});
      await ProgramPart.loadUsed(parts(), always: ['workshop']);
      expect(loaded, ['workshop']);
    });

    test('sin conexión se detiene y no revienta', () async {
      SharedPreferences.setMockInitialValues({
        'program_parts_used': ['home', 'money'],
      });
      await ProgramPart.loadUsed(parts(broken: 'home'), always: ['workshop']);
      expect(loaded, isEmpty);
    });
  });
}

class _Typed extends StatefulWidget {
  const _Typed({required this.generation, required this.onDispose});

  final int generation;
  final VoidCallback onDispose;

  @override
  State<_Typed> createState() => _TypedState();
}

class _TypedState extends State<_Typed> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(
          children: [
            Text('generación ${widget.generation}'),
            const TextField(),
          ],
        ),
      );
}
