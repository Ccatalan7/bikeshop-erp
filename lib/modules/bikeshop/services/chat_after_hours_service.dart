import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import 'chat_review_service.dart'
    show ChatReviewFailure, ChatReviewService, chatReviewClock;

/// Cómo responde Claude lo que nadie contestó: lo que llega con el taller
/// cerrado (`company_settings.chat_after_hours_mode`, 20261211234457) y lo que
/// espera con el taller abierto (`chat_cover_mode`, 20261223280000).
enum ChatAfterHoursMode {
  /// No prepara nada.
  off('off', 'Apagado'),

  /// Prepara la respuesta y la guarda, sin mandarla.
  shadow('shadow', 'Sólo propone'),

  /// La manda por el mismo chat.
  on('on', 'Responde');

  const ChatAfterHoursMode(this.code, this.label);

  final String code;
  final String label;

  static ChatAfterHoursMode fromCode(Object? code) => values.firstWhere(
        (mode) => mode.code == code,
        orElse: () => ChatAfterHoursMode.off,
      );
}

enum ChatAfterHoursChannel {
  whatsapp('whatsapp', 'WhatsApp'),
  instagram('instagram', 'Instagram');

  const ChatAfterHoursChannel(this.code, this.label);

  final String code;
  final String label;

  static ChatAfterHoursChannel fromCode(Object? code) => values.firstWhere(
        (channel) => channel.code == code,
        orElse: () => ChatAfterHoursChannel.whatsapp,
      );
}

enum ChatAfterHoursState {
  /// Claude la está escribiendo.
  dispatched('dispatched'),

  /// Va camino a Instagram.
  sending('sending'),

  /// En sombra: lo que habría mandado.
  drafted('drafted'),
  sent('sent'),
  skipped('skipped'),
  failed('failed');

  const ChatAfterHoursState(this.code);

  final String code;

  static ChatAfterHoursState fromCode(Object? code) => values.firstWhere(
        (state) => state.code == code,
        orElse: () => ChatAfterHoursState.dispatched,
      );
}

/// Un mensaje del cliente que Claude leyó para responder.
class ChatAfterHoursMessage {
  const ChatAfterHoursMessage({required this.kind, this.text, this.at});

  /// «texto», «foto», «archivo», «audio»…
  final String kind;
  final String? text;
  final DateTime? at;

  /// Lo que se muestra: el texto, o qué mandó si no es texto.
  String get display {
    final body = text?.trim() ?? '';
    if (body.isNotEmpty) return body;
    return switch (kind) {
      'foto' => 'Foto',
      'archivo' => 'Archivo',
      'audio' => 'Audio',
      'video' => 'Video',
      'sticker' => 'Sticker',
      'location' => 'Ubicación',
      'texto' => '',
      _ => kind.isEmpty ? '' : kind[0].toUpperCase() + kind.substring(1),
    };
  }

  /// No es texto: va con su ícono.
  bool get isMedia => (text?.trim() ?? '').isEmpty && kind != 'texto';

  static ChatAfterHoursMessage? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final message = ChatAfterHoursMessage(
      kind: _text(raw['kind']) ?? 'texto',
      text: _text(raw['text']),
      at: _instant(raw['at']),
    );
    return message.display.isEmpty ? null : message;
  }
}

/// Un producto del catálogo que nombró la respuesta, con el precio y el stock
/// que leyó Claude al buscarlo.
class ChatAfterHoursProduct {
  const ChatAfterHoursProduct({required this.name, this.price, this.inStock});

  final String name;
  final double? price;
  final bool? inStock;

  /// Un nombre suelto (la base antes del 2026-12-12) o `{nombre, precio,
  /// hay_stock}`.
  static ChatAfterHoursProduct? fromRaw(Object? raw) {
    if (raw is Map) {
      final name = _text(raw['nombre']);
      if (name == null) return null;
      final stock = raw['hay_stock'];
      return ChatAfterHoursProduct(
        name: name,
        price: _number(raw['precio']),
        inStock: stock is bool ? stock : null,
      );
    }
    final name = _text(raw);
    return name == null ? null : ChatAfterHoursProduct(name: name);
  }
}

