import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_reply.dart';
import 'package:vinabike_erp/modules/messaging/models/message_reply.dart';
import 'package:vinabike_erp/modules/messaging/services/chat_reply_service.dart';
import 'package:vinabike_erp/shared/services/unsaved_work.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_chat_reply_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Contestar un chat en la barra real, de la fila a mandado, sin salir de «Hoy».
/// Las personas y lo que dicen son inventados, y no sale ningún mensaje.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  const key = 'reply:chat-1';
  const chat = 'chat-1';
  final now = DateTime.now().toUtc();
  String ago(Duration time) => now.subtract(time).toIso8601String();

  // El reproductor nativo no existe en las pruebas, y una nota de voz lo abre.
  setUp(() {
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, handler, message) => channel
            .startsWith('xyz.luan/audioplayers')
        ? Future.value(const StandardMethodCodec().encodeSuccessEnvelope(null))
        : handler?.call(message);
    addTearDown(() => messenger.allMessagesHandler = null);
  });

  late FakeAgentTodayService service;
  late FakeChatReplyService replies;
  late AgentTodayBar bar;

  Map<String, Object?> row({
    String? last,
    Map<String, Object?> job = const {
      'id': 'job-7',
      'number': 'PG-00107',
      'bike': 'Trek Marlin 5',
      'status_name': 'En reparación',
      'total': 45000,
      'balance': 45000,
    },
    String channel = 'whatsapp',
  }) =>
      {
        'key': key,
        'kind': job.isEmpty ? 'chat_reply' : 'job_reply',
        'group': 'first',
        'customer': {'id': 'c9', 'name': 'Paula Vera'},
        'conversation_id': chat,
        'chat': {
          'at': last ?? ago(const Duration(minutes: 50)),
          'text': '¿Cuánto sale la instalación de los frenos?',
          'from_customer': true,
          'channel': channel,
        },
        if (job.isNotEmpty) 'job': job,
      };

  Map<String, Object?> said(
    int n,
    String text,
    Duration time, {
    String? by,
    bool automatic = false,
    String type = 'text',
    Map<String, Object?> metadata = const {},
  }) =>
      {
        'id': 'm$n',
        'conversation_id': chat,
        'content': text,
        'type': type,
        'created_at': ago(time),
        'message_sequence': n,
        'metadata': metadata,
        'from_customer': by == null && !automatic,
        if (by != null) 'by': by,
        if (automatic) 'automatic': true,
      };

  final talk = [
    said(1, 'Hola! Dejé la bici ayer', const Duration(hours: 27)),
    said(2, 'Hola Paula, recibimos su Trek Marlin 5. Le avisamos por aquí.',
        const Duration(hours: 26),
        automatic: true),
    said(3, 'Buenas Paula! La revisamos hoy en la tarde',
        const Duration(hours: 25),
        by: 'Ana Pérez'),
    said(4, 'Ya, gracias', const Duration(minutes: 52)),
    said(5, '¿Cuánto sale la instalación de los frenos?',
        const Duration(minutes: 50)),
  ];

  Map<String, Object?> sheet({
    List<Map<String, Object?>>? messages,
    String channel = 'whatsapp',
    Duration left = const Duration(hours: 23),
    bool proposes = true,
    Map<String, Object?>? proposal,
  }) =>
      {
        'id': chat,
        'channel': channel,
        if (channel == 'whatsapp') 'phone': '56900000000',
        'name': 'Paula',
        'inbound_at': ago(const Duration(minutes: 50)),
        'until': now.add(left).toIso8601String(),
        'can_write': true,
        'messages': messages ?? talk,
        'proposes': proposes,
        if (proposal != null) 'proposal': proposal,
      };

  const text = 'Buenas Paula! La instalación de los dos frenos sale \$14.000.';

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(
        items: [row(), ...FakeAgentTodayService.defaultItems()]);
    replies = FakeChatReplyService({chat: sheet()})
      ..proposal = {
        'state': 'ready',
        'text': text,
        'products': [
          {'name': 'Pastillas de freno', 'price': 6000, 'left': 4},
          {'name': 'Instalación de freno', 'price': 7000},
        ],
      }
      ..onSent =
          (() => service.items.removeWhere((item) => item['key'] == key));
    ChatReplyService.shared = replies;
  });

  tearDown(() => ChatReplyService.shared = ChatReplyService());

  Future<void> open(
    WidgetTester tester, {
    Size size = AgentTodayBar.desktop,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    bar = AgentTodayBar(service);
    await bar.pump(tester,
        size: size, brightness: brightness, textScale: textScale);
    await bar.tap(tester, AgentTodayBar.run(key));
    expect(find.byType(AgentTodayReply), findsOneWidget);
  }

  final action = AgentTodayBar.action;
  final field = find.byKey(const ValueKey('agent-today-reply-field'));
  final proposal = find.byKey(const ValueKey('agent-today-reply-proposal'));
  Finder part(String name) => find.byKey(ValueKey('agent-today-reply-$name'));
  Finder inSheet(Finder finder) =>
      find.descendant(of: find.byType(AgentTodayReply), matching: finder);
  String typed(WidgetTester tester) =>
      tester.widget<TextField>(field).controller!.text;
  bool canPress(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
              find.descendant(of: action, matching: find.byType(FilledButton)))
          .onPressed !=
      null;
  List<String> sent() =>
      [for (final note in replies.sent) note.split(' · ')[1]];
  Set<String> keys() => {for (final note in replies.sent) note.split(' · ')[0]};

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('de la fila a mandado: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await open(tester, size: size, brightness: brightness);
        expect(find.text('Responder a'), findsOneWidget);
        expect(find.text('Paula Vera'), findsOneWidget);
        // Su bici, en qué va y cuánto lleva, a un toque del trabajo.
        expect(inSheet(find.text('Trek Marlin 5')), findsOneWidget);
        expect(inSheet(find.text(r'$45.000')), findsOneWidget);
        // Lo que se conversó, con quién lo dijo.
        expect(inSheet(find.text('Buenas Paula! La revisamos hoy en la tarde')),
            findsOneWidget);
        expect(inSheet(find.textContaining('Ana · ')), findsOneWidget);
        expect(inSheet(find.textContaining('Automático · ')), findsOneWidget);
        // Lo que Claude dejó escrito, listo para cambiarlo.
        expect(typed(tester), text);
        expect(proposal, findsOneWidget);
        expect(inSheet(find.text('Quedan 4')), findsOneWidget);
        expect(inSheet(find.byType(FilledButton)), findsOneWidget,
            reason: 'un solo botón con relleno, además de «⋯»');
        await captureFrame('chat-1-ficha-$name');

        await tester.enterText(field, '$text ¿Los dejamos puestos?');
        await tester.pumpAndSettle();
        expect(proposal, findsNothing,
            reason: 'cambiada, ya es de quien escribe');
        await captureFrame('chat-2-escrito-$name');
        await bar.tap(tester, action);
        expect(sent(), ['$text ¿Los dejamos puestos?']);
        expect(find.text('Enviado'), findsOneWidget);
        await captureFrame('chat-3-enviado-$name');
        expect(bar.toolbar.chats, isEmpty, reason: 'nunca se salió de aquí');
        expect(bar.workspaces.opened, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Claude escribe mientras tanto, y no interrumpe a quien escribe',
      (tester) async {
    replies.writing = Completer();
    bar = AgentTodayBar(service);
    await bar.pump(tester);
    await tester.tap(AgentTodayBar.run(key));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Propuesta de Claude'), findsOneWidget);
    expect(typed(tester), isEmpty);
    expect(canPress(tester), isFalse, reason: 'todavía no hay qué mandar');
    await captureFrame('chat-4-escribiendo-computador');
    await tester.enterText(field, 'Sale 14');
    replies.writing!.complete();
    await tester.pumpAndSettle();
    expect(typed(tester), 'Sale 14');
    expect(proposal, findsNothing);
  });

  testWidgets('borrar la propuesta deja el campo vacío y no vuelve',
      (tester) async {
    await open(tester);
    await bar.tap(tester, part('drop'));
    expect(typed(tester), isEmpty);
    expect(proposal, findsNothing);
    expect(canPress(tester), isFalse);
    // Ir a la de al lado y volver no la trae de nuevo.
    await bar.tap(
        tester, find.byKey(const ValueKey('agent-today-sheet-Siguiente')));
    await bar.tap(
        tester, find.byKey(const ValueKey('agent-today-sheet-Anterior')));
    expect(find.byType(AgentTodayReply), findsOneWidget);
    expect(typed(tester), isEmpty);
    expect(replies.asked, 1);
  });

  testWidgets('un espacio por llenar no le llega al cliente', (tester) async {
    replies.proposal = {
      'state': 'ready',
      'text': 'La instalación sale \$14.000. Estaría lista el ___.',
    };
    await open(tester);
    await bar.tap(tester, action);
    expect(replies.sent, isEmpty);
    expect(find.text('Falta completar un espacio'), findsOneWidget);
    final selection = tester.widget<TextField>(field).controller!.selection;
    expect(selection.textInside(typed(tester)), '___',
        reason: 'queda elegido: se escribe encima');
    await captureFrame('chat-5-espacio-computador');
    await tester.enterText(
        field, 'La instalación sale \$14.000. Estaría lista el lunes.');
    await tester.pumpAndSettle();
    await bar.tap(tester, action);
    expect(sent().single, endsWith('el lunes.'));
  });

  testWidgets('un reintento es el mismo mensaje; con otro texto, otro',
      (tester) async {
    replies.results.addAll([ChatReplySent.failed, ChatReplySent.failed]);
    await open(tester);
    await bar.tap(tester, action);
    expect(find.text('No se pudo enviar'), findsOneWidget);
    expect(typed(tester), text, reason: 'lo escrito no se pierde');
    await bar.tap(tester, action);
    expect(keys(), hasLength(1));
    await tester.enterText(field, 'Sale \$14.000');
    await tester.pumpAndSettle();
    await bar.tap(tester, action);
    expect(keys(), hasLength(2));
    expect(find.text('Enviado'), findsOneWidget);
  });

  testWidgets('si el canal no confirma, se mira en el chat antes de repetirlo',
      (tester) async {
    replies.results.add(ChatReplySent.unsure);
    await open(tester);
    await bar.tap(tester, action);
    expect(find.text('No se sabe si salió'), findsOneWidget);
    expect(field, findsNothing, reason: 'no se manda dos veces a ciegas');
    await bar.tap(tester, action);
    expect(bar.toolbar.chats, [chat]);
    expect(replies.sent, hasLength(1));
  });

  testWidgets('sin conexión queda por salir; si al final no sale, vuelve',
      (tester) async {
    replies.held = Completer();
    await open(tester);
    await tester.tap(action);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Sale al volver la conexión'), findsNothing);
    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.text('Sale al volver la conexión'), findsOneWidget);
    replies.held!.complete(ChatReplySent.failed);
    await tester.pumpAndSettle();
    expect(find.text('Sale al volver la conexión'), findsNothing);
    expect(find.text('No se pudo enviar'), findsOneWidget);
    expect(bar.chats.getComposerDraft(chat)?.text, text,
        reason: 'lo escrito queda también en su chat');
  });

  testWidgets('si el envío que quedó por salir revienta, también vuelve',
      (tester) async {
    replies.held = Completer();
    await open(tester);
    await tester.tap(action);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Sale al volver la conexión'), findsOneWidget);
    replies.held!.completeError(StateError('se cortó'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo enviar'), findsOneWidget);
    expect(bar.chats.getComposerDraft(chat)?.text, text);
  });

  testWidgets('pasadas las 24 horas se va al chat, con lo escrito',
      (tester) async {
    replies.chats[chat] = sheet(left: const Duration(hours: -3));
    await open(tester);
    expect(find.text('Pasaron las 24 horas'), findsOneWidget);
    expect(field, findsNothing);
    expect(replies.asked, 0, reason: 'no se le pide a Claude algo que no sale');
    await captureFrame('chat-6-pasaron-computador');
    await bar.tap(tester, action);
    expect(bar.toolbar.chats, [chat]);
  });

  testWidgets('cuando queda poco para escribirle, se ve', (tester) async {
    replies.chats[chat] = sheet(left: const Duration(minutes: 41));
    await open(tester);
    expect(find.textContaining('min para escribirle'), findsOneWidget);
    expect(field, findsOneWidget);
  });

  testWidgets('con la base de antes se contesta en el chat', (tester) async {
    replies.chats.clear();
    await open(tester);
    expect(inSheet(find.text('¿Cuánto sale la instalación de los frenos?')),
        findsOneWidget,
        reason: 'lo que ya sabía la fila');
    expect(field, findsNothing);
    await bar.tap(tester, action);
    expect(bar.toolbar.chats, [chat]);
  });

  testWidgets('escribe de nuevo mientras se mira: se ve, y se propone otra vez',
      (tester) async {
    await open(tester);
    expect(typed(tester), text);
    replies
      ..chats[chat] = sheet(messages: [
        ...talk,
        said(6, 'Y la cadena también', const Duration(minutes: 1)),
      ])
      ..proposal = {'state': 'ready', 'text': 'Con la cadena, \$20.000.'};
    service.items[0] = row(last: ago(const Duration(minutes: 1)));
    await bar.today.refresh(quiet: true);
    await tester.pumpAndSettle();
    expect(inSheet(find.text('Y la cadena también')), findsOneWidget);
    expect(typed(tester), r'Con la cadena, $20.000.');
    expect(replies.asked, 2);

    // Lo que ya se cambió no se toca.
    await tester.enterText(field, 'Lo mío');
    replies.chats[chat] = sheet(messages: [
      ...talk,
      said(7, '¿Hola?', Duration.zero),
    ]);
    service.items[0] = row(last: ago(Duration.zero));
    await bar.today.refresh(quiet: true);
    await tester.pumpAndSettle();
    expect(inSheet(find.text('¿Hola?')), findsOneWidget);
    expect(typed(tester), 'Lo mío');
    expect(replies.asked, 2);
  });

  testWidgets('lo escrito no se pierde al ir a otra parte', (tester) async {
    await open(tester);
    expect(UnsavedWork.any, isFalse,
        reason: 'la propuesta se puede pedir de nuevo');
    await tester.enterText(field, 'A medio escribir');
    expect(UnsavedWork.any, isTrue);
    await bar.tap(
        tester, find.byKey(const ValueKey('agent-today-sheet-Siguiente')));
    await bar.tap(
        tester, find.byKey(const ValueKey('agent-today-sheet-Anterior')));
    expect(typed(tester), 'A medio escribir');
    // Y al chat se va con lo escrito.
    await bar.tap(tester, AgentTodayBar.more);
    await bar.tap(tester, part('chat'));
    expect(bar.toolbar.chats, [chat]);
    expect(bar.chats.getComposerDraft(chat)?.text, 'A medio escribir');
  });

  testWidgets('lo que se alcanzó a escribir en el chat sigue aquí',
      (tester) async {
    bar = AgentTodayBar(service);
    await bar.pump(tester);
    bar.chats.saveComposerDraft(
        chat, const ChatComposerDraft(text: 'Desde el chat'),
        session: bar.chats.composerSession);
    await bar.tap(tester, AgentTodayBar.run(key));
    expect(typed(tester), 'Desde el chat');
    expect(replies.asked, 0);
    await bar.tap(tester, action);
    expect(bar.chats.getComposerDraft(chat), isNull, reason: 'ya salió');
  });

  testWidgets('Enter manda, como en el chat', (tester) async {
    await open(tester);
    await tester.tap(field);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(sent(), [text]);
  });

  testWidgets('desde su bici se abre el trabajo', (tester) async {
    await open(tester);
    await bar.tap(tester, part('job'));
    expect(bar.workspaces.opened.single, contains('job-7'));
  });

  testWidgets('sin trabajo ni propuesta: la conversación y el campo',
      (tester) async {
    service.items[0] = row(job: const {}, channel: 'instagram');
    replies
      ..proposal = {'state': 'none'}
      ..chats[chat] = sheet(channel: 'instagram', messages: [
        said(1, '¿Tienen cámaras aro 29?', const Duration(hours: 2)),
      ]);
    await open(tester, size: AgentTodayBar.phone);
    expect(part('job'), findsNothing);
    expect(proposal, findsNothing);
    expect(find.text('Enviar por Instagram'), findsOneWidget);
    expect(canPress(tester), isFalse);
    await captureFrame('chat-7-simple-telefono');
    await tester.enterText(field, 'Sí, quedan dos');
    await tester.pumpAndSettle();
    await bar.tap(tester, action);
    expect(sent(), ['Sí, quedan dos']);
  });

  testWidgets('una foto, un audio y un archivo se ven como llegaron',
      (tester) async {
    replies
      ..proposal = null
      ..chats[chat] = sheet(messages: [
        said(1, 'Imagen recibida', const Duration(minutes: 9), type: 'image'),
        said(2, 'Audio recibido', const Duration(minutes: 8),
            type: 'file',
            metadata: {
              'content_type': 'audio/ogg',
              'transcript': {'text': '¿Me la pueden tener para el sábado?'},
            }),
        said(3, 'boleta.pdf', const Duration(minutes: 7),
            type: 'file',
            metadata: {
              'content_type': 'application/pdf',
              'filename': 'boleta.pdf',
            }),
      ]);
    await open(tester, size: AgentTodayBar.phone);
    expect(find.text('Imagen recibida'), findsNothing,
        reason: 'el relleno no lo escribió nadie');
    expect(find.text('¿Me la pueden tener para el sábado?'), findsOneWidget);
    expect(find.text('boleta.pdf'), findsOneWidget);
    await captureFrame('chat-8-archivos-telefono');
    expect(tester.takeException(), isNull);
  });

  testWidgets('una conversación larga se abre en lo último', (tester) async {
    replies.chats[chat] = sheet(messages: [
      for (var n = 1; n <= 14; n++)
        said(
            n,
            'Mensaje $n de una conversación larga que ocupa más de un renglón',
            Duration(minutes: 60 * (15 - n))),
    ]);
    await open(tester, size: AgentTodayBar.phone);
    expect(find.textContaining('Mensaje 14 '), findsOneWidget);
    expect(tester.getBottomLeft(find.textContaining('Mensaje 14 ')).dy,
        lessThan(tester.getTopLeft(field).dy));
    expect(find.textContaining('Mensaje 1 ').hitTestable(), findsNothing);
    await captureFrame('chat-9-larga-telefono');
  });

  testWidgets('con letra grande cabe todo', (tester) async {
    await open(tester, size: AgentTodayBar.phone, textScale: 1.6);
    await captureFrame('chat-10-letra-grande-telefono');
    expect(tester.takeException(), isNull);
    await bar.tap(tester, action);
    expect(sent(), [text]);
  });
}
