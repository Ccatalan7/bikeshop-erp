// «Comprar y recibir»: la caja, en el celular. Va aparte del computador porque
// el tema se arma una vez, con la letra de la primera plataforma.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/purchases/pages/supplier_box_page.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_box_controller.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../../support/fake_supplier_box_service.dart';
import '../../support/guide_chats.dart';
import 'historia.dart';

void main() {
  setUpAll(prepare);

  testWidgets('la caja se marca, y lo que no venía queda dicho',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view
      ..physicalSize = const Size(412, 892)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FormDrafts.store = SharedPreferencesFormDraftStore();
    FormDrafts.currentUserId = () => 'persona-guia';
    addTearDown(() => FormDrafts.currentUserId = () => null);
    final controller =
        SupplierBoxController(service: Boxes(), clock: () => boxNow);
    addTearDown(controller.dispose);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context
                  .push(SupplierBoxPage.routeOf(FakeSupplierBoxService.first)),
              child: const Text('Abrir'),
            ),
          ),
        ),
        GoRoute(
          path: '${SupplierBoxPage.route}/:orderId',
          builder: (context, state) => SupplierBoxPage(
            orderId: state.pathParameters['orderId']!,
            controller: controller,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => NavigationService()),
        ChangeNotifierProvider(
            create: (_) => WorkspaceManager(sessionIdentity: 'guia-compras')),
        ChangeNotifierProvider(create: (_) => AppearanceService()),
        ChangeNotifierProvider<ChatProvider>(create: (_) => Chats([talk()])),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: Brightness.light),
      ),
    ));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    /// El borrador se guarda un poco después de cada toque.
    Future<void> press(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
    }

    Future<void> write(Finder target, String text) async {
      await tester.enterText(target, text);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
    }

    Finder mark(String line) => find.byKey(ValueKey('box-mark-$line'));
    await press(mark('l1'));
    await press(mark('l3'));
    await write(find.byKey(const ValueKey('box-number')), '7741');
    await guide.screen(tester, 'b-marca', phone: true);

    // Venían dos cámaras 29 y cobraron tres.
    await press(mark('l2'));
    await write(find.byKey(const ValueKey('box-count-l2')), '2');
    await guide.screen(tester, 'b-falta', phone: true);

    await press(find.byKey(const ValueKey('box-save')));
    expect(find.text('Ingresada'), findsOneWidget);
    await guide.screen(tester, 'b-lista', phone: true);
    debugDefaultTargetPlatformOverride = null;
  });
}
