// El computador mandó una bici al celular, el celular la guardó con sus fotos y, tres
// segundos después, el computador guardó la misma ficha: el servidor la rechazó,
// la ficha quedó bloqueada y «Recargar» botaba lo escrito (2026-12-29, 17:37).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_form_dialog.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/workshop_command_outbox.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_bike_catalog.dart';
import '../support/frame_capture.dart';
import '../support/pick_bike_color.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'test-anon-key');
  });

  Bike bike([Map<String, dynamic> changes = const {}]) => Bike.fromJson({
        'id': 'bici',
        'tenant_id': 't',
        'customer_id': 'c',
        'brand_id': 'brand-1',
        'brand': 'Trek',
        'model_id': 'model-1',
        'model': 'Marlin 7',
        'bike_type': 'mountain_hardtail',
        'image_urls': <String>[],
        'is_active': true,
        'created_at': '2026-12-29T19:00:00Z',
        'updated_at': '2026-12-29T19:00:00Z',
        ...changes,
      });

  BikeProfile sheet(Map<String, Object?> values) => BikeProfile(
          id: 'ficha',
          tenantId: 't',
          bikeId: 'bici',
          technicalProfile: {
            'values': values,
            'sources': {for (final key in values.keys) key: 'mechanic'},
            'confirmed': {for (final key in values.keys) key: true},
          });

  Future<(_Shop, List<Bike?>)> open(
      WidgetTester tester, List<BikeAggregate> versions) async {
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shop = _Shop(versions);
    final closed = <Bike?>[];
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<BikeshopService>.value(value: shop),
          ChangeNotifierProvider<TenantService>.value(value: _Tenant()),
        ],
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.resolve(
                preset: AppearancePresets.all.first,
                brightness: Brightness.light),
            home: Builder(
                builder: (context) => Scaffold(
                    body: TextButton(
                        onPressed: () async => closed.add(
                            await showDialog<Bike>(
                                context: context,
                                builder: (_) => BikeFormDialog(
                                    customerId: 'c',
                                    bike: versions.first.bike,
                                    catalogService:
                                        FakeBikeCatalog(const [])))),
                        child: const Text('Editar')))))));
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    return (shop, closed);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Guardar rápido').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('queda lo del celular y lo del computador, y la ficha se cierra',
      (tester) async {
    final (shop, closed) = await open(tester, [
      BikeAggregate(bike: bike(), profile: null),
      BikeAggregate(
          bike: bike({
            'year': 2021,
            'image_url': 'https://fotos/celular.jpg',
            'image_urls': ['https://fotos/celular.jpg'],
            'updated_at': '2026-12-29T20:37:42Z'
          }),
          profile: sheet({'brakeType': 'hydraulic_disc'})),
    ]);
    await pickBikeColor(tester, ['Naranjo']);
    shop.refuse = 1;
    await save(tester);

    expect(shop.saves, hasLength(2));
    final (bike: sent, :profile, :expected) = shop.saves.last;
    expect(expected, DateTime.utc(2026, 12, 29, 20, 37, 42));
    expect(sent.color, 'Naranjo');
    expect(sent.year, 2021);
    expect(sent.imageUrls, ['https://fotos/celular.jpg']);
    expect(sent.displayName, 'Trek Marlin 7 2021');
    expect(profile!.technicalValues['brakeType'], 'hydraulic_disc');
    expect(profile.technicalConfirmed['brakeType'], isTrue);
    expect(find.byType(BikeFormDialog), findsNothing);
    expect(closed.single?.year, 2021);
    expect(find.text('Bici guardada, con el cambio que hizo otra persona'),
        findsOneWidget);
    await captureFrame('ficha-guardada-con-el-otro-cambio');
    await tester.pumpAndSettle(const Duration(seconds: 9));
  });

  testWidgets('el mismo dato distinto se dice al guardar', (tester) async {
    final (shop, _) = await open(tester, [
      BikeAggregate(bike: bike(), profile: null),
      BikeAggregate(bike: bike({'color': 'Azul'}), profile: null),
    ]);
    await pickBikeColor(tester, ['Naranjo']);
    shop.refuse = 1;
    await save(tester);
    expect(shop.saves.last.bike.color, 'Naranjo');
    expect(find.textContaining('Color: Naranjo, no Azul'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 9));
  });

  testWidgets('sin leer lo del otro no se pierde nada: se vuelve a guardar',
      (tester) async {
    final (shop, _) =
        await open(tester, [BikeAggregate(bike: bike(), profile: null)]);
    await pickBikeColor(tester, ['Naranjo']);
    shop
      ..refuse = 1
      ..offline = true;
    await save(tester);
    expect(find.byType(BikeFormDialog), findsOneWidget);
    expect(find.text('Recargar'), findsNothing);
    expect(find.textContaining('vuelve a guardar'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 9));
    shop
      ..refuse = 1
      ..offline = false;
    await save(tester);
    expect(shop.saves.last.bike.color, 'Naranjo');
    expect(find.byType(BikeFormDialog), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 9));
  });
}

class _Tenant extends ChangeNotifier implements TenantService {
  @override
  Future<String?> getTenantId() async => 't';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Shop extends ChangeNotifier implements BikeshopService {
  _Shop(this.versions);

  /// Lo que se lee cada vez; la última se repite.
  final List<BikeAggregate> versions;
  var refuse = 0, offline = false, _reads = 0;
  final saves = <({Bike bike, BikeProfile? profile, DateTime? expected})>[];

  @override
  Future<BikeAggregate> getBikeAggregate(String bikeId) async {
    if (offline) throw Exception('sin conexión');
    return versions[(_reads++).clamp(0, versions.length - 1)];
  }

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
    saves.add((bike: bike, profile: profile, expected: expectedBikeUpdatedAt));
    if (refuse-- > 0) {
      throw const PostgrestException(
          message: 'Bicycle changed since it was loaded; reload before saving',
          code: 'PT409');
    }
    return BikeAggregateSaveResult(
        bike: bike, profile: profile, operationId: 'o', replayed: false);
  }

  @override
  Future<({String? pendingSaveKey, bool unreadable})> pendingBikeSaveState(
          String bikeId) async =>
      (pendingSaveKey: null, unreadable: false);
  @override
  Future<List<WorkshopCommandRun>> resumePendingBikeCommands(
          {String? bikeId, String? jobId}) async =>
      const [];
  @override
  Future<List<BikeBrand>> getBikeBrands({bool activeOnly = true}) async =>
      [BikeBrand(id: 'brand-1', tenantId: 't', name: 'Trek')];
  @override
  Future<List<BikeModel>> getBikeModels(
          {String? brandId, bool activeOnly = true}) async =>
      [
        BikeModel(
            id: 'model-1', tenantId: 't', brandId: 'brand-1', name: 'Marlin 7')
      ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
