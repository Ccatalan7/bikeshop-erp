import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/utils/unsent_after_greeting.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/messaging/widgets/unsent_text_strip.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/cut_text.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';
import '../support/silent_realtime.dart';

/// El chat en la barra derecha: su nombre entero, el plazo entero y lo que quedó
/// escrito sin enviar. La persona y lo que dice son inventados.
class _Chats extends ChatProvider {
  _Chats(this.messages);

  final List<Message> messages;

  @override
  List<Message> messagesForConversation(String conversationId) => messages;

  @override
  bool isTenantStaffUser(String userId) => userId.startsWith('staff-');

  @override
  void setActiveConversation(String conversationId) {}

  @override
  void updateConversationView({
    required Object owner,
    required String conversationId,
    required bool visible,
  }) {}
}

void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'k',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  const text = 'Llegó el cassette de 9! Sale \$24.000. Te lo guardo?';
  final now = DateTime.now().toUtc();
  var index = 0;
  Message message(String content, Duration ago,
          {bool ours = false, Map<String, dynamic> metadata = const {}}) =>
      Message(
        id: 'm${++index}',
        conversationId: 'chat',
        // Lo escribió otra persona, en otro computador.
        senderId: ours ? 'staff-otra' : null,
        content: content,
        type: 'text',
        metadata: {
          'message_direction': ours ? 'outbound' : 'inbound',
          'external_provider': 'whatsapp',
          ...metadata,
        },
        createdAt: now.subtract(ago),
      );
  List<Message> waiting(String key) => [
        message('Buscaba un cassette de 9', const Duration(days: 3)),
        message('Hola Florencia, hablas con Simona de Viñabike.',
            const Duration(minutes: 20),
            ours: true,
            metadata: {
              'template_name': 'seguimiento_servicio_bicicleta',
              'client_message_id': key,
              unsentTextKey: text,
            }),
      ];

  Future<_Chats> open(
    WidgetTester tester,
    List<Message> messages, {
    Brightness brightness = Brightness.light,
    String? prepared,
    bool phone = false,
  }) async {
    tester.view
      ..physicalSize = phone ? const Size(384, 820) : const Size(1280, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chats = _Chats(messages);
    addTearDown(chats.dispose);
    if (prepared != null) chats.setConversationDraft('chat', prepared);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ChatProvider>.value(value: chats),
        ChangeNotifierProvider(create: (_) => AppearanceService()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: SizedBox(
              // La barra derecha, sin su columna de íconos; o el teléfono.
              width: phone ? 384 : 332,
              child: ChatWindow(
                compact: true,
                headerLeading: IconButton(
                    icon: const Icon(Icons.arrow_back), onPressed: () {}),
                headerActions: [
                  if (!phone)
                    IconButton(
                        icon: const Icon(Icons.open_in_full), onPressed: () {}),
                ],
                conversation: Conversation(
                  id: 'chat',
                  type: 'support',
                  channel: 'whatsapp',
                  counterpartyType: 'customer',
                  creatorName: 'Florencia Duarte',
                  updatedAt: now,
                  participantIds: const [],
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    return chats;
  }

  final strip = find.byType(UnsentTextStrip);
  final field = find.byKey(const ValueKey<String>('chat-message-composer'));
  Finder inStrip(String label) =>
      find.descendant(of: strip, matching: find.text(label));
  String typed(WidgetTester tester) =>
      tester.widget<TextField>(field).controller!.text;

  for (final phone in [false, true]) {
    for (final brightness in Brightness.values) {
      final place = '${phone ? 'telefono' : 'barra'}-${brightness.name}';
      testWidgets('mientras espera se lee entero: $place', (tester) async {
        await open(tester, waiting('espera-$place'),
            brightness: brightness, phone: phone);
        expect(inStrip('Espera su respuesta'), findsOneWidget);
        expect(inStrip(text), findsOneWidget);
        expect(inStrip('Usar'), findsNothing, reason: 'todavía no se puede');
        expect(
            find.text('WhatsApp: sólo mensajes autorizados'), findsOneWidget);
        expect(find.text('Florencia Duarte'), findsWidgets);
        expect(cutTexts(), isEmpty);
        if (phone) {
          for (final button in find.byType(IconButton).evaluate()) {
            expect(button.size!.shortestSide, greaterThanOrEqualTo(48),
                reason: 'en el teléfono se toca con el dedo');
          }
        }
        await captureFrame('sin-enviar-$place');
      });
    }
  }

  testWidgets('ya contestó: se usa, sin borrar lo que se escribía',
      (tester) async {
    await open(tester, [
      ...waiting('contesto'),
      message('Hola! Sí, dime', const Duration(minutes: 2)),
    ]);
    expect(inStrip('Quedó sin enviar'), findsOneWidget);
    await tester.enterText(field, 'Buenas!');
    await tester.pump();
    expect(inStrip(text), findsOneWidget, reason: 'eso todavía no está abajo');
    await tester.tap(inStrip('Usar'));
    await tester.pump();
    expect(typed(tester), 'Buenas!\n$text');
    expect(inStrip(text), findsNothing, reason: 'ya está en el campo');
    // Lo que se le cambia sigue siendo lo mismo.
    await tester.enterText(field, 'Llegó! Te lo guardo?');
    await tester.pump();
    expect(inStrip(text), findsNothing);
    await tester.enterText(field, '');
    await tester.pump();
    expect(inStrip(text), findsOneWidget, reason: 'se borró: vuelve a verse');
  });

  testWidgets('alguien ya le escribió, o se descartó: no se ve',
      (tester) async {
    await open(tester, [
      ...waiting('escrito'),
      message('Hola! Sí, dime', const Duration(minutes: 5)),
      message('Llegó el tuyo', const Duration(minutes: 3), ours: true),
    ]);
    expect(strip, findsNothing);
    await open(tester, waiting('descartado'));
    await tester.tap(find.byTooltip('Descartar borrador'));
    await tester.pump();
    expect(strip, findsNothing);
  });

  testWidgets('un mensaje preparado no se muestra dos veces', (tester) async {
    const prepared = 'Hola! Tu bici ya está lista para retirar.';
    final chats = await open(
        tester, [message('Hola', const Duration(hours: 1))],
        prepared: prepared);
    expect(inStrip('Mensaje preparado'), findsOneWidget);
    expect(typed(tester), prepared);
    expect(inStrip(prepared), findsNothing);
    expect(cutTexts(), isEmpty);
    await captureFrame('sin-enviar-preparado');
    await tester.tap(find.byTooltip('Descartar borrador'));
    await tester.pump();
    expect(chats.getConversationDraft('chat'), isNull);
    expect(strip, findsNothing);
  });
}
