// Las pantallas de «Contestar un chat». Cada una se compara con lo que decía
// cuando se escribió la guía, y de aquí salen sus imágenes:
// docs/guides/README.md.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/messaging/services/chat_reply_service.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/guides/app_guide.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/quick_messages_panel.dart';
import 'package:vinabike_erp/shared/widgets/right_toolbar.dart';

import '../../support/agent_today_bar.dart';
import '../../support/fake_agent_today_service.dart';
import '../../support/fake_chat_reply_service.dart';
import 'historia.dart';

void main() {
  setUpAll(prepare);

  setUp(() => SharedPreferences.setMockInitialValues(
      {'right_toolbar_blur_enabled': false}));

  const size = Size(1280, 780);
  final bar = find.byType(RightToolbar);

  /// «Mensajería» abierta en la barra derecha, con los chats de la guía.
  Future<Chats> open(WidgetTester tester, List<Talk> talks) async {
    final chats = Chats(talks);
    addTearDown(chats.dispose);
    final host = AgentTodayBar(FakeAgentTodayService(items: []),
        providers: chatProviders(chats));
    await host.pump(tester, size: size);
    host.toolbar.openTool(ToolbarTool.messages);
    await settle(tester);
    return chats;
  }

  /// El menú que se abre sobre el chat, más ancho que la barra.
  Finder menuWith(String option) => find
      .ancestor(of: find.text(option), matching: find.byType(Material))
      .first;

  Future<void> press(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('la bandeja dice quién espera', (tester) async {
    await open(tester, talks());
    await guide.screen(tester, 'b-bandeja', of: bar);
  });

  testWidgets('se contesta un precio y se manda una foto', (tester) async {
    await open(tester, talks());
    await press(tester, find.text('Ignacia Lobos'));
    await tester.enterText(
        composer,
        'Hola Ignacia! La cámara 29 sale \$6.000 y el cambio \$5.000. La '
        'traes hoy?');
    await settle(tester);
    await guide.screen(tester, 'c-precio', of: bar);
    await press(tester, find.byTooltip('Agregar al mensaje'));
    await press(tester, find.text('Foto o archivo'));
    await guide.screen(tester, 'c-adjuntar', of: bar);
  });

  testWidgets('el trabajo está arriba del chat', (tester) async {
    await open(tester, talks());
    await press(tester, find.text('Tomás Vera'));
    await guide.screen(tester, 'c-trabajo', of: bar);
  });

  /// El chat solo, para mirar un menú que se sale de la barra.
  Future<void> openAlone(WidgetTester tester, Talk talk) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chats = Chats([talk]);
    addTearDown(chats.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ...chatProviders(chats),
        ChangeNotifierProvider(create: (_) => AppearanceService()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
        home: Scaffold(
          body: ChatWindow(
            conversation: chats.conversations.single,
            whatsAppTemplatePreviewLoader: (_) async => greeting,
          ),
        ),
      ),
    ));
    await settle(tester);
  }

  testWidgets('los datos para transferir ya están escritos', (tester) async {
    await openAlone(tester, talks().firstWhere((talk) => talk.id == 'emilia'));
    await press(tester, find.byTooltip('Agregar al mensaje'));
    await press(tester, find.text('Mensajes para el cliente'));
    await press(tester, find.text('Mensajes automáticos'));
    await guide.screen(tester, 'c-transferencia',
        of: menuWith('Datos de transferencia'), height: 216);
  });

  testWidgets('pasadas las 24 horas', (tester) async {
    await open(tester, [benjamin()]);
    await press(tester, find.text('Benjamín Tapia'));
    await tester.enterText(composer, arrived);
    await settle(tester);
    await guide.screen(tester, 'c-24', of: bar);
  });

  testWidgets('se elige un saludo y se lee antes de enviarlo', (tester) async {
    await openAlone(tester, benjamin());
    await tester.enterText(composer, arrived);
    await settle(tester);
    await press(
        tester, find.byKey(const ValueKey<String>('chat-message-send')));
    // El estado de las plantillas se lee en otro hilo.
    for (var i = 0; i < 20; i++) {
      if (find.byType(LinearProgressIndicator).evaluate().isEmpty) break;
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await settle(tester);
    }
    await press(tester, find.text('Primer contacto'));
    await guide.screen(tester, 'c-saludo', of: menuWith('Mensajes WhatsApp'));
  });

  testWidgets('contestó, y lo que se quería decir sigue ahí', (tester) async {
    await open(tester, [benjamin(greeted: true)]);
    await press(tester, find.text('Benjamín Tapia'));
    await guide.screen(tester, 'c-contesto', of: bar);
  });

  group('su botón', () {
    final button = find.byTooltip(AppGuide.chats.label);
    void publish() => AppGuideService.shared
        .debugSet({AppGuide.chats: Uri.parse('https://example.com/chats')});
    tearDown(() => AppGuideService.shared.debugSet(const {}));

    testWidgets('arriba de Mensajería, y sin enlace no está', (tester) async {
      final chats = Chats(talks());
      addTearDown(chats.dispose);
      final host = AgentTodayBar(FakeAgentTodayService(items: []),
          providers: chatProviders(chats));
      await host.pump(tester, size: size);
      host.toolbar.openTool(ToolbarTool.messages);
      await settle(tester);
      expect(button, findsNothing);
      publish();
      await settle(tester);
      expect(find.descendant(of: bar, matching: button), findsOneWidget);
      expect(tester.takeException(), isNull);
      host.toolbar.openTool(ToolbarTool.aiAssistant);
      await settle(tester);
      expect(button, findsNothing, reason: 'es de los chats');
    });

    testWidgets('en el teléfono, con las acciones de la bandeja',
        (tester) async {
      tester.view
        ..physicalSize = const Size(384, 820)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final chats = Chats(talks());
      addTearDown(chats.dispose);
      publish();
      await tester.pumpWidget(MultiProvider(
        providers: chatProviders(chats),
        child: const MaterialApp(
            home: Scaffold(body: QuickMessagesPanel(showTitle: false))),
      ));
      await settle(tester);
      expect(button, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('desde «Hoy»', () {
    const key = 'chat:ignacia:0';
    tearDown(() => ChatReplyService.shared = ChatReplyService());

    testWidgets('sigue ahí hasta que se contesta, con la respuesta escrita',
        (tester) async {
      final asked = today(const Duration(minutes: 10));
      final comes = todayAt(11, 30).toIso8601String();
      final service = FakeAgentTodayService(items: [
        {
          'key': 'job:renata:job_pickup',
          'kind': 'job_pickup',
          'group': 'pickup',
          'customer': {'id': 'cliente-renata', 'name': 'Renata Lobos'},
          'conversation_id': 'renata',
          'job': {
            'id': 'job-renata',
            'number': 'PG-00839',
            'bike': 'Trek FX 2',
            'balance': 32000,
          },
          'visit': {
            'from': comes,
            'to': comes,
            'purpose': 'pickup',
          },
        },
        {
          'key': key,
          'kind': 'chat_reply',
          'group': 'first',
          'customer': {'id': 'cliente-ignacia', 'name': 'Ignacia Lobos'},
          'conversation_id': 'ignacia',
          'chat': {
            'at': asked.toIso8601String(),
            'text': 'Cuánto sale cambiar la cámara?',
            'from_customer': true,
            'channel': 'whatsapp',
          },
        },
        {
          'key': 'job:tomas:reply:0',
          'kind': 'job_reply',
          'group': 'first',
          'customer': {'id': 'cliente-tomas', 'name': 'Tomás Vera'},
          'conversation_id': 'tomas',
          'job': {
            'id': 'job-tomas',
            'number': 'PG-00846',
            'bike': 'Giant Talon 2',
            'status_name': 'En Curso',
            'total': 38000,
          },
          'chat': {
            'at': today(const Duration(minutes: 24)).toIso8601String(),
            'text': 'Hola, está lista mi bici?',
            'from_customer': true,
            'channel': 'whatsapp',
          },
        },
      ]);
      service
        ..byWeight = true
        ..hours = (
          today(const Duration(hours: 3)).toIso8601String(),
          todayAt(18, 30).toIso8601String(),
        );
      ChatReplyService.shared = FakeChatReplyService({
        'ignacia': {
          'id': 'ignacia',
          'channel': 'whatsapp',
          'phone': '56900000000',
          'name': 'Ignacia',
          'inbound_at': asked.toIso8601String(),
          'until': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 23))
              .toIso8601String(),
          'can_write': true,
          'messages': [
            for (final message in talks().first.messages)
              {...message.toJson(), 'from_customer': true},
          ],
          'proposes': true,
        },
      })
        ..proposal = {
          'state': 'ready',
          'text': 'Hola Ignacia! La cámara 29 sale \$6.000 y el cambio '
              '\$5.000. La traes hoy?',
          'products': [
            {'name': 'Cámara 29 x 1.95/2.40', 'price': 6000, 'left': 4},
            {'name': 'Cambio de cámara', 'price': 5000},
          ],
        };
      final host = AgentTodayBar(service);
      await host.pump(tester, size: size);
      await guide.screen(tester, 'h-esperan', of: bar);
      await host.tap(tester, AgentTodayBar.run(key));
      await guide.screen(tester, 'h-responder', of: bar);
    });
  });
}
