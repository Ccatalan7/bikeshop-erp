import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/notification_digest.dart';
import '../utils/coalesced_read.dart';
import 'chat_notification_gate.dart';
import 'erp_employee_directory_service.dart';
import 'erp_notification_gate.dart';
import 'mail_notification_gate.dart';
import 'tenant_broadcast_channel.dart';
import 'tenant_service.dart';

/// Top-level function required by firebase_messaging for background handling.
/// Must be outside any class and cannot be an anonymous function.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Ensure Firebase is initialized (required for background isolate)
  await Firebase.initializeApp();

  // Alguien de Viñabike leyó el chat en otro dispositivo: su notificación sale
  // de la bandeja del sistema aunque esta app esté cerrada, como en WhatsApp.
  final readConversationId = conversationReadSignalId(message.data);
  if (readConversationId != null) {
    try {
      if (!await readSignalCoversAlerts(message.data)) return;
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      await dismissConversationNotificationsWith(plugin, readConversationId);
    } catch (error) {
      debugPrint('ℹ️ Could not drop a read chat notification: $error');
    }
    return;
  }
  await rememberAlertedMessageSequence(message.data);

  if (kDebugMode) {
    debugPrint(
      '🔔 Background notification received; native FCM presentation retained '
      'for ${message.messageId ?? 'unknown message'}',
    );
  }

  // push-notification sends a native Android/APNs alert. Firebase/OS presents
  // that alert while the app is backgrounded. Creating another local
  // notification from this isolate would display the same message twice and
  // cannot apply the foreground conversation gate. Conversation state is
  // refreshed from the authoritative store when the app resumes.
}

/// What this installation tells `push-notification` it is.
String fcmDeviceType() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    _ => defaultTargetPlatform.name.toLowerCase(),
  };
}

/// The conversation named by a «read elsewhere» push, or null.
///
/// Viaja como `read_conversation_id` y nunca como `conversation_id`: la app
/// publicada antes del 2026-10-08 anuncia como mensaje nuevo cualquier aviso
/// con `conversation_id`.
String? conversationReadSignalId(Map<String, dynamic> data) {
  if (data['kind']?.toString() != 'conversation_read') return null;
  final id = data['read_conversation_id']?.toString().trim();
  return id == null || id.isEmpty ? null : id;
}

const String _alertedSequencePrefix = 'chat.alerted_sequence.';

/// Marker reads and writes run one after another in this isolate, so a read
/// signal handled while a message alert is being recorded sees the record.
Future<void> _alertedSequenceTail = Future<void>.value();

Future<T> _serialAlertedSequence<T>(Future<T> Function() operation) {
  final result = _alertedSequenceTail.then((_) => operation());
  _alertedSequenceTail = result.then<void>((_) {}, onError: (_) {});
  return result;
}

/// Records the newest message this device alerted for its conversation.
///
/// Una señal de leído puede llegar DESPUÉS del aviso de un mensaje que entró
/// tras esa lectura (revisión cruzada, 2026-10-08): sin esta marca la señal
/// borraba también el aviso del mensaje nuevo, que nadie había leído. Corre en
/// el proceso de segundo plano y en el principal, por eso relee el disco.
Future<void> rememberAlertedMessageSequence(Map<String, dynamic> data) =>
    _serialAlertedSequence(() => _rememberAlertedMessageSequence(data));

Future<void> _rememberAlertedMessageSequence(Map<String, dynamic> data) async {
  final conversationId = data['conversation_id']?.toString().trim();
  final sequence = int.tryParse(data['message_sequence']?.toString() ?? '');
  if (conversationId == null || conversationId.isEmpty || sequence == null) {
    return;
  }
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final key = '$_alertedSequencePrefix$conversationId';
    final current = prefs.getInt(key);
    if (current == null || sequence > current) {
      await prefs.setInt(key, sequence);
    }
  } catch (error) {
    debugPrint('ℹ️ Could not record an alerted message: $error');
  }
}

/// Whether a read signal reads through every alert this device showed for
/// its conversation; when it does, the record is cleared.
///
/// Un aviso sin secuencia (servidor anterior a la v149 de `push-notification`)
/// no deja marca y la señal lo borra como antes: la función se desplegó antes
/// que esta app, así que toda app que corre este código recibe secuencias.
Future<bool> readSignalCoversAlerts(Map<String, dynamic> data) =>
    _serialAlertedSequence(() => _readSignalCoversAlerts(data));

Future<bool> _readSignalCoversAlerts(Map<String, dynamic> data) async {
  final conversationId = conversationReadSignalId(data);
  if (conversationId == null) return false;
  final readThrough =
      int.tryParse(data['read_through_sequence']?.toString() ?? '');
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final key = '$_alertedSequencePrefix$conversationId';
    final alerted = prefs.getInt(key);
    if (alerted != null && (readThrough == null || readThrough < alerted)) {
      return false;
    }
    await prefs.remove(key);
  } catch (error) {
    debugPrint('ℹ️ Could not compare a read signal: $error');
  }
  return true;
}

/// Drops every notification this device shows for [conversationId].
///
/// Android guarda dos clases: la que el sistema pinta desde FCM con la app
/// cerrada (id 0 y la conversación como etiqueta) y la que la app pinta al
/// frente (id = hash de la conversación, misma etiqueta). El escritorio usa
/// sólo el hash.
Future<void> dismissConversationNotificationsWith(
  FlutterLocalNotificationsPlugin plugin,
  String conversationId,
) async {
  if (kIsWeb) return;
  if (defaultTargetPlatform == TargetPlatform.android) {
    await plugin.cancel(0, tag: conversationId);
    await plugin.cancel(conversationId.hashCode, tag: conversationId);
    return;
  }
  await plugin.cancel(conversationId.hashCode);
}

/// Who a chat notification says a message is from.
///
/// A WhatsApp message carries its sender's profile name (`contact_name`). An
/// Instagram or Messenger message carries only a pseudonymous label
/// («Instagram • 1B5849»); the name Meta gave for the contact is the
/// conversation title. So the title speaks before the label: the notice kept
/// showing the code after the inbox learned the name (2026-11-09).
String incomingMessageNotificationTitle({
  required Map<dynamic, dynamic>? metadata,
  required String? conversationTitle,
}) {
  String clean(Object? value) => value?.toString().trim() ?? '';
  final contactName = clean(metadata?['contact_name']);
  if (contactName.isNotEmpty) return contactName;
  final title = clean(conversationTitle);
  if (title.isNotEmpty) return title;
  final label = clean(metadata?['contact_label']);
  return label.isNotEmpty ? label : 'Mensaje nuevo';
}

