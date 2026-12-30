import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/messaging/services/team_people.dart';
import 'package:vinabike_erp/modules/messaging/services/today_asks.dart';
import 'package:vinabike_erp/modules/messaging/services/today_since.dart';
import 'package:vinabike_erp/modules/messaging/widgets/today_ask.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_team_chat.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';
import '../support/silent_realtime.dart';

/// Preguntarle a quien tiene una cosa de «Hoy», desde su fila, y leer ahí mismo
/// lo que contestó (dueño, 2026-12-29). En la barra real; todo inventado.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      anonKey: 'test-anon-key',
      realtimeClientOptions: silentRealtimeOptions,
    );
  });

  late FakeAgentTodayService service;
  late AgentTodayBar bar;
  late TeamStage team;
  late List<(String, Map<String, dynamic>)> calls;
  late List<Map<String, dynamic>> asks;
  Object? failure;

  const crown = 'job:job-4:job_workshop';
  const reply = 'job:job-2:reply:0';

  String at(int hour, int minute) {
    final today = shopTime(DateTime.now());
    return shopClockToUtc(today.year, today.month, today.day, hour, minute)
        .subtract(const Duration(days: 1))
        .toIso8601String();
  }

  Map<String, dynamic> asked({
    String id = 'q1',
    String subject = 'job:job-4',
    String words = '¿La puedes dejar para hoy?',
    String by = 'aurora',
    String to = 'benito',
    String? answer,
    bool answered = true,
    Map<String, dynamic> also = const {},
  }) =>
      {
        'id': id,
        'subject': subject,
        'chat_id': 'chat-$to',
        'at': at(15, 5),
        'words': words,
        'by': by,
        'by_name': by == 'aurora' ? 'Aurora' : 'Benito',
        'to': to,
        'to_name': to == 'aurora' ? 'Aurora' : 'Benito',
        if (by == team.me) 'mine': true,
        if (to == team.me) 'for_me': true,
        if (answer != null) ...{
          'answer': answer,
          'answer_at': at(15, 9),
          'answered': answered,
        },
        ...also,
      };

  void start({String me = 'aurora', bool on = true, bool away = false}) {
    team = TeamStage(me: me, on: on, away: away);
    calls = [];
    TodayLooks.shared = TodayLooks(read: (_) async => {'mode': 'on'});
    TodayAsks.shared = TodayAsks(call: (name, params) async {
      calls.add((name, params));
      if (failure case final error?) throw error;
      if (name == 'today_ask_v1') {
        asks = [
          asked(id: params['p_id'] as String, words: params['p_text'] as String)
        ];
      }
      if (name == 'today_ask_read_v1') {
        asks = [
          for (final ask in asks)
            if (ask['id'] == params['p_id'])
              {...ask, 'read_at': at(15, 12)}
            else
              ask,
        ];
      }
      return {'mode': 'on', 'asks': asks};
    });
    final day = shopTime(DateTime.now()).toIso8601String().split('T').first;
    service = FakeAgentTodayService(items: [
      for (final item in FakeAgentTodayService.defaultItems())
        switch (item['key']) {
          crown => {
              ...item,
              'thing': {
                'subject': 'job:job-4',
                'work': 'work',
                'turn': true,
              },
              'assignee': {
                'id': 'a-1',
                'employee_id': 'benito',
                'user_id': 'benito',
                'name': 'Benito',
                'work': 'work',
              },
            },
          reply => {
              ...item,
              'thing': {'subject': 'job:job-2', 'work': 'reply', 'turn': true},
            },
          _ => item,
        },
    ])
      ..team = {
        'day': day,
        'people': [
          {
            'employee_id': 'aurora',
            'user_id': 'aurora',
            'name': 'Aurora',
            if (me == 'aurora') 'me': true,
            'here': true,
            'day': day,
          },
          {
            'employee_id': 'benito',
            'user_id': 'benito',
            'name': 'Benito',
            if (me == 'benito') 'me': true,
            'here': true,
            'day': day,
          },
        ],
      };
    bar = AgentTodayBar(service, providers: [
      ChangeNotifierProvider<ChatProvider>.value(value: team.chats),
    ]);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    NewScreens.showsNew = true;
    failure = null;
    asks = [];
    start();
  });

  tearDown(() {
    TeamStage.reset();
    TodayAsks.shared = TodayAsks();
    TodayLooks.shared = TodayLooks();
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = AgentTodayBar.desktop,
    Brightness brightness = Brightness.light,
  }) async {
    team.desk = size.width >= 600;
    await TeamPeople.shared.refresh();
    await bar.pump(tester, size: size, brightness: brightness);
  }

  final field = find.byKey(const ValueKey('today-ask-field'));
  final send = find.byKey(const ValueKey('today-ask-send'));
  final talks = find.byType(TodayAskTalk);
  final title = find.text('Marta · Marca Cuatro');
  final list = find.byKey(const PageStorageKey('agent-today'));

  /// La lista se dibuja a medida que baja.
  Future<void> reach(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 160,
          scrollable: find
              .descendant(of: list, matching: find.byType(Scrollable))
              .first);
    }
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
  }

  /// La que tiene otro está plegada bajo su nombre.
  Future<void> unfold(WidgetTester tester) async {
    if (title.evaluate().isNotEmpty) return;
    final rest = find.byKey(const ValueKey('agent-today-rest'));
    if (rest.evaluate().isNotEmpty) await bar.tap(tester, rest);
    final his = find.byKey(const ValueKey('today-others-benito'));
    await reach(tester, his);
    await bar.tap(tester, his);
    await reach(tester, title);
  }

  Future<void> open(WidgetTester tester) async {
    await unfold(tester);
    await bar.tap(tester, title.first);
  }

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('de la ficha a la fila: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await pump(tester, size: size, brightness: brightness);
        await open(tester);
        expect(talks, findsNothing);
        expect(find.text('Preguntarle a Benito'), findsOneWidget);
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await captureFrame('preguntar-1-ficha-$name');

        await tester.enterText(field, '¿La puedes dejar para hoy?');
        await tester.pump();
        await bar.tap(tester, send);
        final (called, params) =
            calls.firstWhere((one) => one.$1 != 'today_asks_v1');
        expect(called, 'today_ask_v1');
        expect(params['p_key'], crown);
        expect(params['p_to'], 'benito');
        expect(params['p_text'], '¿La puedes dejar para hoy?');
        expect(talks, findsOneWidget);
        expect(find.textContaining('le suena'), findsNothing,
            reason: 'ya le sonó: no se dice que le va a sonar');
        expect(tester.takeException(), isNull);
        await captureFrame('preguntar-2-enviada-$name');

        // Contestó: aunque la tenga otro, la fila sube a la vista.
        asks = [asked(answer: 'Sí, a las 6 está')];
        await TodayAsks.shared.look();
        await tester.pumpAndSettle();
        expect(find.text('Sí, a las 6 está'), findsOneWidget);
        await captureFrame('preguntar-3-contestada-$name');
        bar.toolbar.closeAssistantPage();
        await tester.pumpAndSettle();
        await tester.drag(list, const Offset(0, 2000));
        await tester.pumpAndSettle();
        await reach(tester, talks);
        expect(find.text('Sí, a las 6 está'), findsOneWidget);
        expect(find.text('Avisarle al cliente'), findsOneWidget);
        expect(find.byKey(const ValueKey('today-others-benito')), findsNothing);
        await captureFrame('preguntar-4-fila-$name');

        await bar.tap(tester, find.byKey(const ValueKey('today-ask-read')));
        expect(calls.last.$1, 'today_ask_read_v1');
        expect(talks, findsNothing, reason: 'la fila vuelve a su tamaño');
        // Al abrirla sigue ahí, para cualquiera.
        await open(tester);
        expect(talks, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('desde la cara de quien la tiene', (tester) async {
    await pump(tester);
    await unfold(tester);
    await bar.tap(tester,
        find.byKey(const ValueKey('today-holder-Marta · Marca Cuatro')));
    // Una sola caja a la vista: la de la nota.
    expect(field, findsNothing);
    final ask = find.byKey(const ValueKey('today-ask-open'));
    expect(find.text('Preguntarle a Benito'), findsOneWidget);
    await reach(tester, ask);
    await captureFrame('preguntar-5-cara');
    await bar.tap(tester, ask);
    await reach(tester, field);
    await tester.enterText(field, '¿Le falta algo?');
    await tester.pump();
    await bar.tap(tester, send);
    expect(calls.any((one) => one.$1 == 'today_ask_v1'), isTrue);
    expect(talks, findsOneWidget);
    // La que nadie tiene no ofrece a quién: eso va en su ficha.
    await tester.drag(list, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await bar.tap(
        tester, find.byKey(const ValueKey('today-holder-Responder a Pedro')));
    expect(find.byKey(const ValueKey('today-assign-$reply')), findsOneWidget);
    expect(field, findsNothing);
  });

  testWidgets('la que nadie tiene se le pregunta a quien está', (tester) async {
    await pump(tester);
    await bar.tap(tester, find.text('Responder a Pedro').first);
    // En la ficha de un chat la caja es la del cliente.
    expect(field, findsNothing);
    bar.toolbar.closeAssistantPage();
    await tester.pumpAndSettle();
    service.items = [
      for (final item in service.items)
        item['key'] == crown ? ({...item}..remove('assignee')) : item,
    ];
    await bar.today.refresh();
    await tester.pumpAndSettle();
    await reach(tester, title);
    await bar.tap(tester, title.first);
    expect(find.text('Preguntarle a Benito'), findsOneWidget);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await bar.tap(tester, find.byKey(const ValueKey('today-ask-who')));
    await bar.tap(tester, find.byKey(const ValueKey('today-ask-who-camila')));
    expect(find.text('Preguntarle a Camila'), findsOneWidget);
  });

  testWidgets('«Lo reviso» se ve, y todavía no es la respuesta',
      (tester) async {
    asks = [asked(answer: 'Lo reviso', answered: false)];
    await pump(tester);
    expect(talks, findsNothing, reason: 'sigue con lo de Benito');
    await unfold(tester);
    expect(find.text('Lo reviso'), findsOneWidget);
    expect(find.text('Entendido'), findsNothing);
    expect(find.text('Avisarle al cliente'), findsNothing);
  });

  testWidgets('si no sale queda escrita, y repetirla no la manda dos veces',
      (tester) async {
    await pump(tester);
    await open(tester);
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    failure = StateError('sin conexión');
    await tester.enterText(field, '¿Le falta algo?');
    await tester.pump();
    await bar.tap(tester, send);
    expect(find.text('No salió'), findsOneWidget);
    expect(find.text('¿Le falta algo?'), findsOneWidget);
    failure = null;
    await bar.tap(tester, send);
    expect(find.text('No salió'), findsNothing);
    expect(talks, findsOneWidget);
    final ids = [
      for (final (name, params) in calls)
        if (name == 'today_ask_v1') params['p_id']
    ];
    expect(ids, hasLength(2));
    expect(ids.toSet(), hasLength(1));
  });

  testWidgets(
      'a quien le preguntaron contesta ahí mismo, en el chat de los dos',
      (tester) async {
    start(me: 'benito');
    asks = [asked(answered: false)];
    await pump(tester, size: AgentTodayBar.phone);
    expect(talks, findsNothing, reason: 'en la lista la ve quien preguntó');
    await reach(tester, title);
    await bar.tap(tester, title.first);
    expect(talks, findsOneWidget);
    expect(find.text('Contestarle a Aurora'), findsOneWidget);
    await captureFrame('preguntar-6-contestar');
    await tester.enterText(field, 'Sí, a las 6 está');
    await tester.pump();
    await bar.tap(tester, send);
    final (text, metadata) = team.chats.sentMessages.single;
    expect(text, 'Sí, a las 6 está');
    expect((metadata['reply_to'] as Map)['message_id'], 'q1');
    expect(metadata['awaits_reply'], isFalse);
    expect(calls.any((one) => one.$1 == 'today_ask_v1'), isFalse);
  });

  testWidgets('al dueño le sube aunque el taller vaya aparte', (tester) async {
    asks = [asked(answer: 'Sí, a las 6 está')];
    service
      ..isOwner = true
      ..items = [
        {
          'key': 'month:2026-11',
          'kind': 'month_review',
          'group': 'calm',
          'audience': 'owner',
          'month': {'month': '2026-11', 'result': 170000, 'before': 236000},
        },
        ...service.items,
      ];
    await pump(tester);
    expect(find.byKey(const ValueKey('agent-today-rest')), findsOneWidget);
    await reach(tester, talks);
    expect(talks, findsOneWidget);
  });

  testWidgets('apagado, o en el computador de quien ya salió, no hay nada',
      (tester) async {
    asks = [];
    start(on: false);
    asks = [asked(answer: 'Sí, a las 6 está')];
    await pump(tester);
    expect(talks, findsNothing);
    await open(tester);
    expect(field, findsNothing);
    expect(talks, findsNothing);
    expect(calls, isEmpty);

    start(away: true);
    asks = [asked(answer: 'Sí, a las 6 está')];
    await pump(tester);
    await tester.pumpAndSettle();
    expect(talks, findsNothing);
    await open(tester);
    expect(field, findsNothing);
    expect(talks, findsNothing);
  });

  test('avisarle no borra lo que ya estaba escrito para ese cliente', () {
    final chats = RecordingChats();
    addTearDown(chats.dispose);
    chats.setConversationDraft('conv-1', 'Marta, una consulta');
    for (var i = 0; i < 2; i++) {
      chats.addConversationDraft('conv-1', 'La cadena llega mañana.',
          title: 'Aviso al cliente');
    }
    final draft = chats.getConversationDraft('conv-1')!;
    expect(draft.body, 'Marta, una consulta\n\nLa cadena llega mañana.');
    expect(draft.title, 'Aviso al cliente');
    expect(draft.subtitle, 'Sin enviar');
  });

  test('lo que se le deja escrito al cliente', () {
    final items = {
      for (final item in AgentToday.fromMap(service.json)!.items) item.key: item
    };
    TodayAsk said(String words) => TodayAsk.fromJson(asked(answer: words));
    expect(
        todayAskCustomerMessage(items[crown]!, said('La cadena llega mañana.')),
        'Hola Marta. De tu Marca Cuatro: la cadena llega mañana.');
    expect(todayAskCustomer(items[crown]!), 'Marta');
    expect(todayAskCustomer(items['order:o1:coming']!), isNull);
  });
}
