// «Del mesón al celular», lo que se ve en el computador. Cada pantalla se
// compara con lo que decía cuando se publicó la guía, y de aquí mismo salen sus
// imágenes: docs/guides/README.md.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_form_dialog.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/mechanic_job_form_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../../support/fake_bike_intake.dart';
import '../../support/fake_phone_handoff.dart';
import '../../support/frame_capture.dart';
import '../../support/guide_screens.dart';
import 'historia.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    SharedPreferences.setMockInitialValues({});
    await _signIn();
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    BikeCameraSwitch.forced = null;
  });

  Future<void> receive(WidgetTester tester,
      {required bool known, required String request}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    sizeTo(tester, const Size(1080, 900));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<BikeshopService>.value(value: _Shop(known)),
        ChangeNotifierProvider<CustomerService>.value(value: _Customers()),
        ChangeNotifierProvider<InventoryService>.value(value: _Stock()),
        ChangeNotifierProvider<JobStatusService>.value(value: _Statuses()),
        ChangeNotifierProvider<TenantService>.value(value: TenantService()),
      ],
      child: app(const Scaffold(
          body: MechanicJobFormPage(customerId: 'c', isEmbedded: true))),
    ));
    await _settle(tester);
    await tester.enterText(
        find.byKey(const ValueKey('job-intake-request')), request);
    FocusManager.instance.primaryFocus?.unfocus();
    await _settle(tester, 60);
  }

  testWidgets('recibir a Camila', (tester) async {
    await receive(tester, known: false, request: complaint);
    await guide.screen(tester, 'r-recibir');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('recibir con la bici elegida', (tester) async {
    await receive(tester, known: true, request: complaint);
    await guide.screen(tester, 'r-con-bici');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('pide algo concreto', (tester) async {
    await receive(tester, known: true, request: askedFor);
    await guide.screen(tester, 'r-pide');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('la bici nueva sigue en el celular', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    BikeCameraSwitch.forced = true;
    sizeTo(tester, const Size(1440, 920));
    final server = FakePhoneHandoffs();
    final photos = FakeBikeIntake()
      ..remotePhoto = await guidePhoto(tester, 'bici.jpg')
      ..portraitBytes = await guidePhoto(tester, 'bici-catalogo.jpg');
    final desk = PhoneHandoffSession(gateway: server);
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<BikeshopService>.value(value: _Shop(false)),
          ChangeNotifierProvider<TenantService>.value(value: _Tenant()),
        ],
        child: app(Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () => showDialog<Bike>(
                        context: context,
                        builder: (_) => BikeFormDialog(
                            customerId: 'c',
                            phone: desk,
                            canReviewOnPhone: true,
                            intakeSession: BikeIntakeSession(
                                gateway: photos,
                                prepare: plainPhotos,
                                patience: const Duration(milliseconds: 20)))),
                    child: const Text('Nueva bici')))))));
    await tester.tap(find.text('Nueva bici'));
    await tester.pumpAndSettle();
    final form = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    await guide.screen(tester, 'f-ofrece', of: form);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await _work(tester);
    await tester.pumpAndSettle();
    await guide.screen(tester, 'f-notificacion', of: form);
    await tester.tap(find.byKey(const ValueKey('phone-sent-close')));
    await tester.pumpAndSettle();
    final id = desk.current!.id;
    photos.set = {'portraitStatus': 'done', 'portraitPath': 'x.jpg'};
    photos.onLook = () => {
          'readingStatus': 'done',
          'portraitStatus': 'done',
          'portraitPath': 'x.jpg',
          'reading': readFromPhotos(),
        };
    await server.move(id, 'open');
    await _work(tester);
    await server.move(id, 'photo', setId: 'fotos');
    await _work(tester);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)));
    await _work(tester);
    await tester.pumpAndSettle();
    await guide.screen(tester, 'f-lleno', of: form);
    await server.move(id, 'done');
    await _work(tester);
    debugDefaultTargetPlatformOverride = null;
  });
}

