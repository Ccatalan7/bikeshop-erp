// Los chats inventados que muestran las guías, sin servidor: qué se ha dicho y a
// qué hora, contado desde ahora.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation_context_hint.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/utils/unsent_after_greeting.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

/// Hace tanto, sin salirse de hoy: el chat separa «Hoy» de «Ayer».
DateTime today(Duration ago) {
  final now = shopTime(DateTime.now());
  final at = now.subtract(ago);
  return at.day == now.day
      ? at.toUtc()
      : shopClockToUtc(now.year, now.month, now.day);
}

DateTime hoursAgo(int hours) => today(Duration(hours: hours));

DateTime daysAgo(int days, int hour, int minute) {
  final day = shopTime(DateTime.now()).subtract(Duration(days: days));
  return shopClockToUtc(day.year, day.month, day.day, hour, minute);
}

/// Un rato después, también de hoy.
DateTime laterToday(Duration time) {
  final now = shopTime(DateTime.now());
  final at = now.add(time);
  return at.day == now.day
      ? at.toUtc()
      : shopClockToUtc(now.year, now.month, now.day, 23, 59);
}

/// A esa hora, o una hora más si la prueba corre después. Con 45 minutos justos,
/// desde las 16:45 «Hoy» daba a la persona por llegada y la prueba fallaba según
/// la hora (2026-12-30).
DateTime todayAt(int hour, int minute) {
  final now = shopTime(DateTime.now());
  final usual = shopClockToUtc(now.year, now.month, now.day, hour, minute);
  final soon = laterToday(const Duration(hours: 1));
  return usual.isAfter(soon) ? usual : soon;
}

/// Ayer a esa hora, o más tarde si ya pasaron 22: WhatsApp deja contestar 24, y
/// con menos de una el plazo se dice en minutos.
DateTime yesterdayAt(int hour, int minute) {
  final usual = daysAgo(1, hour, minute);
  final open = DateTime.now().toUtc().subtract(const Duration(hours: 22));
  return usual.isAfter(open) ? usual : open;
}

/// Muy tarde no queda un «más rato, hoy» ni un «ayer» de hace menos de un día.
bool get tooLateForToday => shopTime(DateTime.now()).hour >= 21;

/// [unsent]: lo que se quería decir y viajó con un saludo.
typedef Line = ({bool ours, String text, DateTime at, String? unsent});

Line said(String text, DateTime at) =>
    (ours: false, text: text, at: at, unsent: null);
Line answered(String text, DateTime at, {String? unsent}) =>
    (ours: true, text: text, at: at, unsent: unsent);

/// Un chat y lo que se ha dicho en él.
class Talk {
  Talk(
    this.id,
    this.name, {
    required this.lines,
    this.channel = 'whatsapp',
    this.unread = 0,
    this.hint,
    this.isSupplier = false,
  });

  final String id;
  final String name;
  final String channel;
  final int unread;
  final ConversationContextHint? hint;

  /// Es de un proveedor, no de un cliente.
  final bool isSupplier;
  final List<Line> lines;

  List<Message> get messages => [
        for (final (index, line) in lines.indexed)
          Message(
            id: '$id-$index',
            conversationId: id,
            senderId: line.ours ? 'staff-meson' : null,
            content: line.text,
            type: 'text',
            isMe: line.ours,
            messageSequence: index,
            metadata: {
              'message_direction': line.ours ? 'outbound' : 'inbound',
              'external_provider': channel,
              if (line.ours) 'external_status': 'read',
              if (line.unsent case final unsent?) ...{
                'template_name': 'seguimiento_servicio_bicicleta',
                unsentTextKey: unsent,
              },
            },
            createdAt: line.at,
          ),
      ];

  Conversation get conversation => Conversation(
        id: id,
        type: 'support',
        channel: channel,
        counterpartyType: isSupplier ? 'supplier' : 'customer',
        creatorName: name,
        updatedAt: lines.last.at,
        lastMessageAt: lines.last.at,
        lastMessageContent: lines.last.text,
        lastMessageType: 'text',
        lastMessageIsMine: lines.last.ours,
        lastMessageDirection: lines.last.ours ? 'outbound' : 'inbound',
        lastMessageExternalStatus: lines.last.ours ? 'read' : null,
        unreadCount: unread,
        participantIds: const [],
        contextHint: hint,
      );
}

/// Los chats de la guía, sin servidor.
class Chats extends ChatProvider {
  Chats(this.talks);

  final List<Talk> talks;

  @override
  List<Conversation> get conversations =>
      [for (final talk in talks) talk.conversation];

  @override
  int get totalUnreadCount =>
      talks.fold(0, (total, talk) => total + talk.unread);

  @override
  List<Message> messagesForConversation(String conversationId) => [
        for (final talk in talks)
          if (talk.id == conversationId) ...talk.messages,
      ];

  @override
  bool isTenantStaffUser(String userId) => userId.startsWith('staff-');

  @override
  Future<void> refreshConversationContextHints() async {}

  @override
  Future<bool> ensureConversationListed(String conversationId) async => true;

  @override
  void setActiveConversation(String conversationId) {}

  @override
  void clearActiveConversation({String? conversationId, bool notify = true}) {}

  @override
  void updateConversationView({
    required Object owner,
    required String conversationId,
    required bool visible,
  }) {}
}

class Customers extends CustomerService {
  Customers() : super(DatabaseService(), TenantService());

  @override
  Future<List<Customer>> searchCustomers(String term,
          {bool activeOnly = false, int limit = 50, int offset = 0}) async =>
      const [];
}

List<InheritedProvider<Object?>> chatProviders(Chats chats) => [
      ChangeNotifierProvider<ChatProvider>.value(value: chats),
      ChangeNotifierProvider<CustomerService>(create: (_) => Customers()),
    ];

/// El chat tiene un reloj andando: nunca se queda quieto.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

final composer = find.byKey(const ValueKey<String>('chat-message-composer'));
