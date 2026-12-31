import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_reference.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/team_cards.dart';
import 'package:vinabike_erp/modules/messaging/services/team_chats.dart';
import 'package:vinabike_erp/modules/messaging/services/team_desk.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_window.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// El equipo de las pruebas: Aurora escribe desde fuera, Benito está en el
/// taller y Camila ya salió. Todo inventado.
class TeamStage {
  TeamStage({
    this.me = 'aurora',
    this.on = true,
    this.away = false,
    this.messages = const [],
    this.sent = const [],
    this.questions = const [],
    this.needs = const [],
    this.rows = const {},
    this.people = _team,
  }) {
    TeamPeople.shared = TeamPeople(me: () => me, read: () async => _people());
    TeamChats.shared = TeamChats(call: _call);
    TeamDesk.shared =
        TeamDesk(read: () async => {'away': away}, onPhone: () => !desk);
    TeamCards.shared = TeamCards(
      read: (references) async {
        askedCards.addAll(references.map((one) => one['id'] as String));
        return [
          for (final one in references)
            if (_cards[one['id']] case final card?) {...one, ...card}
        ];
      },
      search: (query, open, before) async {
        searches.add((query, before));
        return [
          for (final (kind, id, label, title, sub) in _options)
            if ('$label $sub ${_cards[id]?['title']}'
                .toLowerCase()
                .contains(query.toLowerCase()))
              AIAssistantReferenceOption(
                reference:
                    AIAssistantReference(kind: kind, id: id, label: label),
                title: title,
                subtitle: sub,
                group: query.isEmpty
                    ? AIAssistantReferenceGroup.recent
                    : AIAssistantReferenceGroup.match,
              )
        ];
      },
    );
    chats = StageChats(this);
  }

  final String me;
  final bool on;
  bool away;

  /// Puede pedir que suene con el taller cerrado, y a cuántos les salió.
  bool ringNow = false;
  int told = 1;

  /// La prueba corre como computador.
  bool desk = true;
  List<Message> messages;
  List<Map<String, dynamic>> sent;
  List<Map<String, dynamic>> questions;
  List<Map<String, dynamic>> needs;

  /// Lo que se buscó para citar, y las tarjetas que se pidieron.
  final List<(String, String)> searches = [];
  final List<String> askedCards = [];

  static const crown = '5c5c0000-0000-4000-8000-000000000001';
  static const trek = '5c5c0000-0000-4000-8000-000000000002';
  static const tube = '5c5c0000-0000-4000-8000-000000000003';

  static const _options = [
    (
      AIAssistantReferenceKind.salesInvoice,
      '5c5c0000-0000-4000-8000-000000000004',
      'Factura 90412',
      '90412',
      'Elena',
    ),
    (
      AIAssistantReferenceKind.workshopJob,
      crown,
      'Trabajo PG-90001',
      'PG-90001',
      'Elena · Crown'
    ),
    (
      AIAssistantReferenceKind.workshopJob,
      trek,
      'Trabajo PG-90002',
      'PG-90002',
      'Marta · Trek'
    ),
  ];

  static const _cards = <String, Map<String, dynamic>>{
    crown: {
      'title': 'Crown verde',
      'sub': 'Elena · En curso',
      'number': 'PG-90001',
    },
    trek: {'title': 'Trek roja', 'sub': 'Marta · Por comenzar'},
  };

  /// Lo que la lista dice de cada persona, por su id.
  Map<String, Map<String, dynamic>> rows;
  List<Map<String, dynamic>> people;
  late final StageChats chats;

  /// Lo que se le pidió a la base.
  final List<(String, Map<String, dynamic>)> calls = [];

  static const _team = [
    {
      'user_id': 'aurora',
      'name': 'Aurora',
      'rings': 'now',
      'phone': "Aurora's S23 Ultra",
    },
    {
      'user_id': 'benito',
      'name': 'Benito',
      'here': true,
      'rings': 'now',
      'phone': 'iPhone',
    },
    {
      'user_id': 'camila',
      'name': 'Camila',
      'out': true,
      'rings': 'opening',
      'phone': 'Honor',
    },
  ];

  Map<String, dynamic> _people() => {
        'open': true,
        'chat': on,
        'people': [
          for (final one in people)
            {...one, if (one['user_id'] == me) 'me': true}
        ],
      };

  /// La lista del equipo no llega.
  Object? lost;

  Future<Object?> _call(String name, Map<String, dynamic> params) async {
    calls.add((name, params));
    if (lost case final error? when name == 'team_inbox_v1') throw error;
    return switch (name) {
      'team_chat_v1' => {
          'mode': 'on',
          if (ringNow) 'ring_now': true,
          'sent': sent,
          'questions': questions,
          'needs': needs,
        },
      'team_inbox_v1' => {
          ..._people(),
          'mode': 'on',
          'people': [
            for (final one in people)
              {
                ...one,
                if (one['user_id'] == me) 'me': true,
                ...?rows[one['user_id']],
              }
          ],
        },
      'team_ring_now_v1' => {'told': told},
      _ => {'mode': 'on'},
    };
  }