/// What a chat notification says about a message row.
///
/// Una foto con texto decía sólo «Imagen adjunta» y escondía lo que el
/// proveedor escribió («confírmame si es eso entonces…», 2026-10-08).
String notificationBodyForMessage(Map<String, dynamic> row) {
  String clean(Object? value) =>
      (value?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final type = clean(row['type']);
  final content = clean(row['content']);
  final metadata = row['metadata'] is Map
      ? Map<String, dynamic>.from(row['metadata'] as Map)
      : const <String, dynamic>{};
  final caption = clean(metadata['caption']);
  final filename = clean(metadata['filename'] ?? metadata['file_name']);
  final contentType = clean(metadata['content_type'] ?? metadata['mime_type']);
  final isGenericMediaText = content.isEmpty ||
      const {
        'Imagen enviada',
        'Imagen adjunta',
        'Archivo adjunto',
        'Archivo enviado',
      }.contains(content);
  if (type == 'image') {
    final text = caption.isNotEmpty
        ? caption
        : isGenericMediaText
            ? ''
            : content;
    return text.isEmpty ? '📷 Foto' : '📷 $text';
  }
  if (type == 'file') {
    if (contentType.startsWith('audio/')) return '🎤 Audio';
    final text = caption.isNotEmpty
        ? caption
        : filename.isNotEmpty
            ? filename
            : isGenericMediaText
                ? 'Archivo'
                : content;
    return '📄 $text';
  }
  return content.isEmpty ? 'Mensaje nuevo' : content;
}

enum NotificationCategory {
  general,
  message,
  email,
}

enum NotificationSoundGroup {
  mountainBike,
  workshop,
  pointOfSale,
  digital,
  desk,
  regular,
}

class NotificationSoundOption {
  final String id;
  final String label;
  final String description;
  final String assetPath;
  final NotificationSoundGroup group;
  final double volumeScale;

  const NotificationSoundOption({
    required this.id,
    required this.label,
    required this.description,
    required this.assetPath,
    this.group = NotificationSoundGroup.regular,
    this.volumeScale = 1,
  });
}

class NotificationService {
  // Singleton pattern
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static bool _debugPushExtensionRegistered = false;

  /// Push simulado para la app de depuración (2026-11-21): el Mac no recibe
  /// FCM, y así se prueba lo que hace la app **abierta** con un push. Entra
  /// por el mismo stream que `FirebaseMessaging.onMessage`, sin pasar por
  /// Firebase ni escribir nada. Sólo en depuración; se llama con
  /// `scripts/dev/app_control.sh push kind=… route=… title=… body=…`.
  static void registerDebugExtension() {
    if (!kDebugMode || _debugPushExtensionRegistered) return;
    _debugPushExtensionRegistered = true;
    developer.registerExtension('ext.vinabike.push.simulate',
        (_, params) async {
      final data = <String, dynamic>{
        for (final entry in params.entries)
          if (entry.key != 'isolateId') entry.key: entry.value,
      };
      _instance._messageStreamController.add(RemoteMessage(data: data));
      return developer.ServiceExtensionResponse.result(
        jsonEncode({'result': 'push simulado', 'data': data}),
      );
    });
  }

  final _supabase = Supabase.instance.client;
  final _employeeDirectory = ErpEmployeeDirectoryService();
  final _localNotifications = FlutterLocalNotificationsPlugin();
  AudioPlayer? _audioPlayer;

  static const defaultMessageSoundId = 'mtb_freehub';
  static const defaultEmailSoundId = 'low_tap';
  static const defaultGeneralSoundId = 'soft_snap';

  static const List<NotificationSoundOption> soundOptions = [
    NotificationSoundOption(
      id: 'mtb_freehub',
      label: 'MTB freehub',
      description: 'Ratchet real, corto y seco',
      assetPath: 'sounds/notify_mtb_freehub.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.58,
    ),
    NotificationSoundOption(
      id: 'mtb_freehub_soft',
      label: 'MTB freehub suave',
      description: 'Misma textura, menos mordida',
      assetPath: 'sounds/notify_mtb_freehub_soft.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.64,
    ),
    NotificationSoundOption(
      id: 'mtb_gravel',
      label: 'MTB gravilla',
      description: 'Gravilla real, breve y sin tono',
      assetPath: 'sounds/notify_mtb_gravel.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.50,
    ),
    NotificationSoundOption(
      id: 'mtb_trail',
      label: 'MTB sendero',
      description: 'Rodado apagado, muy corto',
      assetPath: 'sounds/notify_mtb_trail.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.62,
    ),
    NotificationSoundOption(
      id: 'mtb_rock_ping',
      label: 'MTB piedra',
      description: 'Golpe de sendero, seco',
      assetPath: 'sounds/notify_mtb_rock_ping.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.60,
    ),
    NotificationSoundOption(
      id: 'mtb_pebble_snap',
      label: 'MTB piedrita',
      description: 'Chasquido corto de gravilla',
      assetPath: 'sounds/notify_mtb_pebble_snap.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.50,
    ),
    NotificationSoundOption(
      id: 'mtb_gravel_bite',
      label: 'MTB gravel bite',
      description: 'Gravilla con más carácter',
      assetPath: 'sounds/notify_mtb_gravel_bite.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.52,
    ),
    NotificationSoundOption(
      id: 'mtb_road_tick',
      label: 'MTB road tick',
      description: 'Rodado rápido, compacto',
      assetPath: 'sounds/notify_mtb_road_tick.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.42,
    ),
    NotificationSoundOption(
      id: 'mtb_dust_tick',
      label: 'MTB polvo seco',
      description: 'Tick de camino muy corto',
      assetPath: 'sounds/notify_mtb_dust_tick.wav',
      group: NotificationSoundGroup.mountainBike,
      volumeScale: 0.60,
    ),
    NotificationSoundOption(
      id: 'mtb_spokes',
      label: 'Rayos',
      description: 'Metal real, sin campana larga',
      assetPath: 'sounds/notify_mtb_spokes.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.54,
    ),
    NotificationSoundOption(
      id: 'mtb_shift',
      label: 'Cambio seco',
      description: 'Golpe seco con textura de rueda',
      assetPath: 'sounds/notify_mtb_shift.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.56,
    ),
    NotificationSoundOption(
      id: 'mtb_bell',
      label: 'Trail bell corta',
      description: 'Campana real, recortada y suave',
      assetPath: 'sounds/notify_mtb_bell.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.48,
    ),
    NotificationSoundOption(
      id: 'bike_brake_chirp',
      label: 'Freno chirp',
      description: 'Chirrido breve, con carácter',
      assetPath: 'sounds/notify_bike_brake_chirp.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.34,
    ),
    NotificationSoundOption(
      id: 'bike_brake_soft',
      label: 'Freno suave',
      description: 'Freno real, más apagado',
      assetPath: 'sounds/notify_bike_brake_soft.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.30,
    ),
    NotificationSoundOption(
      id: 'bike_bell_ping',
      label: 'Bell ping',
      description: 'Campana corta y limpia',
      assetPath: 'sounds/notify_bike_bell_ping.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.56,
    ),
    NotificationSoundOption(
      id: 'bike_bell_double',
      label: 'Bell doble',
      description: 'Doble campana muy recortada',
      assetPath: 'sounds/notify_bike_bell_double.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.62,
    ),
    NotificationSoundOption(
      id: 'bike_spoke_flick',
      label: 'Spoke flick',
      description: 'Toque metálico de rueda',
      assetPath: 'sounds/notify_bike_spoke_flick.wav',
      group: NotificationSoundGroup.workshop,
      volumeScale: 0.56,
    ),
    NotificationSoundOption(
      id: 'pos_scan',
      label: 'Scan caja',
      description: 'Beep POS corto y limpio',
      assetPath: 'sounds/notify_pos_scan.wav',
      group: NotificationSoundGroup.pointOfSale,
      volumeScale: 0.44,
    ),
    NotificationSoundOption(
      id: 'pos_scan_soft',
      label: 'Scan suave',
      description: 'Scanner menos brillante',
      assetPath: 'sounds/notify_pos_scan_soft.wav',
      group: NotificationSoundGroup.pointOfSale,
      volumeScale: 0.42,
    ),
    NotificationSoundOption(
      id: 'pos_confirm',
      label: 'Confirmación POS',
      description: 'Confirmación compacta',
      assetPath: 'sounds/notify_pos_confirm.wav',
      group: NotificationSoundGroup.pointOfSale,
      volumeScale: 0.40,
    ),
    NotificationSoundOption(
      id: 'digital_blip',
      label: 'Blip digital',
      description: 'Digital, corto, no invasivo',
      assetPath: 'sounds/notify_digital_blip.wav',
      group: NotificationSoundGroup.digital,
      volumeScale: 0.62,
    ),
    NotificationSoundOption(
      id: 'digital_glint',
      label: 'Glint digital',
      description: 'Brillante pero recortado',
      assetPath: 'sounds/notify_digital_glint.wav',
      group: NotificationSoundGroup.digital,
      volumeScale: 0.50,
    ),
    NotificationSoundOption(
      id: 'digital_sent',
      label: 'Enviado suave',
      description: 'Confirmación digital baja',
      assetPath: 'sounds/notify_digital_sent.wav',
      group: NotificationSoundGroup.digital,
      volumeScale: 0.34,
    ),
    NotificationSoundOption(
      id: 'desk_trackpad',
      label: 'Trackpad',
      description: 'Click físico limpio',
      assetPath: 'sounds/notify_desk_trackpad.wav',
      group: NotificationSoundGroup.desk,
      volumeScale: 0.74,
    ),
    NotificationSoundOption(
      id: 'desk_keys',
      label: 'Teclas rápidas',
      description: 'Teclado real, muy corto',
      assetPath: 'sounds/notify_desk_keys.wav',
      group: NotificationSoundGroup.desk,
      volumeScale: 0.76,
    ),
    NotificationSoundOption(
      id: 'desk_key_soft',
      label: 'Tecla suave',
      description: 'Click de escritorio apagado',
      assetPath: 'sounds/notify_desk_key_soft.wav',
      group: NotificationSoundGroup.desk,
      volumeScale: 0.82,
    ),
    NotificationSoundOption(
      id: 'dry_click',
      label: 'Clic seco',
      description: 'Corto, seco, sin melodía',
      assetPath: 'sounds/notify_dry_click.wav',
      volumeScale: 0.9,
    ),
    NotificationSoundOption(
      id: 'low_tap',
      label: 'Tap bajo',
      description: 'Muy discreto para uso constante',
      assetPath: 'sounds/notify_low_tap.wav',
      volumeScale: 0.95,
    ),
    NotificationSoundOption(
      id: 'soft_tock',
      label: 'Tock suave',
      description: 'Más redondo y menos brillante',
      assetPath: 'sounds/notify_soft_tock.wav',
      volumeScale: 0.92,
    ),
    NotificationSoundOption(
      id: 'soft_snap',
      label: 'Chasquido suave',
      description: 'El más corto de la lista',
      assetPath: 'sounds/notify_soft_snap.wav',
      volumeScale: 0.88,
    ),
    NotificationSoundOption(
      id: 'double_click',
      label: 'Doble clic',
      description: 'Dos golpes secos y bajos',
      assetPath: 'sounds/notify_double_click.wav',
      volumeScale: 0.82,
    ),
    NotificationSoundOption(
      id: 'muted_ping',
      label: 'Ping apagado',
      description: 'Claro, pero sin campana larga',
      assetPath: 'sounds/notify_muted_ping.wav',
      volumeScale: 0.78,
    ),
    NotificationSoundOption(
      id: 'classic',
      label: 'Clásico original',
      description: 'El sonido original de la app',
      assetPath: 'sounds/notification.mp3',
      volumeScale: 0.78,
    ),
  ];

  String? _fcmToken;
  String? get fcmToken => _fcmToken;

  bool _isInitialized = false;
  Future<void>? _initializingFuture;
  StreamSubscription<AuthState>? _authStateSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _openedAppSubscription;
  TenantBroadcastListener? _desktopMessagesChannel;
  Timer? _desktopMessagesRetryTimer;
  int _desktopMessagesRetryAttempt = 0;
  bool _desktopMessagesSetupInFlight = false;
  String? _desktopMessagesTenantId;
  String? _desktopMessagesAuthUserId;

  // Cache for messaging style notifications to support grouping
  // Key: conversation_id (or sender_id if 1:1)
  final Map<String, List<Message>> _activeConversations = {};

  // Cache for sender names to avoid repeated DB lookups
  final Map<String, String> _senderNames = {};

  // Track last handled notification to prevent duplicate navigation
  String? _lastHandledNotificationId;

  // User Settings
  bool _notificationsEnabled = true;
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;
  bool _messageNotificationsEnabled = true;
  bool _emailNotificationsEnabled = true;
  String _messageSoundId = defaultMessageSoundId;
  String _emailSoundId = defaultEmailSoundId;
  double _soundVolume = 0.56;

  bool get notificationsEnabled => _notificationsEnabled;
  bool get soundEnabled => _soundEnabled;
  bool get vibrationEnabled => _vibrationEnabled;
  bool get messageNotificationsEnabled => _messageNotificationsEnabled;
  bool get emailNotificationsEnabled => _emailNotificationsEnabled;
  String get messageSoundId => _messageSoundId;
  String get emailSoundId => _emailSoundId;
  double get soundVolume => _soundVolume;

  final ValueNotifier<int> onlineOrderAlertCount = ValueNotifier<int>(0);
  final Set<String> _seenOnlineOrderAlertIds = {};
  final List<Map<String, dynamic>> _onlineOrderAlertRows = [];
  String? _onlineOrderTenantId;

  final _messageStreamController = StreamController<RemoteMessage>.broadcast();
  Object? _foregroundPresentationPolicyOwner;
  bool Function(RemoteMessage message)? _foregroundPresentationPolicy;

  /// Stream of incoming messages (foreground & background)
  /// Listen to this to update UI badges or show in-app alerts
  Stream<RemoteMessage> get onMessageReceived =>
      _messageStreamController.stream;

  // Deprecated getter, keeping for backward compatibility if needed, map to new stream
  Stream<RemoteMessage> get messageStream => _messageStreamController.stream;

  /// Installs the process-level foreground presentation policy owned by the
  /// stable workspace shell. Incoming events still reach [messageStream] so
  /// providers can update unread state, but sounds and native banners may be
  /// suppressed while the matching conversation is visibly open.
  void setForegroundPresentationPolicy(
    Object owner,
    bool Function(RemoteMessage message) policy,
  ) {
    _foregroundPresentationPolicyOwner = owner;
    _foregroundPresentationPolicy = policy;
  }

  void clearForegroundPresentationPolicy(Object owner) {
    if (!identical(_foregroundPresentationPolicyOwner, owner)) return;
    _foregroundPresentationPolicyOwner = null;
    _foregroundPresentationPolicy = null;
  }

  bool shouldPresentForegroundMessage(RemoteMessage message) {
    return _foregroundPresentationPolicy?.call(message) ?? true;
  }

  /// Whether the stable application shell owns foreground presentation.
  ///
  /// The service still publishes every event through [messageStream] so the
  /// canonical inbox can reconcile unread state. When a shell owner is
  /// installed, sounds, banners and local notifications must be emitted only
  /// after that owner has applied its process-wide stable-event gate.
  bool get hasForegroundPresentationOwner =>
      _foregroundPresentationPolicyOwner != null &&
      _foregroundPresentationPolicy != null;

  /// Stream for notification taps that require navigation (deep links)
  final _navigationStreamController = StreamController<String>.broadcast();
  Stream<String> get onNotificationTap => _navigationStreamController.stream;

  String? get latestOnlineOrderAlertRoute {
    if (_onlineOrderAlertRows.isEmpty) return null;
    return _onlineOrderAlertRows.first['route']?.toString();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _notificationsEnabled = prefs.getBool('notifications_enabled') ?? true;
    _soundEnabled = prefs.getBool('notification_sound') ?? true;
    _vibrationEnabled = prefs.getBool('notification_vibration') ?? true;
    _messageNotificationsEnabled =
        prefs.getBool('notification_messages_enabled') ?? true;
    _emailNotificationsEnabled =
        prefs.getBool('notification_email_enabled') ?? true;
    _messageSoundId = _validSoundId(
      prefs.getString('notification_message_sound') ?? defaultMessageSoundId,
      fallback: defaultMessageSoundId,
    );
    _emailSoundId = _validSoundId(
      prefs.getString('notification_email_sound') ?? defaultEmailSoundId,
      fallback: defaultEmailSoundId,
    );
    _soundVolume = (prefs.getDouble('notification_sound_volume') ?? 0.56)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  Future<void> loadSettingsForUi() => _loadSettings();

  static NotificationSoundOption soundOptionById(String id) {
    for (final option in soundOptions) {
      if (option.id == id) return option;
    }
    return soundOptions
        .firstWhere((option) => option.id == defaultGeneralSoundId);
  }

  static List<NotificationSoundOption> soundOptionsForGroup(
    NotificationSoundGroup group,
  ) {
    return soundOptions
        .where((option) => option.group == group)
        .toList(growable: false);
  }

  static String _validSoundId(String id, {required String fallback}) {
    for (final option in soundOptions) {
      if (option.id == id) return id;
    }
    return fallback;
  }

  bool notificationsEnabledFor(NotificationCategory category) {
    if (!_notificationsEnabled) return false;
    return switch (category) {
      NotificationCategory.general => true,
      NotificationCategory.message => _messageNotificationsEnabled,
      NotificationCategory.email => _emailNotificationsEnabled,
    };
  }

  String soundIdForCategory(NotificationCategory category) {
    return switch (category) {
      NotificationCategory.general => defaultGeneralSoundId,
      NotificationCategory.message => _messageSoundId,
      NotificationCategory.email => _emailSoundId,
    };
  }

  Future<void> setNotificationsEnabled(bool value) async {
    _notificationsEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications_enabled', value);
  }

  Future<void> setSoundEnabled(bool value) async {
    _soundEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notification_sound', value);
  }

  Future<void> setVibrationEnabled(bool value) async {
    _vibrationEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notification_vibration', value);
  }

  Future<void> setCategoryNotificationsEnabled(
    NotificationCategory category,
    bool value,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    switch (category) {
      case NotificationCategory.general:
        await setNotificationsEnabled(value);
        return;
      case NotificationCategory.message:
        _messageNotificationsEnabled = value;
        await prefs.setBool('notification_messages_enabled', value);
        return;
      case NotificationCategory.email:
        _emailNotificationsEnabled = value;
        await prefs.setBool('notification_email_enabled', value);
        return;
    }
  }

  Future<void> setSoundForCategory(
    NotificationCategory category,
    String soundId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final validSoundId =
        _validSoundId(soundId, fallback: defaultGeneralSoundId);
    switch (category) {
      case NotificationCategory.general:
        return;
      case NotificationCategory.message:
        _messageSoundId = validSoundId;
        await prefs.setString('notification_message_sound', validSoundId);
        return;
      case NotificationCategory.email:
        _emailSoundId = validSoundId;
        await prefs.setString('notification_email_sound', validSoundId);
        return;
    }
  }

  Future<void> setSoundVolume(double value) async {
    _soundVolume = value.clamp(0.0, 1.0).toDouble();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('notification_sound_volume', _soundVolume);
  }

  Future<List<Map<String, dynamic>>> loadOnlineOrderAlerts(
    String tenantId,
  ) async {
    if (tenantId.trim().isEmpty) return const [];
    final generation = _notificationScopeGeneration;
    if (_notificationScopeTenantId != tenantId) return const [];
    _onlineOrderTenantId = tenantId;

    try {
      final response = await _supabase
          .from('erp_notifications')
          .select('id,title,body,route,entity_id,created_at')
          .eq('tenant_id', tenantId)
          .eq('type', 'online_order_created')
          .isFilter('read_at', null)
          .order('created_at', ascending: false)
          .limit(200);

      final rows = (response as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (generation != _notificationScopeGeneration ||
          _notificationScopeTenantId != tenantId) {
        return const [];
      }
      _onlineOrderAlertRows
        ..clear()
        ..addAll(rows);
      _seenOnlineOrderAlertIds
        ..clear()
        ..addAll(rows.map((row) => row['id']?.toString() ?? ''));
      _seenOnlineOrderAlertIds.remove('');
      onlineOrderAlertCount.value = rows.length;
      return rows;
    } catch (e) {
      debugPrint('⚠️ Could not load online order alerts: $e');
      return const [];
    }
  }

  bool recordOnlineOrderAlert(
    String notificationId, {
    Map<String, dynamic>? notification,
  }) {
    final notificationTenantId = notification?['tenant_id']?.toString();
    if (_notificationScopeTenantId == null ||
        (notificationTenantId != null &&
            notificationTenantId != _notificationScopeTenantId)) {
      return false;
    }
    if (notificationId.trim().isEmpty ||
        !_seenOnlineOrderAlertIds.add(notificationId)) {
      return false;
    }

    if (notification != null) {
      _onlineOrderAlertRows.insert(0, Map<String, dynamic>.from(notification));
    }
    onlineOrderAlertCount.value = onlineOrderAlertCount.value + 1;
    return true;
  }

  /// Removes a previously active order alert when that same durable
  /// notification identity transitions to a cancelled lifecycle type.
  void removeOnlineOrderAlert(String notificationId) {
    final id = notificationId.trim();
    if (id.isEmpty) return;
    _seenOnlineOrderAlertIds.remove(id);
    _onlineOrderAlertRows.removeWhere(
      (row) => row['id']?.toString() == id,
    );
    onlineOrderAlertCount.value = _onlineOrderAlertRows.length;
  }

  Future<void> markOnlineOrderAlertReadForOrder(String orderId) async {
    final tenantId =
        _onlineOrderTenantId ?? await TenantService().getTenantId();
    final trimmedOrderId = orderId.trim();
    if (tenantId == null || tenantId.isEmpty || trimmedOrderId.isEmpty) return;
    _onlineOrderTenantId = tenantId;

    final existingIndex = _onlineOrderAlertRows.indexWhere(
      (row) => row['entity_id']?.toString() == trimmedOrderId,
    );
    final existing = existingIndex == -1
        ? null
        : _onlineOrderAlertRows.removeAt(existingIndex);
    final notificationId = existing?['id']?.toString();
    if (existing != null) {
      if (notificationId != null && notificationId.isNotEmpty) {
        _seenOnlineOrderAlertIds.remove(notificationId);
      }
      if (onlineOrderAlertCount.value > 0) {
        onlineOrderAlertCount.value = onlineOrderAlertCount.value - 1;
      }
    }

    try {
      await _supabase
          .from('erp_notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('tenant_id', tenantId)
          .eq('type', 'online_order_created')
          .eq('entity_type', 'online_order')
          .eq('entity_id', trimmedOrderId)
          .isFilter('read_at', null);
      if (existing == null) {
        await loadOnlineOrderAlerts(tenantId);
      }
    } catch (e) {
      debugPrint('⚠️ Could not mark online order alert read: $e');
      if (existing != null) {
        _onlineOrderAlertRows.insert(existingIndex, existing);
        if (notificationId != null && notificationId.isNotEmpty) {
          _seenOnlineOrderAlertIds.add(notificationId);
        }
        onlineOrderAlertCount.value = onlineOrderAlertCount.value + 1;
      }
    }
  }

  void clearOnlineOrderAlerts() {
    if (onlineOrderAlertCount.value == 0) return;
    onlineOrderAlertCount.value = 0;
    _onlineOrderAlertRows.clear();
    _seenOnlineOrderAlertIds.clear();
  }

  Future<void> markOnlineOrderAlertsRead() async {
    final tenantId = _onlineOrderTenantId;
    clearOnlineOrderAlerts();
    if (tenantId == null || tenantId.isEmpty) return;

    try {
      await _supabase
          .from('erp_notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('tenant_id', tenantId)
          .eq('type', 'online_order_created')
          .isFilter('read_at', null);
    } catch (e) {
      debugPrint('⚠️ Could not mark online order alerts read: $e');
    }
  }

  // ============================================================
  // GENERIC NOTIFICATIONS CENTER FEED
  // Backed by the shared erp_notifications table. Surfaces every
  // notification type (jobs, payments, expenses, online orders, WhatsApp
  // catalog approvals, ...) in one feed for the right-side panel.
  // ============================================================

  /// Latest notifications (read + unread) for the current tenant.
  final ValueNotifier<List<Map<String, dynamic>>> notificationsFeed =
      ValueNotifier<List<Map<String, dynamic>>>(const []);

  /// Unread ERP alerts recorded during the current Chile business day.
  ///
  /// The right-toolbar badge is a prompt for today's attention, not a lifetime
  /// inbox counter. Older unread rows remain available through the briefing's
  /// calendar-period selector and can still be marked read, but no longer
  /// accumulate into a permanent `99+` badge.
  final ValueNotifier<int> unreadNotificationsCount = ValueNotifier<int>(0);

  String? _notificationsTenantId;
  String? _notificationScopeKey;
  String? _notificationScopeTenantId;
  int _notificationScopeGeneration = 0;
  int _todayUnreadCountRequestEpoch = 0;
  static const int _historicalNotificationPageSize = 500;

  /// Clears process-wide notification projections when the authenticated
  /// user/tenant changes. The stable workspace shell calls this before loading
  /// the new baseline, so old badges and previews can never leak across users.
  void activateNotificationScope({
    required String userId,
    required String tenantId,
  }) {
    final nextScope = '${userId.trim()}:${tenantId.trim()}';
    if (userId.trim().isEmpty || tenantId.trim().isEmpty) {
      throw ArgumentError('Notification scope requires user and tenant IDs.');
    }
    if (_notificationScopeKey == nextScope) return;
    _notificationScopeKey = nextScope;
    _notificationScopeTenantId = tenantId.trim();
    _notificationScopeGeneration++;
    _clearUserScopedNotificationState();
  }

  void clearNotificationScope() {
    _notificationScopeKey = null;
    _notificationScopeTenantId = null;
    _notificationScopeGeneration++;
    _clearUserScopedNotificationState();
  }

  void _clearUserScopedNotificationState() {
    _onlineOrderTenantId = null;
    _onlineOrderAlertRows.clear();
    _seenOnlineOrderAlertIds.clear();
    onlineOrderAlertCount.value = 0;
    _notificationsTenantId = null;
    notificationsFeed.value = const [];
    unreadNotificationsCount.value = 0;
    _activeConversations.clear();
    _senderNames.clear();
    _employeeDirectory.clear();
    _lastHandledNotificationId = null;
  }

  void _recomputeUnreadCount() {
    final today = NotificationDigestWindow.resolve(
      period: NotificationDigestPeriod.today,
    );
    final unread = notificationsFeed.value.where((row) {
      if (row['read_at'] != null) return false;
      final createdAt = DateTime.tryParse(
        row['created_at']?.toString() ?? '',
      );
      return createdAt != null && today.contains(createdAt);
    }).length;
    unreadNotificationsCount.value = unread;
  }

  /// Counts today's unread notifications, one read at a time: a burst of
  /// notification signals (someone marks fifty as read and every open ERP
  /// hears fifty) is one more read, not one per signal.
  Future<void> _refreshTodayUnreadCount(String tenantId) {
    _todayUnreadCountTenantId = tenantId;
    return _todayUnreadCountRead.request();
  }

  String? _todayUnreadCountTenantId;
  late final CoalescedRead _todayUnreadCountRead = CoalescedRead(() async {
    final tenantId = _todayUnreadCountTenantId;
    if (tenantId != null) await _readTodayUnreadCount(tenantId);
  });

  Future<void> _readTodayUnreadCount(String tenantId) async {
    final generation = _notificationScopeGeneration;
    final requestEpoch = ++_todayUnreadCountRequestEpoch;
    final window = NotificationDigestWindow.resolve(
      period: NotificationDigestPeriod.today,
    );
    try {
      final response = await _supabase
          .from('erp_notifications')
          .select('id')
          .eq('tenant_id', tenantId)
          .gte('created_at', window.startsAt.toIso8601String())
          .lt('created_at', window.endsAt.toIso8601String())
          .isFilter('read_at', null);
      if (_notificationScopeGeneration == generation &&
          _notificationScopeTenantId == tenantId &&
          _todayUnreadCountRequestEpoch == requestEpoch) {
        unreadNotificationsCount.value = (response as List<dynamic>).length;
      }
    } catch (error) {
      debugPrint('⚠️ Could not count today notifications: $error');
      if (_notificationScopeGeneration == generation &&
          _notificationScopeTenantId == tenantId &&
          _todayUnreadCountRequestEpoch == requestEpoch) {
        _recomputeUnreadCount();
      }
    }
  }

  /// Load the latest notifications for the notifications center.
  Future<List<Map<String, dynamic>>> loadNotifications(String tenantId) async {
    if (tenantId.trim().isEmpty) return const [];
    final generation = _notificationScopeGeneration;
    if (_notificationScopeTenantId != tenantId) return const [];
    _notificationsTenantId = tenantId;

    try {
      final response = await _supabase
          .from('erp_notifications')
          .select(
              'id,type,title,body,route,entity_type,entity_id,severity,data,read_at,created_at,occurred_at')
          .eq('tenant_id', tenantId)
          .order('created_at', ascending: false)
          .limit(100);

      final rows = (response as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (generation != _notificationScopeGeneration ||
          _notificationScopeTenantId != tenantId) {
        return const [];
      }
      notificationsFeed.value = rows;
      _recomputeUnreadCount();
      unawaited(_refreshTodayUnreadCount(tenantId));
      return rows;
    } catch (e) {
      debugPrint('⚠️ Could not load notifications: $e');
      return const [];
    }
  }

  /// Loads every notification recorded or economically effective in the range.
  ///
  /// This historical projection is tenant/scope safe and intentionally does
  /// not publish into [notificationsFeed], which remains the latest realtime
  /// projection used by the toolbar badge.
  Future<List<Map<String, dynamic>>> loadNotificationsForRange({
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final startUtc = startsAt.toUtc();
    final endUtc = endsAt.toUtc();
    if (!endUtc.isAfter(startUtc)) {
      throw ArgumentError.value(
        endsAt,
        'endsAt',
        'Must be after startsAt.',
      );
    }

    final tenantId = _notificationScopeTenantId;
    if (tenantId == null || tenantId.isEmpty) return const [];
    final generation = _notificationScopeGeneration;
    const fields =
        'id,type,title,body,route,entity_type,entity_id,severity,data,read_at,created_at,occurred_at';

    Future<List<Map<String, dynamic>>> loadBy(String timestamp) async {
      final rows = <Map<String, dynamic>>[];
      var offset = 0;
      while (true) {
        final response = await _supabase
            .from('erp_notifications')
            .select(fields)
            .eq('tenant_id', tenantId)
            .gte(timestamp, startUtc.toIso8601String())
            .lt(timestamp, endUtc.toIso8601String())
            .order(timestamp, ascending: false)
            .order('id', ascending: false)
            .range(
              offset,
              offset + _historicalNotificationPageSize - 1,
            );

        if (generation != _notificationScopeGeneration ||
            _notificationScopeTenantId != tenantId) {
          return const [];
        }

        final page = (response as List<dynamic>)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList(growable: false);
        rows.addAll(page);
        if (page.length < _historicalNotificationPageSize) break;
        offset += _historicalNotificationPageSize;
      }
      return rows;
    }

    try {
      final pages = await Future.wait([
        loadBy('created_at'),
        loadBy('occurred_at'),
      ]);
      if (generation != _notificationScopeGeneration ||
          _notificationScopeTenantId != tenantId) {
        return const [];
      }
      final byId = <String, Map<String, dynamic>>{};
      for (final row in pages.expand((page) => page)) {
        final id = row['id']?.toString();
        if (id != null && id.isNotEmpty) byId[id] = row;
      }
      final rows = byId.values.toList(growable: false)
        ..sort((left, right) {
          final leftAt = DateTime.tryParse(
                left['created_at']?.toString() ?? '',
              ) ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          final rightAt = DateTime.tryParse(
                right['created_at']?.toString() ?? '',
              ) ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
          return rightAt.compareTo(leftAt);
        });
      return rows;
    } catch (e) {
      debugPrint('⚠️ Could not load historical notifications: $e');
      rethrow;
    }
  }

  /// Insert/refresh a single notification row (used by realtime inserts).
  void recordNotification(Map<String, dynamic> notification) {
    final id = notification['id']?.toString();
    final tenantId = notification['tenant_id']?.toString();
    if (id == null ||
        id.isEmpty ||
        tenantId == null ||
        tenantId.isEmpty ||
        _notificationScopeTenantId == null ||
        tenantId != _notificationScopeTenantId) {
      return;
    }

    final current = List<Map<String, dynamic>>.from(notificationsFeed.value);
    final existingIndex =
        current.indexWhere((row) => row['id']?.toString() == id);
    final row = Map<String, dynamic>.from(notification);
    if (existingIndex == -1) {
      current.insert(0, row);
    } else {
      current[existingIndex] = row;
    }
    notificationsFeed.value = current;
    _recomputeUnreadCount();
    unawaited(_refreshTodayUnreadCount(tenantId));
  }

  /// Mark a single notification as read (local + database).
  Future<void> markNotificationRead(String notificationId) async {
    final id = notificationId.trim();
    if (id.isEmpty) return;
    final tenantId = _notificationScopeTenantId;
    if (tenantId == null || tenantId.isEmpty) return;

    final current = List<Map<String, dynamic>>.from(notificationsFeed.value);
    final index = current.indexWhere((row) => row['id']?.toString() == id);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    if (index != -1 && current[index]['read_at'] == null) {
      current[index] = {...current[index], 'read_at': nowIso};
      notificationsFeed.value = current;
      _recomputeUnreadCount();
    }

    try {
      await _supabase
          .from('erp_notifications')
          .update({'read_at': nowIso})
          .eq('tenant_id', tenantId)
          .eq('id', id)
          .isFilter('read_at', null);
      await _refreshTodayUnreadCount(tenantId);
    } catch (e) {
      debugPrint('⚠️ Could not mark notification read: $e');
    }
  }

  /// Marks unread notifications created within [startsAt, endsAt) as read.
  ///
  /// Only matching rows in the latest local projection are reconciled. Rows
  /// outside the latest feed are still updated through the tenant-scoped
  /// database query.
  Future<void> markNotificationsReadForRange({
    required DateTime startsAt,
    required DateTime endsAt,
  }) async {
    final startUtc = startsAt.toUtc();
    final endUtc = endsAt.toUtc();
    if (!endUtc.isAfter(startUtc)) {
      throw ArgumentError.value(
        endsAt,
        'endsAt',
        'Must be after startsAt.',
      );
    }

    final tenantId = _notificationScopeTenantId;
    if (tenantId == null || tenantId.isEmpty) return;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    var changed = false;
    final current = notificationsFeed.value.map((row) {
      if (row['read_at'] != null) return row;
      final createdAt =
          DateTime.tryParse(row['created_at']?.toString() ?? '')?.toUtc();
      if (createdAt == null ||
          createdAt.isBefore(startUtc) ||
          !createdAt.isBefore(endUtc)) {
        return row;
      }
      changed = true;
      return <String, dynamic>{...row, 'read_at': nowIso};
    }).toList(growable: false);

    if (changed) {
      notificationsFeed.value = current;
      _recomputeUnreadCount();
    }

    try {
      await _supabase
          .from('erp_notifications')
          .update({'read_at': nowIso})
          .eq('tenant_id', tenantId)
          .gte('created_at', startUtc.toIso8601String())
          .lt('created_at', endUtc.toIso8601String())
          .isFilter('read_at', null);
      await _refreshTodayUnreadCount(tenantId);
    } catch (e) {
      debugPrint('⚠️ Could not mark historical notifications read: $e');
    }
  }

  /// Mark every unread notification as read for the current tenant.
  Future<void> markAllNotificationsRead() async {
    final tenantId =
        _notificationsTenantId ?? await TenantService().getTenantId();
    if (tenantId == null || tenantId.isEmpty) return;
    _notificationsTenantId = tenantId;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final current = notificationsFeed.value
        .map(
            (row) => row['read_at'] == null ? {...row, 'read_at': nowIso} : row)
        .toList();
    notificationsFeed.value = current;
    _recomputeUnreadCount();

    try {
      await _supabase
          .from('erp_notifications')
          .update({'read_at': nowIso})
          .eq('tenant_id', tenantId)
          .isFilter('read_at', null);
      await _refreshTodayUnreadCount(tenantId);
    } catch (e) {
      debugPrint('⚠️ Could not mark all notifications read: $e');
    }
  }

  Future<void> playNotificationSound({
    NotificationCategory category = NotificationCategory.general,
    String? soundId,
    bool preview = false,
  }) async {
    if (!preview && (!_soundEnabled || !notificationsEnabledFor(category))) {
      return;
    }

    // Web: audio playback is often blocked by browser policy, and plugin
    // initialization can throw MissingPluginException depending on build.
    // Never let notification sounds crash app startup.
    if (kIsWeb) return;

    try {
      _audioPlayer ??= AudioPlayer();
      final option = soundOptionById(soundId ?? soundIdForCategory(category));
      final effectiveVolume =
          (_soundVolume * option.volumeScale).clamp(0.0, 1.0).toDouble();
      await _audioPlayer!.play(
        AssetSource(option.assetPath),
        volume: effectiveVolume,
      );
    } catch (e) {
      debugPrint('⚠️ Audio playback failed: $e');
    }
  }

  void _triggerVibration() {
    if (!_vibrationEnabled || kIsWeb) return;

    try {
      HapticFeedback.mediumImpact();
    } catch (e) {
      debugPrint('⚠️ Could not trigger vibration: $e');
    }
  }

  Future<void> init() {
    if (_isInitialized) return Future<void>.value();
    final inFlight = _initializingFuture;
    if (inFlight != null) return inFlight;

    final operation = _initInternal();
    _initializingFuture = operation;
    return operation.whenComplete(() {
      if (identical(_initializingFuture, operation)) {
        _initializingFuture = null;
      }
    });
  }

  Future<void> _initInternal() async {
    if (_isInitialized) return;

    // Web: Skip FCM for now - causes service worker conflicts and permission violations
    // TODO: Re-enable web push with proper user-initiated permission flow
    if (kIsWeb) {
      await _loadSettings();
      _isInitialized = true;
      debugPrint(
          'ℹ️ [NotificationService] Web push disabled - using in-app only');
      return;
    }

    // 1. Initialize Local Notifications for ALL platforms
    const initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const initializationSettingsIOS = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initializationSettingsMacOS = DarwinInitializationSettings();
    const initializationSettingsLinux =
        LinuxInitializationSettings(defaultActionName: 'Open notification');
    const initializationSettingsWindows = WindowsInitializationSettings();
    const initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
      macOS: initializationSettingsMacOS,
      linux: initializationSettingsLinux,
      windows: initializationSettingsWindows,
    );

    debugPrint('🔔 [NotificationService] Initializing...');
    await _localNotifications.initialize(
      initializationSettings,
      // Una notificación que la app misma mostró (app al frente en el
      // teléfono, o escritorio) no abría nada al tocarla: el chat se buscaba
      // a mano en la bandeja.
      onDidReceiveNotificationResponse: _handleLocalNotificationResponse,
    );
    unawaited(_consumeLocalNotificationLaunch());
    _isInitialized = true;
    debugPrint('✅ [NotificationService] Local notifications initialized');

    // Create dedicated chat notification channel on Android
    if (defaultTargetPlatform == TargetPlatform.android) {
      const chatChannel = AndroidNotificationChannel(
        'chat_messages',
        'Mensajes de chat',
        description: 'Notificaciones de mensajes de chat',
        importance: Importance.high,
        enableVibration: true,
        playSound: false,
      );

      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(chatChannel);

      const mailChannel = AndroidNotificationChannel(
        'mail_messages',
        'Correos',
        description: 'Notificaciones de correos entrantes',
        importance: Importance.high,
        enableVibration: true,
        playSound: false,
      );

      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(mailChannel);
    }

    // Load user settings
    await _loadSettings();

    // Listen for auth changes to save token when user logs in
    await _authStateSubscription?.cancel();
    _authStateSubscription = _supabase.auth.onAuthStateChange.listen((data) {
      if (data.session != null && _fcmToken != null) {
        debugPrint('👤 [NotificationService] User logged in, saving token...');
        _saveTokenToDatabase(_fcmToken!);
      }

      if (data.event == AuthChangeEvent.signedOut) {
        ChatNotificationGate.shared.clearScope();
        MailNotificationGate.shared.clearScope();
        ErpNotificationGate.shared.clearScope();
        clearNotificationScope();
      }

      if (_usesDesktopRealtimeNotifications) {
        if (data.session != null) {
          unawaited(_setupDesktopMessageRealtime());
        } else if (data.event == AuthChangeEvent.signedOut) {
          unawaited(_teardownDesktopMessageRealtime());
        }
      }
    });

    if (kIsWeb ||
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      await _initMobile();
    } else {
      await _initDesktop();
    }
  }

  Future<void> _initMobile() async {
    // Safety check: specific platforms might be misidentified or init might have failed
    if (Firebase.apps.isEmpty) {
      debugPrint(
          '⚠️ Firebase not initialized, skipping mobile notification setup.');
      return;
    }

    final firebaseMessaging = FirebaseMessaging.instance;

    // 1. Request Permission
    NotificationSettings settings = await firebaseMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      debugPrint('User granted permission');

      // 2. Register Background Handler
      FirebaseMessaging.onBackgroundMessage(
          _firebaseMessagingBackgroundHandler);

      // 3. Get Token (with retry for iOS APNS token not ready)
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // Wait a bit for APNS token to be ready on iOS
        for (int i = 0; i < 5; i++) {
          try {
            final apnsToken = await firebaseMessaging.getAPNSToken();
            if (apnsToken != null) {
              _fcmToken = await firebaseMessaging.getToken();
              break;
            }
          } catch (e) {
            debugPrint('⏳ APNS token not ready, retrying... ($i/5)');
          }
          await Future.delayed(const Duration(seconds: 2));
        }
      } else {
        _fcmToken = await firebaseMessaging.getToken(
          vapidKey: kIsWeb
              ? 'BEiJc0XNBT3YycnP1Rk1_lojF3EKAEQzyiOceq1vWM20OmeoS4bkDShbVSHIuVCuNP6uHDHYhpaFbNayxv24Iws'
              : null,
        );
      }

      // 4. Save Token to Database
      if (_fcmToken != null) {
        await _saveTokenToDatabase(_fcmToken!);
      }

      // 5. Listen for token refreshes
      await _tokenRefreshSubscription?.cancel();
      _tokenRefreshSubscription =
          FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        _saveTokenToDatabase(newToken);
      });

      // 6. Listen for Foreground Messages
      await _foregroundMessageSubscription?.cancel();
      _foregroundMessageSubscription =
          FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        if (kDebugMode) {
          debugPrint('🔔 Foreground notification received');
        }

        final readConversationId = conversationReadSignalId(message.data);
        if (readConversationId != null) {
          // Señal silenciosa: se borra la notificación y nada más; la bandeja
          // ya se entera del leído por su canal en vivo.
          unawaited(() async {
            if (await readSignalCoversAlerts(message.data)) {
              await dismissConversationNotifications(readConversationId);
            }
          }());
          return;
        }
        unawaited(rememberAlertedMessageSequence(message.data));

        // Handle both notification+data and data-only messages
        final hasNotification = message.notification != null;
        final hasData = message.data.isNotEmpty;

        if (hasData || hasNotification) {
          final category = categoryForMessage(message);

          // Notify in-app listeners (Snackbar)
          _messageStreamController.add(message);

          if (!hasForegroundPresentationOwner &&
              notificationsEnabledFor(category) &&
              shouldPresentForegroundMessage(message)) {
            // Play sound and vibrate
            playNotificationSound(category: category);
            _triggerVibration();

            handleIncomingMessage(message);
          }
        }
      });

      // 7. Handle notification tap when app is in background (not terminated)
      await _openedAppSubscription?.cancel();
      _openedAppSubscription =
          FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        if (kDebugMode) debugPrint('🔔 Background notification opened');
        _handleNotificationTap(message);
      });

      // 8. Handle notification tap when app was terminated (cold start)
      FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null) {
          if (kDebugMode) debugPrint('🔔 Initial notification opened');
          // Delay slightly to ensure app is ready
          Future.delayed(const Duration(milliseconds: 500), () {
            _handleNotificationTap(message);
          });
        }
      });
    } else {
      debugPrint('User declined or has not accepted permission');
    }
  }

  void _handleLocalNotificationResponse(NotificationResponse response) {
    final route = response.payload?.trim();
    if (route == null || route.isEmpty || !route.startsWith('/')) return;
    _deliverNotificationTap(route);
  }

  Future<void> _consumeLocalNotificationLaunch() async {
    try {
      final details =
          await _localNotifications.getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp == true && response != null) {
        _handleLocalNotificationResponse(response);
      }
    } catch (error) {
      debugPrint('ℹ️ Notification launch details unavailable: $error');
    }
  }

  /// A tap waits here until a workspace takes it.
  ///
  /// El stream es broadcast: un toque que abre la app en frío llegaba antes de
  /// que el espacio de trabajo existiera para escucharlo y se perdía.
  String? _pendingTapRoute;

  /// The route of a notification tap that nobody has handled yet.
  String? takePendingNotificationTap() {
    final route = _pendingTapRoute;
    _pendingTapRoute = null;
    return route;
  }

  void _deliverNotificationTap(String route) {
    if (_navigationStreamController.hasListener) {
      _pendingTapRoute = null;
      _navigationStreamController.add(route);
    } else {
      _pendingTapRoute = route;
    }
  }

  /// Handle navigation when user taps a notification
  void _handleNotificationTap(RemoteMessage message) {
    // Prevent duplicate handling of the same notification
    final messageId =
        (message.data['message_id'] ?? message.data['id'] ?? message.messageId)
            ?.toString()
            .trim();
    if (messageId != null &&
        messageId.isNotEmpty &&
        messageId == _lastHandledNotificationId) {
      debugPrint('🔔 Already handled notification $messageId, skipping');
      return;
    }
    if (messageId != null && messageId.isNotEmpty) {
      _lastHandledNotificationId = messageId;
    }

    final route = message.data['route']?.toString();
    if (route != null && route.isNotEmpty) {
      debugPrint('🔔 Navigating to notification route: $route');
      _deliverNotificationTap(_withInboxHint(route, message.data));
      return;
    }

    final conversationId = message.data['conversation_id'];
    if (conversationId != null && conversationId.toString().isNotEmpty) {
      debugPrint('🔔 Navigating to chat: $conversationId');
      // Emit to stream for main.dart to handle navigation
      _deliverNotificationTap(
        _withInboxHint(
          '/chat?conversation=$conversationId',
          message.data,
        ),
      );
    } else {
      // Fallback: just go to chat list
      debugPrint('🔔 No conversation_id, navigating to chat list');
      _deliverNotificationTap('/chat');
    }
  }

  /// Carries the server's word on which inbox the thread belongs to, so a
  /// cold start opens Proveedores for a supplier before the list has loaded.
  String _withInboxHint(String route, Map<String, dynamic> data) {
    final counterparty = data['counterparty_type']?.toString().trim();
    if (counterparty == null || counterparty.isEmpty) return route;
    final uri = Uri.tryParse(route);
    if (uri == null || uri.path != '/chat') return route;
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      'counterparty': counterparty,
    }).toString();
  }

  /// Request web notification permission - MUST be called from user gesture (click/tap)
  Future<bool> requestWebNotificationPermission() async {
    if (!kIsWeb) return false;

    try {
      final firebaseMessaging = FirebaseMessaging.instance;

      NotificationSettings settings = await firebaseMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        debugPrint('✅ Web push permission granted');
        await _setupWebMessaging(firebaseMessaging);
        return true;
      }
    } catch (e) {
      debugPrint('❌ Error requesting web permission: $e');
    }
    return false;
  }

  /// Set up FCM messaging after permission is granted
  Future<void> _setupWebMessaging(FirebaseMessaging firebaseMessaging) async {
    // Get FCM token with VAPID key
    _fcmToken = await firebaseMessaging.getToken(
      vapidKey:
          'BEiJc0XNBT3YycnP1Rk1_lojF3EKAEQzyiOceq1vWM20OmeoS4bkDShbVSHIuVCuNP6uHDHYhpaFbNayxv24Iws',
    );

    debugPrint('🔑 Web FCM Token: $_fcmToken');

    if (_fcmToken != null) {
      await _saveTokenToDatabase(_fcmToken!);
    }

    // Listen for foreground messages
    await _foregroundMessageSubscription?.cancel();
    _foregroundMessageSubscription =
        FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (kDebugMode) debugPrint('🔔 Web foreground notification received');
      _messageStreamController.add(message);
      // The in-app notification overlay will handle display
    });

    // Listen for token refresh
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription =
        firebaseMessaging.onTokenRefresh.listen((newToken) {
      debugPrint('🔄 Web FCM token refreshed');
      _fcmToken = newToken;
      _saveTokenToDatabase(newToken);
    });
  }

  // ignore: unused_element
  Future<void> _initDesktop() async {
    debugPrint('🖥️ Initializing Desktop Notifications...');

    // const initializationSettingsLinux =
    //     LinuxInitializationSettings(defaultActionName: 'Open notification');
    // const initializationSettings = InitializationSettings(
    //   macOS: initializationSettingsMacOS,
    //   linux: initializationSettingsLinux,
    // );
    // await _localNotifications.initialize(initializationSettings);

    // Request Permissions explicitly for macOS
    await _localNotifications
        .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );

    // 2. Listen to Realtime Messages
    if (_supabase.auth.currentUser == null) {
      debugPrint(
          '🔔 Desktop message notifications waiting for authenticated session');
      return;
    }

    unawaited(_setupDesktopMessageRealtime());
  }

  bool get _usesDesktopRealtimeNotifications {
    if (kIsWeb) return false;
    return defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS;
  }

  Future<void> _setupDesktopMessageRealtime({bool force = false}) async {
    if (_desktopMessagesSetupInFlight) return;

    final currentUser = _supabase.auth.currentUser;
    if (currentUser == null) {
      debugPrint(
          '🔔 Desktop message notifications waiting for authenticated session');
      return;
    }

    final tenantService = TenantService();
    final cachedTenantId = tenantService.currentTenantId;
    final tenantId = (cachedTenantId != null && cachedTenantId.isNotEmpty)
        ? cachedTenantId
        : await tenantService.getTenantId();

    if (_supabase.auth.currentUser?.id != currentUser.id) return;

    if (tenantId == null || tenantId.isEmpty) {
      debugPrint('⚠️ Desktop message notifications waiting for tenant context');
      _scheduleDesktopMessageRealtimeReconnect('tenant context unavailable');
      return;
    }

    if (!force &&
        _desktopMessagesChannel != null &&
        _desktopMessagesTenantId == tenantId &&
        _desktopMessagesAuthUserId == currentUser.id) {
      return;
    }

    // Buscar la tienda espera: otra llamada pudo empezar mientras tanto. Al
    // arrancar llegan dos seguidas, las dos pasaban la revisión de arriba y
    // cada una unía su oyente al tema; el primero quedaba puesto para siempre
    // (2026-12-04, tres oyentes en un tema que tiene dos dueños).
    if (_desktopMessagesSetupInFlight) return;
    _desktopMessagesSetupInFlight = true;
    try {
      _desktopMessagesRetryTimer?.cancel();
      _desktopMessagesRetryTimer = null;

      if (_desktopMessagesChannel != null) {
        await _teardownDesktopMessageRealtime(cancelRetry: false);
      }

      if (_supabase.auth.currentUser?.id != currentUser.id) return;

      debugPrint(
          '🔔 Joining the tenant messaging Broadcast topic for desktop notifications...');

      // The database emits a payload-minimal signal per message on the
      // tenant's private Broadcast topic (migration 20260916010000). The row
      // is re-read under RLS before anything is presented, so content never
      // travels through Realtime and a row the user cannot read stays silent.
      late final TenantBroadcastListener listener;
      listener = await TenantBroadcastHub.instance.listen(
        client: _supabase,
        topic: messagingTopic(tenantId),
        onEvent: (payload) {
          if (!identical(listener, _desktopMessagesChannel)) return;
          if (payload['table'] != 'messages' ||
              payload['operation'] != 'insert') {
            return;
          }
          final messageId = payload['message_id']?.toString();
          if (messageId == null || messageId.isEmpty) return;
          unawaited(
            _presentIncomingDesktopMessage(messageId, currentUser.id, tenantId),
          );
        },
        onStatus: (status, error) {
          _handleDesktopMessageRealtimeStatus(listener, status, error);
        },
      );

      if (_supabase.auth.currentUser?.id != currentUser.id) {
        await listener.cancel();
        return;
      }
      _desktopMessagesChannel = listener;
      _desktopMessagesTenantId = tenantId;
      _desktopMessagesAuthUserId = currentUser.id;
    } catch (e) {
      debugPrint('⚠️ Desktop message notification realtime setup failed: $e');
      _scheduleDesktopMessageRealtimeReconnect('setup failed');
    } finally {
      _desktopMessagesSetupInFlight = false;
      final activeUserId = _supabase.auth.currentUser?.id;
      if (activeUserId != null &&
          (_desktopMessagesChannel == null ||
              _desktopMessagesAuthUserId != activeUserId)) {
        unawaited(_setupDesktopMessageRealtime(force: true));
      }
    }
  }

  /// Reads the signalled message under RLS and presents it when it comes
  /// from someone else. A row the current user cannot read returns null and
  /// stays silent, which keeps the postgres_changes semantics.
  Future<void> _presentIncomingDesktopMessage(
    String messageId,
    String expectedUserId,
    String tenantId,
  ) async {
    if (_supabase.auth.currentUser?.id != expectedUserId) return;
    Map<String, dynamic>? newMessage;
    try {
      newMessage = await _supabase
          .from('messages')
          .select(
            'id, conversation_id, sender_id, tenant_id, content, type, '
            'metadata, created_at, message_direction, message_sequence, '
            'conversation:conversations(type, title)',
          )
          .eq('id', messageId)
          .eq('tenant_id', tenantId)
          .maybeSingle();
    } catch (error) {
      debugPrint('⚠️ Desktop message notification read failed: $error');
      return;
    }
    if (newMessage == null) return;
    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null || currentUserId != expectedUserId) return;
    final senderId = newMessage['sender_id']?.toString();
    // Only incoming messages are presented; our own sends stay silent.
    if (senderId == currentUserId) return;
    final conversation = newMessage.remove('conversation');
    final conversationType =
        conversation is Map ? conversation['type']?.toString() : null;
    final conversationTitle =
        conversation is Map ? conversation['title']?.toString() : null;
    // Con clientes y proveedores todo el equipo es Viñabike: lo que escribe
    // un compañero sale de la misma casa y no se anuncia como si llegara
    // (2026-10-08, «genera como una dinámica de grupo»).
    if (conversationType == 'support' &&
        !await _isCustomerSideMessage(newMessage, currentUserId)) {
      return;
    }

    final metadata = newMessage['metadata'];
    final title = incomingMessageNotificationTitle(
      metadata: metadata is Map ? metadata : null,
      conversationTitle: conversationTitle,
    );
    final body = notificationBodyForMessage(newMessage);
    final conversationId = newMessage['conversation_id']?.toString();
    newMessage['sender_name'] = title;
    newMessage['body'] = body;
    if (conversationId != null && conversationId.isNotEmpty) {
      newMessage['route'] = '/chat?conversation=$conversationId';
    }
    final incomingMessage = RemoteMessage(
      notification: RemoteNotification(title: title, body: body),
      data: newMessage,
    );

    // Notify in-app listeners (Desktop)
    _messageStreamController.add(incomingMessage);
    if (kDebugMode) {
      // Sin nombres ni contenido: sólo que el aviso salió.
      debugPrint('🔔 [DesktopMessage] mensaje entrante: aviso entregado');
    }

    if (!hasForegroundPresentationOwner &&
        notificationsEnabledFor(NotificationCategory.message) &&
        shouldPresentForegroundMessage(incomingMessage)) {
      // Lo avisado aquí también lo respeta la reconciliación de leídos.
      await rememberAlertedMessageSequence(newMessage);
      playNotificationSound(category: NotificationCategory.message);
      _triggerVibration();
      showLocalNotification(
        title,
        body,
        notificationId: conversationId?.hashCode,
        category: NotificationCategory.message,
        payload: conversationId == null
            ? null
            : '/chat?conversation=$conversationId',
      );
    }
  }

  /// Whether a support-conversation row was written by the customer or
  /// supplier side, not by someone at Viñabike.
  Future<bool> _isCustomerSideMessage(
    Map<String, dynamic> row,
    String currentUserId,
  ) async {
    final direction = row['message_direction']?.toString();
    if (direction == 'inbound') return true;
    if (direction == 'outbound') return false;
    final senderId = row['sender_id']?.toString();
    if (senderId == null || senderId.isEmpty) return true;
    if (senderId == currentUserId) return false;
    final tenantId = _notificationScopeTenantId;
    if (tenantId == null) return true;
    try {
      final employee = await _employeeDirectory
          .findByUserId(senderId, authorityTenantId: tenantId)
          .timeout(const Duration(seconds: 2));
      return employee == null;
    } catch (_) {
      return true;
    }
  }

  void _handleDesktopMessageRealtimeStatus(
    TenantBroadcastListener listener,
    TenantBroadcastStatus status,
    Object? error,
  ) {
    if (!identical(listener, _desktopMessagesChannel)) return;

    switch (status) {
      case TenantBroadcastStatus.subscribed:
        _desktopMessagesRetryAttempt = 0;
        _desktopMessagesRetryTimer?.cancel();
        _desktopMessagesRetryTimer = null;
        debugPrint(
            '✅ Desktop message notification realtime active for tenant $_desktopMessagesTenantId');
        break;
      // El hub vuelve a unir el tema solo y RealtimeHealth revive el socket.
      // Desarmar y rearmar aquí también competía con ellos por el mismo canal
      // (2026-10-08).
      case TenantBroadcastStatus.degraded:
        debugPrint(
            '⚠️ Desktop message notification realtime issue: ${_describeDesktopRealtimeIssue(error)}');
        break;
      case TenantBroadcastStatus.closed:
        debugPrint('ℹ️ Desktop message notification realtime closed');
        break;
    }
  }

  String _describeDesktopRealtimeIssue(Object? error) {
    if (error == null) return 'socket closed without error details';

    final description = error.toString();
    if (description.contains('RealtimeCloseEvent(code: 1002')) {
      return '$description; websocket protocol close, retrying';
    }
    return description;
  }

  void _scheduleDesktopMessageRealtimeReconnect(String reason) {
    if (!_usesDesktopRealtimeNotifications ||
        _supabase.auth.currentUser == null ||
        (_desktopMessagesRetryTimer?.isActive ?? false)) {
      return;
    }

    const retryDelays = <Duration>[
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 10),
      Duration(seconds: 20),
      Duration(seconds: 30),
    ];
    final nextAttempt = _desktopMessagesRetryAttempt + 1;
    final delayIndex = nextAttempt > retryDelays.length
        ? retryDelays.length - 1
        : nextAttempt - 1;
    final delay = retryDelays[delayIndex];
    _desktopMessagesRetryAttempt = nextAttempt;

    debugPrint(
        '🔁 Desktop message notification realtime reconnect in ${delay.inSeconds}s ($reason)');

    _desktopMessagesRetryTimer = Timer(delay, () {
      _desktopMessagesRetryTimer = null;
      unawaited(_reconnectDesktopMessageRealtime());
    });
  }

  Future<void> _reconnectDesktopMessageRealtime() async {
    if (_supabase.auth.currentUser == null) {
      await _teardownDesktopMessageRealtime();
      return;
    }

    await _teardownDesktopMessageRealtime(cancelRetry: false);
    await _setupDesktopMessageRealtime(force: true);
  }

  Future<void> _teardownDesktopMessageRealtime({
    bool cancelRetry = true,
  }) async {
    if (cancelRetry) {
      _desktopMessagesRetryTimer?.cancel();
      _desktopMessagesRetryTimer = null;
      _desktopMessagesRetryAttempt = 0;
    }

    final channel = _desktopMessagesChannel;
    _desktopMessagesChannel = null;
    _desktopMessagesTenantId = null;
    _desktopMessagesAuthUserId = null;
    if (channel != null) {
      await channel.cancel();
    }
  }

  /// Drops this device's notifications for a conversation that was read —
  /// here or on any other device of the team.
  /// Drops the alerts of chats the team already read.
  ///
  /// La señal de leído es un aviso de FCM sin reintento: si no llega a un
  /// equipo, su notificación quedaba pegada aunque todos hubieran leído el
  /// chat (revisión cruzada, 2026-10-08). Al abrir la app y al volver al
  /// frente, la bandeja recién leída manda el cursor de cada chat leído y aquí
  /// se compara con lo que este equipo avisó, igual que la señal.
  Future<void> dropAlertsForReadConversations(
    Map<String, int> readThroughByConversation,
  ) async {
    if (kIsWeb || readThroughByConversation.isEmpty) return;
    try {
      final active = await _localNotifications.getActiveNotifications();
      if (active.isEmpty) return;
      final byHash = {
        for (final id in readThroughByConversation.keys) id.hashCode: id,
      };
      final targets = <String>{};
      for (final alert in active) {
        final tag = alert.tag;
        if (tag != null && readThroughByConversation.containsKey(tag)) {
          targets.add(tag);
          continue;
        }
        final byId = byHash[alert.id];
        if (byId != null) targets.add(byId);
      }
      for (final conversationId in targets) {
        final covered = await readSignalCoversAlerts({
          'kind': 'conversation_read',
          'read_conversation_id': conversationId,
          'read_through_sequence':
              '${readThroughByConversation[conversationId]}',
        });
        if (covered) await dismissConversationNotifications(conversationId);
      }
    } catch (error) {
      debugPrint('ℹ️ Could not reconcile read chat notifications: $error');
    }
  }

  Future<void> dismissConversationNotifications(String conversationId) async {
    _activeConversations.remove(conversationId);
    if (kIsWeb || !_isInitialized) return;
    try {
      await dismissConversationNotificationsWith(
        _localNotifications,
        conversationId,
      );
    } catch (error) {
      debugPrint('ℹ️ Could not drop chat notification: $error');
    }
  }

  /// Handles an incoming FCM message and decides how to show it
  // Made public to be accessible from top-level background handler
  Future<void> handleIncomingMessage(RemoteMessage message) async {
    final category = categoryForMessage(message);
    if (!notificationsEnabledFor(category)) return;

    final data = message.data;
    final notification = message.notification;

    final isMailNotification = data['type'] == 'mail' ||
        data['notification_type'] == 'mail' ||
        data['route'] == '/mail';

    if (isMailNotification) {
      await showLocalNotification(
        data['title'] ?? notification?.title ?? 'Nuevo correo',
        data['body'] ?? notification?.body ?? 'Correo entrante',
        notificationId: (data['history_id'] ?? data['email_address'] ?? 'mail')
            .toString()
            .hashCode,
        category: NotificationCategory.email,
      );
      return;
    }

    // Data-only messages have no notification field, so don't return early
    // if (notification == null) return;

    // Try to get conversation ID and Sender ID from data
    // Fallback: Use 'general' if missing
    final String conversationId =
        data['conversation_id'] ?? data['chat_id'] ?? 'general';
    final String senderId = data['sender_id'] ?? 'unknown_sender';

    if (kDebugMode) {
      debugPrint('🔔 Presenting a messaging notification');
    }

    try {
      // Determine sender name from data (preferred) or cache or DB
      String? senderName = data['sender_name'] ?? _senderNames[senderId];

      if (senderName == null) {
        // Attempt to fetch if we have a senderId (senderId = auth.users.id)
        if (senderId != 'unknown_sender') {
          try {
            final authorityTenantId = _notificationScopeTenantId;
            final employee = authorityTenantId == null
                ? null
                : await _employeeDirectory
                    .findByUserId(
                      senderId,
                      authorityTenantId: authorityTenantId,
                    )
                    .timeout(const Duration(seconds: 2));
            if (employee != null) {
              senderName = employee.fullName;
              _senderNames[senderId] = senderName;
            }
          } catch (e) {
            // The historical actor-name helper is intentionally not executable
            // by authenticated clients. If an inactive link has left the
            // current directory, retain the generic server-supplied title
            // instead of reopening employee or profile tables.
            debugPrint('Sender name is unavailable (${e.runtimeType})');
          }
        }
        // Final fallback
        senderName ??= data['title'] ?? notification?.title ?? 'Nuevo Mensaje';
      }

      // Get body from data first, then notification
      final String body = data['body'] ?? notification?.body ?? '';

      // Create the Message object for MessagingStyle
      final Person person = Person(
        key: senderId,
        name: senderName,
        // icon: // Could load avatar if needed
      );

      final Message newMessage = Message(
        body,
        DateTime.now(),
        person,
      );

      // Update conversation cache
      if (!_activeConversations.containsKey(conversationId)) {
        _activeConversations[conversationId] = [];
      }
      _activeConversations[conversationId]!.add(newMessage);

      // Limit cache size per conversation (e.g. last 5 messages)
      if (_activeConversations[conversationId]!.length > 5) {
        _activeConversations[conversationId]!.removeAt(0);
      }

      await _showMessagingNotification(
        conversationId: conversationId,
        conversationTitle: data['group_name'], // Null if 1:1
        messages: _activeConversations[conversationId]!,
      );
    } catch (e) {
      debugPrint(
          '⚠️ MessagingStyle failed, falling back to simple notification: $e');
      showLocalNotification(
        data['title'] ?? notification?.title ?? 'New Message',
        data['body'] ?? notification?.body ?? '',
        notificationId: conversationId.hashCode,
        category: NotificationCategory.message,
      );
    }
  }

  NotificationCategory categoryForMessage(RemoteMessage message) {
    final data = message.data;
    final isMailNotification = data['type'] == 'mail' ||
        data['notification_type'] == 'mail' ||
        data['route'] == '/mail';
    if (isMailNotification) return NotificationCategory.email;
    return NotificationCategory.message;
  }

  Future<void> _showMessagingNotification({
    required String conversationId,
    String? conversationTitle,
    required List<Message> messages,
  }) async {
    if (!notificationsEnabledFor(NotificationCategory.message)) return;

    // Generate a consistent ID based on conversationId hash
    // This allows updating the *same* notification slot instead of creating new ones
    final int notificationId = conversationId.hashCode;

    final MessagingStyleInformation styleInfo = MessagingStyleInformation(
      messages.last.person ??
          const Person(
              name:
                  'User'), // Main persona (usually user, but here sender works)
      groupConversation: conversationTitle != null,
      conversationTitle: conversationTitle,
      messages: messages,
    );

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'chat_messages', // Dedicated chat channel
      'Mensajes de chat',
      channelDescription: 'Notificaciones de mensajes de chat',
      importance: Importance.max,
      priority: Priority.high,
      styleInformation: styleInfo,
      groupKey: 'com.vinabike.chat', // Group key for stacking
      tag:
          conversationId, // Same tag = replaces previous notification for this conversation
      setAsGroupSummary: false, // Individual conversation
      onlyAlertOnce: true, // Don't re-alert for updates to same notification
      playSound: false,
      color: const Color(0xFF000000),
    );

    final NotificationDetails details = NotificationDetails(
      android: androidDetails,
      macOS: const DarwinNotificationDetails(presentSound: false),
      linux: const LinuxNotificationDetails(),
      windows: const WindowsNotificationDetails(),
    );

    try {
      await _localNotifications.show(
        notificationId,
        conversationTitle ??
            messages.last.person?.name ??
            'Chat', // Title: Group Name or Sender Name
        messages.last.text, // Body: Last message text
        details,
        payload: conversationId == 'general'
            ? '/chat'
            : '/chat?conversation=$conversationId',
      );
      debugPrint('✅ Messaging notification updated for $conversationId');
    } catch (e) {
      debugPrint('❌ Error showing messaging notification: $e');
    }
  }

  // Legacy method kept for simple alerts or errors
  Future<void> showLocalNotification(
    String title,
    String body, {
    int? notificationId,
    NotificationCategory category = NotificationCategory.general,
    String? payload,
  }) async {
    if (!notificationsEnabledFor(category)) return;
    if (kIsWeb) return;
    try {
      const notificationDetails = NotificationDetails(
        android: AndroidNotificationDetails(
          'default_channel',
          'General Notifications',
          importance: Importance.max,
          priority: Priority.high,
          playSound: false,
        ),
        macOS: DarwinNotificationDetails(presentSound: false),
        linux: LinuxNotificationDetails(),
        windows: WindowsNotificationDetails(),
      );

      await _localNotifications.show(
        notificationId ?? DateTime.now().millisecond,
        title,
        body,
        notificationDetails,
        payload: payload,
      );
    } catch (e) {
      debugPrint('❌ Error: $e');
    }
  }

  /// Cómo se llama este teléfono en sus ajustes («Galaxy S23»): así se elige a
  /// cuál pasarle una tarea. Decirlo también cuenta que esta versión sabe abrirla:
  /// a un teléfono sin nombre no se le manda (`phone_handoff_targets_v2`). Un
  /// computador no lo dice.
  Future<String?> _phoneName() async {
    if (kIsWeb) return null;
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'iPhone';
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final name = await const MethodChannel('com.vinabike.erp/android_update')
          .invokeMethod<String>('getDeviceName');
      final clean = name?.trim() ?? '';
      return clean.isEmpty
          ? 'Android'
          : clean.substring(0, clean.length.clamp(0, 60));
    } on Object catch (error) {
      debugPrint('Sin el nombre del teléfono: $error');
      return 'Android';
    }
  }

  Future<void> _saveTokenToDatabase(String token) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    try {
      await _supabase.from('user_fcm_tokens').upsert({
        'user_id': userId,
        'fcm_token': token,
        // La señal de leído sólo va a apps que la entienden: un navegador
        // no puede recibir un aviso silencioso sin mostrar algo, y la app
        // publicada antes del 2026-10-08 no manda este campo.
        'device_type': fcmDeviceType(),
        'device_name': await _phoneName(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id, fcm_token');

      debugPrint('✅ FCM Token saved to Supabase');
    } catch (e) {
      debugPrint('❌ Error saving FCM token: $e');
    }
  }
}
