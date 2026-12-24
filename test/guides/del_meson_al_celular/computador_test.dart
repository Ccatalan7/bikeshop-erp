// «Del mesón al celular», lo que se ve en el computador. Cada pantalla se
// compara con lo que decía cuando se publicó la guía, y de aquí mismo salen sus
// imágenes: docs/guides/README.md.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/bike_form_dialog.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

import '../../support/fake_bike_intake.dart';
import '../../support/fake_phone_handoff.dart';
import '../../support/frame_capture.dart';
import '../../support/guide_screens.dart';
import '../../support/intake_screen.dart';
import 'historia.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CL');
    SharedPreferences.setMockInitialValues({});
    await signInToShop(
        answer: (rpc, args) =>
            rpc == 'job_diagnosis_gaps_v1' && args['p_request'] == askedFor
                ? guideAnswer(folder, 'lo-que-pidio')
                : null);
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    BikeCameraSwitch.forced = null;
  });

  Future<void> receive(WidgetTester tester,
      {required bool known, required String request}) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    sizeTo(tester, const Size(1080, 900));
    await tester.pumpWidget(
        intakeScreen(IntakeShop([if (known) camilasBike()]), app: app));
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
          ChangeNotifierProvider<BikeshopService>.value(value: IntakeShop()),
          ChangeNotifierProvider<TenantService>.value(value: IntakeTenant()),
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