/// Lo que hizo Claude con una conversación en un cierre del taller.
class ChatAfterHoursReply {
  const ChatAfterHoursReply({
    required this.id,
    required this.conversationId,
    required this.channel,
    required this.state,
    required this.createdAt,
    this.contact,
    this.skipReason,
    this.kind,
    this.replyText,
    this.reason,
    this.errorCode,
    this.costUsd,
    this.finishedAt,
    this.sentAt,
    this.opensAt,
    this.whileOpen = false,
    this.waitingSince,
    this.owes = false,
    this.products = const [],
    this.customerMessages = const [],
  });

  final String id;
  final String conversationId;
  final ChatAfterHoursChannel channel;
  final ChatAfterHoursState state;
  final DateTime createdAt;

  /// El nombre de la ficha del cliente, o el de su perfil.
  final String? contact;
  final String? skipReason;

  /// horario, direccion, producto, servicio, bicicleta, persona, saludo o
  /// no_responder.
  final String? kind;
  final String? replyText;

  /// Por qué respondió así, o por qué no respondió.
  final String? reason;
  final String? errorCode;
  final double? costUsd;
  final DateTime? finishedAt;
  final DateTime? sentAt;
  final DateTime? opensAt;

  /// El taller estaba abierto y nadie había contestado.
  final bool whileOpen;
  final DateTime? waitingSince;

  /// Quedó algo para una persona: sigue en «Hoy».
  final bool owes;

  /// Los productos del catálogo que nombró la respuesta.
  final List<ChatAfterHoursProduct> products;
  final List<ChatAfterHoursMessage> customerMessages;

  static ChatAfterHoursReply? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = _text(map['id']);
    final conversationId = _text(map['conversation_id']);
    final createdAt = _instant(map['created_at']);
    if (id == null || conversationId == null || createdAt == null) {
      return null;
    }
    return ChatAfterHoursReply(
      id: id,
      conversationId: conversationId,
      channel: ChatAfterHoursChannel.fromCode(map['channel']),
      state: ChatAfterHoursState.fromCode(map['state']),
      createdAt: createdAt,
      contact: _text(map['contact']),
      skipReason: _text(map['skip_reason']),
      kind: _text(map['kind']),
      replyText: _text(map['reply_text']),
      reason: _text(map['reason']),
      errorCode: _text(map['error_code']),
      costUsd: _number(map['cost_usd']),
      finishedAt: _instant(map['finished_at']),
      sentAt: _instant(map['sent_at']),
      opensAt: _instant(map['opens_at']),
      whileOpen: map['while_open'] == true,
      waitingSince: _instant(map['waiting_since']),
      owes: map['owes'] == true,
      products: [
        for (final raw in (map['products'] as List? ?? const []))
          if (ChatAfterHoursProduct.fromRaw(raw) case final product?) product,
      ],
      customerMessages: [
        for (final message in (map['customer_messages'] as List? ?? const []))
          if (ChatAfterHoursMessage.fromMap(message) case final parsed?) parsed,
      ],
    );
  }

  /// Claude escribió una respuesta que pasó los controles: la mandó, o la
  /// habría mandado.
  bool get answered =>
      state == ChatAfterHoursState.drafted || state == ChatAfterHoursState.sent;

  /// No respondió: no hacía falta, alguien del equipo contestó, o falló.
  bool get unanswered =>
      state == ChatAfterHoursState.skipped ||
      state == ChatAfterHoursState.failed;

  /// Escribió algo, pero un control de la base lo detuvo (un proveedor, un
  /// precio o una hora que no están en el ERP, un enlace ajeno).
  bool get blocked =>
      state == ChatAfterHoursState.skipped &&
      replyText != null &&
      const {
        'nombra_proveedor',
        'enlace_no_permitido',
        'precio_no_verificado',
        'hora_no_verificada',
        'estado_no_verificado',
        'respuesta_invalida',
      }.contains(skipReason);

  /// El texto de Claude que se muestra: el que salió, el que habría salido o
  /// el que se detuvo.
  String? get shownReply => answered || blocked ? replyText : null;

  /// «Esperó 47 min», si el taller estaba abierto.
  String? get waitedLabel {
    final since = waitingSince;
    if (!whileOpen || since == null) return null;
    final minutes = at.difference(since).inMinutes;
    if (minutes < 1) return null;
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return hours == 0
        ? 'Esperó $minutes min'
        : 'Esperó $hours h${rest == 0 ? '' : ' $rest min'}';
  }

  /// Cuándo terminó: lo que muestra la lista.
  DateTime get at => sentAt ?? finishedAt ?? createdAt;

  /// «Habría respondido», «Respondió», «No hacía falta», «Para el equipo»…
  String get stateLabel => switch (state) {
        ChatAfterHoursState.drafted => 'Habría respondido',
        ChatAfterHoursState.sent => 'Respondió',
        ChatAfterHoursState.dispatched => 'Escribiendo',
        ChatAfterHoursState.sending => 'Enviando',
        ChatAfterHoursState.failed =>
          'No respondió · ${ChatReviewFailure(code: errorCode ?? '', since: createdAt).cause}',
        ChatAfterHoursState.skipped => blocked
            ? 'Detenida · ${_skipLabel(skipReason)}'
            : _skipLabel(skipReason),
      };

  /// Sobre el texto de Claude.
  String get replyCaption => switch (state) {
        ChatAfterHoursState.sent => 'Claude · respondió',
        ChatAfterHoursState.skipped => 'Claude · no salió',
        _ => 'Claude · habría respondido',
      };

  /// La etiqueta de lo que preguntaban, si respondió.
  String? get kindLabel => switch (kind) {
        'horario' => 'Horario',
        'direccion' => 'Dirección',
        'producto' => 'Producto',
        'servicio' => 'Servicio',
        'bicicleta' => 'Su bicicleta',
        'persona' => 'Para el equipo',
        'saludo' => 'Saludo',
        _ => null,
      };

  /// «20:08».
  String get clock => chatReviewClock(at);
}

