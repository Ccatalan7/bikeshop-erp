import 'dart:async';

import 'package:vinabike_erp/modules/bikeshop/services/chat_after_hours_service.dart';

/// Answers like `chat_after_hours_overview_v2`, `chat_after_hours_set_mode_v1`
/// and `chat_cover_set_mode_v1` (20261223280000) without a database.
/// Every name, number and message is invented.
class FakeChatAfterHoursService implements ChatAfterHoursService {
  FakeChatAfterHoursService({
    this.mode = 'shadow',
    this.coverMode = 'off',
    this.canEdit = true,
    this.openNow = false,
    this.hasHours = true,
    this.opensAt = '2026-12-12T13:30:00Z',
    List<Map<String, dynamic>>? items,
  }) : items = items ?? defaultItems();

  String mode;
  String coverMode;
  final bool canEdit;
  final bool openNow;
  final bool hasHours;
  final String? opensAt;
  final List<Map<String, dynamic>> items;
  final modes = <ChatAfterHoursMode>[];
  final coverModes = <ChatAfterHoursMode>[];
  int loads = 0;

  /// Con qué falla el servidor, si falla.
  Object? loadError;
  Object? modeError;

  /// Retiene el próximo cambio de modo.
  Completer<void>? holdMode;

  static Map<String, dynamic> item(
    String id,
    String state, {
    String channel = 'whatsapp',
    String contact = 'Camila Rojas',
    String? kind,
    String? reply,
    String? reason,
    String? skipReason,
    String? errorCode,
    double? cost = 0.028,
    String at = '2026-12-11T23:08:00Z',
    String? waitingSince,
    bool owes = false,
    List<Object> products = const [],
    List<Map<String, dynamic>> messages = const [],
  }) =>
      {
        'id': id,
        'conversation_id': 'conv-$id',
        'channel': channel,
        'contact': contact,
        'state': state,
        'mode': 'shadow',
        'replay': false,
        if (kind != null) 'kind': kind,
        if (reply != null) 'reply_text': reply,
        if (reason != null) 'reason': reason,
        if (skipReason != null) 'skip_reason': skipReason,
        if (errorCode != null) 'error_code': errorCode,
        if (cost != null) 'cost_usd': cost,
        if (waitingSince != null) ...{
          'while_open': true,
          'waiting_since': waitingSince,
        },
        if (owes) 'owes': true,
        'created_at': at,
        'finished_at': at,
        if (products.isNotEmpty) 'products': products,
        'customer_messages': messages,
      };

  static List<Map<String, dynamic>> defaultItems() => [
        item(
          'hours',
          'drafted',
          kind: 'horario',
          reply: 'Hola Camila, buenas noches. Sí, mañana sábado abrimos de '
              '10:30 a 15:30. Saludos.',
          reason: 'Preguntó si abren mañana. El sábado 12 abren de 10:30 a '
              '15:30.',
          messages: [
            {
              'kind': 'texto',
              'text': 'Hola, ¿mañana abren?',
              'at': '2026-12-11T23:06:00Z',
            },
          ],
        ),
        item(
          'pedals',
          'drafted',
          contact: 'Pedro Soto',
          kind: 'producto',
          at: '2026-12-11T02:07:00Z',
          cost: 0.032,
          reply: 'Hola Pedro, buenas noches. Sí, tenemos pedales de aluminio '
              r'a $12.000. Saludos.',
          reason: 'Buscó «pedales aluminio» en el catálogo.',
          products: [
            {
              'nombre': 'Pedal plataforma aluminio',
              'precio': 12000,
              'hay_stock': true
            },
          ],
          messages: [
            {
              'kind': 'texto',
              'text': '¿Tiene pedales de aluminio?',
              'at': '2026-12-11T02:05:00Z',
            },
          ],
        ),
        item(
          'thanks',
          'skipped',
          channel: 'instagram',
          contact: 'Lucía Fuentes',
          skipReason: 'nada_que_responder',
          reason: 'Sólo agradeció. No había nada que responder.',
          at: '2026-12-09T01:52:00Z',
          cost: 0.026,
          messages: [
            {
              'kind': 'texto',
              'text': 'Muchas gracias',
              'at': '2026-12-09T01:50:00Z',
            },
            {'kind': 'foto', 'at': '2026-12-09T01:51:00Z'},
          ],
        ),
        item(
          'price',
          'skipped',
          contact: 'Tomás Vera',
          kind: 'producto',
          skipReason: 'precio_no_verificado',
          reply: r'Hola Tomás, el cambio sale $9.990. Saludos.',
          reason: 'Preguntó por un cambio trasero.',
          at: '2026-12-08T03:10:00Z',
          messages: [
            {
              'kind': 'texto',
              'text': '¿Cuánto sale un cambio trasero?',
              'at': '2026-12-08T03:09:00Z',
            },
          ],
        ),
      ];

  Map<String, dynamic> _overview() => {
        'mode': mode,
        'cover_mode': coverMode,
        'wait_whatsapp_minutes': 45,
        'wait_instagram_minutes': 15,
        'can_edit': canEdit,
        'enabled': true,
        'quiet_minutes': 2,
        'has_hours': hasHours,
        'open_now': openNow,
        if (!openNow && opensAt != null) 'opens_at': opensAt,
        'month_cost_usd': 1.36,
        'items': items,
      };

  @override
  Future<ChatAfterHoursOverview> load() async {
    loads++;
    final error = loadError;
    if (error != null) throw error;
    return ChatAfterHoursOverview.fromMap(_overview());
  }

  @override
  Future<ChatAfterHoursOverview> setMode(ChatAfterHoursMode next) async {
    await holdMode?.future;
    final error = modeError;
    if (error != null) throw error;
    modes.add(next);
    mode = next.code;
    return ChatAfterHoursOverview.fromMap(_overview());
  }

  @override
  Future<ChatAfterHoursOverview> setCoverMode(ChatAfterHoursMode next) async {
    await holdMode?.future;
    final error = modeError;
    if (error != null) throw error;
    coverModes.add(next);
    coverMode = next.code;
    return ChatAfterHoursOverview.fromMap(_overview());
  }

  /// Un chat de día: esperó, Claude contestó una parte y el resto quedó en Hoy.
  static Map<String, dynamic> daytime() => item(
        'day',
        'drafted',
        channel: 'instagram',
        contact: 'Rocío Paz',
        kind: 'bicicleta',
        at: '2026-12-11T15:47:00Z',
        waitingSince: '2026-12-11T15:00:00Z',
        owes: true,
        reply: 'Hola, buenas tardes. Su bicicleta está en reparación.',
        reason: 'Preguntó cómo va su bicicleta.',
        messages: [
          {
            'kind': 'texto',
            'text': '¿Cómo va mi bici?',
            'at': '2026-12-11T15:00:00Z',
          },
        ],
      );
}
