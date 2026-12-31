import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/modules/messaging/models/message.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/utils/conversation_preview.dart';
import 'package:vinabike_erp/modules/messaging/widgets/chat_audio_message.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';

import '../support/frame_capture.dart';

/// Lo que dice una nota de voz se lee donde se oye (2026-12-29): la base la
/// transcribe a los pocos segundos y nadie que atiende veía el texto.
void main() {
  setUpAll(prepareFrameCapture);

  // El reproductor nativo no existe en las pruebas y cada nota abre su canal.
  setUp(() {
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, handler, message) {
      if (!channel.startsWith('xyz.luan/audioplayers')) {
        return handler?.call(message);
      }
      return Future.value(
          const StandardMethodCodec().encodeSuccessEnvelope(null));
    };
    addTearDown(() => messenger.allMessagesHandler = null);
  });

  Message note([Map<String, dynamic>? transcript]) => Message(
        id: 'nota',
        conversationId: 'chat',
        content: 'Audio recibido',
        type: 'file',
        metadata: {
          'content_type': 'audio/ogg',
          'duration_seconds': 11,
          if (transcript != null) 'transcript': transcript,
        },
        createdAt: DateTime.utc(2026, 12, 29, 14),
      );

  Future<void> pump(WidgetTester tester, Message message,
          {double width = 420, bool dark = false}) =>
      tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width),
              child: ChatAudioMessage(
                message: message,
                isMe: false,
                resolveUrl: () async => null,
              ),
            ),
          ),
        ),
      ));

  testWidgets('bajo la nota sale lo que dijo', (tester) async {
    await pump(tester, note({'text': '¿Hasta qué hora atienden hoy?'}));
    expect(find.text('¿Hasta qué hora atienden hoy?'), findsOneWidget);
    expect(find.byKey(ChatAudioMessage.playKey), findsOneWidget);
    expect(find.text('0:11'), findsOneWidget);
    expect(find.text('Puede tener errores'), findsNothing);
    expect(find.text('Ver todo'), findsNothing);
  });

  testWidgets('sin transcribir sigue siendo sólo la nota', (tester) async {
    await pump(tester, note());
    expect(find.byKey(ChatAudioMessage.playKey), findsOneWidget);
    expect(find.text('0:11'), findsOneWidget);
    expect(find.text('Audio recibido'), findsNothing);
  });

  testWidgets('si se entendió a medias, lo dice', (tester) async {
    await pump(tester, note({'text': 'la maza suena', 'quality': 'uncertain'}));
    expect(find.text('Puede tener errores'), findsOneWidget);
  });

  testWidgets('una larga muestra el comienzo y se abre, también angosta',
      (tester) async {
    final words = List.filled(90, 'la cadena salta').join(' ');
    await pump(tester, note({'text': words}), width: 250);
    expect(tester.widget<Text>(find.text(words)).maxLines, 8);
    await tester.tap(find.text('Ver todo'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(words)).maxLines, isNull);
    expect(find.text('Ver menos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('en el teléfono, ${dark ? 'oscuro' : 'claro'}', (tester) async {
      tester.view.physicalSize = const Size(384 * 2, 420 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        note({
          'text': 'Hola, una pregunta. La cadena salta entre cambios y no '
              'ajusta con los dientes del piñón. ¿Cuánto podría costar '
              'cambiar el piñón y la cadena?',
          'quality': 'uncertain',
        }),
        width: 336,
        dark: dark,
      );
      expect(find.text('Puede tener errores'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame('audio-telefono-${dark ? 'oscuro' : 'claro'}');
    });
  }

  test('la lista de chats dice lo que se habló', () {
    Conversation last(Map<String, dynamic> metadata) => Conversation.fromJson({
          'id': 'chat',
          'tenant_id': 'taller',
          'type': 'support',
          'created_at': '2026-12-29T14:00:00Z',
          'updated_at': '2026-12-29T14:00:00Z',
          'last_message_type': 'file',
          'last_message_content': 'Audio recibido',
          'last_message_direction': 'inbound',
          'last_message_metadata': metadata,
        });
    String line(Map<String, dynamic> metadata) =>
        conversationPreviewLine(last(metadata), _NoChat());
    expect(
      line({
        'content_type': 'audio/ogg',
        'filename': 'nota.ogg',
        'transcript': {'text': '¿Hasta qué hora\natienden hoy?'},
      }),
      '¿Hasta qué hora atienden hoy?',
    );
    expect(line({'content_type': 'audio/ogg', 'filename': 'nota.ogg'}),
        'Nota de voz');
    expect(line({'content_type': 'application/pdf', 'filename': 'factura.pdf'}),
        'Archivo: factura.pdf');
  });

  // «Vicente: Comprobante» era un aviso, y «Tú: Hola…» lo contestó Claude
  // (2026-12-31).
  test('en la lista, lo que nadie escribió no lleva el nombre de nadie', () {
    Conversation last(Map<String, dynamic> metadata) => Conversation.fromJson({
          'id': 'chat',
          'tenant_id': 'taller',
          'type': 'support',
          'created_at': '2026-12-31T14:00:00Z',
          'updated_at': '2026-12-31T14:00:00Z',
          'last_message_type': 'text',
          'last_message_content': 'Hola, ya está lista.',
          'last_message_direction': 'outbound',
          'last_message_is_mine': true,
          'last_message_sender_id': 'yo',
          'last_message_metadata': metadata,
        });
    final notice = last({
      'source': 'workshop_notice',
      'template_purpose': 'workshop_ready',
    });
    final claude = last({'source': 'claude_after_hours'});
    final mine = last({'source': 'flutter_erp'});
    final quote = last({
      'source': 'workshop_notice',
      'template_purpose': 'workshop_quote_ready',
    });
    expect(conversationPreviewLine(notice, _NoChat()), 'Hola, ya está lista.');
    expect(conversationPreviewLine(claude, _NoChat()),
        'Claude: Hola, ya está lista.');
    expect(conversationPreviewLine(claude, _NoChat(), signed: false),
        'Hola, ya está lista.',
        reason: 'la lista ya le pone su signo');
    expect(
        conversationPreviewLine(mine, _NoChat()), 'Tú: Hola, ya está lista.');
    expect(
        conversationPreviewLine(quote, _NoChat()), 'Tú: Hola, ya está lista.',
        reason: 'el presupuesto lo mandó una persona');
    expect(conversationLastTypedByNobody(notice, _NoChat())?.kind,
        ChangeActorKind.system);
    expect(conversationLastTypedByNobody(claude, _NoChat())?.kind,
        ChangeActorKind.claude);
    expect(conversationLastTypedByNobody(mine, _NoChat()), isNull);
  });
}

class _NoChat extends Fake implements ChatProvider {}
