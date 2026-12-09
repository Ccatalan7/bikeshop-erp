import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/customer_whatsapp_chat_button.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';

/// 2026-12-09: el «⋮» de la columna Cliente de Trabajos sólo copiaba el
/// teléfono («Llamar») y en el escritorio no se llama desde la app. El ícono
/// abre el chat de WhatsApp del cliente en el panel de Mensajería.
class _Chats extends ChatProvider {
  final List<Map<String, String?>> opened = [];
  Completer<String>? pending;
  Object? failure;

  @override
  Future<String> openWhatsAppConversationForHandoff({
    required String phoneNumber,
    required String contactName,
    String? customerId,
    String? contextType,
    String? contextId,
  }) {
    opened.add({
      'phone': phoneNumber,
      'name': contactName,
      'customer': customerId,
      'contextType': contextType,
      'contextId': contextId,
    });
    final error = failure;
    if (error != null) return Future.error(error);
    final waiting = pending;
    if (waiting != null) return waiting.future;
    return Future.value('conv-cliente');
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  Future<RightToolbarService> pump(
    WidgetTester tester,
    _Chats chats, {
    Size size = const Size(1440, 900),
    String? jobId = 'job-1',
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    final toolbar = RightToolbarService();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ChatProvider>.value(value: chats),
          ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: CustomerWhatsAppChatButton(
                phone: '+56 9 1234 5678',
                customerName: 'Cliente de prueba',
                customerId: 'customer-1',
                jobId: jobId,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return toolbar;
  }

  test('sólo un celular chileno abre chat', () {
    expect(CustomerWhatsAppChatButton.reaches('+56 9 1234 5678'), isTrue);
    expect(CustomerWhatsAppChatButton.reaches('912345678'), isTrue);
    expect(CustomerWhatsAppChatButton.reaches('12345678'), isTrue);
    expect(CustomerWhatsAppChatButton.reaches('+56 2 2345 6789'), isFalse);
    expect(CustomerWhatsAppChatButton.reaches('+54 9 11 2345 6789'), isFalse);
    expect(CustomerWhatsAppChatButton.reaches(''), isFalse);
    expect(CustomerWhatsAppChatButton.reaches(null), isFalse);
  });

  testWidgets('abre el chat del cliente, enlazado al trabajo, en Mensajería',
      (tester) async {
    final chats = _Chats();
    final toolbar = await pump(tester, chats);

    expect(find.byTooltip('Chat de WhatsApp'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Chat de WhatsApp de Cliente de prueba'),
      findsOneWidget,
    );
    await tester.tap(find.byType(IconButton));
    await tester.pump();

    expect(chats.opened, [
      {
        'phone': '+56 9 1234 5678',
        'name': 'Cliente de prueba',
        'customer': 'customer-1',
        'contextType': 'job',
        'contextId': 'job-1',
      },
    ]);
    expect(toolbar.activeTool, ToolbarTool.messages);
    expect(
      toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
      'conv-cliente',
    );
  });

  testWidgets('sin trabajo no manda un contexto a medias', (tester) async {
    final chats = _Chats();
    await pump(tester, chats, jobId: null);

    await tester.tap(find.byType(IconButton));
    await tester.pump();

    expect(chats.opened.single['contextType'], isNull);
    expect(chats.opened.single['contextId'], isNull);
  });

  testWidgets('un segundo toque mientras abre no pide otro chat',
      (tester) async {
    final chats = _Chats()..pending = Completer<String>();
    final toolbar = await pump(tester, chats);

    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(IconButton), warnIfMissed: false);
    await tester.pump();
    expect(chats.opened, hasLength(1));

    chats.pending!.complete('conv-cliente');
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(toolbar.activeTool, ToolbarTool.messages);
  });

  testWidgets('si falla lo dice y el ícono vuelve a quedar disponible',
      (tester) async {
    final chats = _Chats()
      ..failure = StateError('La sesión cambió. No se abrió el chat.');
    final toolbar = await pump(tester, chats);

    await tester.tap(find.byType(IconButton));
    await tester.pump();
    await tester.pump();

    expect(find.text('La sesión cambió. No se abrió el chat.'), findsOneWidget);
    expect(toolbar.activeTool, isNot(ToolbarTool.messages));
    final button = tester.widget<IconButton>(find.byType(IconButton));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('28 en la tabla del escritorio, 48 en pantalla táctil',
      (tester) async {
    await pump(tester, _Chats());
    expect(
      tester.getSize(find.byType(IconButton)),
      const Size.square(CustomerWhatsAppChatButton.desktopSide),
    );

    await pump(tester, _Chats(), size: const Size(820, 1180));
    expect(
      tester.getSize(find.byType(IconButton)),
      const Size.square(CustomerWhatsAppChatButton.touchSide),
    );
  });
}
