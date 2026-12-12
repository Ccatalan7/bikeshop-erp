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
import '../support/real_fonts.dart';

/// Claude en los chats › Fuera de horario (20261211234457): lo que Claude
/// respondió o habría respondido con el taller cerrado.
void main() {
  setUpAll(loadRealFonts);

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

  Finder row(String id) => find.byKey(ValueKey('after-hours-$id'));
  Finder inRow(String id, String text) => find.descendant(
        of: row(id),
        matching: find.textContaining(text, findRichText: true),
      );

  testWidgets('it shows what Claude would have answered, and why',
      (tester) async {
    final service = FakeChatAfterHoursService();
    await open(tester, service);

    final opensAt = DateTime.parse('2026-12-12T13:30:00Z').toLocal();
    expect(
      find.text('Cerrado · abre ${chatAfterHoursOpening(opensAt, now: now)}'),
      findsOneWidget,
    );
    expect(find.text(r'Diciembre US$1,36'), findsOneWidget);

    // Quién escribió, qué escribió, qué habría respondido y por qué.
    expect(inRow('hours', 'Camila Rojas'), findsOneWidget);
    expect(inRow('hours', 'Hola, ¿mañana abren?'), findsOneWidget);
    expect(inRow('hours', 'CLAUDE · HABRÍA RESPONDIDO'), findsOneWidget);
    expect(inRow('hours', 'mañana sábado abrimos de 10:30 a 15:30'),
        findsOneWidget);
    expect(inRow('hours', 'HORARIO'), findsOneWidget);
    expect(inRow('hours', 'Habría respondido'), findsWidgets);
    expect(inRow('hours', r'US$0,028'), findsOneWidget);

    // Un producto, con el precio y el stock que leyó Claude.
    expect(inRow('pedals', 'Pedal plataforma aluminio'), findsOneWidget);
    expect(inRow('pedals', r'$12.000'), findsWidgets);
    expect(inRow('pedals', 'Con stock'), findsOneWidget);

    // Sin respuesta: por qué, y lo que mandó el cliente aunque sea una foto.
    expect(inRow('thanks', 'Sin respuesta · No hacía falta'), findsOneWidget);
    expect(inRow('thanks', 'Foto'), findsOneWidget);
    expect(inRow('thanks', 'CLAUDE ·'), findsNothing);

    // Lo que detuvo un control se ve, marcado.
    expect(inRow('price', 'Detenida · Precio fuera del ERP'), findsOneWidget);
    expect(inRow('price', 'CLAUDE · NO SALIÓ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the filters split answers from what got no answer',
      (tester) async {
    await open(tester, FakeChatAfterHoursService());
    expect(find.text('Todo'), findsOneWidget);

    await tester.tap(
      find.byKey(VbViewTabs.tabKey(ChatAfterHoursFilter.answered)),
    );
    await tester.pumpAndSettle();
    expect(row('hours'), findsOneWidget);
    expect(row('pedals'), findsOneWidget);
    expect(row('thanks'), findsNothing);
    expect(row('price'), findsNothing);

    await tester.tap(
      find.byKey(VbViewTabs.tabKey(ChatAfterHoursFilter.unanswered)),
    );
    await tester.pumpAndSettle();
    expect(row('hours'), findsNothing);
    expect(row('thanks'), findsOneWidget);
    expect(row('price'), findsOneWidget);
  });

  testWidgets('the mode switch saves the mode, and only for administration',
      (tester) async {
    final service = FakeChatAfterHoursService();
    await open(tester, service);
    final segmented = find.byType(VbSegmented<ChatAfterHoursMode>);
    await tester.tap(
      find.descendant(of: segmented, matching: find.text('Responde')),
    );
    await tester.pumpAndSettle();
    expect(service.modes, [ChatAfterHoursMode.on]);

    final readOnly = FakeChatAfterHoursService(canEdit: false);
    await open(tester, readOnly);
    await tester.tap(
      find.descendant(
        of: find.byType(VbSegmented<ChatAfterHoursMode>),
        matching: find.text('Apagado'),
      ),
    );
    await tester.pumpAndSettle();
    expect(readOnly.modes, isEmpty);
  });

  testWidgets('a reply opens its chat in the right bar', (tester) async {
    await open(tester, FakeChatAfterHoursService());
    await tester.tap(inRow('hours', 'Abrir chat'));
    await tester.pumpAndSettle();
    expect(toolbar.activeTool, ToolbarTool.messages);
    expect(
      toolbar.takePendingConversation(ToolbarTool.messages)?.conversationId,
      'conv-hours',
    );
  });

  testWidgets('it says when there are no hours or the shop is open',
      (tester) async {
    await open(tester, FakeChatAfterHoursService(openNow: true));
    expect(find.text('Abierto'), findsOneWidget);

    await open(tester, FakeChatAfterHoursService(hasHours: false));
    expect(find.text('Sin horario en el ERP'), findsOneWidget);

    await open(tester, FakeChatAfterHoursService(items: []));
    expect(find.text('Sin chats fuera de horario'), findsOneWidget);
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
      }
    }

    // En el teléfono el botón del chat se alcanza con el dedo, y el nombre
    // va en la barra de la app, no dos veces.
    await open(tester, FakeChatAfterHoursService(), size: const Size(390, 844));
    expect(find.text('Claude en los chats'), findsNothing);
    await tester.scrollUntilVisible(
      inRow('hours', 'Abrir chat'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final button = tester.getSize(find
        .ancestor(
          of: inRow('hours', 'Abrir chat'),
          matching: find.byWidgetPredicate((widget) => widget is InkWell),
        )
        .first);
    expect(button.height, greaterThanOrEqualTo(44),
        reason: 'a finger-sized target on the phone');
  });
}
