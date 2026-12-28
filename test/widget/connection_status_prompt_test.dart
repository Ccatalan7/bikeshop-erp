import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:vinabike_erp/shared/services/network/network_resilience.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/connection_status_prompt.dart';
import 'package:vinabike_erp/shared/widgets/workspace_prompt_bar.dart';

class _MemoryStore implements UnsavedChangesStore {
  final Map<String, String> values = {};
  @override
  Future<Map<String, String>> readAll() async => Map.of(values);
  @override
  Future<void> remove(String id) async => values.remove(id);
  @override
  Future<void> write(String id, String value) async => values[id] = value;
}

/// Lo que el ERP muestra de la conexión: nunca «guardado» si no llegó.
void main() {
  late ConnectionStatus status;
  late UnsavedChangesJournal journal;

  setUp(() {
    StableOperationKeys.resetForTest();
    RecordIdentities.resetForTest();
    RecordIdentities.persist = false;
    status = ConnectionStatus(slowAfter: const Duration(milliseconds: 50));
    journal = UnsavedChangesJournal(
      store: _MemoryStore(),
      currentUserId: () => 'usuario-1',
      currentAccessToken: () => 'token',
      apiKey: 'llave',
    );
  });

  tearDown(() {
    journal.dispose();
    status.dispose();
  });

  Future<void> pump(WidgetTester tester,
      {Brightness brightness = Brightness.light, VoidCallback? onPage}) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: brightness,
      ),
      home: WorkspacePromptScaffold(
        body: GestureDetector(
          key: const ValueKey('page'),
          behavior: HitTestBehavior.opaque,
          onTap: onPage,
        ),
        prompts: [ConnectionStatusPrompt(status: status, journal: journal)],
      ),
    ));
  }

  Future<void> recordFailure(String name, {bool notSent = false}) async {
    final request = http.Request(
      'POST',
      Uri.parse('https://demo.supabase.co/rest/v1/customers'),
    )..body = jsonEncode({'name': name});
    await journal.record(
      request: request,
      safety: classifyRequest('POST', request.url, body: request.bodyBytes),
      body: request.bodyBytes,
      notSent: notSent,
      error: 'SocketException: Connection reset by peer',
    );
  }

  testWidgets('sin nada que decir no ocupa lugar', (tester) async {
    await pump(tester);
    expect(tester.getSize(find.byType(WorkspacePromptBar)).height, 0);
    expect(find.textContaining('Sin conexión'), findsNothing);
    expect(find.textContaining('sin guardar'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('sin conexión dice que reintenta (${brightness.name})',
        (tester) async {
      await pump(tester, brightness: brightness);
      status.reportUnreachable();
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin conexión'), findsOneWidget);
      expect(find.textContaining('Reintentando'), findsOneWidget);
      expect(find.text('Probar ahora'), findsOneWidget);
      // El lector de pantalla no oye «Reintentando….».
      expect(
        find.bySemanticsLabel('Sin conexión. Reintentando… Probar ahora'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('al volver avisa y después se va', (tester) async {
    await pump(tester);
    status.reportUnreachable();
    await tester.pumpAndSettle();
    status.reportReachable();
    await tester.pump();
    expect(find.textContaining('Conexión recuperada'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.textContaining('Conexión recuperada'), findsNothing);
    expect(tester.getSize(find.byType(WorkspacePromptBar)).height, 0);
  });

  testWidgets(
    'en el computador flota: no mueve la página ni le quita un clic',
    (tester) async {
      var clicks = 0;
      await pump(tester, onPage: () => clicks++);
      final page = find.byKey(const ValueKey('page'));
      final before = tester.getRect(page);
      status.reportUnreachable();
      await tester.pumpAndSettle();
      final pill = tester
          .getRect(find.byKey(const ValueKey('connection-prompt-offline')));
      expect(tester.getRect(page), before);
      expect(before.bottom - pill.bottom, 18);
      await tester.tapAt(Offset(40, pill.center.dy));
      expect(clicks, 1);
    },
    variant: const TargetPlatformVariant(
        {TargetPlatform.macOS, TargetPlatform.windows}),
  );

  testWidgets(
    'en una pantalla táctil la página termina donde empieza el aviso',
    (tester) async {
      await pump(tester);
      status.reportUnreachable();
      await tester.pumpAndSettle();
      final pill = tester
          .getRect(find.byKey(const ValueKey('connection-prompt-offline')));
      expect(tester.getRect(find.byKey(const ValueKey('page'))).bottom,
          lessThanOrEqualTo(pill.top));
    },
    variant: const TargetPlatformVariant(
        {TargetPlatform.android, TargetPlatform.iOS}),
  );

  testWidgets('un guardado lento lo dice mientras espera', (tester) async {
    await pump(tester);
    final token = status.beginWrite();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.textContaining('Guardando'), findsOneWidget);
    expect(find.textContaining('lenta'), findsOneWidget);
    status.endWrite(token);
    await tester.pumpAndSettle();
    expect(find.textContaining('Guardando'), findsNothing);
  });

  testWidgets('lo que no llegó queda a la vista hasta que se resuelve',
      (tester) async {
    await pump(tester);
    await recordFailure('Juan Peña');
    await tester.pumpAndSettle();
    expect(find.textContaining('1 cambio sin guardar', findRichText: true),
        findsOneWidget);

    await tester
        .tap(find.textContaining('1 cambio sin guardar', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Cliente · Juan Peña'), findsOneWidget);
    expect(find.textContaining('Puede que haya llegado'), findsOneWidget);
    expect(find.text('Si ya está guardado, reenviarlo lo deja dos veces'),
        findsOneWidget);
    // Se lee: el tono callado es el del contenido, no el de la barra oscura.
    final context = tester.element(find.text('Cliente · Juan Peña'));
    expect(
        tester
            .widget<Text>(find.textContaining('Puede que haya llegado'))
            .style!
            .color,
        Theme.of(context).colorScheme.onSurfaceVariant);

    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(find.text('No se va a guardar'), findsOneWidget);
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(journal.pendingCount, 0);
    expect(
        find.text('No queda nada pendiente en este equipo.'), findsOneWidget);
  });

  testWidgets('en el teléfono lo que no se corta es cuánto quedó sin guardar',
      (tester) async {
    // El ancho que lee la pantalla es el de la vista, no el de la superficie.
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: Brightness.dark,
      ),
      home: WorkspacePromptScaffold(
        body: const SizedBox.expand(),
        prompts: [ConnectionStatusPrompt(status: status, journal: journal)],
      ),
    ));
    await recordFailure('Ana', notSent: true);
    status.reportUnreachable();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Sin conexión. 1 sin guardar. Revisar'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sin conexión y con pendientes, el aviso lleva a revisarlos',
      (tester) async {
    await pump(tester);
    await recordFailure('Ana', notSent: true);
    status.reportUnreachable();
    await tester.pumpAndSettle();
    expect(find.textContaining('1 sin guardar', findRichText: true),
        findsOneWidget);
    expect(find.text('Revisar'), findsOneWidget);
  });

  Future<void> recordIdentified(String name, String id) async {
    final request = http.Request(
      'POST',
      Uri.parse('https://demo.supabase.co/rest/v1/customers'),
    )..body = jsonEncode({'id': id, 'name': name});
    await journal.record(
      request: request,
      safety: classifyRequest('POST', request.url, body: request.bodyBytes),
      body: request.bodyBytes,
      notSent: true,
      error: 'SocketException: Failed host lookup',
    );
  }

  testWidgets('lo que su dueño sostiene dice que se envía solo',
      (tester) async {
    const id = '0b5f8f1e-6a3c-4c39-9d2a-2f4f6f8a9b10';
    StableOperationKeys.hold(id);
    await pump(tester);
    await recordIdentified('Dora', id);
    await tester.pumpAndSettle();
    await tester
        .tap(find.textContaining('1 cambio sin guardar', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Cliente · Dora'), findsOneWidget);
    expect(find.textContaining('Se envía solo cuando vuelva la conexión'),
        findsOneWidget);
    expect(find.textContaining('reenviarlo lo deja dos veces'), findsNothing);
  });

  testWidgets('lo que espera a la persona le avisa si ya lo repitió',
      (tester) async {
    await pump(tester);
    await recordIdentified('Eva', '9c2d7a4e-1b3f-4e5a-8c6d-0f1e2d3c4b5a');
    await tester.pumpAndSettle();
    await tester
        .tap(find.textContaining('1 cambio sin guardar', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('No llegó al servidor'), findsOneWidget);
    expect(find.text('Si ya se hizo de nuevo, reenviarlo lo deja dos veces'),
        findsOneWidget);
  });
}
