import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_service.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/chat_review_note.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/chat_review_view.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_button.dart';
import 'package:vinabike_erp/shared/widgets/vb_segmented.dart';

import '../support/fake_chat_review_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// «Claude en los chats» a página completa (`/taller/claude`). La pestaña del
/// Asistente IA dibuja esta misma vista: `ai_assistant_panel_test.dart`.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  final now = DateTime.parse('2026-12-02T23:30:00Z').toLocal();
  final opened = <String>[];
  late RightToolbarService toolbar;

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
          builder: (_, __) => Scaffold(body: ChatReviewView(now: () => now)),
        ),
        GoRoute(path: '/chat', builder: (_, state) => stub(state)),
        GoRoute(path: '/taller/pegas/:id', builder: (_, state) => stub(state)),
      ],
    );
    addTearDown(router.dispose);
    toolbar = RightToolbarService();
    await tester.pumpWidget(MultiProvider(
      // Cada apertura es una app nueva, con su propia lectura.
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider(
          create: (_) => ChatReviewController(service: service),
        ),
        ChangeNotifierProvider.value(value: toolbar),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: brightness,
        ),
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('chat-review-$id'));
  Finder inRow(String id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));
  Finder rowSays(String id, String text) => find.descendant(
        of: row(id),
        matching: find.textContaining(text, findRichText: true),
      );
  Finder filter(ChatReviewFilter value) =>
      find.byKey(Key('vb-view-tab-$value'));

  /// Cómo trabaja Claude: la línea que se abre.
  final line = find.byKey(const ValueKey('claude-acts-toggle'));
  Finder lineSays(String text) => find.descendant(
        of: line,
        matching: find.textContaining(text, findRichText: true),
      );

  /// Lo que se hace a veces está en «⋯».
  Future<void> openMore(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(ValueKey('chat-review-more-$id')));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String id, String label) async {
    await openMore(tester, id);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('the month compares the whole ERP with the cap, chats apart',
      (tester) async {
    await open(tester, FakeChatReviewService(chatsCostUsd: 1.67));
    expect(find.textContaining('de US\$60'), findsNothing,
        reason: 'el gasto se mira rara vez: está un toque más adentro');
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(
      find.text(r'Diciembre · Chats US$1,67 · ERP US$9,80 de US$60'),
      findsOneWidget,
    );
  });

  testWidgets(
      'the list says what Claude registered, what waits and how it is going',
      (tester) async {
    await open(tester, FakeChatReviewService());

    expect(find.text('Claude en los chats'), findsOneWidget);
    expect(lineSays('Actúa solo'), findsOneWidget);
    expect(find.byType(VbSegmented<ChatReviewMode>), findsNothing);
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.byType(VbSegmented<ChatReviewMode>), findsOneWidget);
    expect(find.textContaining('Última revisión hoy '), findsOneWidget);
    expect(find.text(r'Diciembre · US$0,42 de US$60'), findsOneWidget);
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.byType(VbSegmented<ChatReviewMode>), findsNothing);

    // Qué es, de quién, con qué mensaje y en qué quedó.
    expect(
        inRow('yes', r'Aprobación del presupuesto · $140.000'), findsOneWidget);
    expect(
        inRow('yes', 'Camila Rojas · Trek Marlin 5 · TR-0101'), findsOneWidget);
    expect(
      rowSays(
        'yes',
        '«dale, hágale nomás»  Camila '
            '${chatReviewClock(DateTime.parse('2026-12-02T19:16:00Z').toLocal())}',
      ),
      findsOneWidget,
    );
    expect(inRow('yes', 'Registrada · pasó a COMENZAR'), findsOneWidget);
    expect(inRow('extra', 'Agregar caliper y disco a TR-0102'), findsOneWidget);
    expect(rowSays('extra', 'Tarea abierta'), findsOneWidget);
    expect(inRow('extra', 'Agregar al trabajo'), findsOneWidget);

    // Lo que espera se titula igual que lo hecho: su botón lo distingue.
    expect(inRow('doubt', r'Aprobación del presupuesto · $140.000'),
        findsOneWidget);
    expect(
      rowSays('doubt', 'Aceptó un monto distinto al de las líneas'),
      findsOneWidget,
      reason: 'what waits says what there is to square',
    );

    // Lo que Claude comprobó en el ERP va con lo que alguien tiene que
    // decidir o hacer; lo ya registrado no lo repite.
    expect(
      rowSays('doubt', 'Sigue en ESPERANDO_APROBACION desde ayer a las 15:58.'),
      findsOneWidget,
    );
    expect(rowSays('extra', r'Las líneas suman $16.000'), findsOneWidget);

    // Un solo botón por fila, y sólo si falta algo; el resto, en «⋯».
    for (final (id, buttons) in [('yes', 0), ('extra', 1), ('doubt', 1)]) {
      expect(find.descendant(of: row(id), matching: find.byType(VbButton)),
          findsNWidgets(buttons),
          reason: id);
    }
    expect(inRow('doubt', 'Aplicar'), findsOneWidget);
    for (final hidden in ['Deshacer', 'Descartar', 'Ver en el chat']) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    await openMore(tester, 'doubt');
    for (final option in ['Ver en el chat', 'Abrir el trabajo', 'Descartar']) {
      expect(find.text(option), findsOneWidget, reason: option);
    }
    expect(find.text('Deshacer'), findsNothing);
    await tester.tapAt(const Offset(5, 890));
    await tester.pumpAndSettle();
    // Los botones quedan del mismo ancho y a la misma línea.
    Rect button(String id) => tester
        .getRect(find.descendant(of: row(id), matching: find.byType(VbButton)));
    expect(button('extra').width, button('doubt').width);
    expect(button('extra').right, button('doubt').right);

    // Lo que no necesitó nada no está; lo deshecho queda con los demás.
    expect(row('gone'), findsOneWidget);
    expect(row('noop'), findsNothing);
    // Lo que alguien tiene que decidir va primero, aunque sea de ayer.
    expect(tester.getTopLeft(row('doubt')).dy,
        lessThan(tester.getTopLeft(row('yes')).dy));
    expect(
      find.text(chatReviewDayHeading(
        DateTime.parse('2026-12-02T19:16:00Z').toLocal(),
        today: now,
      )),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('it speaks in labels and figures, not in sentences',
      (tester) async {
    for (final size in const [Size(1440, 900), Size(390, 844)]) {
      for (final service in [
        FakeChatReviewService(),
        FakeChatReviewService(items: []),
        FakeChatReviewService(mode: 'off', items: []),
      ]) {
        await open(tester, service, size: size);
        for (final said in [
          '¿',
          'Claude registra',
          'aparece aquí',
          'Lee cada'
        ]) {
          expect(find.textContaining(said, findRichText: true), findsNothing,
              reason: '«$said» en $size');
        }
      }
    }
    expect(find.text('Sin registros'), findsOneWidget);
    await tester.tap(filter(ChatReviewFilter.review));
    await tester.pumpAndSettle();
    expect(find.text('Nada por revisar'), findsOneWidget);
  });

  testWidgets('each filter is one reading of the same actions', (tester) async {
    await open(tester, FakeChatReviewService());
    expect(row('yes'), findsOneWidget);

    // «Por revisar» y «Deshecho» también son el estado de una fila: el
    // filtro se toca por su llave.
    await tester.tap(filter(ChatReviewFilter.review));
    await tester.pumpAndSettle();
    expect(row('doubt'), findsOneWidget);
    expect(row('yes'), findsNothing);

    // Lo que registró sin que nadie apretara.
    await tester.tap(filter(ChatReviewFilter.alone));
    await tester.pumpAndSettle();
    expect(find.text('Nada hecho solo'), findsOneWidget);

    await tester.tap(filter(ChatReviewFilter.all));
    await tester.pumpAndSettle();
    expect(inRow('gone', 'Deshecho'), findsOneWidget);
    await openMore(tester, 'gone');
    expect(find.text('Deshacer'), findsNothing,
        reason: 'what was undone has no action left');
  });

  testWidgets('a person undoes, applies and dismisses', (tester) async {
    final service = FakeChatReviewService();
    await open(tester, service);

    await choose(tester, 'date', 'Deshacer');
    expect(service.commands, ['undo:date']);
    expect(inRow('date', 'Deshecho'), findsOneWidget);
    expect(find.text('Deshecho.'), findsOneWidget);

    await tester.tap(inRow('doubt', 'Aplicar'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'apply:doubt');
    expect(inRow('doubt', 'Registrada'), findsOneWidget);

    service.items.firstWhere((item) => item['id'] == 'doubt')['state'] =
        'proposed';
    await open(tester, service);
    await choose(tester, 'doubt', 'Descartar');
    expect(service.commands.last, 'dismiss:doubt');
    expect(inRow('doubt', 'Aplicar'), findsNothing);
    expect(inRow('doubt', 'Descartado'), findsOneWidget);
  });

  testWidgets('applying what the ERP already shows done says so and drops it',
      (tester) async {
    final service = FakeChatReviewService()
      ..alreadyDone['doubt'] = 'already_started';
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
    ChatReviewMode shown() => tester
        .widget<VbSegmented<ChatReviewMode>>(
            find.byType(VbSegmented<ChatReviewMode>))
        .value;

    final service = FakeChatReviewService();
    await open(tester, service);
    await tester.tap(line);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sólo propone'));
    await tester.pump();
    expect(shown(), ChatReviewMode.shadow, reason: 'it answers at once');
    await tester.pumpAndSettle();
    expect(service.modes, [ChatReviewMode.shadow]);
    expect(shown(), ChatReviewMode.shadow);
    expect(lineSays('Sólo propone'), findsOneWidget);

    // Si no se pudo guardar, vuelve a lo que es.
    service.modeError = StateError('Sin conexión.');
    await tester.tap(find.text('Actúa solo'));
    await tester.pumpAndSettle();
    expect(shown(), ChatReviewMode.shadow);
    expect(find.text('Sin conexión.'), findsOneWidget);

    final readOnly = FakeChatReviewService(canEdit: false);
    await open(tester, readOnly);
    await tester.tap(line);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apagado'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(readOnly.modes, isEmpty);
  });

  testWidgets('when Claude stops, the page says since when, why and where',
      (tester) async {
    await open(
      tester,
      FakeChatReviewService(failure: {
        'code': 'sin_saldo',
        'since': '2026-12-02T17:20:00Z',
        'count': 4,
      }),
    );
    expect(
      find.textContaining('Crédito de Claude agotado · sin revisar desde hoy '),
      findsOneWidget,
    );
    expect(find.text('Abrir la Consola de Claude'), findsOneWidget);

    await open(tester, FakeChatReviewService(mode: 'off'));
    expect(lineSays('Apagado'), findsOneWidget);
  });

  testWidgets('when the list cannot be read it says so and can be retried',
      (tester) async {
    final service = FakeChatReviewService()..loadError = Exception('red');
    await open(tester, service);
    expect(find.text('No se pudo leer la lista'), findsOneWidget);

    service.loadError = null;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(row('yes'), findsOneWidget);
  });

  testWidgets('the proof opens its chat in the toolbar, an extra opens its job',
      (tester) async {
    await open(tester, FakeChatReviewService());
    // Tocando lo que se dijo, o desde «⋯».
    for (final go in <Future<void> Function()>[
      () => tester.tap(find.byKey(const ValueKey('chat-review-quote-yes'))),
      () => choose(tester, 'yes', 'Ver en el chat'),
    ]) {
      await go();
      await tester.pumpAndSettle();
      expect(toolbar.activeTool, ToolbarTool.messages);
      expect(
        toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
        'conv-TR-0101',
      );
      expect(opened, isEmpty, reason: 'the page stays where it was');
    }

    await tester.tap(inRow('extra', 'Agregar al trabajo'));
    await tester.pumpAndSettle();
    expect(opened, ['/taller/pegas/job-TR-0102?tab=products&claude=extra']);
  });

  testWidgets('a long reason folds, and one tap reads it whole',
      (tester) async {
    const long = 'Después del resumen que mandó el taller, el cliente aprobó '
        'todo sin condiciones, aunque pidió que le confirmen si los rayos '
        'traseros van aparte o si no hacen falta, porque el presupuesto trae '
        'únicamente el centrado de la rueda y nadie se lo ha respondido.';
    await open(
      tester,
      FakeChatReviewService(items: [
        FakeChatReviewService.item('doubt', 'quote_approval', 'proposed',
            reason: long),
      ]),
      size: const Size(390, 844),
    );
    final text = find.descendant(
      of: row('doubt'),
      matching: find.textContaining('Después del resumen', findRichText: true),
    );
    final folded = tester.getSize(text).height;
    await tester.tap(text);
    await tester.pumpAndSettle();
    expect(tester.getSize(text).height, greaterThan(folded * 1.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('it fits a phone and reads in the dark', (tester) async {
    await open(tester, FakeChatReviewService(), size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    // En el teléfono el nombre va en la barra de la app, no dos veces.
    expect(find.text('Claude en los chats'), findsNothing);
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

    for (final size in const [
      Size(320, 720),
      Size(390, 844),
      Size(820, 1180),
      Size(1440, 900),
    ]) {
      for (final brightness in Brightness.values) {
        await open(
          tester,
          FakeChatReviewService(chatsCostUsd: 1.67, failure: {
            'code': 'tope_mensual',
            'since': '2026-12-02T17:20:00Z',
            'count': 1,
          }),
          size: size,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull, reason: '$size $brightness');
      }
    }
  });

  Finder toggle(String code) => find.byKey(ValueKey('claude-act-$code'));
  bool isOn(WidgetTester tester, String code) =>
      tester.widget<Switch>(toggle(code)).value;

  /// Un paso que Claude marcó, uno que la base dejó para una persona y un sí
  /// que se registró solo.
  List<Map<String, dynamic>> stepItems() => [
        {
          ...FakeChatReviewService.item('finished', 'task', 'applied',
              payload: {
                'tarea_titulo': 'Marcar terminada la Trek de Camila',
                'tarea_tipo': 'estado',
                'paso': 'finish',
              },
              result: {
                'moved_to_name': 'Terminado',
                'closed_reason': 'already_moved',
                'would': 'act',
              },
              from: 'taller',
              quote: 'ya está lista tu bici, puedes pasar'),
          'applied_auto': true,
        },
        FakeChatReviewService.item('owes', 'task', 'proposed',
            number: 'TR-0102',
            payload: {
              'tarea_titulo': 'Marcar entregada la Trek de Camila',
              'tarea_tipo': 'estado',
              'paso': 'deliver',
              'erp': r'Terminada desde ayer, con un saldo de $44.000.',
            },
            result: {'would': 'debe'},
            reason: 'Cuenta cómo anda: ya se la llevó.',
            quote: 'quedó súper suave, gracias!'),
        {
          ...FakeChatReviewService.item('alone', 'quote_approval', 'applied',
              number: 'TR-0103',
              result: {'total': 125000, 'moved_to_name': 'COMENZAR'}),
          'applied_auto': true,
        },
      ];

  testWidgets('what Claude does alone is one line and one switch per type',
      (tester) async {
    final service = FakeChatReviewService(
        acts: FakeChatReviewService.defaultActs(), items: stepItems());
    await open(tester, service);

    // Cerrada: cuántas están prendidas. Un tipo que esta app no conoce no sale.
    expect(lineSays('Hace solo  5 de 7'), findsOneWidget);
    expect(find.text(ClaudeActType.approval.label), findsNothing);
    await captureFrame('acuerdos-computador-cerrado');

    await tester.tap(line);
    await tester.pumpAndSettle();
    for (final type in ClaudeActType.values) {
      expect(find.text(type.label), findsOneWidget);
      expect(toggle(type.code), findsOneWidget);
    }
    expect(find.text('Últimas 20 · 1 deshecha'), findsOneWidget);
    expect(find.text('8 veces · 1 deshecha'), findsOneWidget);
    expect(find.text('Volvió a proponer · 2 deshechas'), findsOneWidget,
        reason: 'se apagó sola, y dice por qué');
    expect(find.text('Propone · 3 de 4 aceptadas'), findsOneWidget);
    // Lo que emite un documento lo dice antes de prenderlo.
    expect(find.text('Terminado · factura'), findsNWidgets(2));
    // El modo va de menos a más, igual que en los ajustes del asistente.
    expect(tester.getCenter(find.text('Apagado')).dx,
        lessThan(tester.getCenter(find.text('Actúa solo')).dx));
    // Los interruptores quedan en una sola línea, a la derecha.
    expect(
      {
        for (final type in ClaudeActType.values)
          tester.getTopRight(toggle(type.code)).dx,
      },
      hasLength(1),
    );
    await captureFrame('acuerdos-computador');

    await tester.tap(toggle('deliver'));
    await tester.pumpAndSettle();
    expect(service.commands, ['on:deliver']);
    expect(lineSays('6 de 7'), findsOneWidget);
    expect(isOn(tester, 'deliver'), isTrue);

    // Lo que no se pudo guardar vuelve donde estaba, y lo dice.
    service.actError = Exception('sin red');
    await tester.tap(toggle('approval'));
    await tester.pumpAndSettle();
    expect(isOn(tester, 'approval'), isTrue);
    expect(find.text(ChatReviewService.genericError), findsOneWidget);
  });

  testWidgets('what went back to proposing shows by itself while it is news',
      (tester) async {
    List<Map<String, dynamic>> restedAt(String at) => [
          for (final act in FakeChatReviewService.defaultActs())
            {...act, if (act['rested'] == true) 'rested_at': at},
        ];
    await open(
        tester, FakeChatReviewService(acts: restedAt('2026-12-02T12:00:00Z')));
    // Sólo ése, sin abrir lo demás.
    expect(find.text('Volvió a proponer · 2 deshechas'), findsOneWidget);
    expect(find.byType(Switch), findsOneWidget);
    // La línea lo abre entero y lo cierra entero.
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNWidgets(ClaudeActType.values.length));
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsNothing);

    await open(
        tester, FakeChatReviewService(acts: restedAt('2026-11-27T12:00:00Z')));
    expect(find.text('Volvió a proponer · 2 deshechas'), findsNothing,
        reason: 'a los tres días ya no es novedad');
  });

  testWidgets('the switches rest with the mode that allows them',
      (tester) async {
    final service =
        FakeChatReviewService(acts: FakeChatReviewService.defaultActs());
    await open(tester, service);
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(toggle('approval'), findsOneWidget);
    await tester.tap(find.text('Sólo propone'));
    await tester.pumpAndSettle();
    expect(lineSays('Hace solo'), findsNothing);
    expect(toggle('approval'), findsNothing);

    // Un servidor de antes no los manda, y quien no puede los lee.
    await open(tester, FakeChatReviewService());
    expect(lineSays('Hace solo'), findsNothing);
    await open(
      tester,
      FakeChatReviewService(
          acts: FakeChatReviewService.defaultActs(), canEdit: false),
    );
    await tester.tap(line);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle('approval')).onChanged, isNull);
  });

  testWidgets('the list says what went alone and why something did not',
      (tester) async {
    await open(tester, FakeChatReviewService(items: stepItems()));
    expect(inRow('finished', 'Ya está lista'), findsOneWidget);
    expect(inRow('finished', 'Automático · a Terminado'), findsOneWidget);
    expect(inRow('owes', 'Marcar entregada la Trek de Camila'), findsOneWidget);
    expect(rowSays('owes', 'Con saldo · Terminada desde ayer, con un saldo'),
        findsOneWidget,
        reason: 'el dato antes que la explicación');
    expect(inRow('owes', 'Entregar'), findsOneWidget);
    expect(inRow('alone', 'Automático · a COMENZAR'), findsOneWidget);

    await tester.tap(filter(ChatReviewFilter.alone));
    await tester.pumpAndSettle();
    expect(row('finished'), findsOneWidget);
    expect(row('alone'), findsOneWidget);
    expect(row('owes'), findsNothing);
    await openMore(tester, 'finished');
    expect(find.text('Deshacer'), findsOneWidget);
  });

  testWidgets('the acts fit a phone, light and dark', (tester) async {
    for (final width in const [320.0, 390.0, 820.0]) {
      for (final brightness in Brightness.values) {
        await open(
          tester,
          FakeChatReviewService(
              acts: FakeChatReviewService.defaultActs(), items: stepItems()),
          size: Size(width, 900),
          brightness: brightness,
        );
        if (width == 390 && brightness == Brightness.light) {
          await captureFrame('acuerdos-celular-cerrado');
        }
        await tester.tap(line);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$width $brightness');
        for (final type in ClaudeActType.values) {
          expect(
              tester
                  .getSize(find
                      .ancestor(
                          of: toggle(type.code),
                          matching: find.byType(FittedBox))
                      .first)
                  .height,
              greaterThanOrEqualTo(32));
        }
        if (width == 390) {
          await captureFrame('acuerdos-celular-${brightness.name}');
        }
      }
    }
  });

  testWidgets('it holds with large letters on the phone', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final width in const [320.0, 390.0]) {
      await open(
        tester,
        FakeChatReviewService(
            acts: FakeChatReviewService.defaultActs(), items: stepItems()),
        size: Size(width, 900),
      );
      expect(tester.takeException(), isNull, reason: '$width cerrado');
      if (width == 390) await captureFrame('acuerdos-celular-letra-grande');
      await tester.tap(line);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$width abierto');
    }
  });

  testWidgets('a step the table does not show is one button, not a task',
      (tester) async {
    final item = ChatReviewItem.fromMap({
      ...FakeChatReviewService.defaultItems()[3],
      'kind': 'task',
      'payload': {
        'tarea_titulo': 'Marcar terminada la rueda de Camila',
        'tarea_tipo': 'estado',
        'paso': 'finish',
      },
    })!;
    var runs = 0;
    Future<void> pump({bool busy = false}) => tester.pumpWidget(MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: ChatReviewNote(
              item: item,
              busy: busy,
              onApply: () => fail('applying it would leave a task instead'),
              onDismiss: () {},
              onRunStep: (_) => runs++,
            ),
          ),
        ));
    await pump();
    expect(find.text('Aplicar'), findsNothing);
    expect(
      find.textContaining('Claude propone marcar terminada la rueda de Camila',
          findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Terminar'));
    expect(runs, 1);
  });

  testWidgets('what the shop said it already ordered is confirmed in one tap',
      (tester) async {
    Map<String, dynamic> ordered(String state) =>
        FakeChatReviewService.item('ordered', 'task', state,
            payload: {
              'tarea_titulo': 'Anotar que ya se pidió el neumático',
              'tarea_tipo': 'estado',
              'paso': 'part_ordered',
              'repuestos': [
                {'need': 'n1', 'nombre': 'Neumático Andino 29'},
              ],
              'llega': '2026-12-11',
              'erp': 'El neumático sigue en «falta pedirlo».',
            },
            reason: 'El taller lo dijo por escrito.',
            from: 'taller',
            quote: 'Ya hicimos el pedido, llega la próxima semana');
    final service = FakeChatReviewService(items: [ordered('proposed')]);
    await open(tester, service);
    expect(find.text('Ya se pidió: Neumático Andino 29 · llega el vie 11-12'),
        findsOneWidget);
    expect(find.text('Aplicar'), findsNothing);
    await captureFrame('acuerdos-ya-se-pidio');
    await tester.tap(find.text('Ya se pidió'));
    await tester.pumpAndSettle();
    expect(service.commands, ['apply:ordered']);

    // Lo mismo bajo el mensaje, y sobre las líneas del trabajo.
    final taps = <String>[];
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: ListView(padding: const EdgeInsets.all(16), children: [
          for (final style in ChatReviewNoteStyle.values)
            for (final state in ['proposed', 'applied'])
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ChatReviewNote(
                  item: ChatReviewItem.fromMap(ordered(state))!,
                  style: style,
                  onApply: () => taps.add('apply'),
                  onDismiss: () => taps.add('dismiss'),
                  onUndo: () => taps.add('undo'),
                ),
              ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('propone anotar que ya se pidió',
            findRichText: true),
        findsNWidgets(2));
    expect(find.textContaining('lo confirmó: ya se pidió', findRichText: true),
        findsNWidgets(2));
    await captureFrame('nota-ya-se-pidio');
    await tester.tap(find.text('Ya se pidió').first);
    await tester.tap(find.text('Descartar').first);
    await tester.tap(find.text('Deshacer').first);
    expect(taps, ['apply', 'dismiss', 'undo']);
  });

  testWidgets('a note under a message says what Claude did, with its undo',
      (tester) async {
    final item =
        ChatReviewItem.fromMap(FakeChatReviewService.defaultItems().first)!;
    final extra =
        ChatReviewItem.fromMap(FakeChatReviewService.defaultItems()[2])!;
    final doubt =
        ChatReviewItem.fromMap(FakeChatReviewService.defaultItems()[3])!;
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
          r'Claude registró la aprobación del presupuesto · $140.000 y pasó el trabajo a COMENZAR',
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
