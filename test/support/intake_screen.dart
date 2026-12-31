// La pantalla «Recibir» con una persona y su bici inventadas, y una base que
// contesta lo mínimo. La usan las guías y las pruebas del ingreso.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/mechanic_job_form_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_status_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/workshop_command_outbox.dart';
import 'package:vinabike_erp/modules/crm/models/crm_models.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/shared/models/product.dart';
import 'package:vinabike_erp/shared/services/inventory_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

/// «Recibir» para Camila, con las bicis que [shop] le conoce y los productos de
/// [stock].
Widget intakeScreen(IntakeShop shop,
        {required Widget Function(Widget) app,
        List<Product> stock = const []}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider<BikeshopService>.value(value: shop),
        ChangeNotifierProvider<CustomerService>.value(value: _Customers()),
        ChangeNotifierProvider<InventoryService>.value(value: _Stock(stock)),
        ChangeNotifierProvider<JobStatusService>.value(value: _Statuses()),
        ChangeNotifierProvider<TenantService>.value(value: TenantService()),
      ],
      child: app(const Scaffold(
          body: MechanicJobFormPage(customerId: 'c', isEmbedded: true))),
    );

/// La bici de Camila, por si ya había venido.
Bike camilasBike({String id = 'b', List<String> photos = const []}) => Bike(
      id: id,
      tenantId: 't',
      customerId: 'c',
      brandId: 'brand-1',
      modelId: 'model-1',
      brand: 'Specialized',
      model: 'Carve Comp 29',
      imageUrls: photos,
      createdAt: DateTime(2026, 12, 22),
      updatedAt: DateTime(2026, 12, 22),
    );

/// Una sesión del taller, con «Recibir», el diagnóstico rápido y [settings]
/// encendidos. [answer] contesta una función de la base; sin respuesta, viene
/// vacía.
Future<void> signInToShop(
    {Object? Function(String rpc, Map<String, dynamic> args)? answer,
    List<String> settings = const []}) async {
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
          for (final key in settings) {'key': key, 'value': 'on'},
        ], request);
      }
      if (path.contains('/rpc/') && answer != null) {
        // Sin parámetros, el cliente manda «null».
        final args = request.body.isEmpty
            ? const <String, dynamic>{}
            : jsonDecode(request.body) as Map<String, dynamic>? ?? const {};
        return rows(answer(path.split('/rpc/').last, args) ?? [], request);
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

class IntakeTenant extends ChangeNotifier implements TenantService {
  @override
  Future<String?> getTenantId() async => 't';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class IntakeShop extends ChangeNotifier implements BikeshopService {
  IntakeShop([this.bikes = const []]);

  /// Las bicis que Camila ya trajo.
  List<Bike> bikes;
  final saves = <Bike>[];

  /// Lo que se le pidió y aquí no se contesta: hasta dónde llegó un guardado.
  final asked = <Symbol>[];

  @override
  Future<List<Bike>> getBikes(
          {String? customerId,
          String? searchTerm,
          bool forceRefresh = false}) async =>
      bikes;
  @override
  Future<BikeAggregate> getBikeAggregate(String bikeId) async => BikeAggregate(
      bike: bikes.singleWhere((bike) => bike.id == bikeId), profile: null);
  @override
  Future<BikeAggregateSaveResult> saveBikeAggregate({
    required Bike bike,
    required BikeProfile? profile,
    required String operationKey,
    DateTime? expectedBikeUpdatedAt,
    DateTime? expectedProfileUpdatedAt,
    WorkshopCommandTrigger trigger = WorkshopCommandTrigger.save,
    Set<String>? acknowledgedPendingCreations,
    Set<String> clearCatalogLinks = const {},
  }) async {
    saves.add(bike);
    return BikeAggregateSaveResult(
        bike: bike, profile: profile, operationId: 'o', replayed: false);
  }

  @override
  Future<List<WorkshopCommandRun>> resumePendingBikeCommands(
          {String? bikeId, String? jobId}) async =>
      const [];
  @override
  Future<({String? pendingSaveKey, bool unreadable})> pendingBikeSaveState(
          String bikeId) async =>
      (pendingSaveKey: null, unreadable: false);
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
  Future<BikeBrand?> getBikeBrandById(String id) async =>
      BikeBrand(id: 'brand-1', tenantId: 't', name: 'Specialized');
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
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getJobSubjects) {
      return Future.value(<JobSubject>[]);
    }
    asked.add(invocation.memberName);
    return super.noSuchMethod(invocation);
  }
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
  _Stock(this.products);
  @override
  final List<Product> products;
  @override
  bool get hasLoaded => true;
  @override
  Future<Product?> getProductById(String id,
          {bool forceRefresh = false}) async =>
      products.where((product) => product.id == id).firstOrNull;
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
