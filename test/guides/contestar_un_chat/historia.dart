// «Contestar un chat»: quién espera, qué se le contesta y qué no se promete.
// Las personas, las bicis y los montos son inventados.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation_context_hint.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/utils/unsent_after_greeting.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/whatsapp_service.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../../support/frame_capture.dart';
import '../../support/guide_screens.dart';
import '../../support/silent_realtime.dart';

const folder = 'contestar-un-chat';
const guide = GuideScreens(folder);

/// Una base que sabe del trabajo de Tomás y nada más.
Future<void> prepare() async {
  await prepareFrameCapture();
  SharedPreferences.setMockInitialValues({});
  await initializeDateFormatting('es_CL');
  await Supabase.initialize(
    url: 'http://127.0.0.1:54321',
    publishableKey: 'guia',
    authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(), autoRefreshToken: false),
    realtimeClientOptions: silentRealtimeOptions,
    httpClient: MockClient((request) async => http.Response(
          jsonEncode(switch (request.url.pathSegments.last) {
            'conversation_jobs_v1' when request.body.contains('tomas') => [
                _tomasJob,
              ],
            'whatsapp-template-manager' => {
                'templates': [
                  {
                    'name': WhatsAppService.documentTemplateName,
                    'language': 'es_CL',
                    'status': 'APPROVED',
                  },
                ],
              },
            _ => [],
          }),
          200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        )),
  );
}

const _tomasJob = {
  'job_id': 'job-tomas',
  'job_number': 'PG-00846',
  'is_primary': true,
  'is_open': true,
  'status_id': 'en-curso',
  'status_code': 'EN_CURSO',
  'status_name': 'En Curso',
  'status_color': '#2563EB',
  'stage': 'taller',
  'bike_label': 'Giant Talon 2',
  'bike_count': 1,
  'workflow_kind': 'quotation',
  'quotation_status': 'approved',
  'job_total': 38000,
  'total': 38000,
  'paid': 0,
  'balance': 38000,
  'approval_id': 'si-tomas',
  'approval_scope': 'quote',
  'approval_channel': 'whatsapp_button',
  'approved_total': 38000,
  'approved_at': '2026-12-28T15:10:00Z',
  'customer_name': 'Tomás Vera',
};

/// Hace tanto, sin salirse de hoy: el chat separa «Hoy» de «Ayer».
DateTime today(Duration ago) {
  final now = shopTime(DateTime.now());
  final at = now.subtract(ago);
  return at.day == now.day
      ? at.toUtc()
      : shopClockToUtc(now.year, now.month, now.day);
}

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

/// A esa hora, o un rato más si la prueba corre después.
DateTime todayAt(int hour, int minute) {
  final now = shopTime(DateTime.now());
  final usual = shopClockToUtc(now.year, now.month, now.day, hour, minute);
  final soon = laterToday(const Duration(minutes: 45));
  return usual.isAfter(soon) ? usual : soon;
}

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
  });

  final String id;
  final String name;
  final String channel;
  final int unread;
  final ConversationContextHint? hint;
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
        counterpartyType: 'customer',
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

/// La bandeja de la guía, de lo último a lo más viejo.
List<Talk> talks() => [
      Talk(
        'ignacia',
        'Ignacia Lobos',
        unread: 2,
        lines: [
          said('Hola! Se me pinchó la rueda de atrás, es aro 29',
              today(const Duration(minutes: 11))),
          said('Cuánto sale cambiar la cámara?',
              today(const Duration(minutes: 10))),
        ],
      ),
      Talk(
        'tomas',
        'Tomás Vera',
        unread: 1,
        hint: const ConversationContextHint(
          customerId: 'cliente-tomas',
          customerName: 'Tomás Vera',
          jobId: 'job-tomas',
          jobNumber: 'PG-00846',
          jobStatus: 'En Curso',
          jobStatusColor: '#2563EB',
          bikeName: 'Giant Talon 2',
        ),
        lines: [
          answered('Hola Tomás! Ya está aprobado, empezamos con los frenos.',
              daysAgo(1, 16, 20)),
          said('Dale, gracias', daysAgo(1, 16, 24)),
          said('Hola, está lista mi bici?', today(const Duration(minutes: 24))),
        ],
      ),
      Talk(
        'florencia',
        'Florencia Duarte',
        unread: 1,
        lines: [
          said('Hola! Tienen pastillas de freno? Me sirven para la mía?',
              today(const Duration(minutes: 41))),
        ],
      ),
      Talk(
        'emilia',
        'Emilia Sáez',
        lines: [
          said('Puedo dejarla pagada por transferencia?',
              today(const Duration(minutes: 58))),
        ],
      ),
      Talk(
        'lucas',
        'Lucas Oyarce',
        channel: 'instagram',
        lines: [said('Ya, muchas gracias!', daysAgo(1, 18, 5))],
      ),
    ];

const arrived = 'Llegó el cassette de 9! Sale \$24.000. Te lo guardo?';
const greeting = 'Hola Benjamín, hablas con Simona de Viñabike. Te escribo por '
    'el servicio de tu bicicleta.';

/// Escribió hace tres días, y hoy hay algo que contarle. [greeted]: ya le llegó
/// el saludo, y contestó.
Talk benjamin({bool greeted = false}) => Talk(
      'benjamin',
      'Benjamín Tapia',
      unread: greeted ? 1 : 0,
      lines: [
        said('Hola, buscaba un cassette de 9 para mi bici', daysAgo(3, 12, 10)),
        answered('Hola Benjamín! Ahora no hay. Te avisamos cuando llegue.',
            daysAgo(3, 12, 18)),
        if (greeted) ...[
          answered(greeting, today(const Duration(minutes: 14)),
              unsent: arrived),
          said('Hola! Sí, dime', today(const Duration(minutes: 1))),
        ],
      ],
    );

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
