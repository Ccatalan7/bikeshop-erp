import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/accounting_service.dart';
import 'package:vinabike_erp/modules/accounting/services/expense_service.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/models/current_user_profile.dart';
import 'package:vinabike_erp/shared/services/current_user_profile_service.dart';
import 'package:vinabike_erp/shared/services/form_drafts/form_draft_store.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/network/operation_identity.dart';
import 'package:vinabike_erp/shared/services/ocr_file_handoff_service.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import 'fake_expense_entry.dart';
import 'frame_capture.dart';
import 'real_fonts.dart';

/// La app alrededor de una pantalla de Gastos, con el taller inventado de
/// `fake_expense_entry.dart`. Una por prueba: `setUp(() => app = ExpenseApp())`.
class ExpenseApp {
  ExpenseApp() {
    SharedPreferences.setMockInitialValues({});
    FormDrafts.currentUserId = () => 'user';
    FormDrafts.store = SharedPreferencesFormDraftStore();
    DraftSlots.resetForTest();
    RecordIdentities.resetForTest();
    addTearDown(() => FormDrafts.currentUserId = () => null);
  }

  final expenses = FakeExpenses();
  final purchases = FakePurchases();

  /// Dónde se abre la pantalla que se prueba.
  static const route = '/lista/pantalla';

  /// Las rutas a las que llevó la pantalla.
  final opened = <String>[];

  /// En un `setUpAll`. La red es de mentira: contesta el folio y, a lo demás,
  /// que no hay nada.
  static Future<void> prepare() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321',
        publishableKey: 'local',
        httpClient: MockClient((request) async => http.Response(
            request.url.path.endsWith('_next_document_number')
                ? jsonEncode('GTO-350')
                : '[]',
            200,
            request: request,
            headers: {'content-type': 'application/json'})));
  }

  /// Con lo que se consulta al dejar de escribir.
  static Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  /// Abre [home] desde una lista, para que tenga a dónde volver.
  Future<GoRouter> pump(
    WidgetTester tester,
    Widget home, {
    required Size size,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    CurrentUserProfile? profile,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final manager = WorkspaceManager(sessionIdentity: 'expense-app');
    final workspace = manager.activeWorkspace!
      ..isPinned = true
      ..pinnedRouteRoot = '/accounting/expenses';
    addTearDown(manager.dispose);
    final router = GoRouter(initialLocation: '/lista', routes: [
      GoRoute(
        path: '/lista',
        builder: (_, __) => const Scaffold(body: Text('La lista')),
        routes: [GoRoute(path: 'pantalla', builder: (_, __) => home)],
      ),
      for (final path in const [
        '/accounting/expenses',
        '/accounting/expenses/:id',
        '/accounting/expenses/:id/edit',
        '/purchases/:id',
        '/purchases/suppliers/:id',
        '/hr/payroll',
        '/accounting/bank-reconciliation',
      ])
        GoRoute(
          path: path,
          builder: (_, state) {
            opened.add(state.uri.toString());
            return Scaffold(body: Text('Otra: ${state.uri}'));
          },
        ),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<NavigationService>(
            create: (_) => NavigationService()),
        ChangeNotifierProvider<WorkspaceManager>.value(value: manager),
        ChangeNotifierProvider<AppearanceService>(
            create: (_) => AppearanceService()),
        ChangeNotifierProvider<ChatProvider>(create: (_) => ChatProvider()),
        Provider<Workspace>.value(value: workspace),
        ChangeNotifierProvider<RightToolbarService>(
            create: (_) => RightToolbarService()),
        ChangeNotifierProvider<OcrFileHandoffService>(
            create: (_) => OcrFileHandoffService()),
        ChangeNotifierProvider<AccountingService>(
            create: (_) => FakeAccounting()),
        ChangeNotifierProvider<ExpenseService>.value(value: expenses),
        ChangeNotifierProvider<PurchaseService>.value(value: purchases),
        ChangeNotifierProvider<PaymentMethodService>(
            create: (_) => FakePaymentMethods()),
        if (profile != null)
          ChangeNotifierProvider<CurrentUserProfileService>(
              create: (_) => _Profiles(profile)),
        ChangeNotifierProvider<TenantService>(
            create: (_) => TenantService.testing(
                currentUserId: () => 'user',
                profileLookup: (_) async => [
                      {'tenant_id': 'shop'}
                    ])),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        locale: const Locale('es', 'CL'),
        supportedLocales: const [Locale('es', 'CL')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ));
    router.push(route);
    await tester.pumpAndSettle();
    await settle(tester);
    return router;
  }
}

class _Profiles extends CurrentUserProfileService {
  _Profiles(this._value);

  final CurrentUserProfile _value;

  @override
  CurrentUserProfile? get profile => _value;

  @override
  bool get isLoading => false;
}

/// Compra y anota gastos, y no lleva la contabilidad.
const fakeBuyer = CurrentUserProfile(
  userId: 'user',
  email: 'compras@example.cl',
  emailVerified: true,
  displayName: 'Compras',
  tenantId: 'shop',
  tenantName: 'Taller',
  tenantSubdomain: 'taller',
  role: 'mechanic',
  permissions: {'access_purchases': true},
  employeeLinkState: EmployeeLinkState.unlinked,
  employee: null,
);
