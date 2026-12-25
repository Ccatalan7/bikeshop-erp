// Una bici que ya había venido y no tiene foto se fotografía al recibirla. Una de
// cada tres que se reciben ya estaba, y ninguna tenía (2026-12-24).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/job_intake.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_form_dialog.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_guided_camera_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/job_intake_parts.dart';
import 'package:vinabike_erp/modules/settings/services/workshop_calendar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_bike_intake.dart';
import '../support/fake_phone_handoff.dart';
import '../support/frame_capture.dart';
import '../support/intake_screen.dart';

void main() {
  var calendar = const <Map<String, dynamic>>[];

  setUpAll(prepareFrameCapture);
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    SharedPreferences.setMockInitialValues({});
    await signInToShop(
        answer: (rpc, args) => rpc == 'workshop_calendar_v1' ? calendar : null);
    // Un teléfono sin cámara: aquí importa que se abra, no lo que ve.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/camera'),
            (call) async => const <Object?>[]);
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    BikeCameraSwitch.forced = null;
  });

  Future<void> settle(WidgetTester tester, [int turns = 20]) async {
    for (var i = 0; i < turns; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Hasta que aparezca: abrir la ficha y la cámara espera trabajo de verdad, y
  /// en una máquina cargada de GitHub veinte vueltas no alcanzaron (2026-12-25).
  Future<void> settleUntil(WidgetTester tester, Finder wanted) async {
    for (var i = 0; i < 25 && wanted.evaluate().isEmpty; i++) {
      await settle(tester, 10);
    }
    await settle(tester);
  }

  Future<IntakeShop> receive(WidgetTester tester, List<Bike> bikes,
      {bool camera = true,
      TargetPlatform on = TargetPlatform.macOS,
      Size size = const Size(1440, 920),
      Brightness brightness = Brightness.light}) async {
    debugDefaultTargetPlatformOverride = on;
    BikeCameraSwitch.forced = camera;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shop = IntakeShop(bikes);
    await tester.pumpWidget(intakeScreen(shop,
        app: (home) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.resolve(
                preset: AppearancePresets.all.first, brightness: brightness),
            home: home)));
    await settle(tester);
    return shop;
  }

  Finder chip(String bike) => find.byKey(ValueKey('job-intake-photo-$bike'));

  testWidgets('se ofrece al lado de la bici, y se va al guardar su ficha',
      (tester) async {
    final shop = await receive(tester, [camilasBike()]);
    expect(chip('b'), findsOneWidget);
    expect(find.bySemanticsLabel('Fotografiar Specialized Carve Comp 29'),
        findsOneWidget);
    await captureFrame('recibir-conocida-sin-foto');

    await tester.tap(chip('b'));
    await settle(tester);
    expect(tester.widget<BikeFormDialog>(find.byType(BikeFormDialog)).bike!.id,
        'b',
        reason: 'es la ficha de esa bici, no una nueva');
    expect(find.byType(BikeGuidedCameraPage), findsNothing,
        reason: 'en el computador la foto la saca el celular');
    await captureFrame('recibir-conocida-ficha');

    await tester.tap(find.text('Guardar rápido'));
    await settle(tester);
    expect(find.byType(BikeFormDialog), findsNothing);
    expect(shop.saves.single.id, 'b');
    expect(find.byKey(const ValueKey('job-intake-bike-b')), findsOneWidget);
    expect(chip('b'), findsNothing,
        reason: 'la imagen todavía viene en camino: no se pide otra vez');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('cerrar la ficha sin guardar la deja ofrecida', (tester) async {
    await receive(tester, [camilasBike()]);
    await tester.tap(chip('b'));
    await settle(tester);
    await tester.tap(find.text('Cancelar').last);
    await settle(tester);
    expect(find.byType(BikeFormDialog), findsNothing);
    expect(chip('b'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('sólo la bici que deja, y sólo si le falta la foto',
      (tester) async {
    await receive(tester, [
      camilasBike(),
      camilasBike(id: 'con-foto', photos: const ['https://x.cl/bici.jpg'])
    ]);
    expect(chip('b'), findsNothing, reason: 'todavía no dice cuál deja');
    expect(chip('con-foto'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('job-intake-bike-con-foto')));
    await settle(tester, 6);
    expect(chip('con-foto'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('job-intake-bike-b')));
    await settle(tester, 6);
    expect(chip('b'), findsOneWidget);
    expect(chip('con-foto'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('con la cámara apagada, el ingreso queda como estaba',
      (tester) async {
    await receive(tester, [camilasBike()], camera: false);
    expect(find.byKey(const ValueKey('job-intake-bike-b')), findsOneWidget);
    expect(chip('b'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('en un celular parte en la cámara, y al volver no se abre sola',
      (tester) async {
    await receive(tester, [camilasBike()],
        on: TargetPlatform.android, size: const Size(412, 915));
    await settleUntil(tester, chip('b'));
    final target = tester.getSize(chip('b'));
    expect(target.height, greaterThanOrEqualTo(48));
    await captureFrame('recibir-conocida-celular');
    await tester.tap(chip('b'));
    await settleUntil(tester, find.byType(BikeGuidedCameraPage));
    expect(find.byType(BikeGuidedCameraPage), findsOneWidget);
    Navigator.of(tester.element(find.byType(BikeGuidedCameraPage))).pop();
    await settle(tester);
    await settleUntil(tester, find.byKey(const ValueKey('bike-intake-start')));
    expect(find.byType(BikeGuidedCameraPage), findsNothing);
    expect(find.byType(BikeFormDialog), findsOneWidget);
    expect(find.byKey(const ValueKey('bike-intake-start')), findsOneWidget,
        reason: 'la foto se puede sacar igual, con el botón de siempre');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('si en el celular piden el diagnóstico, se recibe sola',
      (tester) async {
    final phones = FakePhoneHandoffs();
    final photos = FakeBikeIntake()
      ..remotePhoto = img.encodePng(img.Image(width: 24, height: 16))
      ..onLook = () => {
            'readingStatus': 'done',
            'reading': FakeBikeIntake.facts({'color': 'Rojo y negro'})
          };
    PhoneHandoffSession.debugGateway = phones;
    BikeIntakeSession.debugGateway = photos;
    addTearDown(() {
      PhoneHandoffSession.debugGateway = null;
      BikeIntakeSession.debugGateway = null;
    });
    final shop = await receive(tester, [camilasBike()]);
    await tester.enterText(find.byKey(const ValueKey('job-intake-request')),
        'Frena poco y suena al pedalear');
    await settle(tester, 6);
    await tester.tap(chip('b'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('bike-intake-phone')));
    await settle(tester);
    final sent = phones.rows.values.single;
    expect((sent.bikeId, sent.canReview), ('b', true),
        reason: 'la misma bici, y con la firma y el diagnóstico a mano');

    await phones.move(sent.id, 'photo', setId: 'fotos');
    await phones.move(sent.id, 'review');
    await settle(tester, 60);
    expect(find.byType(BikeFormDialog), findsNothing);
    expect(shop.saves.single.id, 'b');
    expect(photos.attached, [('fotos', 'b')]);
    expect(shop.asked, contains(#jobCreationCommand),
        reason: 'nadie volvió al mesón a apretar «Recibir»');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('no propone entregar un día que el taller cierra',
      (tester) async {
    final now = DateTime.now();
    final closed = jobIntakeNextWorkshopDay(now);
    calendar = [
      {
        'day': WorkshopCalendarService.dateParam(closed),
        'closed': true,
        'name': 'Navidad',
        'origin': 'holiday',
        'irrenunciable': true,
        'week_hours': 8.5,
      }
    ];
    addTearDown(() => calendar = const []);
    await receive(tester, [camilasBike()]);
    final offered = tester.widget<JobIntakeChip>(
        find.byKey(const ValueKey('job-intake-deadline-next')));
    expect(offered.label,
        jobIntakeDayLabel(jobIntakeNextWorkshopDay(now, closed: {closed})));
    expect(offered.label, isNot(jobIntakeDayLabel(closed)));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('se ve bien de noche', (tester) async {
    await receive(tester, [camilasBike()], brightness: Brightness.dark);
    expect(chip('b'), findsOneWidget);
    await captureFrame('recibir-conocida-oscuro');
    debugDefaultTargetPlatformOverride = null;
  });
}
