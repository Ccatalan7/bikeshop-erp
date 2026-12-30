// «Seguir en el celular»: lo que se ve en el teléfono y en el computador
// (láminas 3 y 4 de GPT, 2026-12-21).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/pages/phone_intake_page.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_intake_card.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/phone_sent_dialog.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_bike_intake.dart';
import '../support/fake_phone_handoff.dart';
import '../support/frame_capture.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final photo = Uint8List.fromList(
      File('test/fixtures/bike_camera/mtb-oxford.jpg').readAsBytesSync());
  ThemeData theme(Brightness brightness) => AppTheme.resolve(
      preset: AppearancePresets.all.first, brightness: brightness);

  void screen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> settlePhoto(WidgetTester tester) async {
    await tester.runAsync(() => precacheImage(
        MemoryImage(photo), tester.element(find.byType(Scaffold).first)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<(FakePhoneHandoffs, FakeBikeIntake, PhoneHandoffSession)> phonePage(
      WidgetTester tester,
      {bool canReview = true,
      bool canSign = false,
      FutureOr<BikeCapture?> capture,
      bool inBrowser = false,
      Map<String, dynamic>? answer,
      String? jobBikeId}) async {
    screen(tester, const Size(400, 860));
    final server = FakePhoneHandoffs()..signs = canSign;
    final photos = FakeBikeIntake()
      ..answer = (_) =>
          answer ??
          FakeBikeIntake.facts({
            'brand': 'Oxford',
            'model': 'Merak',
            'color': 'Rojo y negro',
            'wheel': '27.5',
            'brakes': 'hydraulic_disc',
          }, low: {
            'years': '2021'
          });
    final desk = PhoneHandoffSession(gateway: server);
    await desk.send(server.phones.first,
        bikeId: 'bici', canReview: canReview, jobBikeId: jobBikeId);
    final id = desk.current!.id;
    await tester.pumpWidget(MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      routerConfig: GoRouter(initialLocation: '/taller/bicicletas', routes: [
        GoRoute(
            path: '/taller/bicicletas',
            builder: (context, _) => Scaffold(
                body: TextButton(
                    onPressed: () => context.push('/celular'),
                    child: const Text('la app')))),
        GoRoute(
            path: '/celular',
            builder: (_, __) => PhoneIntakePage(
                handoffId: id,
                includeWorkspaceShell: false,
                phone: PhoneHandoffSession(gateway: server),
                intake:
                    BikeIntakeSession(gateway: photos, prepare: plainPhotos),
                camera: inBrowser ? null : (_) async => capture)),
        GoRoute(
            path: '/taller/pegas/firma/:id',
            builder: (_, state) =>
                Scaffold(body: Text('firma ${state.pathParameters['id']}'))),
        GoRoute(
            path: '/taller/pegas/revision/:id',
            builder: (_, state) =>
                Scaffold(body: Text('revisión ${state.pathParameters['id']}'))),
      ]),
    ));
    await tester.tap(find.text('la app'));
    await tester.pumpAndSettle();
    addTearDown(desk.dispose);
    return (server, photos, desk);
  }

  testWidgets('abre la cámara de esa bici, se llena sola y «Listo» vuelve',
      (tester) async {
    final (server, photos, desk) =
        await phonePage(tester, capture: BikeCapture.single(photo));
    await settlePhoto(tester);
    expect(photos.startedFor, ['bici']);
    expect(desk.current!.setId, photos.started.single,
        reason: 'el computador ya sabe cuáles fotos mirar');
    expect(find.text('Camila Rojas'), findsOneWidget);
    expect(find.text('Oxford Merak'), findsOneWidget);
    await captureFrame('celular-ficha-llena');
    await tester.tap(find.byKey(const ValueKey('phone-intake-done')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Nada pendiente en el celular'), findsNothing,
        reason: 'al salir se va lo que había, no otra pantalla');
    await tester.pumpAndSettle();
    expect(find.text('la app'), findsOneWidget);
    expect(server.moves, ['open', 'photo', 'done']);
  });

  testWidgets('lo que se confirma o corrige aquí aparece en el computador',
      (tester) async {
    final (server, photos, desk) = await phonePage(tester,
        capture: BikeCapture.single(photo),
        answer: FakeBikeIntake.facts({
          'brand': 'Oxford',
          'model': 'Merak'
        }, low: {
          'years': '2021',
          'fork': 'RST Gila',
          'tires': 'WTB Trail Boss 29x2.25',
        }));
    await settlePhoto(tester);
    await captureFrame('celular-por-confirmar');
    Future<void> press(Finder what) async {
      await tester.ensureVisible(what);
      await tester.pumpAndSettle();
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    await press(find.bySemanticsLabel('Confirmar Horquilla'));
    expect(desk.current!.said, {'fork': 'RST Gila'});
    await press(find.text('WTB Trail Boss 29x2.25'));
    await tester.enterText(
        find.byKey(const ValueKey('bike-part-tires')), 'Maxxis Ardent 29x2.25');
    // Se cortó la señal justo ahí: se ve igual, y va con lo siguiente.
    server.failure = StateError('sin red');
    await press(find.byKey(const ValueKey('bike-part-save')));
    expect(find.text('Maxxis Ardent 29x2.25'), findsOneWidget);
    expect(find.bySemanticsLabel('Confirmar Neumáticos'), findsNothing);
    expect(desk.current!.said, {'fork': 'RST Gila'});

    await tester.tap(find.byKey(const ValueKey('phone-intake-done')));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo enviar. Revisa la conexión.'), findsOneWidget);
    expect(find.text('Maxxis Ardent 29x2.25'), findsOneWidget,
        reason: 'no se va sin entregarlo');
    server.failure = null;
    await tester.tap(find.byKey(const ValueKey('phone-intake-done')));
    await tester.pumpAndSettle();
    expect(find.text('la app'), findsOneWidget);
    expect(server.rows.values.single.said,
        {'fork': 'RST Gila', 'tires': 'Maxxis Ardent 29x2.25'});
  });

  testWidgets(
      'el diagnóstico espera a que el computador guarde, y se abre solo',
      (tester) async {
    final (_, __, desk) =
        await phonePage(tester, capture: BikeCapture.single(photo));
    await settlePhoto(tester);
    await tester.tap(find.byKey(const ValueKey('phone-intake-review')));
    await tester.pump();
    await tester.pump();
    expect(desk.current!.state, PhoneHandoffState.review);
    expect(find.text('Guardando el ingreso'), findsOneWidget);
    await captureFrame('celular-guardando');
    await tester.pump(const Duration(seconds: 16));
    expect(find.text('Falta guardar en el computador'), findsOneWidget);
    await desk.saved('bici-del-trabajo');
    await tester.pumpAndSettle();
    expect(find.text('revisión bici-del-trabajo'), findsOneWidget);
    expect(desk.waiting, isFalse);
  });

  testWidgets(
      'con la recepción encendida, la firma va primero y abre la del trabajo',
      (tester) async {
    final (_, __, desk) = await phonePage(tester,
        canSign: true, capture: BikeCapture.single(photo));
    await settlePhoto(tester);
    final sign = find.byKey(const ValueKey('phone-intake-sign'));
    expect(
        find.descendant(of: sign, matching: find.text('Condiciones y firma')),
        findsOneWidget);
    expect(
        tester.getTopLeft(sign).dy,
        lessThan(tester
            .getTopLeft(find.byKey(const ValueKey('phone-intake-review')))
            .dy));
    await captureFrame('celular-con-firma');
    await tester.tap(sign);
    await tester.pump();
    await tester.pump();
    expect(desk.current!.state, PhoneHandoffState.review,
        reason: 'el computador guarda igual que para el diagnóstico');
    expect(find.text('Guardando el ingreso'), findsOneWidget);
    await desk.saved('bici-del-trabajo');
    await tester.pumpAndSettle();
    expect(find.text('firma trabajo-de-bici-del-trabajo'), findsOneWidget);
  });

  testWidgets('sin trabajo que guardar no ofrece ni la firma ni el diagnóstico',
      (tester) async {
    final (_, __, desk) = await phonePage(tester,
        canReview: false, canSign: true, capture: BikeCapture.single(photo));
    await settlePhoto(tester);
    expect(find.byKey(const ValueKey('phone-intake-sign')), findsNothing);
    expect(find.byKey(const ValueKey('phone-intake-review')), findsNothing);
    expect(find.byKey(const ValueKey('phone-intake-done')), findsOneWidget);
    desk.close(saved: true);
    await tester.pumpAndSettle();
    expect(find.text('Nada pendiente en el celular'), findsOneWidget);
  });

  testWidgets('el diagnóstico de un trabajo guardado se abre directo',
      (tester) async {
    await phonePage(tester, jobBikeId: 'ya-guardada');
    expect(find.text('revisión ya-guardada'), findsOneWidget);
  });

  testWidgets(
      'salir de la cámara deja volver a abrirla; traerlo de vuelta lo dice',
      (tester) async {
    final (_, __, desk) = await phonePage(tester);
    expect(find.text('Fotografiar bici'), findsOneWidget);
    desk.bringBack();
    await tester.pumpAndSettle();
    expect(find.text('Este ingreso sigue en el computador'), findsOneWidget);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('la app'), findsOneWidget);
  });

  // El iPhone entra por la página: su navegador sólo muestra la cámara cuando la
  // persona la toca (2026-12-29).
  testWidgets(
      'en el navegador espera el toque, y la foto sigue el mismo camino',
      (tester) async {
    var shots = 0;
    BikeIntakeSession.debugPick = () async {
      shots++;
      return photo;
    };
    addTearDown(() => BikeIntakeSession.debugPick = null);
    final (server, photos, desk) = await phonePage(tester, inBrowser: true);
    expect(shots, 0, reason: 'abrirla sola la dejaría bloqueada');
    expect(find.text('Camila Rojas'), findsOneWidget);
    await captureFrame('celular-navegador');
    await tester.tap(find.text('Fotografiar bici'));
    await tester.pumpAndSettle();
    expect(shots, 1);
    // El cambio y el mando, cada uno con su toque, y «Listo».
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('bike-shots-next')));
      await tester.pumpAndSettle();
    }
    await settlePhoto(tester);
    expect(shots, 3);
    expect(find.text('Oxford Merak'), findsOneWidget);
    expect(desk.current!.setId, photos.started.single);
    expect(server.moves, ['open', 'photo']);
    desk.close(saved: true);
    await tester.pumpAndSettle();
    // Donde no se puede guiar la foto es, para esta pantalla, lo mismo que un
    // navegador.
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('traído de vuelta con la cámara abierta, esa foto no se manda',
      (tester) async {
    final camera = Completer<BikeCapture?>();
    final (server, photos, desk) =
        await phonePage(tester, capture: camera.future);
    desk.bringBack();
    await tester.pumpAndSettle();
    camera.complete(BikeCapture.single(photo));
    await tester.pumpAndSettle();
    expect(photos.uploads, isEmpty);
    expect(server.moves, ['open', 'back']);
    expect(find.text('Este ingreso sigue en el computador'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('el computador ofrece el celular y espera (${brightness.name})',
        (tester) async {
      screen(tester, const Size(420, 520));
      final server = FakePhoneHandoffs();
      final phone = PhoneHandoffSession(gateway: server);
      final intake =
          BikeIntakeSession(gateway: FakeBikeIntake(), prepare: plainPhotos);
      addTearDown(phone.dispose);
      addTearDown(intake.dispose);
      await phone.loadTargets();
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme(brightness),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: BikeIntakeCard(
                session: intake,
                form: const {},
                roomy: true,
                phone: phone,
                onPhone: (to) =>
                    phone.send(to, bikeId: 'bici', customerId: 'c'),
                onPick: () {}),
          ),
        ),
      ));
      expect(find.text('Seguir en el celular'), findsOneWidget);
      expect(find.text('Elegir foto'), findsOneWidget);
      await captureFrame('computador-ofrece-${brightness.name}');
      await tester.tap(find.byKey(const ValueKey('bike-intake-other-phone')));
      await tester.pumpAndSettle();
      expect(find.text('Celular de Braulio'), findsOneWidget);
      await tester.tap(find.text('Celular de Braulio'));
      await tester.pumpAndSettle();
      expect(server.sentTo, ['otro']);
      expect(find.byType(PhoneSentDialog), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('phone-sent-close')));
      await tester.pumpAndSettle();
      expect(find.text('Notificación enviada'), findsOneWidget);
      expect(find.text('Celular de Braulio'), findsOneWidget);
      await captureFrame('computador-espera-${brightness.name}');
      await tester.tap(find.byKey(const ValueKey('bike-intake-bring-back')));
      await tester.pumpAndSettle();
      expect(find.text('Seguir en el celular'), findsOneWidget);
    });
  }
}