  /// La base cambió: se vuelve a leer.
  Future<void> changed(WidgetTester tester) async {
    await TeamChats.shared.lookAtChat('chat');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// Otros chats de la lista: un grupo, uno con un cliente.
  List<Conversation> others = [];

  Conversation get conversation => Conversation(
        id: 'chat',
        type: 'internal',
        channel: 'internal',
        title: me == 'aurora' ? 'Benito Inventado' : 'Aurora Inventada',
        status: 'active',
        updatedAt: DateTime.now(),
        participantIds: const ['aurora', 'benito'],
      );

  Widget app(Widget home, {Brightness brightness = Brightness.light}) =>
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<ChatProvider>.value(value: chats),
          ChangeNotifierProvider(create: (_) => RightToolbarService()),
          ChangeNotifierProvider(
              create: (_) =>
                  PurchaseService(DatabaseService(), TenantService())),
          ChangeNotifierProvider(create: (_) => AppearanceService()),
          ChangeNotifierProvider(create: (_) => InventoryService()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.resolve(
              preset: AppearancePresets.pacific, brightness: brightness),
          home: Scaffold(body: SafeArea(child: home)),
        ),
      );

  Future<void> pumpChat(
    WidgetTester tester, {
    Size size = const Size(394, 800),
    Brightness brightness = Brightness.light,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    desk = size.width >= 600;
    await TeamPeople.shared.refresh();
    await tester.pumpWidget(app(
      ChatWindow(
        compact: size.width < 600,
        conversation: conversation,
        headerLeading: size.width < 600
            ? IconButton(
                onPressed: () {}, icon: const Icon(Icons.arrow_back_rounded))
            : null,
      ),
      brightness: brightness,
    ));
    // El chat mantiene un indicador vivo: el árbol nunca asienta.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  static void reset() {
    TeamPeople.shared = TeamPeople();
    TeamChats.shared = TeamChats();
    TeamDesk.shared = TeamDesk();
    TeamCards.shared = TeamCards();
  }
}

/// Un mensaje inventado de [from], hace [ago].
Message stageMessage(
  String id,
  String from,
  String text, {
  required TeamStage stage,
  Duration ago = Duration.zero,
  String type = 'text',
  Map<String, dynamic> metadata = const {},
}) =>
    Message(
      id: id,
      conversationId: 'chat',
      senderId: from,
      content: text,
      type: type,
      metadata: metadata,
      createdAt: DateTime.now().subtract(ago),
      isMe: from == stage.me,
    );

class StageChats extends ChatProvider {
  StageChats(this.stage);

  final TeamStage stage;

  /// Lo enviado: el texto y su metadata.
  final List<(String, Map<String, dynamic>)> sentMessages = [];

  /// El mensaje no sale.
  Object? lost;

  /// Cuánto demora en salir.
  Completer<void>? sending;

  /// Si el chat quedó a la vista: es lo que marca leído.
  bool? visible;

  /// A quiénes se les abrió un chat nuevo.
  final List<String> created = [];
  String? _active;

  @override
  List<Conversation> get conversations => [stage.conversation, ...stage.others];

  @override
  String? get activeConversationId => _active;

  @override
  void setActiveConversation(String conversationId) => _active = conversationId;

  @override
  void clearActiveConversation({String? conversationId, bool notify = true}) =>
      _active = null;

  @override
  Future<void> createInternalChat(String otherUserId) async {
    created.add(otherUserId);
    stage.others.add(Conversation(
      id: 'nuevo',
      type: 'internal',
      channel: 'internal',
      status: 'active',
      updatedAt: DateTime.now(),
      participantIds: [stage.me, otherUserId],
    ));
    _active = 'nuevo';
    notifyListeners();
  }

  @override
  Future<bool> ensureConversationListed(String conversationId) async => true;

  @override
  Future<void> refreshConversationContextHints() async {}

  @override
  Future<void> loadConversations({
    String? type,
    bool refreshContextHints = true,
  }) async {}

  @override
  List<Message> messagesForConversation(String id) => stage.messages;

  @override
  bool isConversationLoading(String id) => false;

  @override
  void updateConversationView({
    required Object owner,
    required String conversationId,
    required bool visible,
  }) =>
      this.visible = visible;

  @override
  Future<void> sendMessage(
    String content, {
    String type = 'text',
    Map<String, dynamic>? metadata,
    String? conversationId,
    String? threadRootMessageId,
  }) async {
    await sending?.future;
    if (lost case final error?) throw error;
    sentMessages.add((content, metadata ?? const {}));
  }
}
