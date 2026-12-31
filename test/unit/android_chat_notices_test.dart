import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/models/message_reaction.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/messaging_service.dart';
import 'package:vinabike_erp/shared/services/notification_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../support/silent_realtime.dart';

class _Chats extends Fake implements MessagingService {
  @override
  String? get currentUserId => 'aurora';

  @override
  Future<List<Message>> getRecentMessages(String conversationId,
          {int limit = 60}) async =>
      [];

  @override
  Stream<List<Message>> getMessagesStream(String conversationId,
          {String? staffTenantId, Stream<void>? missed}) =>
      const Stream.empty();

  @override
  Stream<Map<String, List<MessageReaction>>> getReactionsStream(
          String conversationId,
          {String? staffTenantId}) =>
      const Stream.empty();
}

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

  test('lo que se contestó desde el aviso y no salió espera en su chat',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var kept = 'Sí, a las cinco';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(phone, (call) async {
      if (call.method != 'unsent' || call.arguments != 'chat') return null;
      final text = kept.isEmpty ? null : kept;
      kept = '';
      return text;
    });
    final tenant = TenantService.testing(
        currentUserId: () => null, profileLookup: (_) async => []);
    final chats = ChatProvider.forInbox(_Chats(), tenant)
      ..setActiveConversation('chat')
      ..setActiveConversation('otro');
    await pumpEventQueue();
    final draft = chats.getConversationDraft('chat');
    expect(draft?.body, 'Sí, a las cinco');
    expect(draft?.title, 'Quedó sin enviar');
    expect(chats.getConversationDraft('otro'), isNull);

    // Descartado, no vuelve: el teléfono la entrega una vez.
    chats
      ..clearConversationDraft('chat')
      ..setActiveConversation('chat');
    await pumpEventQueue();
    expect(chats.getConversationDraft('chat'), isNull);
    chats.dispose();
    tenant.dispose();
  });

  test('lo que se elige en Configuración vale con la app cerrada', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final service = NotificationService();
    Future<Object?> after(Future<void> change) async {
      asked.clear();
      await change;
      expect(asked.single.$1, 'settings');
      return asked.single.$2;
    }

    Map<String, Object> chosen({
      String sound = 'notify_mtb_freehub',
      bool vibrates = true,
      bool chats = true,
    }) =>
        {'sound': sound, 'vibrates': vibrates, 'chats': chats};

    const chat = NotificationCategory.message;
    expect(await after(service.setSoundForCategory(chat, 'bike_bell_ping')),
        chosen(sound: 'notify_bike_bell_ping'));
    expect(await after(service.setSoundForCategory(chat, 'classic')),
        chosen(sound: 'notification'));
    expect(await after(service.setSoundForCategory(chat, 'mtb_freehub')),
        chosen());

    // Sin sonido, o con el volumen en cero.
    expect(await after(service.setSoundEnabled(false)), chosen(sound: ''));
    expect(await after(service.setSoundEnabled(true)), chosen());
    expect(await after(service.setSoundVolume(0)), chosen(sound: ''));
    expect(await after(service.setSoundVolume(0.56)), chosen());
    expect(await after(service.setVibrationEnabled(false)),
        chosen(vibrates: false));
    expect(await after(service.setVibrationEnabled(true)), chosen());

    // Apagados, el teléfono no muestra un chat y el servidor no lo manda.
    expect(service.turnedOff, isEmpty);
    expect(await after(service.setCategoryNotificationsEnabled(chat, false)),
        chosen(chats: false));
    expect(service.turnedOff, ['messages']);
    expect(await after(service.setCategoryNotificationsEnabled(chat, true)),
        chosen());
    expect(await after(service.setNotificationsEnabled(false)),
        chosen(chats: false));
    expect(service.turnedOff, ['all']);
    await service.setNotificationsEnabled(true);
    await service.setCategoryNotificationsEnabled(
        NotificationCategory.email, false);
    expect(service.turnedOff, ['email']);
    await service.setCategoryNotificationsEnabled(
        NotificationCategory.email, true);
  });

  test('Android tiene cada sonido que se puede elegir', () {
    // Un canal con un sonido que no existe suena como el teléfono, sin decirlo.
    expect(File('android/app/build.gradle.kts').readAsStringSync(),
        contains('fileTree("../../assets/sounds")'));
    final names = [
      for (final file in Directory('assets/sounds').listSync())
        if (!file.uri.pathSegments.last.startsWith('.'))
          file.uri.pathSegments.last.split('.').first,
    ];
    // Android los nombra sin extensión, y sólo con minúsculas, números y «_».
    expect(names.toSet(), hasLength(names.length));
    expect(names, everyElement(matches(RegExp(r'^[a-z][a-z0-9_]*$'))));
    expect(
        names,
        containsAll(
            NotificationService.soundOptions.map((option) => option.resource)));
  });

  test('lo que dibuja Firebase tiene dónde caer cuando debe sonar', () {
    // El servidor pide un canal que no suena; si no está, Firebase usa el del
    // manifiesto. Con otro nombre, un pedido caería en el de Firebase, sin asomar.
    final channels =
        File('android/app/src/main/kotlin/com/vinabike/erp/NoticeChannels.kt')
            .readAsStringSync();
    String named(String key) =>
        RegExp('const val $key = "([^"]+)"').firstMatch(channels)!.group(1)!;
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      matches(RegExp('default_notification_channel_id"\\s+android:value='
          '"${named('OTHERS')}"')),
    );
    final asked = RegExp(r'channel_id: "([^"]+)"')
        .allMatches(File('supabase/functions/push-notification/index.ts')
            .readAsStringSync())
        .map((one) => one.group(1));
    expect(asked, isNotEmpty);
    expect(asked.toSet(), {named('SILENT')});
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
