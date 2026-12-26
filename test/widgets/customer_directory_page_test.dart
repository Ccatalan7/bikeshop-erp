import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/crm/pages/customer_list_page.dart';
import 'package:vinabike_erp/modules/crm/services/customer_directory.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_segmented.dart';

import '../support/real_fonts.dart';

class _Sales extends ChangeNotifier implements SalesService {
  @override
  final invoiceRevision = ValueNotifier(0);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Customers extends ChangeNotifier implements CustomerService {
  @override
  final customerRevision = ValueNotifier(0);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Db extends DatabaseService {
  final requests = <Map<String, dynamic>>[];
  bool fail = false;
  Completer<void>? hold;

  @override
  SupabaseClient get supabase => throw UnsupportedError('sin socket');

  @override
  Future<dynamic> rpc(String functionName,
      {Map<String, dynamic>? params}) async {
    if (functionName != 'customer_directory_page_v1') {
      throw StateError(functionName);
    }
    final q = params!['p_query'] as Map<String, dynamic>;
    requests.add(q);
    await hold?.future;
    final label = q['view'] == 'all'
        ? 'Todos'
        : q['query'] == null
            ? 'Ficha'
            : 'Coincide';
    if (fail) throw StateError('sin conexión');
    final p = q['page'] as int;
    return {
      'tenant_id': 'shop',
      'page': p,
      'total': 100,
      'elsewhere': 0,
      'all_count': 150,
      'active_count': 100,
      'workshop_count': 0,
      'owed_count': 0,
      'owed_total': 0,
      'owed_invoice_count': 0,
      'reviewed_count': 29,
      'google_reviews': {'total': 51, 'without_customer': 22, 'average': 4.6},
      'unassigned_count': 0,
      'unassigned_total': 0,
      'rows': [
        for (int n = (p - 1) * 50; n < p * 50; n++)
          {
            'tenant_id': 'shop',
            'customer': {'id': 'c-$n', 'name': '$label $n'},
            'has_activity': true,
            'bikes': [],
            'owed_invoices': [],
            'paid': 0,
            if (q['view'] == 'reviewed' && n == 0)
              'review': {
                'stars': 5,
                'comment': 'Quedó suave.\nVolveré.',
                'reviewed_at': '2026-12-17T22:52:00+00:00',
                'reviewed_precision': 'time',
              },
          },
      ],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321',
        publishableKey: 'local',
        httpClient: MockClient((_) async => http.Response('[]', 200)));
  });

  for (final width in [1600.0, 412.0]) {
    testWidgets(
        'Clientes en $width, página visible, cambios locales y vuelta desde la ficha',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 915);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final visible = ValueNotifier(false);
      final db = _Db();
      final sales = _Sales();
      final customers = _Customers();
      final manager =
          WorkspaceManager(sessionIdentity: 'customer-directory-test');
      final workspace = manager.activeWorkspace!
        ..isPinned = true
        ..pinnedRouteRoot = '/clientes';
      final router = GoRouter(initialLocation: '/clientes', routes: [
        GoRoute(
            path: '/clientes',
            builder: (_, __) => ValueListenableBuilder(
                valueListenable: visible,
                child: const CustomerListPage(),
                builder: (_, show, child) => Visibility(
                    visible: show,
                    maintainState: true,
                    maintainAnimation: true,
                    child: child!))),
        GoRoute(
            path: '/clientes/:id',
            builder: (context, _) => Scaffold(
                body: TextButton(
                    onPressed: () => context.pop(),
                    child: const Text('Volver')))),
      ]);
      addTearDown(router.dispose);
      addTearDown(visible.dispose);
      addTearDown(manager.dispose);
      addTearDown(sales.invoiceRevision.dispose);
      addTearDown(customers.customerRevision.dispose);
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider<NavigationService>(
                create: (_) => NavigationService()),
            ChangeNotifierProvider<WorkspaceManager>.value(value: manager),
            ChangeNotifierProvider<AppearanceService>(
                create: (_) => AppearanceService()),
            ChangeNotifierProvider<ChatProvider>(create: (_) => ChatProvider()),
            Provider<Workspace>.value(value: workspace),
            ChangeNotifierProvider<DatabaseService>.value(value: db),
            ChangeNotifierProvider<TenantService>(
                create: (_) => TenantService.testing(
                    currentUserId: () => 'user',
                    profileLookup: (_) async => [
                          {'tenant_id': 'shop'}
                        ])),
            ChangeNotifierProvider<CustomerService>.value(value: customers),
            ChangeNotifierProvider<SalesService>.value(value: sales),
          ],
          child: MaterialApp.router(
              theme: AppTheme.resolve(
                  preset: AppearancePresets.all.first,
                  brightness: Brightness.light),
              routerConfig: router)));
      await tester.pump();
      expect(db.requests, isEmpty);
      visible.value = true;
      await tester.pumpAndSettle();
      expect(
          db.requests.single, {'page': 1, 'page_size': 50, 'view': 'active'});
      expect(find.text('Ficha 0'), findsOneWidget);
      // Quién ya dejó su reseña en Google, con las que no tienen cliente.
      await tester.tap(find.text(width > 1000 ? 'Con reseña 29' : 'Reseña 29'));
      await tester.pumpAndSettle();
      expect(db.requests.last['view'], 'reviewed');
      expect(find.text('«Quedó suave. Volveré.»'), findsOneWidget);
      expect(find.text('4,6'), findsOneWidget);
      expect(find.text('51 reseñas en Google'), findsOneWidget);
      expect(find.text('22 sin cliente'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester
          .tap(find.text(width > 1000 ? 'Con actividad 100' : 'Activos 100'));
      await tester.pumpAndSettle();
      db.requests.removeRange(1, db.requests.length);
      final scrollable = find
          .ancestor(of: find.text('Ficha 0'), matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      for (var i = 0; i < 6 && find.text('Ver más').evaluate().isEmpty; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Ver más'));
      await tester.pumpAndSettle();
      expect(db.requests.length, 1);
      await tester.tap(find.text('Ver más'));
      await tester.pumpAndSettle();
      expect(db.requests.length, 2);
      expect(db.requests.last['page'], 2);
      await tester.drag(find.text('Ficha 49'), const Offset(0, -280));
      await tester.pumpAndSettle();
      final offset = position.pixels;
      expect(offset, greaterThan(0));
      await tester.tap(find.text('Ficha 50'));
      await tester.pumpAndSettle();
      sales.invoiceRevision.value++;
      customers.customerRevision.value++;
      await tester.pumpAndSettle();
      expect(db.requests.length, 2);
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      expect(db.requests[2]['page'], 2);
      expect(position.pixels, offset);
      expect(find.text('Ficha 50'), findsOneWidget);
      db.fail = true;
      customers.customerRevision.value++;
      await tester.pumpAndSettle();
      expect(find.text('Ficha 50'), findsOneWidget);
      if (width > 1000) {
        expect(find.textContaining('No pudimos actualizar'), findsOneWidget);
        db.fail = false;
        CustomerListView selected() => tester
            .widget<VbSegmented<CustomerListView>>(
                find.byType(VbSegmented<CustomerListView>))
            .value;
        void expectCounts() {
          for (final label in [
            'Con actividad 100',
            'En el taller 0',
            'Por cobrar 0',
            'Todos 150'
          ]) {
            expect(find.text(label), findsWidgets);
          }
        }

        db.hold = Completer<void>();
        await tester.enterText(
            find.byKey(const ValueKey('customer-list-search')), 'Órbita');
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('Ficha 50'), findsOneWidget);
        expect(position.pixels, offset);
        expectCounts();
        await tester.pump(const Duration(milliseconds: 140));
        expect(find.text('Ficha 50'), findsOneWidget);
        expectCounts();
        expect(db.requests.last['page'], 1);
        expect(db.requests.last['patterns'], ['orbita']);
        db.hold!.complete();
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        expect(find.text('Coincide 0'), findsOneWidget);
        db.hold = Completer<void>();
        await tester.tap(find.text('Todos 150'));
        await tester.pump();
        expect(db.requests.last['view'], 'all');
        expect(selected(), CustomerListView.active);
        expect(find.text('Coincide 0'), findsOneWidget);
        expectCounts();
        db.hold!.complete();
        await tester.pumpAndSettle();
        expect(selected(), CustomerListView.all);
        expect(find.text('Todos 0'), findsOneWidget);
        expect(find.text('Coincide 0'), findsNothing);
        expectCounts();
      }
    });
  }
}
