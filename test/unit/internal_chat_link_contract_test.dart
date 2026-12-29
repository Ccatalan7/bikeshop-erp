import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/route_share_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/utils/internal_chat_link.dart';
import 'package:vinabike_erp/shared/utils/notification_deep_link.dart';

/// «Cualquier link a chat interno, tiene que ser abierto en los chats de right
/// toolbar (no el módulo general de chat que prácticamente no lo usamos)» —
/// el dueño, 2026-12-10, y ya lo había pedido antes.
///
/// No se cumplía porque la primera vez se arregló un solo caso (el toque de
/// una notificación en el teléfono) y cada pantalla siguió decidiendo la suya.
/// Esta prueba cuida que la decisión tenga un solo dueño.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('qué es un enlace a un chat', () {
    test('la ruta de un hilo, con o sin su bandeja y su tarea', () {
      final plain = InternalChatLink.tryParse('/chat?conversation=abc')!;
      expect(plain.conversationId, 'abc');
      expect(plain.supplier, isNull);
      expect(plain.threadRootMessageId, isNull);

      final supplier = InternalChatLink.tryParse(
        '/chat?conversation=abc&counterparty=supplier',
      )!;
      expect(supplier.supplier, isTrue);
      expect(
        InternalChatLink.tryParse(
          '/chat?conversation=abc&counterparty=customer',
        )!
            .supplier,
        isFalse,
      );
      expect(
        InternalChatLink.tryParse('/chat?conversation=abc&thread_root=root-1')!
            .threadRootMessageId,
        'root-1',
      );
    });

    test('la bandeja, cuando no nombra un hilo', () {
      for (final route in ['/chat', '/chat?conversation=', '/chat?x=1']) {
        final link = InternalChatLink.tryParse(route);
        expect(link, isNotNull, reason: route);
        expect(link!.conversationId, isNull, reason: route);
      }
    });

    test('el origen de un archivo guardado desde un chat', () {
      // Esa ruta nunca existió en el ERP: «Abrir origen» caía en un error.
      expect(
        InternalChatLink.tryParse('/messaging/conversations/abc')!
            .conversationId,
        'abc',
      );
    });

    test('otra ruta, otro sitio o el módulo pedido a propósito, no', () {
      for (final route in [
        null,
        '',
        '/dashboard',
        '/chatear',
        '/chat/otra-cosa',
        '/messaging/conversations',
        'https://vinabike.cl/chat?conversation=abc',
        '/chat?view=full',
        '/chat?conversation=abc&view=full',
      ]) {
        expect(InternalChatLink.tryParse(route), isNull, reason: '$route');
      }
    });

    test('el módulo se abre a propósito y su enlace compartido no', () {
      expect(InternalChatLink.routeFor('abc'), '/chat?conversation=abc');
      expect(InternalChatLink.fullPage('/chat'), '/chat?view=full');
      expect(
        InternalChatLink.fullPage('/chat?conversation=abc'),
        '/chat?conversation=abc&view=full',
      );
      expect(InternalChatLink.fullPage('/taller/pegas'), '/taller/pegas');

      expect(InternalChatLink.shareable('/chat?view=full'), '/chat');
      expect(
        InternalChatLink.shareable('/chat?conversation=abc&view=full'),
        '/chat?conversation=abc',
      );
      expect(
        InternalChatLink.shareable('/taller/pegas?view=full'),
        '/taller/pegas?view=full',
        reason: 'la marca es sólo del módulo de chats',
      );
      // Quien abre el módulo entero y copia su enlace manda el chat, que a
      // quien lo toca se le abre en la barra.
      expect(
        RouteShareService.normalizeRoute('/chat?conversation=abc&view=full'),
        '/chat?conversation=abc',
      );
    });
  });

  group('el chat se abre en la barra', () {
    test('en la bandeja que dice la lista de chats', () {
      final toolbar = RightToolbarService();
      addTearDown(toolbar.dispose);
      toolbar.isSupplierChat = (id) => switch (id) {
            'proveedor' => true,
            'cliente' => false,
            _ => null,
          };

      toolbar.openChat('proveedor');
      expect(toolbar.activeTool, ToolbarTool.supplierMessages);
      toolbar.openChat('cliente', supplier: true);
      expect(toolbar.activeTool, ToolbarTool.messages,
          reason: 'la lista manda sobre lo que dice el enlace');
      toolbar.openChat('desconocido', supplier: true);
      expect(toolbar.activeTool, ToolbarTool.supplierMessages,
          reason: 'sin la lista, decide el enlace');
      toolbar.openChat('desconocido');
      expect(toolbar.activeTool, ToolbarTool.messages);
    });

    test('un enlace lleva el hilo y la raíz de su tarea', () {
      final toolbar = RightToolbarService();
      addTearDown(toolbar.dispose);

      expect(
        toolbar.openChatLink('/chat?conversation=abc&thread_root=root-1'),
        isTrue,
      );
      expect(
        toolbar.takePendingConversation(ToolbarTool.messages),
        (
          conversationId: 'abc',
          threadRootMessageId: 'root-1',
          returnTo: null,
        ),
      );
      expect(toolbar.openChatLink('/taller/pegas/1'), isFalse);
    });

    test('sin hilo abre la bandeja que tiene algo por responder', () {
      final toolbar = RightToolbarService();
      addTearDown(toolbar.dispose);

      expect(toolbar.openChatLink('/chat'), isTrue);
      expect(toolbar.activeTool, ToolbarTool.messages);

      toolbar.inboxToOpen = () => ToolbarTool.supplierMessages;
      toolbar.openChatLink('/chat');
      expect(toolbar.activeTool, ToolbarTool.supplierMessages);
      expect(toolbar.takePendingConversation(ToolbarTool.supplierMessages),
          isNull);
    });

    test('recuerda el panel desde el que se pidió, no la otra bandeja', () {
      final toolbar = RightToolbarService();
      addTearDown(toolbar.dispose);

      toolbar.openTool(ToolbarTool.aiAssistant);
      toolbar.openChat('abc');
      expect(
        toolbar.takePendingConversation(ToolbarTool.messages)!.returnTo,
        ToolbarTool.aiAssistant,
      );

      toolbar.openChat('otro', supplier: true);
      expect(
        toolbar.takePendingConversation(ToolbarTool.supplierMessages)!.returnTo,
        isNull,
        reason: 'de una bandeja a la otra no hay a qué panel volver',
      );

      toolbar.close();
      toolbar.openChat('desde-una-pantalla');
      expect(
        toolbar.takePendingConversation(ToolbarTool.messages)!.returnTo,
        isNull,
      );
    });
  });

  group('lo que navega desde fuera de una página pasa por la barra', () {
    late GoRouter router;
    late WorkspaceManager workspaces;
    late RightToolbarService toolbar;

    String location() =>
        router.routerDelegate.currentConfiguration.uri.toString();

    Future<void> pump(WidgetTester tester) async {
      router = GoRouter(
        routes: [
          for (final path in ['/', '/chat', '/taller/pegas'])
            GoRoute(path: path, builder: (_, __) => Scaffold(body: Text(path))),
        ],
      );
      addTearDown(router.dispose);
      toolbar = RightToolbarService();
      addTearDown(toolbar.dispose);
      workspaces = WorkspaceManager();
      addTearDown(workspaces.dispose);
      workspaces.activeWorkspace!.router = router;
      workspaces.openOutsideWorkspace = toolbar.openLink;
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
    }

    final ways = <String, void Function(String route)>{
      'un aviso o una tarjeta del asistente': (route) =>
          workspaces.navigateActiveWorkspace(route),
      'una herramienta de la barra': (route) =>
          workspaces.pushActiveWorkspace<void>(route),
      'un enlace pegado': (route) =>
          workspaces.navigateActiveWorkspaceFromSharedLink(route),
      'otra pestaña de trabajo': (route) =>
          workspaces.openRouteInWorkspace(route),
    };

    for (final MapEntry(key: name, value: open) in ways.entries) {
      testWidgets('$name: abre la barra y la página no se mueve',
          (tester) async {
        await pump(tester);
        final before = location();

        open('/chat?conversation=abc');
        await tester.pumpAndSettle();

        expect(toolbar.activeTool, ToolbarTool.messages);
        expect(
          toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
          'abc',
        );
        expect(location(), before);
        expect(workspaces.workspaces, hasLength(1));

        // El aviso de un traspaso: «Hoy» también vive en la barra.
        toolbar.openAssistant(tab: AssistantTab.settings);
        toolbar.close();
        open(todayRoute);
        await tester.pumpAndSettle();
        expect(toolbar.activeTool, ToolbarTool.aiAssistant);
        expect(toolbar.assistantTab, AssistantTab.today);
        expect(location(), before);
        expect(workspaces.workspaces, hasLength(1));
      });
    }

    testWidgets('las demás rutas navegan igual que siempre', (tester) async {
      await pump(tester);

      workspaces.navigateActiveWorkspace('/taller/pegas');
      await tester.pumpAndSettle();
      expect(location(), '/taller/pegas');
      expect(toolbar.activeTool, isNull);

      workspaces.navigateActiveWorkspace(
        InternalChatLink.fullPage('/chat?conversation=abc'),
      );
      await tester.pumpAndSettle();
      expect(location(), startsWith('/chat'),
          reason: '«Abrir mensajería completa» sí es la página');
      expect(toolbar.activeTool, isNull);
    });
  });

  group('la regla tiene un solo dueño', () {
    final sources = {
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart')))
        file.path: file.readAsStringSync(),
    };

    test('ninguna pantalla navega al módulo de chats', () {
      final navigates = RegExp(
        r'\.(?:go|push|pushReplacement|replace|goNamed|pushNamed)'
        r'(?:<[^>]*>)?\(\s*(?:'
        r"""['"]/chat(?![\w-])"""
        r"""|Uri\(\s*path:\s*['"]/chat['"]"""
        r'|InternalChatLink\.routeFor'
        r')',
      );
      final offenders = [
        for (final MapEntry(key: path, value: source) in sources.entries)
          for (final match in navigates.allMatches(source))
            '$path:${_lineOf(source, match.start)}',
      ];
      expect(
        offenders,
        isEmpty,
        reason: 'Un chat se abre con RightToolbarService.openChat(id) (o '
            'openChatLink(ruta)), en los chats de la barra derecha.\n'
            '${offenders.join('\n')}',
      );
    });

    test('nadie más elige la bandeja de un chat', () {
      final call = RegExp(r'\.openConversation\(([\s\S]{0,120}?)\)');
      final offenders = [
        for (final MapEntry(key: path, value: source) in sources.entries)
          if (path != 'lib/shared/services/right_toolbar_service.dart')
            for (final match in call.allMatches(source))
              if (!match.group(1)!.contains('tool: ToolbarTool.tasks'))
                '$path:${_lineOf(source, match.start)}',
      ];
      expect(
        offenders,
        isEmpty,
        reason: 'openConversation queda para las tareas; un chat va con '
            'openChat.\n${offenders.join('\n')}',
      );
    });

    test('el armazón conecta la barra con los espacios de trabajo', () {
      final main = sources['lib/main.dart']!;
      expect(main, contains('openOutsideWorkspace = toolbar.openLink'));
      expect(main, contains('RightToolbar.uncoverWorkspace(context)'));
      expect(main, contains('toolbar.isSupplierChat ='));
      expect(main, contains('toolbar.inboxToOpen ='));
      expect(
        main,
        contains('if (_openNotificationInToolbar(route)) return;'),
        reason: 'el toque de una notificación del sistema',
      );
      expect(
        main,
        contains('_handOffInitialToolbarLink();'),
        reason: 'la web que parte en el enlace de un chat o de «Hoy»',
      );
    });
  });
}

int _lineOf(String source, int offset) =>
    '\n'.allMatches(source.substring(0, offset)).length + 1;
