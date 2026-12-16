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
import 'package:vinabike_erp/shared/widgets/vb_segmented.dart';

import '../support/fake_chat_review_service.dart';
import '../support/real_fonts.dart';

/// «Claude en los chats» a página completa (`/taller/claude`). La pestaña del
/// Asistente IA dibuja esta misma vista: `ai_assistant_panel_test.dart`.
void main() {
  setUpAll(loadRealFonts);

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

  testWidgets('the month compares the whole ERP with the cap, chats apart',
      (tester) async {
    await open(tester, FakeChatReviewService(chatsCostUsd: 1.67));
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
    expect(find.text('Revisando'), findsOneWidget);
    expect(find.textContaining('Última revisión hoy '), findsOneWidget);
    expect(find.text(r'Diciembre · US$0,42 de US$60'), findsOneWidget);

    // Qué es, de quién, con qué mensaje y en qué quedó.
    expect(
        inRow('yes', r'Aprobación del presupuesto · $140.000'), findsOneWidget);
    expect(
        inRow('yes', 'TR-0101 · Camila Rojas · Trek Marlin 5'), findsOneWidget);
    expect(inRow('yes', 'dale, hágale nomás'), findsOneWidget);
    expect(
      inRow(
        'yes',
        'Camila ${chatReviewClock(DateTime.parse('2026-12-02T19:16:00Z').toLocal())}',
      ),
      findsOneWidget,
    );
    expect(inRow('yes', 'Registrada · pasó a COMENZAR'), findsOneWidget);
    expect(inRow('yes', 'Deshacer'), findsOneWidget);
    expect(inRow('extra', 'Agregar caliper y disco a TR-0102'), findsOneWidget);
    expect(inRow('extra', 'Tarea abierta'), findsOneWidget);
    expect(inRow('extra', 'Agregar al trabajo'), findsOneWidget);

    // Lo que espera se titula igual que lo hecho: el estado lo distingue.
    expect(inRow('doubt', r'Aprobación del presupuesto · $140.000'),
        findsOneWidget);
    expect(inRow('doubt', 'Por revisar'), findsOneWidget);
    expect(
      rowSays('doubt', 'Aceptó un monto distinto al de las líneas'),
      findsOneWidget,
      reason: 'what waits says what there is to square',
    );
    expect(inRow('doubt', 'Aplicar'), findsOneWidget);
    expect(inRow('doubt', 'Descartar'), findsOneWidget);

    // Lo que Claude comprobó en el ERP va con lo que alguien tiene que
    // decidir o hacer; lo ya registrado no lo repite.
    expect(
      rowSays('doubt',
          'En el ERP: Sigue en ESPERANDO_APROBACION desde ayer a las 15:58.'),
      findsOneWidget,
    );
    expect(rowSays('extra', r'En el ERP: Las líneas suman $16.000'),
        findsOneWidget);
    expect(rowSays('yes', 'En el ERP'), findsNothing);

    // Lo deshecho vive en su filtro; lo que no necesitó nada, en ninguno.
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

    await tester.tap(filter(ChatReviewFilter.tasks));
    await tester.pumpAndSettle();
    expect(row('extra'), findsOneWidget);
    expect(row('doubt'), findsNothing);

    await tester.tap(filter(ChatReviewFilter.reverted));
    await tester.pumpAndSettle();
    expect(row('gone'), findsOneWidget);
    expect(inRow('gone', 'Deshecho'), findsOneWidget);
    expect(inRow('gone', 'Deshacer'), findsNothing,
        reason: 'what was undone has no action left');
  });

  testWidgets('a person undoes, applies and dismisses', (tester) async {
    final service = FakeChatReviewService();
    await open(tester, service);

    await tester.tap(inRow('date', 'Deshacer'));
    await tester.pumpAndSettle();
    expect(service.commands, ['undo:date']);
    expect(row('date'), findsNothing, reason: 'it moved to «Deshecho»');
    expect(find.text('Deshecho.'), findsOneWidget);

    await tester.tap(inRow('doubt', 'Aplicar'));
    await tester.pumpAndSettle();
    expect(service.commands.last, 'apply:doubt');
    expect(inRow('doubt', 'Registrada'), findsOneWidget);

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
    await tester.tap(find.text('Sólo propone'));
    await tester.pump();
    expect(shown(), ChatReviewMode.shadow, reason: 'it answers at once');
    await tester.pumpAndSettle();
    expect(service.modes, [ChatReviewMode.shadow]);
    expect(shown(), ChatReviewMode.shadow);

    // Si no se pudo guardar, vuelve a lo que es.
    service.modeError = StateError('Sin conexión.');
    await tester.tap(find.text('Actúa solo'));
    await tester.pumpAndSettle();
    expect(shown(), ChatReviewMode.shadow);
    expect(find.text('Sin conexión.'), findsOneWidget);

    final readOnly = FakeChatReviewService(canEdit: false);
    await open(tester, readOnly);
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
    expect(find.text('Revisando'), findsNothing);
    expect(
      find.textContaining('Crédito de Claude agotado · sin revisar desde hoy '),
      findsOneWidget,
    );
    expect(find.text('Abrir la Consola de Claude'), findsOneWidget);

    await open(tester, FakeChatReviewService(mode: 'off'));
    expect(find.text('Apagado'), findsNWidgets(2),
        reason: 'the mode and the status line');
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
    await tester.tap(inRow('yes', 'Ver en el chat'));
    await tester.pumpAndSettle();
    expect(toolbar.activeTool, ToolbarTool.messages);
    expect(
      toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
      'conv-TR-0101',
    );
    expect(opened, isEmpty, reason: 'the page stays where it was');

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