String _skipLabel(String? code) => switch (code) {
      'respondio_una_persona' => 'Respondió el equipo',
      'nada_que_responder' => 'No hacía falta',
      'para_el_equipo' => 'Para el equipo',
      'abrio' => 'Ya había abierto',
      'cerro' => 'Ya había cerrado',
      'ventana_cerrada' => 'Fuera de las 24 h',
      'sin_horario' => 'Sin horario',
      'nombra_proveedor' => 'Nombraba un proveedor',
      'enlace_no_permitido' => 'Enlace ajeno',
      'precio_no_verificado' => 'Precio fuera del ERP',
      'hora_no_verificada' => 'Hora fuera del horario',
      'estado_no_verificado' => 'Estado fuera del ERP',
      'respuesta_invalida' => 'Respuesta inválida',
      'sin_canal' => 'Sin canal',
      _ => 'Sin respuesta',
    };

class ChatAfterHoursOverview {
  const ChatAfterHoursOverview({
    required this.mode,
    required this.canEdit,
    required this.enabled,
    required this.hasHours,
    required this.openNow,
    required this.monthCostUsd,
    required this.items,
    this.opensAt,
    this.coverMode = ChatAfterHoursMode.off,
    this.quietMinutes = 2,
    this.waitWhatsappMinutes = 45,
    this.waitInstagramMinutes = 15,
  });

  /// Con el taller cerrado.
  final ChatAfterHoursMode mode;

  /// Con el taller abierto, si nadie contesta en esos minutos.
  final ChatAfterHoursMode coverMode;
  final int quietMinutes;
  final int waitWhatsappMinutes;
  final int waitInstagramMinutes;

  /// Quien mira puede cambiar el modo (administración).
  final bool canEdit;

  /// El interruptor general del servidor.
  final bool enabled;

  /// El taller tiene horario en el ERP: sin él, Claude no responde.
  final bool hasHours;
  final bool openNow;

  /// Cuándo abre, si está cerrado.
  final DateTime? opensAt;

  /// Lo que costaron estas respuestas este mes.
  final double monthCostUsd;
  final List<ChatAfterHoursReply> items;

