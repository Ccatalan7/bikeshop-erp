import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/services/team_chats.dart';
import 'package:vinabike_erp/modules/messaging/widgets/team_chat_parts.dart';
import 'package:vinabike_erp/shared/widgets/change_mark_copy.dart';

import '../support/fake_team_chat.dart';
import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// El chat con un compañero: qué espera respuesta, si se le avisó y si lo vio.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });
  tearDown(TeamStage.reset);

  const desk = Size(1100, 700);
  final field = find.byKey(const ValueKey('chat-message-composer'));
  final send = find.byKey(const ValueKey('chat-message-send'));
  final waits = find.byKey(const ValueKey('team-waits-switch'));
  final button = find.byKey(const ValueKey('team-waits-button'));

  // Una sola hora por prueba: leída dos veces, si justo cambiaba el minuto, lo
  // escrito decía 23:02 y se buscaba 23:03 (frenó la 1.30.0, 2026-12-30).
  late DateTime now;
  setUp(() => now = DateTime.now());
  String ago(Duration time) => now.toUtc().subtract(time).toIso8601String();
  String clock(Duration time) =>
      changeWhen(now.subtract(time), now: now, short: false);

  TeamStage asking() {
    final stage = TeamStage();
    stage
      ..messages = [
        stageMessage('m1', 'aurora', '¿Quedó lista la verde?',
            stage: stage, ago: const Duration(minutes: 50)),
        stageMessage('m2', 'benito', 'Lista. Las cámaras ya están anotadas.',
            stage: stage,
            ago: const Duration(minutes: 40),
            metadata: const {
              'reply_to': {
                'conversation_id': 'chat',
                'message_id': 'm1',
                'content': '¿Quedó lista la verde?',
                'sender_id': 'aurora',
              }
            }),
        stageMessage('m3', 'aurora', 'Mañana llega una caja, revísala',
            stage: stage, ago: const Duration(minutes: 30)),
        stageMessage('m4', 'aurora', '¿Cuánto le falta a la roja?',
            stage: stage, ago: const Duration(minutes: 5)),
      ]
      ..sent = [
        {
          'id': 'm1',
          'rang_at': ago(const Duration(minutes: 50)),
          'seen_at': ago(const Duration(minutes: 46)),
        },
        {
          'id': 'm3',
          'rang_at': ago(const Duration(minutes: 30)),
          'seen_at': ago(const Duration(minutes: 29)),
        },
        {'id': 'm4', 'rang_at': ago(const Duration(minutes: 5))},
      ]
      ..questions = [
        {
          'id': 'm1',
          'chat_id': 'chat',
          'mine': true,
          'at': ago(const Duration(minutes: 50)),
          'answered_at': ago(const Duration(minutes: 40)),
          'answer_id': 'm2',
        },
        {
          'id': 'm4',
          'chat_id': 'chat',
          'mine': true,
          'at': ago(const Duration(minutes: 5)),
          'words': '¿Cuánto le falta a la roja?',
        },
      ];
    return stage;
  }

  TeamStage asked({bool last = true}) {
    final stage = TeamStage(me: 'benito');
    stage
      ..messages = [
        stageMessage('m1', 'aurora', '¿Quedó lista la verde?',
            stage: stage, ago: const Duration(minutes: 9)),
        if (!last)
          stageMessage('m2', 'aurora', 'Mañana llega una caja',
              stage: stage, ago: const Duration(minutes: 8)),
      ]
      ..questions = [
        {
          'id': 'm1',
          'chat_id': 'chat',
          'at': ago(const Duration(minutes: 9)),
          'words': '¿Quedó lista la verde?',
        }
      ];
    return stage;
  }

  testWidgets('quien pregunta ve si se le avisó, si lo vio y qué falta',
      (tester) async {
    await asking().pumpChat(tester);
    // El último que vio y el último: en cada mensaje sería repetir.
    expect(find.text('Visto ${clock(const Duration(minutes: 29))}'),
        findsOneWidget);
    expect(find.text('Aviso enviado ${clock(const Duration(minutes: 5))}'),
        findsOneWidget);
    expect(find.textContaining('Visto'), findsOneWidget);
    expect(find.text('Sin contestar'), findsOneWidget);
    expect(find.byType(TeamQuickReplies), findsNothing);
    // La respuesta va justo debajo de la pregunta: no la repite.
    expect(find.text('¿Quedó lista la verde?'), findsOneWidget);
    await tester.enterText(field, '¿Y la azul?');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    await captureFrame('equipo-escribo-cel-light');
  });

  testWidgets('lo que pregunta sale esperando respuesta', (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester);
    await tester.enterText(field, 'Mañana llega una caja');
    await tester.pump(const Duration(milliseconds: 200));
    expect(waits, findsNothing);
    await tester.enterText(field, 'cuanto le falta a la roja');
    await tester.pump(const Duration(milliseconds: 200));
    expect(waits, findsOneWidget);
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages.single.$2['awaits_reply'], isTrue);
    expect(waits, findsNothing);
  });

  testWidgets('se saca y se pone con un toque', (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester);
    await tester.enterText(field, '¿Viste el partido?');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(waits);
    await tester.pump(const Duration(milliseconds: 200));
    expect(waits, findsNothing);
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages.last.$2['awaits_reply'], isFalse);

    await tester.enterText(field, 'Deja la verde en la vitrina');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 200));
    expect(waits, findsOneWidget);
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages.last.$2['awaits_reply'], isTrue);
    // Lo elegido era para ese mensaje.
    await tester.enterText(field, 'Gracias');
    await tester.pump(const Duration(milliseconds: 200));
    expect(waits, findsNothing);
  });

  testWidgets('a quien le preguntan: lo que escriba la contesta',
      (tester) async {
    final stage = asked();
    await stage.pumpChat(tester);
    expect(find.text('Espera tu respuesta'), findsOneWidget);
    // La pregunta es lo último: ya está a la vista.
    expect(find.byKey(const ValueKey('chat-reply-preview')), findsNothing);
    await captureFrame('equipo-contesto-cel-light');
    await tester.enterText(field, 'Lista');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    final (text, metadata) = stage.chats.sentMessages.single;
    expect(text, 'Lista');
    expect(metadata['reply_to'], containsPair('message_id', 'm1'));
    expect(metadata['awaits_reply'], isFalse);
    // Mientras la base no lo dice, la caja no la vuelve a citar.
    await stage.changed(tester);
    await tester.enterText(field, 'Otra cosa');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages.last.$2.containsKey('reply_to'), isFalse);
  });

  testWidgets('se escribe seguido: la caja no espera a que salga el anterior',
      (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester);
    final sending = stage.chats.sending = Completer<void>();
    for (final text in ['Llegó la caja', 'Falta una cámara']) {
      await tester.enterText(field, text);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(send);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    }
    sending.complete();
    await tester.pump(const Duration(milliseconds: 200));
    expect(stage.chats.sentMessages.map((sent) => sent.$1),
        ['Llegó la caja', 'Falta una cámara']);
  });

  testWidgets('lo que no se pudo enviar vuelve, sin pisar lo que se escribe',
      (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester);
    stage.chats.lost = StateError('rechazado');
    Future<void> write(String text) async {
      await tester.enterText(field, text);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(send);
      await tester.pump(const Duration(milliseconds: 200));
    }

    // Con la caja vacía, a la caja.
    await write('Llegó la caja');
    expect(tester.widget<TextField>(field).controller!.text, 'Llegó la caja');
    ScaffoldMessenger.of(tester.element(field)).removeCurrentSnackBar();
    await tester.pump(const Duration(seconds: 1));

    // Con otra cosa escrita, arriba del chat.
    final sending = stage.chats.sending = Completer<void>();
    await write('Falta una cámara');
    await tester.enterText(field, 'Y otra cosa');
    await tester.pump(const Duration(milliseconds: 200));
    sending.complete();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<TextField>(field).controller!.text, 'Y otra cosa');
    expect(find.text('Quedó sin enviar'), findsOneWidget);
    expect(find.text('Falta una cámara'), findsOneWidget);
    await captureFrame('equipo-sin-enviar-cel-light');
  });

  testWidgets('«Lo reviso» dice que viene, y la pregunta sigue esperando',
      (tester) async {
    final stage = asked();
    await stage.pumpChat(tester);
    await tester.tap(find.text('Lo reviso'));
    await tester.pump(const Duration(milliseconds: 400));
    final (text, metadata) = stage.chats.sentMessages.single;
    expect(text, 'Lo reviso');
    expect(metadata['team_quick'], 'on_it');
    expect(metadata['reply_to'], containsPair('message_id', 'm1'));
    stage.questions = [
      {...stage.questions.single, 'on_it_at': ago(Duration.zero)}
    ];
    await stage.changed(tester);
    expect(find.byType(TeamQuickReplies), findsNothing);
    expect(find.text('Espera tu respuesta'), findsOneWidget);
    await tester.enterText(field, 'Lista');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages.last.$2['reply_to'],
        containsPair('message_id', 'm1'));
  });

  testWidgets('dos toques en «Lo reviso» son un solo mensaje', (tester) async {
    final stage = asked();
    await stage.pumpChat(tester);
    stage.chats.lost = StateError('sin red');
    await tester.tap(find.text('Lo reviso'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('No se pudo enviar «Lo reviso».'), findsOneWidget);
    // No salió: se puede tocar de nuevo.
    stage.chats.lost = null;
    await tester.tap(find.text('Lo reviso'));
    await tester.tap(find.text('Lo reviso'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages, hasLength(1));
    // Aunque la base todavía no lo diga.
    await stage.changed(tester);
    expect(find.byType(TeamQuickReplies), findsNothing);
  });

  testWidgets('citado otro mensaje, «Lo reviso» no se le contesta a ése',
      (tester) async {
    final stage = asked(last: false);
    await stage.pumpChat(tester, size: desk);
    expect(find.byType(TeamQuickReplies), findsOneWidget);
    await tester.tap(find.text('Mañana llega una caja'), buttons: 0x02);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Responder'));
    await tester.pumpAndSettle();
    expect(find.byType(TeamQuickReplies), findsNothing);
    // Soltado, vuelve la que espera.
    await tester.tap(find.byTooltip('Cancelar respuesta'));
    await tester.pump(const Duration(milliseconds: 200));
    await stage.changed(tester);
    await tester.tap(find.text('Lo reviso'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages.single.$2['reply_to'],
        containsPair('message_id', 'm1'));
  });

  testWidgets('con algo escrito después se ve cuál contesta, y se suelta',
      (tester) async {
    final stage = asked(last: false);
    await stage.pumpChat(tester);
    expect(find.byKey(const ValueKey('chat-reply-preview')), findsOneWidget);
    await captureFrame('equipo-contesto-cual-cel-light');
    await tester.tap(find.byTooltip('Cancelar respuesta'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('chat-reply-preview')), findsNothing);
    await stage.changed(tester);
    expect(find.byKey(const ValueKey('chat-reply-preview')), findsNothing);
    await tester.enterText(field, 'Voy a almorzar');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(stage.chats.sentMessages.single.$2.containsKey('reply_to'), isFalse);
  });

  testWidgets('quien preguntó decide: que espere, ya no, o falta',
      (tester) async {
    final stage = asking();
    await stage.pumpChat(tester, size: desk);
    Future<void> choose(String message, String label) async {
      await tester.tap(find.text(message), buttons: 0x02);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('Mañana llega una caja, revísala', 'Que espere respuesta');
    await choose('¿Cuánto le falta a la roja?', 'Ya no espera respuesta');
    await choose('¿Quedó lista la verde?', 'Falta: que siga esperando');
    expect([
      for (final (name, params) in stage.calls)
        if (name == 'team_question_v1')
          '${params['p_message_id']} ${params['p_action']}'
    ], [
      'm3 ask',
      'm4 drop',
      'm1 again'
    ]);
  });

  testWidgets('«Avisar ahora»: con el taller cerrado, que le llegue ya',
      (tester) async {
    TeamStage closed() => TeamStage(people: [
          {'user_id': 'aurora', 'name': 'Aurora', 'rings': 'now'},
          {
            'user_id': 'benito',
            'name': 'Benito',
            'out': true,
            'rings': 'opening',
            'rings_at': '2030-01-05T13:30:00Z',
            'phone': 'iPhone',
          },
        ], sent: [
          {'id': 'm2', 'waits': true},
        ]);
    final ringNow = find.byKey(const ValueKey('team-ring-now'));
    TeamStage writes(TeamStage stage) => stage
      ..messages = [
        stageMessage('m2', 'aurora', '¿Mañana puedes abrir?',
            stage: stage, ago: const Duration(minutes: 3)),
      ];

    // Quien no puede pedirlo ve sólo cuándo le llega.
    // Una vez, bajo el mensaje: arriba queda dónde está.
    await writes(closed()).pumpChat(tester);
    expect(find.text('Aviso el sábado a las 10:30'), findsOneWidget);
    expect(find.text('Fuera del taller'), findsOneWidget);
    expect(ringNow, findsNothing);

    final stage = writes(closed())..ringNow = true;
    await stage.pumpChat(tester);
    expect(find.text('Avisar ahora'), findsOneWidget);
    expect(tester.getSize(ringNow).height, greaterThanOrEqualTo(48));
    await captureFrame('equipo-avisar-ahora-cel-light');

    // No salió: se dice y se puede tocar otra vez.
    stage.told = 0;
    await tester.tap(ringNow);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('No se pudo avisar'), findsOneWidget);
    expect(find.text('Avisar ahora'), findsOneWidget);

    // Dos toques son uno.
    stage.told = 1;
    await tester.tap(ringNow);
    await tester.tap(ringNow, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Avisando'), findsOneWidget);
    expect([
      for (final (name, params) in stage.calls)
        if (name == 'team_ring_now_v1') params['p_message_id']
    ], [
      'm2',
      'm2'
    ]);

    // Salió.
    stage.sent = [
      {'id': 'm2', 'waits': true, 'rang_at': DateTime.now().toIso8601String()},
    ];
    await stage.changed(tester);
    expect(find.textContaining('Aviso enviado'), findsOneWidget);
    expect(ringNow, findsNothing);
    // Para lo que se escriba ahora, la hora vuelve a la cabecera.
    expect(find.text('Aviso el sábado a las 10:30'), findsOneWidget);
  });

  testWidgets('escribió recién: lo que esperaba va saliendo', (tester) async {
    final stage = TeamStage(sent: [
      {'id': 'm2', 'waits': true},
    ])
      ..ringNow = true;
    stage.messages = [
      stageMessage('m2', 'aurora', '¿Mañana puedes abrir?',
          stage: stage, ago: const Duration(minutes: 3)),
    ];
    await stage.pumpChat(tester);
    expect(find.text('Avisando'), findsOneWidget);
    expect(find.byKey(const ValueKey('team-ring-now')), findsNothing);
  });

  testWidgets('en el computador de quien ya salió, tapado y sin leer',
      (tester) async {
    final stage = asked()..away = true;
    await stage.pumpChat(tester, size: desk);
    expect(find.byType(TeamCover), findsOneWidget);
    expect(find.text('¿Quedó lista la verde?'), findsNothing);
    expect(field, findsNothing);
    expect(stage.chats.visible, isFalse);
    await captureFrame('equipo-tapado-pc-light');
    // En su celular se lee.
    final phone = asked()..away = true;
    await phone.pumpChat(tester);
    expect(find.byType(TeamCover), findsNothing);
    expect(phone.chats.visible, isTrue);
  });

  testWidgets('apagado, el chat de siempre', (tester) async {
    final stage = TeamStage(me: 'benito', on: false);
    stage.messages = asked().messages;
    final off = TeamStage(me: 'benito', on: false, messages: stage.messages);
    await off.pumpChat(tester);
    expect(find.text('¿Quedó lista la verde?'), findsOneWidget);
    expect(find.text('Espera tu respuesta'), findsNothing);
    expect(button, findsNothing);
    await tester.enterText(field, '¿Cuál?');
    await tester.pump(const Duration(milliseconds: 200));
    expect(waits, findsNothing);
    await tester.tap(send);
    await tester.pump(const Duration(milliseconds: 400));
    expect(off.chats.sentMessages.single.$2, isEmpty);
    expect(off.calls, isEmpty);
    expect(TeamChats.shared.rows, isEmpty);
  });

  testWidgets('se ve bien en claro, oscuro, teléfono y computador',
      (tester) async {
    for (final (name, size, brightness) in [
      ('equipo-escribo-cel-dark', const Size(394, 800), Brightness.dark),
      ('equipo-escribo-pc-light', desk, Brightness.light),
      ('equipo-escribo-pc-dark', desk, Brightness.dark),
    ]) {
      await asking().pumpChat(tester, size: size, brightness: brightness);
      await tester.enterText(field, '¿Y la azul?');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
      await captureFrame(name);
    }
    await asked().pumpChat(tester, brightness: Brightness.dark);
    await captureFrame('equipo-contesto-cel-dark');
  });
}
