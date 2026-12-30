import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/today_claude.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/today_claude_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_claude_quote.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_glance_service.dart';
import 'package:vinabike_erp/modules/messaging/models/message_reply.dart';
import 'package:vinabike_erp/modules/messaging/services/chat_reply_service.dart';
import 'package:vinabike_erp/modules/tasks/services/today_handoff_service.dart';
import 'package:vinabike_erp/modules/tasks/widgets/today_faces.dart';
import 'package:vinabike_erp/shared/services/new_screens.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/whatsapp_send_receipt.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_chat_reply_service.dart';
import '../support/fake_job_glance_gateway.dart';
import '../support/fake_today_claude_service.dart';
import '../support/fake_today_handoff_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Claude como uno más del equipo en «Hoy»: se le pasa un presupuesto o una
/// respuesta, la fila queda en su lugar y vuelve para que una persona la apruebe
/// (20261231218000). Todo inventado, y no sale ningún mensaje.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  late FakeAgentTodayService service;
  late FakeTodayClaudeService claude;
  late FakeTodayHandoffService handoffs;
  late AgentTodayBar bar;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    NewScreens.showsNew = true;
    service = FakeAgentTodayService(items: _items())
      ..team = _team()
      ..taken = [];
    claude = FakeTodayClaudeService();
    handoffs = FakeTodayHandoffService();
    TodayClaudeService.shared = claude;
    TodayHandoffService.shared = handoffs;
    ChatReplyService.shared = FakeChatReplyService(const {});
    final before = JobGlanceService.shared;
    JobGlanceService.shared =
        JobGlanceService(gateway: FakeJobGlanceGateway([]));
    addTearDown(() => JobGlanceService.shared = before);
    bar = AgentTodayBar(service);
  });

  Finder give(String id) => find.byKey(ValueKey('today-assign-$id'));
  Finder holder(String title) =>
      find.byWidgetPredicate((w) => w is TodayHolderButton && w.about == title);
  const row = AgentTodayBar.run;
  const quote = 'job:j2:job_quote';
  const reply = 'chat:c4:9';

  Future<void> open(WidgetTester tester, String title) async {
    await tester.ensureVisible(holder(title));
    await tester.pump();
    await tester.tap(holder(title));
    await tester.pump();
  }

  testWidgets('apagado, a Claude no se le pasa nada', (tester) async {
    service.taken = null;
    await bar.pump(tester, size: AgentTodayBar.phone);
    await open(tester, 'Presupuesto para Pedro');
    expect(give('beto'), findsOneWidget);
    expect(give('claude'), findsNothing);
  });

  testWidgets('sólo se ofrece en lo que de verdad puede armar', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await open(tester, 'Presupuesto para Pedro');
    expect(give('claude'), findsOneWidget);
    expect(find.bySemanticsLabel('Claude, lo deja armado'), findsOneWidget);
    await captureFrame('claude-panel-telefono');
    await open(tester, 'Responder a Camila');
    expect(find.bySemanticsLabel('Claude, la deja escrita'), findsOneWidget);
    // El que ya tiene líneas se completa a mano, y una bici la entrega alguien.
    await open(tester, 'Presupuesto para Rosa');
    expect(give('beto'), findsOneWidget);
    expect(give('claude'), findsNothing);
    await open(tester, 'Marta · Marca Uno');
    expect(give('beto'), findsOneWidget);
    expect(give('claude'), findsNothing);
  });

  testWidgets('tocarlo se lo deja con la nota, y se deshace', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await open(tester, 'Presupuesto para Pedro');
    // La nota se pide: casi nunca hace falta.
    expect(find.byKey(const ValueKey('today-assign-note')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('today-assign-note-open')));
    await tester.pump();
    await tester.enterText(
        find.byKey(const ValueKey('today-assign-note')), 'con cadena nueva');
    await tester.pump();
    await tester.tap(give('claude'));
    await tester.pump();
    await tester.pump();
    final asked = claude.asked.single;
    expect(asked.note, 'con cadena nueva');
    expect(asked.asks.single.toMap(note: asked.note), {
      'key': quote,
      'kind': 'quote',
      'job': 'j2',
      'note': 'con cadena nueva',
    });
    expect(find.text('Claude lo está armando'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(claude.dropped, ['w-$quote']);
    expect(handoffs.sent, isEmpty);
  });

  testWidgets('lo que no puede armar lo dice en tres palabras', (tester) async {
    claude.refusals[quote] = 'falta revisarla';
    await bar.pump(tester, size: AgentTodayBar.phone);
    await open(tester, 'Presupuesto para Pedro');
    await tester.tap(give('claude'));
    await tester.pump();
    await tester.pump();
    expect(
      find.text('Claude no puede: falta revisarla · '
          'la nota puede decir qué cotizar'),
      findsOneWidget,
    );
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('varias juntas: toma las que puede y dice cuál no',
      (tester) async {
    claude.refusals[reply] = 'ya se contestó';
    await bar.pump(tester, size: AgentTodayBar.phone);
    await tester.longPress(find.text('Responder a Camila'));
    await tester.pump();
    await tester.tap(find.text('Presupuesto para Rosa'));
    await tester.pump(const Duration(milliseconds: 400));
    // El de Rosa ya tiene líneas: ése no se le ofrece.
    expect(find.bySemanticsLabel('Claude, puede 1 de 2'), findsOneWidget);
    await tester.tap(find.text('Presupuesto para Rosa'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(give('claude'));
    await tester.pump();
    await tester.pump();
    expect(claude.asked.single.asks.single.key, reply);
    expect(find.text('Claude no puede: ya se contestó'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('la fila queda en su lugar mientras la arma', (tester) async {
    service.taken = [
      _work(quote, 'quote', state: 'working', job: 'j2'),
      _work(reply, 'reply', state: 'failed', why: 'lo sabe una persona'),
    ];
    await bar.pumpWorking(tester);
    expect(find.textContaining('Claude · armándolo', findRichText: true),
        findsOneWidget);
    expect(
        find.textContaining('Claude no pudo: lo sabe una persona',
            findRichText: true),
        findsOneWidget);
    expect(find.bySemanticsLabel('Claude, 1, armando'), findsOneWidget);
    // La arma él: el botón de la fila no la hace otra vez.
    await tester.tap(row(quote), warnIfMissed: false);
    await tester.pump();
    expect(find.byType(AgentTodayClaudeQuote), findsNothing);
  });

  testWidgets('vuelve lista: se revisa, se saca una cosa y se manda',
      (tester) async {
    claude.total = 47000;
    service.taken = [_ready, _writing];
    await bar.pumpWorking(tester);
    expect(find.textContaining('Listo para aprobar', findRichText: true),
        findsOneWidget);
    expect(find.bySemanticsLabel('Claude, 1, por aprobar'), findsOneWidget);
    await captureFrame('claude-lista-telefono');
    await tester.tap(row(quote));
    await _settle(tester);
    expect(find.text('Presupuesto para Pedro Soto'), findsOneWidget);
    expect(find.text('Claude lo armó · 40 segundos'), findsOneWidget);
    expect(find.textContaining('\$61.900', findRichText: true), findsOneWidget);
    expect(find.text('Falta saber: disco 160 o 180'), findsOneWidget);
    await captureFrame('claude-ficha-telefono');
    await tester.tap(find.byKey(const ValueKey('agent-today-claude-line-1')));
    await tester.pump();
    expect(find.textContaining('\$47.000', findRichText: true), findsOneWidget);
    // La base saca la fila apenas el trabajo tiene su presupuesto mandado.
    await tester.tap(AgentTodayBar.action);
    await _settle(tester);
    expect(claude.added.single.id, 'w1');
    expect(claude.added.single.without, {1});
    expect(claude.sent.single, (jobId: 'j2', chatId: 'conv-2'));
    expect(find.text('Enviado'), findsOneWidget);
    expect(find.text('\$47.000 · 2 cosas'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('dejarlo en el trabajo no manda nada, y se deshace',
      (tester) async {
    claude.total = 61900;
    service.taken = [_ready];
    await bar.pumpWorking(tester);
    await tester.tap(row(quote));
    await _settle(tester);
    await tester.tap(AgentTodayBar.more);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('agent-today-claude-keep')));
    await _settle(tester);
    expect(claude.sent, isEmpty);
    expect(find.text('Quedó en el trabajo'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await _settle(tester);
    expect(claude.takenOut, ['w1']);
  });

  testWidgets('si no sale, dice que quedó en el trabajo', (tester) async {
    claude
      ..total = 61900
      ..answer =
          const JobQuoteSendResult.refused('El cliente no tiene celular');
    service.taken = [_ready];
    await bar.pumpWorking(tester);
    await tester.tap(row(quote));
    await _settle(tester);
    await tester.tap(AgentTodayBar.action);
    await _settle(tester);
    expect(find.text('Quedó en el trabajo, sin enviar'), findsOneWidget);
    expect(find.text('El cliente no tiene celular'), findsOneWidget);
  });

  testWidgets('se le pide un cambio y lo arma de nuevo', (tester) async {
    service.taken = [_ready];
    await bar.pumpWorking(tester);
    await tester.tap(row(quote));
    await _settle(tester);
    await tester.tap(AgentTodayBar.more);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('agent-today-claude-change')));
    await _settle(tester);
    await tester.enterText(
        find.byKey(const ValueKey('agent-today-claude-change-field')),
        'la cadena la trae él');
    // El botón termina de prenderse.
    await _settle(tester);
    await captureFrame('claude-cambio-telefono');
    service.taken = [_work(quote, 'quote', state: 'working', job: 'j2')];
    await tester.tap(find.text('Armarlo de nuevo'));
    await _settle(tester);
    expect(claude.asked.single.note, 'la cadena la trae él');
    expect(claude.asked.single.asks.single.key, quote);
    expect(claude.added, isEmpty);
    expect(find.byType(AgentTodayClaudeQuote), findsNothing);
    expect(find.text('Claude · armándolo'), findsOneWidget);
  });

  testWidgets('la pregunta queda escrita en el chat, sin mandarla',
      (tester) async {
    service.taken = [_ready];
    await bar.pumpWorking(tester);
    await tester.tap(row(quote));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('agent-today-claude-ask')));
    await _settle(tester);
    expect(bar.chats.getComposerDraft('conv-2')?.text,
        '¿Tus discos son de 160 o de 180?');
    expect(bar.toolbar.chats, ['conv-2']);
    expect(claude.sent, isEmpty);
    expect(claude.added, isEmpty);
  });

  testWidgets('lo que ya se estaba escribiendo en ese chat no se pierde',
      (tester) async {
    service.taken = [_ready];
    await bar.pumpWorking(tester);
    bar.chats.saveComposerDraft(
        'conv-2', const ChatComposerDraft(text: 'Hola Pedro'),
        session: bar.chats.composerSession);
    await tester.tap(row(quote));
    await _settle(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byKey(const ValueKey('agent-today-claude-ask')));
      await _settle(tester);
      expect(bar.chats.getComposerDraft('conv-2')?.text,
          'Hola Pedro\n\n¿Tus discos son de 160 o de 180?');
      bar.toolbar.openAssistant(tab: AssistantTab.item);
      await _settle(tester);
    }
  });

  testWidgets('si otra persona ya lo envió, dice enviado', (tester) async {
    claude
      ..total = 61900
      ..answer = const JobQuoteSendResult.refused(
          'El presupuesto salió hace un momento.',
          reason: 'sent_just_now');
    service.taken = [_ready];
    await bar.pumpWorking(tester);
    await tester.tap(row(quote));
    await _settle(tester);
    await tester.tap(AgentTodayBar.action);
    await _settle(tester);
    expect(find.text('Ya se había enviado'), findsOneWidget);
    expect(find.textContaining('sin enviar'), findsNothing);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('si no se pudo deshacer, lo dice', (tester) async {
    await bar.pump(tester, size: AgentTodayBar.phone);
    await open(tester, 'Presupuesto para Pedro');
    await tester.tap(give('claude'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    claude.error = StateError('sin red');
    await tester.tap(find.text('Deshacer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('No se pudo deshacer'), findsOneWidget);
    expect(claude.dropped, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
  });

  testWidgets('se le quita con «Nadie»', (tester) async {
    service.taken = [_writing];
    await bar.pumpWorking(tester);
    await tester.tap(holder('Responder a Camila'));
    await _settle(tester);
    expect(find.bySemanticsLabel('Claude, escribiéndola'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('today-assign-nobody')));
    await _settle(tester);
    expect(claude.dropped, ['w-$reply']);
    expect(handoffs.released, isEmpty);
  });

  testWidgets('tocar a Claude en el equipo deja sólo lo suyo', (tester) async {
    service.taken = [_ready, _writing];
    await bar.pumpWorking(tester);
    await tester.tap(find.byKey(const ValueKey('today-team-claude')));
    await tester.pump();
    expect(
      tester
          .widgetList<TodayHolderButton>(find.byType(TodayHolderButton))
          .map((one) => one.about),
      unorderedEquals(['Presupuesto para Pedro', 'Responder a Camila']),
    );
  });

  testWidgets('en el computador, claro y oscuro', (tester) async {
    for (final brightness in Brightness.values) {
      service.taken = [_ready, _writing];
      await bar.pumpWorking(tester,
          size: AgentTodayBar.desktop, brightness: brightness);
      await captureFrame('claude-lista-computador-${brightness.name}');
      await tester.tap(row(quote));
      await _settle(tester);
      await captureFrame('claude-ficha-computador-${brightness.name}');
    }
  });

  test('de lo que contesta la base, sólo lo que se le acaba de pasar', () {
    final taken = TodayClaudeTaken.fromMap({
      'works': [
        _work('otra', 'quote', state: 'working', job: 'j9'),
        _work(quote, 'quote', state: 'working', job: 'j2'),
        _work(reply, 'reply', state: 'failed', why: 'no pudo'),
      ],
      'refused': const [
        {'key': 'job:j7', 'why': 'falta revisarla'},
      ],
    }, const [
      TodayClaudeAsk.quote(quote, job: 'j2'),
      TodayClaudeAsk.reply(reply, chat: 'conv-4'),
    ]);
    expect(taken.works.map((work) => work.key), [quote]);
    expect(taken.refused, ['falta revisarla', 'no pudo']);
  });

  test('lo que no se entiende no rompe la lista', () {
    expect(TodayClaudeWork.byKey(null), isNull);
    expect(TodayClaudeWork.byKey({'works': 3}), isEmpty);
    expect(
      TodayClaudeWork.byKey({
        'works': [
          {'id': 'x', 'key': 'k', 'kind': 'order', 'state': 'ready'},
          {'id': 'y', 'key': 'k', 'kind': 'quote', 'state': 'used'},
        ],
      }),
      isEmpty,
    );
  });
}

/// Mientras arma algo su estrella gira: la pantalla nunca queda quieta.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

extension on AgentTodayBar {
  /// Como [pump], sin esperar a que todo quede quieto.
  Future<void> pumpWorking(
    WidgetTester tester, {
    Size size = AgentTodayBar.phone,
    Brightness brightness = Brightness.light,
  }) async {
    final taken = service.taken;
    service.taken = [];
    await pump(tester, size: size, brightness: brightness);
    service.taken = taken;
    await today.refresh();
    await _settle(tester);
  }
}

Map<String, Object?> _work(
  String key,
  String kind, {
  required String state,
  String? why,
  String? job,
}) =>
    {
      'id': 'w-$key',
      'key': key,
      'kind': kind,
      'state': state,
      if (why != null) 'why': why,
      if (job != null) 'job_id': job,
    };

final _ready = {
  'id': 'w1',
  'key': 'job:j2:job_quote',
  'kind': 'quote',
  'state': 'ready',
  'seconds': 40,
  'job_id': 'j2',
  'conversation_id': 'conv-2',
  'lines': [
    {
      'product_id': 'p1',
      'name': 'Cadena 9 velocidades',
      'service': false,
      'quantity': 1,
      'unit': 14900,
      'total': 14900,
      'stock': 3,
      'why': 'calza con 9 velocidades',
    },
    {
      'product_id': 'p2',
      'name': 'Pastillas de freno',
      'service': false,
      'quantity': 2,
      'side': 'both',
      'unit': 8500,
      'total': 17000,
      'stock': 6,
    },
    {
      'product_id': 'p3',
      'name': 'Mantención completa',
      'service': true,
      'quantity': 1,
      'unit': 30000,
      'total': 30000,
      'why': 'la pidió por chat',
    },
  ],
  'unknown': [
    {
      'what': 'disco 160 o 180',
      'who': 'customer',
      'ask': '¿Tus discos son de 160 o de 180?',
    },
  ],
};

final _writing = {
  ..._work('chat:c4:9', 'reply', state: 'working'),
  'conversation_id': 'conv-4',
};

Map<String, Object?> _thing(String subject, String work) => {
      'thing': {'subject': subject, 'work': work, 'turn': true},
    };

List<Map<String, Object?>> _items() => [
      {
        'key': 'job:j1:job_pickup',
        'kind': 'job_pickup',
        'group': 'pickup',
        'customer': {'id': 'c1', 'name': 'Marta Díaz'},
        'job': {
          'id': 'j1',
          'number': 'PG-1',
          'bike': 'Marca Uno',
          'stage': 'para_retirar',
          'step': 'deliver',
          'total': 52000,
          'balance': 52000,
        },
        ..._thing('job:j1', 'deliver'),
      },
      {
        'key': 'job:j2:job_quote',
        'kind': 'job_quote',
        'group': 'first',
        'customer': {'id': 'c2', 'name': 'Pedro Soto'},
        'conversation_id': 'conv-2',
        'job': {
          'id': 'j2',
          'number': 'PG-2',
          'bike': 'Marca Dos',
          'stage': 'recepcion',
          'step': 'prepare_quote',
          'total': 0,
        },
        ..._thing('job:j2', 'quote'),
      },
      {
        'key': 'chat:c4:9',
        'kind': 'chat_reply',
        'group': 'first',
        'customer': {'id': 'c4', 'name': 'Camila Rojas'},
        'conversation_id': 'conv-4',
        'chat': {'text': '¿Tienen cámaras 29?', 'at': '2026-12-16T14:00:00Z'},
        ..._thing('chat:c4', 'reply'),
      },
      {
        'key': 'job:j5:job_quote',
        'kind': 'job_quote',
        'group': 'first',
        'customer': {'id': 'c5', 'name': 'Rosa León'},
        'job': {
          'id': 'j5',
          'number': 'PG-5',
          'bike': 'Marca Cinco',
          'stage': 'recepcion',
          'step': 'send_quote',
          'total': 48000,
        },
        ..._thing('job:j5', 'quote'),
      },
    ];

/// Ana, que mira, y Beto.
Map<String, Object?> _team() => {
      'day': '2026-12-16',
      'people': [
        {
          'employee_id': 'ana',
          'user_id': 'u-ana',
          'name': 'Ana',
          'me': true,
          'here': true,
          'until': '2026-12-16T17:00:00Z',
          'day': '2026-12-16',
        },
        {
          'employee_id': 'beto',
          'user_id': 'u-beto',
          'name': 'Beto',
          'mechanic': true,
          'here': true,
          'until': '2026-12-16T22:00:00Z',
          'day': '2026-12-16',
        },
      ],
    };
