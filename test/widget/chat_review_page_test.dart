import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/chat_review_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/chat_review_note.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// Answers like `chat_review_overview_v1`, `chat_review_set_mode_v1` and
/// `chat_review_action_command_v1` (20261203010000) without a database.
/// Every name, number and quote is invented.
class _FakeReviews implements ChatReviewService {
  _FakeReviews({
    this.mode = 'act',
    this.canEdit = true,
    this.failure,
    this.chatsCostUsd,
    List<Map<String, dynamic>>? items,
  }) : items = items ?? _defaultItems();

  String mode;
  final bool canEdit;
  final double? chatsCostUsd;
  final Map<String, dynamic>? failure;
  final List<Map<String, dynamic>> items;
  final commands = <String>[];
  final modes = <ChatReviewMode>[];

  /// Lo que el ERP ya muestra hecho cuando alguien toca «Aplicar»: la base
  /// descarta la acción con su motivo en vez de aplicarla.
  final alreadyDone = <String, String>{};

  static Map<String, dynamic> _item(
    String id,
    String kind,
    String state, {
    Map<String, dynamic> payload = const {},
    Map<String, dynamic> result = const {},
    String number = 'TR-0101',
    String quotation = 'pending',
    String at = '2026-12-02T19:16:00Z',
    String reason = 'Quedó claro en el chat.',
    String quote = 'dale, hágale nomás',
    Map<String, dynamic>? task,
  }) =>
      {
        'id': id,
        'kind': kind,
        'state': state,
        'confidence': state == 'proposed' ? 'media' : 'alta',
        'quote': quote,
        'reason': reason,
        'payload': payload,
        'result': result,
        'conversation_id': 'conv-$number',
        'created_at': at,
        'job': {
          'id': 'job-$number',
          'number': number,
          'status': 'COMENZAR',
          'bike': 'Trek Marlin 5',
          'quotation_status': quotation,
          'total': 140000,
        },
        'customer': {'id': 'c-$number', 'name': 'Camila Rojas'},
        'evidence': {'message_id': 'm-$id', 'at': at, 'from': 'cliente'},
        if (task != null) 'task': task,
      };

  static List<Map<String, dynamic>> _defaultItems() => [
        _item('yes', 'quote_approval', 'applied', result: {
          'total': 140000,
          'moved_to_name': 'COMENZAR',
        }),
        _item('date', 'deadline', 'applied',
            payload: {'plazo': '2026-12-05 11:00'},
            result: {'deadline': '2026-12-05T14:00:00Z'},
            quote: 'la paso a buscar el sábado en la mañana'),
        _item('extra', 'task', 'applied',
            number: 'TR-0102',
            payload: {
              'tarea_titulo': 'Agregar caliper y disco a TR-0102',
              'tarea_tipo': 'adicional',
              'erp': r'Las líneas suman $16.000 y no hay caliper ni disco.',
              'lineas': [
                {
                  'nombre': 'Caliper mecánico',
                  'sku': 'CAL-1',
                  'cantidad': 1,
                  'precio': 10000,
                },
                {'nombre': 'Disco 160 mm', 'cantidad': 1, 'precio': 15000},
              ],
            },
            result: {'task_id': 'task-1'},
            task: {'id': 'task-1', 'status': 'pending'},
            quote: 'el caliper a 10 y el disco a 15'),
        _item('doubt', 'quote_approval', 'proposed',
            number: 'TR-0099',
            at: '2026-12-01T18:06:00Z',
            payload: {
              'erp': 'Sigue en ESPERANDO_APROBACION desde ayer a las 15:58.',
            },
            reason: 'Aceptó un monto distinto al de las líneas del trabajo.',
            quote: 'ese sí lo puedo pagar'),
        _item('gone', 'deadline', 'undone',
            number: 'TR-0098',
            at: '2026-11-30T19:08:00Z',
            payload: {'plazo': '2026-12-01 18:00'}),
        _item('noop', 'quote_approval', 'skipped',
            number: 'TR-0097', result: {'skip_reason': 'already_approved'}),
      ];