  factory ChatAfterHoursOverview.fromMap(Map<String, dynamic> map) =>
      ChatAfterHoursOverview(
        mode: ChatAfterHoursMode.fromCode(map['mode']),
        canEdit: map['can_edit'] == true,
        enabled: map['enabled'] == true,
        hasHours: map['has_hours'] == true,
        openNow: map['open_now'] == true,
        opensAt: _instant(map['opens_at']),
        coverMode: ChatAfterHoursMode.fromCode(map['cover_mode']),
        quietMinutes: _number(map['quiet_minutes'])?.round() ?? 2,
        waitWhatsappMinutes:
            _number(map['wait_whatsapp_minutes'])?.round() ?? 45,
        waitInstagramMinutes:
            _number(map['wait_instagram_minutes'])?.round() ?? 15,
        monthCostUsd: _number(map['month_cost_usd']) ?? 0,
        items: [
          for (final raw in (map['items'] as List? ?? const []))
            if (ChatAfterHoursReply.fromMap(raw) case final item?) item,
        ],
      );
}

/// Taller › Claude en los chats › Respuestas. Todo pasa por
/// `chat_after_hours_overview_v2`, `chat_after_hours_set_mode_v1` y
/// `chat_cover_set_mode_v1`: la tabla se lee por esas funciones.
class ChatAfterHoursService {
  ChatAfterHoursService({
    SupabaseClient? client,
    Future<String?> Function()? tenantId,
  })  : _client = client,
        _tenantId = tenantId;

  final SupabaseClient? _client;
  final Future<String?> Function()? _tenantId;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<ChatAfterHoursOverview> load() async {
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'chat_after_hours_overview_v2',
      params: {'p_tenant_id': tenantId},
    );
    return ChatAfterHoursOverview.fromMap(_map(data));
  }

  /// Con el taller cerrado.
  Future<ChatAfterHoursOverview> setMode(ChatAfterHoursMode mode) async {
    final tenantId = await _requireTenantId();
    await _supabase.rpc(
      'chat_after_hours_set_mode_v1',
      params: {'p_tenant_id': tenantId, 'p_mode': mode.code},
    );
    return load();
  }

  /// Con el taller abierto.
  Future<ChatAfterHoursOverview> setCoverMode(ChatAfterHoursMode mode) async {
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'chat_cover_set_mode_v1',
      params: {'p_tenant_id': tenantId, 'p_mode': mode.code},
    );
    return ChatAfterHoursOverview.fromMap(_map(data));
  }

  static String describeError(Object error) =>
      ChatReviewService.describeError(error);

  Future<String> _requireTenantId() async {
    final tenantId = await (_tenantId?.call() ?? TenantService().getTenantId());
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No hay una tienda activa en la sesión.');
    }
    return tenantId;
  }
}

const _weekdays = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

/// Cuándo abre, dicho como en la lista: «hoy 15:00», «mañana sábado 10:30»,
/// «lunes 14 10:30».
String chatAfterHoursOpening(DateTime opensAt, {required DateTime now}) {
  final day = DateTime(opensAt.year, opensAt.month, opensAt.day);
  final today = DateTime(now.year, now.month, now.day);
  final clock = chatReviewClock(opensAt);
  final weekday = _weekdays[opensAt.weekday - 1];
  return switch (day.difference(today).inDays) {
    0 => 'hoy $clock',
    1 => 'mañana $weekday $clock',
    _ => '$weekday ${opensAt.day} $clock',
  };
}

/// `US$0,028` para una respuesta: con dos decimales casi todas serían
/// «US$0,03».
String chatAfterHoursReplyUsd(double amount) =>
    'US\$${amount.toStringAsFixed(3).replaceAll('.', ',')}';

Map<String, dynamic> _map(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : const {};

String? _text(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double? _number(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw);
  return null;
}

/// Un instante de la base, en la hora del equipo.
DateTime? _instant(Object? raw) {
  final text = _text(raw);
  if (text == null) return null;
  return DateTime.tryParse(text)?.toLocal();
}
