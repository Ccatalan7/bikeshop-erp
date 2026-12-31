import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/shared/services/notification_service.dart';

import '../support/silent_realtime.dart';

/// En Android el aviso de un chat lo dibuja el teléfono (`ChatNotice.kt`): la app
/// abierta decide si se muestra y se lo pide. Todo inventado.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const phone = MethodChannel('com.vinabike.erp/chat_notices');
  final asked = <(String, Object?)>[];

  const message = {
    'kind': 'chat_message',
    'message_id': 'm3',
    'conversation_id': 'chat',
    'message_sequence': '3',
    'title': 'Cliente Inventado',
    'body': '🎤 Audio',
    'content': 'Audio recibido',
    'type': 'file',
    'unread': '2',
    'messages': '[{"t":"Hola","at":1},{"t":"🎤 Audio","at":2}]',
    'route': '/chat?conversation=chat&counterparty=customer',
  };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://taller.example.invalid',
      publishableKey: 'inventada',
      realtimeClientOptions: silentRealtimeOptions,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        autoRefreshToken: false,
      ),
    );
  });

  setUp(() {
    asked.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(phone, (call) async {
      asked.add((call.method, call.arguments));
      return null;
    });
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  Future<List<RemoteMessage>> inFront(Map<String, String> data) async {
    final heard = <RemoteMessage>[];
    final service = NotificationService();
    final owner = Object();
    service.setForegroundPresentationPolicy(owner, (_) => true);
    final listening = service.onMessageReceived.listen(heard.add);
    service.receiveInFront(RemoteMessage(data: data));
    await pumpEventQueue();
    await listening.cancel();
    service.clearForegroundPresentationPolicy(owner);
    return heard;
  }

  test('con la app al frente se hace cargo, y el teléfono no lo muestra aparte',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final heard = await inFront(message);
    expect(asked, [('take', 'm3')]);
    expect(heard.single.data['message_id'], 'm3',
        reason: 'la bandeja y el aviso de arriba se enteran igual');
  });

  test('al mostrarlo, el teléfono recibe todo lo que falta por leer', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await NotificationService().showChatNotification(
      {...message, 'photo': null, 'unread': 2},
      title: 'Cliente Inventado',
      body: '🎤 Audio',
      notificationId: 1,
      route: '/chat?conversation=chat',
    );
    final (what, data) = asked.single;
    expect(what, 'show');
    expect(data, {...message, 'unread': '2'},
        reason: 'sólo textos, y nada vacío');
  });

  test('leído aquí o en otra parte, sale', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final service = NotificationService();
    await service.dismissConversationNotifications('chat');
    await service.dropAlertsForReadConversations({'chat': 3, 'otro': 9});
    expect(asked.map((one) => one.$1), ['drop', 'readAll']);
    expect(asked.first.$2, 'chat');
    expect(asked.last.$2, {'chat': 3, 'otro': 9});

    // La señal la atiende el teléfono, con la app abierta o cerrada.
    asked.clear();
    final heard = await inFront({
      'kind': 'conversation_read',
      'read_conversation_id': 'chat',
      'read_through_sequence': '3',
    });
    expect(asked, isEmpty);
    expect(heard, isEmpty);
  });

  test('al cerrar la sesión no quedan avisos ni nombres en el teléfono',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await NotificationService().leaveThisDevice();
    expect(asked, [('forget', null)]);
  });

  test('si el teléfono no contesta, la app sigue', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(phone, null);
    await NotificationService().dismissConversationNotifications('chat');
    expect((await inFront(message)), hasLength(1));
  });

  test('en un iPhone o en el Mac no se le pide nada', () async {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      debugDefaultTargetPlatformOverride = platform;
      expect(await inFront(message), hasLength(1));
      await NotificationService().dismissConversationNotifications('chat');
      await NotificationService().leaveThisDevice();
    }
    expect(asked, isEmpty);
  });

  test('en el fondo lo hace el teléfono, y sólo en Android', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    for (final kind in ['chat_message', 'conversation_read', 'bank_transfer']) {
      expect(isShownByThePhone({'kind': kind}), isTrue, reason: kind);
    }
    expect(isShownByThePhone({'conversation_id': 'chat'}), isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(isShownByThePhone({'kind': 'chat_message'}), isFalse);
  });
}
