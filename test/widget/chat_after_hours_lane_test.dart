import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_after_hours_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_after_hours_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_review_controller.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/chat_after_hours_lane.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/chat_review_view.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_segmented.dart';
import 'package:vinabike_erp/shared/widgets/vb_view_tabs.dart';

import '../support/fake_chat_after_hours_service.dart';
import '../support/fake_chat_review_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// Claude en los chats › Respuestas (20261211234457, 20261223280000): lo que
/// Claude respondió o habría respondido cuando nadie contestó.
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  final now = DateTime.parse('2026-12-11T23:30:00Z').toLocal();
  late RightToolbarService toolbar;

  Future<void> open(
    WidgetTester tester,
    FakeChatAfterHoursService service, {
    Size size = const Size(1440, 900),
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => Scaffold(body: ChatReviewView(now: () => now)),
        ),
      ],
    );
    addTearDown(router.dispose);
    toolbar = RightToolbarService();
    await tester.pumpWidget(MultiProvider(
      key: UniqueKey(),
      providers: [
        ChangeNotifierProvider(
          create: (_) => ChatReviewController(service: FakeChatReviewService()),
        ),
        ChangeNotifierProvider(
          create: (_) => ChatAfterHoursController(service: service),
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
    await tester.tap(
      find.byKey(VbViewTabs.tabKey(ChatReviewSection.afterHours)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, ChatAfterHoursFilter filter) async {
    await tester.tap(find.byKey(VbViewTabs.tabKey(filter)));
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('after-hours-$id'));
  Finder inRow(String id, String text) => find.descendant(
        of: row(id),
        matching: find.textContaining(text, findRichText: true),
      );

  /// Cuándo responde: la línea que se abre.
  final line = find.byKey(chatAfterHoursToggleKey);
  Finder lineSays(String text) => find.descendant(
        of: line,
        matching: find.textContaining(text, findRichText: true),
      );
  Future<void> openLine(WidgetTester tester) async {
    await tester.tap(line);
    await tester.pumpAndSettle();
  }

  testWidgets('it shows what Claude answered or would have, and why',
      (tester) async {
    final service = FakeChatAfterHoursService(mode: 'on', coverMode: 'shadow');
    await open(tester, service);

    // Los modos, el horario y el gasto, un toque más adentro.
    final opensAt = DateTime.parse('2026-12-12T13:30:00Z').toLocal();
    final inside = find.textContaining(
        'Cerrado · abre ${chatAfterHoursOpening(opensAt, now: now)}');
    expect(inside, findsNothing);
    await captureFrame('respuestas-computador');
    await openLine(tester);
    expect(inside, findsOneWidget);
    expect(find.textContaining(r'Diciembre US$1,36'), findsOneWidget);
    await captureFrame('respuestas-computador-abierto');
    await openLine(tester);
    expect(inside, findsNothing);

    // Quién escribió, qué escribió, qué le respondió y por qué.
    expect(inRow('hours', 'Camila Rojas'), findsOneWidget);
    expect(inRow('hours', 'Hola, ¿mañana abren?'), findsOneWidget);
    expect(inRow('hours', 'Claude · respondió'), findsOneWidget);
    expect(inRow('hours', 'mañana sábado abrimos de 10:30 a 15:30'),
        findsOneWidget);
    expect(inRow('hours', 'Horario.'), findsOneWidget);
    // En qué quedó se dice una vez, y lo que cuesta es del mes, no de la fila.
    expect(inRow('hours', 'Respondió'), findsNothing);
    expect(inRow('hours', r'US$'), findsNothing);

    // Lo que sólo propuso va aparte: el producto, con el precio y el stock
    // que leyó Claude.
    await show(tester, ChatAfterHoursFilter.proposed);
    expect(inRow('pedals', 'Claude · habría respondido'), findsOneWidget);
    expect(inRow('pedals', 'Pedal plataforma aluminio'), findsOneWidget);
    expect(inRow('pedals', r'$12.000'), findsWidgets);
    expect(inRow('pedals', 'Con stock'), findsOneWidget);

    // Sin respuesta: por qué, y lo que mandó el cliente aunque sea una foto.
    await show(tester, ChatAfterHoursFilter.all);
    expect(inRow('thanks', 'No hacía falta'), findsOneWidget);
    expect(inRow('thanks', 'Foto'), findsOneWidget);
    expect(inRow('thanks', 'Claude ·'), findsNothing);

    // Lo que detuvo un control se ve, marcado.
    await tester.scrollUntilVisible(
      row('price'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(inRow('price', 'Detenida · Precio fuera del ERP'), findsOneWidget);
    expect(inRow('price', 'Claude · no salió'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what went out is never counted with what was only proposed',
      (tester) async {
    await open(tester, FakeChatAfterHoursService());
    expect(row('hours'), findsOneWidget);
    expect(row('pedals'), findsNothing);
    expect(row('thanks'), findsNothing);
    expect(row('price'), findsNothing);

    await show(tester, ChatAfterHoursFilter.proposed);
    expect(row('hours'), findsNothing);
    expect(row('pedals'), findsOneWidget);
    expect(row('price'), findsNothing, reason: 'un control la detuvo');

    await show(tester, ChatAfterHoursFilter.all);
    expect(row('hours'), findsOneWidget);
    expect(row('pedals'), findsOneWidget);
    expect(row('thanks'), findsOneWidget);
  });

  testWidgets('it opens on what went out, or on the first thing there is',
      (tester) async {
    Map<String, dynamic> item(String id, String state) =>
        FakeChatAfterHoursService.item(id, state, reply: 'Hola.');
    await open(
        tester, FakeChatAfterHoursService(items: [item('only', 'drafted')]));
    expect(row('only'), findsOneWidget);

    // Lo que alguien eligió se respeta aunque esté vacío.
    await show(tester, ChatAfterHoursFilter.sent);
    expect(row('only'), findsNothing);
    expect(find.text('Nada enviado'), findsOneWidget);
  });

  testWidgets('the mode switch saves the mode, and only for administration',
      (tester) async {
    final service = FakeChatAfterHoursService();
    await open(tester, service);
    await openLine(tester);
    Finder mode(int place, String label) => find.descendant(
          of: find.byType(VbSegmented<ChatAfterHoursMode>).at(place),
          matching: find.text(label),
        );
    await tester.tap(mode(0, 'Responde'));
    await tester.pumpAndSettle();
    expect(service.modes, [ChatAfterHoursMode.on]);
    expect(service.coverModes, isEmpty);

    // Con el taller abierto, aparte.
    await tester.tap(mode(1, 'Sólo propone'));
    await tester.pumpAndSettle();
    expect(service.coverModes, [ChatAfterHoursMode.shadow]);
    expect(service.modes, [ChatAfterHoursMode.on]);
    expect(find.text('Instagram 15 min · WhatsApp 45 min'), findsOneWidget);

    expect(
      lineSays('Cerrado: responde · Abierto: sólo propone'),
      findsOneWidget,
    );

    final readOnly = FakeChatAfterHoursService(canEdit: false);
    await open(tester, readOnly);
    await openLine(tester);
    await tester.tap(mode(0, 'Apagado'));
    await tester.tap(mode(1, 'Responde'));
    await tester.pumpAndSettle();
    expect(readOnly.modes, isEmpty);
    expect(readOnly.coverModes, isEmpty);
  });

  testWidgets('with the shop open it says how long they waited',
      (tester) async {
    for (final size in const [Size(1440, 900), Size(390, 844)]) {
      await open(
        tester,
        FakeChatAfterHoursService(items: [FakeChatAfterHoursService.daytime()]),
        size: size,
      );
      expect(inRow('day', 'Esperó 47 min'), findsOneWidget, reason: '$size');
      expect(inRow('day', 'Queda en Hoy · Su bicicleta.'), findsOneWidget,
          reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });

  testWidgets('a reply opens its chat in the right bar', (tester) async {
    await open(tester, FakeChatAfterHoursService());
    // Desde lo que escribió el cliente, o desde el botón del chat.
    for (final target in [
      inRow('hours', 'Hola, ¿mañana abren?'),
      find.byKey(const ValueKey('after-hours-chat-hours')),
    ]) {
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(toolbar.activeTool, ToolbarTool.messages);
      expect(
        toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
        'conv-hours',
      );
    }
  });

  testWidgets('it says when there are no hours or the shop is open',
      (tester) async {
    await open(tester, FakeChatAfterHoursService(openNow: true));
    await openLine(tester);
    expect(find.textContaining('Abierto   Diciembre'), findsOneWidget);

    // Lo que le impide responder se ve sin abrir nada.
    await open(tester, FakeChatAfterHoursService(hasHours: false));
    expect(lineSays('Sin horario en el ERP'), findsOneWidget);

    await open(tester, FakeChatAfterHoursService(items: []));
    expect(find.text('Nada enviado'), findsOneWidget);
  });

  testWidgets('it fits the phone, the side panel and the desk, light and dark',
      (tester) async {
    for (final size in const [
      Size(320, 720),
      Size(390, 844),
      Size(460, 1000),
      Size(820, 1180),
      Size(1440, 900),
    ]) {
      for (final brightness in Brightness.values) {
        await open(
          tester,
          FakeChatAfterHoursService(),
          size: size,
          brightness: brightness,
        );
        expect(row('hours'), findsOneWidget, reason: '$size $brightness');
        expect(tester.takeException(), isNull, reason: '$size $brightness');
        if (size.width == 390) {
          await captureFrame('respuestas-celular-${brightness.name}');
        }
        await openLine(tester);
        expect(tester.takeException(), isNull, reason: '$size $brightness');
      }
    }

    // En el teléfono el botón del chat se alcanza con el dedo, y el nombre
    // va en la barra de la app, no dos veces.
    await open(tester, FakeChatAfterHoursService(), size: const Size(390, 844));
    expect(find.text('Claude en los chats'), findsNothing);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('after-hours-chat-hours')))
          .height,
      greaterThanOrEqualTo(48),
      reason: 'a finger-sized target on the phone',
    );
  });
}