Future<void> _settle(WidgetTester tester, [int turns = 20]) async {
  for (var i = 0; i < turns; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _work(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Una sesión del taller y una base que contesta sólo lo que la guía muestra.
Future<void> _signIn() async {
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  http.Response rows(Object? value, http.BaseRequest request) =>
      http.Response(jsonEncode(value), 200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'});
  await Supabase.initialize(
    url: 'http://127.0.0.1:54321',
    publishableKey: 'test-anon-key',
    authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(), autoRefreshToken: false),
    httpClient: MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/user_profiles')) {
        return rows([
          {
            'tenant_id': 't',
            'role': 'admin',
            'permissions': <String, dynamic>{},
            'is_active': true,
          }
        ], request);
      }
      if (path.endsWith('/company_settings')) {
        return rows([
          {'key': 'job_intake_mode', 'value': 'on'},
          {'key': 'quick_review', 'value': 'on'},
        ], request);
      }
      if (path.endsWith('/rpc/job_diagnosis_gaps_v1')) {
        final asked = (jsonDecode(request.body) as Map)['p_request'];
        return rows(
            asked == askedFor ? guideAnswer(folder, 'lo-que-pidio') : [],
            request);
      }
      return rows([], request);
    }),
  );
  await Supabase.instance.client.auth.recoverSession(jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({
          'sub': 'u',
          'exp': 4102444800,
          'role': 'authenticated'
        })}.x',
    'token_type': 'bearer',
    'expires_in': 360000,
    'expires_at': 4102444800,
    'refresh_token': 'r',
    'user': {
      'id': 'u',
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
    }
  }));
}

class _Tenant extends ChangeNotifier implements TenantService {
  @override
  Future<String?> getTenantId() async => 't';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Shop extends ChangeNotifier implements BikeshopService {
  _Shop(this.known);

  /// Si la bici de Camila ya vino.
  final bool known;

  final _bike = Bike(
    id: 'b',
    tenantId: 't',
    customerId: 'c',
    brand: 'Specialized',
    model: 'Carve Comp 29',
    createdAt: DateTime(2026, 12, 22),
    updatedAt: DateTime(2026, 12, 22),
  );

  @override
  Future<List<Bike>> getBikes(
          {String? customerId,
          String? searchTerm,
          bool forceRefresh = false}) async =>
      [if (known) _bike];
  @override
  Future<BikeAggregate> getBikeAggregate(String bikeId) async =>
      BikeAggregate(bike: _bike, profile: null);
  @override
  Future<({List<({String bikeId, String label})> creations, bool unreadable})>
      pendingBikeCreations(String customerId) async => (
            creations: const <({String bikeId, String label})>[],
            unreadable: false
          );
  @override
  Future<List<BikeBrand>> getBikeBrands({bool activeOnly = true}) async =>
      [BikeBrand(id: 'brand-1', tenantId: 't', name: 'Specialized')];
  @override
  Future<List<BikeModel>> getBikeModels(
          {String? brandId, bool activeOnly = true}) async =>
      [
        BikeModel(
            id: 'model-1',
            tenantId: 't',
            brandId: 'brand-1',
            name: 'Carve Comp 29')
      ];
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #getJobSubjects
          ? Future.value(<JobSubject>[])
          : super.noSuchMethod(invocation);
}

class _Customers extends ChangeNotifier implements CustomerService {
  final camila = Customer(
      id: 'c',
      tenantId: 't',
      name: 'Camila Rojas',
      rut: '',
      phone: '+56 9 0000 0000',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026));
  @override
  bool get hasListCustomersCache => true;
  @override
  List<Customer> get cachedListCustomers => [camila];
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #getCustomersForList
          ? Future.value([camila])
          : super.noSuchMethod(invocation);
}

class _Stock extends ChangeNotifier implements InventoryService {
  @override
  bool get hasLoaded => true;
  @override
  List<Product> get products => [];
  @override
  Future<List<Product>> searchProducts(String query,
          {int limit = 200, ProductType? productType}) async =>
      [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Statuses extends ChangeNotifier implements JobStatusService {
  @override
  List<JobStatusCustom> get activeStatuses => [];
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #loadStatuses
          ? Future<void>.value()
          : super.noSuchMethod(invocation);
}
