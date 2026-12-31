import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/messaging/widgets/team_about_card.dart';
import 'package:vinabike_erp/modules/messaging/widgets/team_need.dart';
import 'package:vinabike_erp/modules/messaging/utils/team_wants.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_reference.dart';
import 'package:vinabike_erp/modules/purchases/models/supplier_box.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/fake_team_chat.dart';
import '../support/frame_capture.dart';
import '../support/silent_realtime.dart';

/// En el chat con un compañero: de cuál bici se habla, y lo que hay que pedir.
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
  const about = {
    'kind': 'workshopJob',
    'id': TeamStage.crown,
    'label': 'Crown verde',
  };
  final field = find.byKey(const ValueKey('chat-message-composer'));
  final send = find.byKey(const ValueKey('chat-message-send'));
  final list = find.byKey(const ValueKey('team-about-list'));

  /// El chat mantiene un indicador vivo: el árbol nunca asienta.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Map<String, dynamic> need({
    String step = 'missing',
    String? on,
    bool mine = false,
    bool heard = false,
  }) =>
      {
        'id': 'n1',
        'message_id': 'm1',
        'job_id': TeamStage.crown,
        'name': 'CAMARA ARO 20 X 1.95 INVENTADA',
        'quantity': 2,
        'step': step,
        if (on != null) 'on': on,
        if (heard) 'heard': true,
        'by': 'benito',
        if (mine) 'mine': true,
      };

  TeamStage told({String me = 'aurora', List<Map<String, dynamic>>? needs}) {
    final stage = TeamStage(me: me, needs: needs ?? const []);
    stage.messages = [
      stageMessage(
        'm1',
        'aurora',
        '¿Quedó lista? Hay que pedirle dos cámaras.',
        stage: stage,
        ago: const Duration(minutes: 9),
        metadata: const {'about': about},
      ),
    ];
    return stage;
  }

  testWidgets('lo que no tiene ficha se dice por su nombre', (tester) async {
    final stage = TeamStage();
    stage.messages = [
      stageMessage(
        'm1',
        'benito',
        '¿La alcanzas a hacer?',
        stage: stage,
        metadata: const {
          'about': {'label': 'Contar la caja'},
          'today': {'subject': 'cash_count'},
        },
      ),
    ];
    await stage.pumpChat(tester);
    expect(find.text('Contar la caja'), findsOneWidget);
    expect(find.byType(TeamAboutCard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se cita con # y la bici va con el mensaje', (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester);
    await tester.enterText(field, '#');
    await settle(tester);
    expect(list, findsOneWidget);
    // Los trabajos primero, con el nombre de la bici y de quién es.
    expect(find.text('Crown verde'), findsOneWidget);
    expect(find.text('Elena · En curso'), findsOneWidget);
    expect(
        tester.getTopLeft(find.text('Crown verde')).dy <
            tester.getTopLeft(find.text('Factura 90412')).dy,
        isTrue);
    await captureFrame('citar-lista-cel');

    await tester.tap(find.text('Crown verde'));
    await settle(tester);
    expect(list, findsNothing);
    expect(find.byType(TeamAboutCard), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty,
        reason: 'el # ya no hace falta');

    await tester.enterText(field, '¿Quedó lista? Hay que pedirle dos cámaras.');
    await settle(tester);
    await captureFrame('citar-caja-cel');
    await tester.tap(send);
    await settle(tester);
    final (text, metadata) = stage.chats.sentMessages.single;
    expect(text, '¿Quedó lista? Hay que pedirle dos cámaras.');
    expect(metadata['about'], about);
    expect(metadata['awaits_reply'], isTrue);
    expect(find.byType(TeamAboutCard), findsNothing,
        reason: 'salió con el mensaje');
  });

  testWidgets('lo que se escribe después del # sigue entrando', (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester);
    await tester.enterText(field, 'revisa #');
    await settle(tester);
    expect(list, findsOneWidget);
    // Como el teclado: sin volver a tocar la caja. Al entrar la lista el campo
    // nacía de nuevo, y en un iPhone el teclado se cerraba.
    tester.testTextInput.enterText('revisa #crown');
    await settle(tester);
    expect(tester.widget<TextField>(field).controller!.text, 'revisa #crown');
    expect(find.text('Crown verde'), findsOneWidget);
  });

  testWidgets('en el computador se elige con el teclado', (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester, size: desk);
    await tester.enterText(field, 'cuanto le falta a #tre');
    await settle(tester);
    expect(find.text('Trek roja'), findsOneWidget);
    expect(find.text('Crown verde'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(stage.chats.sentMessages, isEmpty, reason: 'eligió, no envió');
    expect(
        tester.widget<TextField>(field).controller!.text, 'cuanto le falta a');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(stage.chats.sentMessages.single.$2['about'],
        {'kind': 'workshopJob', 'id': TeamStage.trek, 'label': 'Trek roja'});

    // Escape la cierra y el # queda escrito.
    await tester.enterText(field, 'el #');
    await settle(tester);
    expect(list, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(list, findsNothing);
    await tester.enterText(field, 'el #1');
    await settle(tester);
    expect(list, findsNothing, reason: 'ese # ya se cerró');
  });

  testWidgets('se puede quitar antes de enviar', (tester) async {
    final stage = TeamStage();
    await stage.pumpChat(tester);
    await tester.enterText(field, '#crown');
    await settle(tester);
    await tester.tap(find.text('Crown verde'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('team-about-remove')));
    await tester.enterText(field, 'Hola');
    await settle(tester);
    await tester.tap(send);
    await settle(tester);
    expect(stage.chats.sentMessages.single.$2.containsKey('about'), isFalse);
  });

  testWidgets('el mensaje muestra la bici y ofrece anotar lo que falta',
      (tester) async {
    final stage = told(me: 'benito');
    await stage.pumpChat(tester);
    await settle(tester);
    expect(find.text('Crown verde'), findsOneWidget);
    expect(find.text('Elena · En curso'), findsOneWidget);
    expect(stage.askedCards, [TeamStage.crown], reason: 'se pide una vez');
    expect(find.text('2 cámaras'), findsOneWidget);
    expect(find.text('Anotar por pedir'), findsOneWidget);
    await captureFrame('pedir-ofrece-cel');
    await stage.pumpChat(tester, brightness: Brightness.dark);
    await settle(tester);
    await captureFrame('pedir-ofrece-cel-dark');
  });

  testWidgets('anotado, dice en qué va y quién lo anotó', (tester) async {
    final stage = told(needs: [need()]);
    await stage.pumpChat(tester);
    await settle(tester);
    expect(find.text('Anotar por pedir'), findsNothing);
    expect(find.text('2 × Camara ARO 20 X 1.95 Inventada'), findsOneWidget);
    expect(find.text('Por pedir · lo anotó Benito'), findsOneWidget);
    await captureFrame('pedir-anotado-cel');

    // El taller ya le dijo al cliente que lo pidió.
    stage.needs = [need(heard: true)];
    await stage.changed(tester);
    expect(find.text('Pedido por confirmar · lo anotó Benito'), findsOneWidget);

    // El día es del taller, corra a la hora que corra.
    final day = shopTime(DateTime.now()).add(const Duration(days: 1));
    stage.needs = [
      need(step: 'ordered', on: day.toIso8601String().substring(0, 10))
    ];
    await stage.changed(tester);
    expect(find.text('Pedido · llega mañana'), findsOneWidget);
    stage.needs = [need(step: 'here')];
    await stage.changed(tester);
    expect(find.text('En el taller'), findsOneWidget);
    await stage.pumpChat(tester, size: desk);
    await settle(tester);
    await captureFrame('pedir-llego-pc');
  });

  Widget sheet(TeamStage stage, {bool job = true}) => TeamNeedSheet(
        chatId: 'chat',
        messageId: 'm1',
        touch: true,
        job: job
            ? AIAssistantReference(
                kind: AIAssistantReferenceKind.workshopJob,
                id: TeamStage.crown,
                label: 'Trabajo PG-90001')
            : null,
        wanted: teamWantsPart('Hay que pedirle dos cámaras'),
        onSearch: (text) async => [
          if (text == 'cámara')
            const SupplierBoxProduct(
                id: 'p1', name: 'Cámara aro 20 inventada', stock: 0),
        ],
      );

  Future<void> pumpSheet(WidgetTester tester, TeamStage stage,
      {bool job = true}) async {
    tester.view
      ..physicalSize = const Size(394, 800) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(stage.app(sheet(stage, job: job)));
    await settle(tester);
  }

  testWidgets('parte buscando lo que dijo el mensaje, y lo anota',
      (tester) async {
    final stage = TeamStage();
    await pumpSheet(tester, stage);
    expect(find.text('Crown verde'), findsOneWidget);
    expect(find.text('Cámara aro 20 inventada'), findsOneWidget);
    expect(find.text('2'), findsOneWidget, reason: 'la cantidad que dijo');
    await captureFrame('pedir-hoja-cel');
    await tester.tap(find.text('Anotar').first);
    await settle(tester);
    final (name, params) =
        stage.calls.firstWhere((call) => call.$1 == 'team_need_v1');
    expect(name, 'team_need_v1');
    expect(params, {
      'p_message_id': 'm1',
      'p_job_id': TeamStage.crown,
      'p_name': 'Cámara aro 20 inventada',
      'p_product_id': 'p1',
      'p_quantity': 2.0,
    });
  });

  testWidgets('si no dice de cuál bici, se elige', (tester) async {
    final stage = TeamStage();
    await pumpSheet(tester, stage, job: false);
    expect(find.text('Crown verde'), findsOneWidget);
    expect(find.text('Trek roja'), findsOneWidget);
    expect(find.text('Factura 90412'), findsNothing, reason: 'sólo trabajos');
    await captureFrame('pedir-cual-cel');
    await tester.tap(find.text('Trek roja'));
    await settle(tester);
    expect(find.text('Cámara aro 20 inventada'), findsOneWidget);
  });
}