  Map<String, dynamic> _data() => {
        'mode': mode,
        'can_edit': canEdit,
        'enabled': true,
        'quiet_minutes': 10,
        'last_review_at': '2026-12-02T22:58:00Z',
        'month_cost_usd': chatsCostUsd == null ? 0.42 : 9.8,
        if (chatsCostUsd != null) 'month_chats_cost_usd': chatsCostUsd,
        'month_cap_usd': 60,
        if (failure != null) 'failure': failure,
        'items': items,
      };

  @override
  Future<ChatReviewOverview> load() async =>
      ChatReviewOverview.fromMap(_data());

  @override
  Future<ChatReviewOverview> setMode(ChatReviewMode next) async {
    modes.add(next);
    mode = next.code;
    return ChatReviewOverview.fromMap(_data());
  }

  @override
  Future<ChatReviewItem> command(
    String actionId,
    ChatReviewCommand command,
  ) async {
    commands.add('${command.code}:$actionId');
    final item = items.firstWhere((item) => item['id'] == actionId);
    final done = alreadyDone[actionId];
    if (command == ChatReviewCommand.apply && done != null) {
      item['state'] = 'skipped';
      item['result'] = {'skip_reason': done};
      return ChatReviewItem.fromMap(item)!;
    }
    item['state'] = switch (command) {
      ChatReviewCommand.apply => 'applied',
      ChatReviewCommand.dismiss => 'skipped',
      ChatReviewCommand.undo => 'undone',
      _ => item['state'],
    };
    return ChatReviewItem.fromMap(item)!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Roboto');
    for (final asset in const <String>[
      'assets/fonts/Barlow-Regular.ttf',
      'assets/fonts/Barlow-Medium.ttf',
      'assets/fonts/Barlow-SemiBold.ttf',
    ]) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
    final icons =
        File('${Platform.environment['FLUTTER_ROOT'] ?? '.fvm/flutter_sdk'}'
            '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final bytes = icons.readAsBytesSync();
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.view(bytes.buffer))))
          .load();
    }
  });

  final now = DateTime.parse('2026-12-02T23:30:00Z').toLocal();
  final opened = <String>[];

  Future<void> open(
    WidgetTester tester,
    ChatReviewService service, {
    Size size = const Size(1440, 900),
    Brightness brightness = Brightness.light,
  }) async {
    opened.clear();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget stub(GoRouterState state) {
      opened.add(state.uri.toString());
      return const Scaffold(body: Text('otra pantalla'));
    }

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(
            body: ChatReviewView(service: service, now: () => now),
          ),
        ),
        GoRoute(path: '/chat', builder: (_, state) => stub(state)),
        GoRoute(path: '/taller/pegas/:id', builder: (_, state) => stub(state)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: brightness,
      ),
      routerConfig: router,
    ));
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('chat-review-$id'));
  Finder inRow(String id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));

  testWidgets('the month compares the whole ERP with the cap, chats apart',
      (tester) async {
    await open(tester, _FakeReviews(chatsCostUsd: 1.67));
    expect(
      find.textContaining(
          r'diciembre, todo el ERP: US$9,80 de US$60 (chats: US$1,67)'),
      findsOneWidget,
    );
  });

  testWidgets(
      'the list says what Claude registered, what waits and how it is going',
      (tester) async {
    await open(tester, _FakeReviews());

    expect(find.text('Claude en los chats'), findsOneWidget);
    expect(find.text('Revisando'), findsOneWidget);
    expect(
      find.textContaining(r'diciembre: US$0,42 de US$60'),
      findsOneWidget,
    );
    expect(
      find.text(r'Registró el sí al presupuesto · $140.000'),
      findsOneWidget,
    );
    expect(inRow('yes', 'Registrado'), findsOneWidget);
    expect(inRow('yes', 'Deshacer'), findsOneWidget);
    expect(inRow('extra', 'Tarea creada'), findsOneWidget);
    expect(inRow('extra', 'Agregar al trabajo'), findsOneWidget);
    expect(
      find.text(r'¿Registrar el sí al presupuesto por $140.000?'),
      findsOneWidget,
    );
    expect(
      find.text('Aceptó un monto distinto al de las líneas del trabajo.'),
      findsOneWidget,
      reason: 'what waits says what there is to square',
    );
    expect(inRow('doubt', 'Aplicar'), findsOneWidget);
    expect(inRow('doubt', 'Descartar'), findsOneWidget);
    // Lo que Claude comprobó en el ERP va con lo que alguien tiene que
    // decidir o hacer; lo ya registrado no lo repite.
    expect(
      find.descendant(
        of: row('doubt'),
        matching: find.textContaining(
          'En el ERP: Sigue en ESPERANDO_APROBACION desde ayer a las 15:58.',
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: row('extra'),
        matching: find.textContaining(
          r'En el ERP: Las líneas suman $16.000',
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: row('yes'),
        matching: find.textContaining('En el ERP', findRichText: true),
      ),
      findsNothing,
    );
    // Lo deshecho vive en su pestaña; lo que no necesitó nada, en ninguna.
    expect(row('gone'), findsNothing);
    expect(row('noop'), findsNothing);
    expect(
      find.text(chatReviewDayHeading(
        DateTime.parse('2026-12-02T19:16:00Z').toLocal(),
        today: now,
      )),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('each tab is one reading of the same actions', (tester) async {
    await open(tester, _FakeReviews());
    expect(row('yes'), findsOneWidget);

    // «Por revisar» y «Deshecho» también son el estado de una fila: la
    // pestaña se toca por su llave.
    await tester.tap(find.byKey(const Key('vb-view-tab-_ReviewTab.review')));
    await tester.pumpAndSettle();
    expect(row('doubt'), findsOneWidget);
    expect(row('yes'), findsNothing);

    await tester.tap(find.byKey(const Key('vb-view-tab-_ReviewTab.tasks')));
    await tester.pumpAndSettle();
    expect(row('extra'), findsOneWidget);
    expect(row('doubt'), findsNothing);

    await tester.tap(find.byKey(const Key('vb-view-tab-_ReviewTab.reverted')));
    await tester.pumpAndSettle();
    expect(row('gone'), findsOneWidget);
    expect(inRow('gone', 'Deshecho'), findsOneWidget);
    expect(
      find.descendant(of: row('gone'), matching: find.text('Deshacer')),
      findsNothing,
      reason: 'what was undone has no action left',
    );
  });

  testWidgets('a person undoes, applies and dismisses', (tester) async {
    final service = _FakeReviews();
    await open(tester, service);

    await tester.tap(inRow('date', 'Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands, ['undo:date']);
    expect(row('date'), findsNothing, reason: 'it moved to «Deshecho»');
    expect(find.text('Deshecho.'), findsOneWidget);

    await tester.tap(inRow('doubt', 'Aplicar'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'apply:doubt');
    expect(inRow('doubt', 'Registrado'), findsOneWidget);

    service.items.firstWhere((item) => item['id'] == 'doubt')['state'] =
        'proposed';
    await open(tester, service);
    await tester.tap(inRow('doubt', 'Descartar'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'dismiss:doubt');
    expect(row('doubt'), findsNothing);
  });

  testWidgets('applying what the ERP already shows done says so and drops it',
      (tester) async {
    final service = _FakeReviews()..alreadyDone['doubt'] = 'already_started';
    await open(tester, service);

    await tester.tap(inRow('doubt', 'Aplicar'));
    await tester.pumpAndSettle();
    expect(service.commands, ['apply:doubt']);
    expect(row('doubt'), findsNothing);
    expect(
      find.text('El trabajo ya está en marcha: no falta nada.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an admin changes how Claude works; anyone else only reads it',
      (tester) async {
    final service = _FakeReviews();
    await open(tester, service);
    await tester.tap(find.text('Sólo propone'));
    await tester.pumpAndSettle();
    expect(service.modes, [ChatReviewMode.shadow]);
    expect(
      find.text(
          'Claude sólo propone: nada cambia hasta que alguien lo aplique.'),
      findsOneWidget,
    );

    final readOnly = _FakeReviews(canEdit: false);
    await open(tester, readOnly);
    await tester.tap(find.text('Apagado'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(readOnly.modes, isEmpty);
  });

  testWidgets('when Claude stops, the page says since when, why and where',
      (tester) async {
    await open(
      tester,
      _FakeReviews(failure: {
        'code': 'sin_saldo',
        'since': '2026-12-02T17:20:00Z',
        'count': 4,
      }),
    );
    expect(find.text('Revisando'), findsNothing);
    expect(
      find.textContaining('se acabó el crédito de Claude de este mes'),
      findsOneWidget,
    );
    expect(find.text('Abrir la Consola de Claude'), findsOneWidget);

    await open(tester, _FakeReviews(mode: 'off'));
    expect(find.text('Apagado'), findsNWidgets(2),
        reason: 'the mode and the status line');
    expect(
      find.textContaining('Claude no está leyendo los chats'),
      findsOneWidget,
    );
  });

  testWidgets('the proof opens its chat and an extra opens its job',
      (tester) async {
    await open(tester, _FakeReviews());
    await tester.tap(find
        .descendant(of: row('yes'), matching: find.text('Ver en el chat'))
        .first);
    await tester.pumpAndSettle();
    expect(opened, ['/chat?conversation=conv-TR-0101']);

    await open(tester, _FakeReviews());
    await tester.tap(inRow('extra', 'Agregar al trabajo'));
    await tester.pumpAndSettle();
    expect(opened, ['/taller/pegas/job-TR-0102?tab=products&claude=extra']);
  });

  testWidgets('it fits a phone and reads in the dark', (tester) async {
    await open(tester, _FakeReviews(), size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    // En el teléfono el nombre va en la barra de la app, no dos veces.
    expect(find.text('Claude en los chats'), findsNothing);
    expect(
      find.textContaining('lo compara con lo que el ERP ya tiene'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      inRow('doubt', 'Aplicar'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final apply = tester.getSize(find
        .ancestor(
          of: inRow('doubt', 'Aplicar'),
          matching: find.byWidgetPredicate((widget) => widget is InkWell),
        )
        .first);
    expect(apply.height, greaterThanOrEqualTo(44),
        reason: 'a finger-sized target on the phone');
    expect(tester.takeException(), isNull);

    await open(
      tester,
      _FakeReviews(),
      size: const Size(390, 844),
      brightness: Brightness.dark,
    );
    expect(tester.takeException(), isNull);
    await open(tester, _FakeReviews(), brightness: Brightness.dark);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a note under a message says what Claude did, with its undo',
      (tester) async {
    final item = ChatReviewItem.fromMap(_FakeReviews._defaultItems().first)!;
    final extra = ChatReviewItem.fromMap(_FakeReviews._defaultItems()[2])!;
    final doubt = ChatReviewItem.fromMap(_FakeReviews._defaultItems()[3])!;
    final taps = <String>[];

    Future<void> pump(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: ListView(
            children: [
              ChatReviewNote(item: item, onUndo: () => taps.add('undo')),
              ChatReviewNote(
                item: extra,
                onUndo: () => taps.add('undo-extra'),
                onAddLines: () => taps.add('lines'),
              ),
              ChatReviewNote(
                item: doubt,
                onApply: () => taps.add('apply'),
                onDismiss: () => taps.add('dismiss'),
              ),
              ChatReviewNote(
                item: item,
                style: ChatReviewNoteStyle.form,
                onUndo: () => taps.add('undo-form'),
              ),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await pump(const Size(1200, 800));
    expect(
      find.textContaining(
          r'Claude registró el sí al presupuesto · $140.000 y pasó el trabajo a COMENZAR',
          findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Camila escribió «dale, hágale nomás»',
          findRichText: true),
      findsOneWidget,
      reason: 'in the job form the note carries the customer\'s words',
    );
    await tester.tap(find.text('Agregar al trabajo'));
    await tester.tap(find.text('Aplicar'));
    await tester.tap(find.text('Descartar'));
    await tester.tap(find.text('Deshacer').first);
    expect(taps, ['lines', 'apply', 'dismiss', 'undo']);
    expect(tester.takeException(), isNull);

    await pump(const Size(390, 844));
    expect(tester.takeException(), isNull);
    final add = tester.getSize(find
        .ancestor(
          of: find.text('Agregar al trabajo'),
          matching: find.byWidgetPredicate((widget) => widget is InkWell),
        )
        .first);
    expect(add.height, greaterThanOrEqualTo(44));
  });
}
