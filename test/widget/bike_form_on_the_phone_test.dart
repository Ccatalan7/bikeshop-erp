// El formulario del computador mientras la foto se saca con el celular: se llena
// solo, respeta lo escrito y, si en el celular piden el diagnóstico, guarda solo.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_form_dialog.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_photo_analysis.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/services/workshop_command_outbox.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_color_field.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/phone_sent_dialog.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_bike_intake.dart';
import '../support/fake_phone_handoff.dart';
import '../support/frame_capture.dart';
import '../support/pick_bike_color.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'test-anon-key');
  });

  late FakePhoneHandoffs server;
  late FakeBikeIntake photos;
  late PhoneHandoffSession desk;
  late _Shop shop;
  Bike? saved;

  Future<void> open(WidgetTester tester, {List<PhoneTarget>? phones}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    BikeCameraSwitch.forced = true;
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server = FakePhoneHandoffs();
    if (phones != null) server.phones = phones;
    photos = FakeBikeIntake()
      ..remotePhoto = img.encodePng(img.Image(width: 24, height: 16));
    desk = PhoneHandoffSession(gateway: server);
    shop = _Shop();
    saved = null;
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
                        onPressed: () async => saved = await showDialog<Bike>(
                            context: context,
                            builder: (_) => BikeFormDialog(
                                customerId: 'c',
                                phone: desk,
                                canReviewOnPhone: true,
                                intakeSession: BikeIntakeSession(
                                    gateway: photos,
                                    prepare: plainPhotos,
                                    patience:
                                        const Duration(milliseconds: 20)))),
                        child: const Text('Nueva bici')))))));
    await tester.tap(find.text('Nueva bici'));
    await tester.pumpAndSettle();
  }

  void close() {
    debugDefaultTargetPlatformOverride = null;
    BikeCameraSwitch.forced = null;
  }

  Future<void> work(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('el de quien vive afuera se ofrece, y un toque no lo hace sonar',
      (tester) async {
    await open(tester, phones: const [
      PhoneTarget(userId: 'afuera', name: 'Claudia', mine: false, away: true)
    ]);
    expect(find.text('Seguir en el celular'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await work(tester);
    expect(server.sentTo, isEmpty);
    await captureFrame('formulario-elige-celular');
    await tester.tap(find.text('Celular de Claudia'));
    await work(tester);
    expect(server.sentTo, ['afuera']);
    expect(find.text('Notificación enviada'), findsWidgets);
    await server.move(desk.current!.id, 'done');
    await work(tester);
    close();
  });

  testWidgets('la foto del celular llena el formulario, sin pisar lo escrito',
      (tester) async {
    await open(tester);
    await pickBikeColor(tester, ['Naranjo']);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await work(tester);
    // El cuadro lo deja de manifiesto; al cerrarlo, la tarjeta lo sigue diciendo.
    expect(find.byType(PhoneSentDialog), findsOneWidget);
    await tester.pumpAndSettle();
    await captureFrame('formulario-notificacion-enviada');
    await tester.tap(find.byKey(const ValueKey('phone-sent-close')));
    await tester.pumpAndSettle();
    expect(find.text('Notificación enviada'), findsOneWidget);
    await captureFrame('formulario-espera-al-celular');

    final id = desk.current!.id;
    photos.onLook = () => {
          'readingStatus': 'done',
          'reading': FakeBikeIntake.facts(
              {'brand': 'Trek', 'model': 'Marlin 7', 'color': 'Azul'})
        };
    await server.move(id, 'open');
    await work(tester);
    expect(find.text('Abierto en el celular'), findsOneWidget);
    expect(find.byType(PhoneSentDialog), findsNothing,
        reason: 'el cuadro ya se había cerrado');
    await captureFrame('formulario-abierto-en-el-celular');
    await server.move(id, 'photo', setId: 'fotos');
    await work(tester);
    expect(find.text('Trek Marlin 7'), findsWidgets);
    expect(find.widgetWithText(BikeColorField, 'Naranjo'), findsOneWidget);
    expect(shop.saves, isEmpty, reason: 'nadie pidió guardar');

    // «Listo» en el celular: aquí sigue todo como estaba.
    await server.move(id, 'done');
    await work(tester);
    expect(find.text('Trek Marlin 7'), findsWidgets);
    expect(saved, isNull);
    close();
  });

  testWidgets('«Seguir aquí» desde el código trae la tarea de vuelta',
      (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('phone-sent-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bike-intake-code')));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('phone-sent-here')));
    await tester.pumpAndSettle();
    expect(server.moves, ['back']);
    expect(find.byType(PhoneSentDialog), findsNothing);
    expect(find.byKey(const ValueKey('bike-intake-phone')), findsOneWidget);
    expect(find.byType(BikeFormDialog), findsOneWidget);
    close();
  });

  testWidgets('si en el celular piden el diagnóstico, la bici se guarda sola',
      (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await work(tester);
    final id = desk.current!.id, bike = desk.current!.bikeId;
    Map<String, dynamic> reading(String status) => {
          'readingStatus': status,
          'reading':
              FakeBikeIntake.facts({'brand': 'Trek', 'model': 'Marlin 7'})
        };
    photos.onLook = () => reading('seen');
    await server.move(id, 'photo', setId: 'fotos');
    await server.move(id, 'review');
    await work(tester);
    expect(shop.saves, isEmpty, reason: 'todavía se está leyendo');
    photos.onLook = () => reading('done');
    await work(tester);
    await tester.pumpAndSettle();
    expect(shop.saves.single.id, bike);
    expect(shop.saves.single.brand, 'Trek');
    expect(saved!.id, bike);
    expect(photos.attached, [('fotos', bike)]);
    expect(desk.current!.state, PhoneHandoffState.review,
        reason: 'el trabajo todavía no se guarda: el celular sigue esperando');
    desk.close(saved: true);
    await tester.pumpAndSettle();
    close();
  });

  testWidgets('lo confirmado y lo corregido de la foto se guardan con la bici',
      (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await work(tester);
    final id = desk.current!.id;
    photos.onLook = () => {
          'readingStatus': 'done',
          'reading': FakeBikeIntake.facts({
            'brand': 'Trek',
            'model': 'Marlin 7',
            'groupset': 'Shimano Altus',
          }, low: {
            'wheel': '29',
            'fork': 'RST Gila',
            'tires': 'WTB Trail Boss 29x2.25',
            'cassette': 'Shimano HG200',
          })
        };
    await server.move(id, 'photo', setId: 'fotos');
    await tester.pumpAndSettle();
    for (final label in ['Aro', 'Horquilla']) {
      final confirm = find.bySemanticsLabel('Confirmar $label');
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(confirm, findsNothing);
    }
    await tester.ensureVisible(find.text('WTB Trail Boss 29x2.25'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WTB Trail Boss 29x2.25'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('bike-part-tires')), 'Maxxis Ardent 29x2.25');
    await tester.tap(find.byKey(const ValueKey('bike-part-save')));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar'), findsOneWidget, reason: 'queda el piñón');

    await server.move(id, 'review');
    await work(tester);
    await tester.pumpAndSettle();
    final profile = shop.profiles.single!;
    expect(photoObservations(profile), {
      'groupset': 'Shimano Altus',
      'fork': 'RST Gila',
      'tires': 'Maxxis Ardent 29x2.25',
      'cassette': 'Shimano HG200',
    });
    expect(confirmedObservations(profile), {'fork', 'tires'});
    expect(sheetObservations(profile), {'cassette'});
    expect(profile.technicalConfirmed['wheelSize'], isTrue);
    expect(profile.technicalSources['wheelSize'], 'mechanic');
    desk.close(saved: true);
    await tester.pumpAndSettle();
    close();
  });

  testWidgets('lo dicho en el celular llega solo, sin pisar lo escrito aquí',
      (tester) async {
    await open(tester);
    await pickBikeColor(tester, ['Naranjo']);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await work(tester);
    final id = desk.current!.id;
    photos.onLook = () => {
          'readingStatus': 'done',
          'reading': FakeBikeIntake.facts({
            'brand': 'Trek',
            'model': 'Marlin 7'
          }, low: {
            'color': 'Azul',
            'wheel': '29',
            'fork': 'RST Gila',
            'tires': 'WTB Trail Boss 29x2.25',
            'seatpost_diameter_mm': '27.2',
          })
        };
    // Lo dicho puede llegar antes que la lectura.
    await server.say(id, {'fork': 'RST Gila'});
    await server.move(id, 'photo', setId: 'fotos');
    await tester.pumpAndSettle();
    await server.say(id, {
      'color': 'Azul',
      'wheel': '29',
      'tires': 'Maxxis Ardent 29x2.25',
      'seatpost_diameter_mm': '',
    });
    await tester.pumpAndSettle();
    expect(find.text('Confirmar'), findsNothing);
    expect(find.widgetWithText(BikeColorField, 'Naranjo'), findsOneWidget);
    await server.say(id, {'tires': 'Maxxis Ardent 29x2.4'});
    await tester.pumpAndSettle();
    expect(find.text('Maxxis Ardent 29x2.4'), findsOneWidget);

    await server.move(id, 'review');
    await work(tester);
    await tester.pumpAndSettle();
    final profile = shop.profiles.single!;
    expect(photoObservations(profile),
        {'fork': 'RST Gila', 'tires': 'Maxxis Ardent 29x2.4'});
    expect(confirmedObservations(profile), {'fork', 'tires'});
    expect(profile.technicalConfirmed['wheelSize'], isTrue);
    expect(shop.saves.single.color, 'Naranjo');
    desk.close(saved: true);
    await tester.pumpAndSettle();
    close();
  });

  testWidgets('sin marca no guarda a medias: queda abierto para completarla',
      (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await work(tester);
    final id = desk.current!.id;
    photos.onLook = () => {
          'readingStatus': 'done',
          'reading': FakeBikeIntake.facts({'color': 'Azul'})
        };
    await server.move(id, 'photo', setId: 'fotos');
    await server.move(id, 'review');
    await work(tester);
    await tester.pumpAndSettle();
    expect(shop.saves, isEmpty);
    expect(find.byType(BikeFormDialog), findsOneWidget);
    desk.close(saved: false);
    await tester.pumpAndSettle();
    close();
  });
}

class _Tenant extends ChangeNotifier implements TenantService {
  @override
  Future<String?> getTenantId() async => 't';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Shop extends ChangeNotifier implements BikeshopService {
  final saves = <Bike>[];
  final profiles = <BikeProfile?>[];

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
    profiles.add(profile);
    return BikeAggregateSaveResult(
        bike: bike, profile: profile, operationId: 'o', replayed: false);
  }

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
