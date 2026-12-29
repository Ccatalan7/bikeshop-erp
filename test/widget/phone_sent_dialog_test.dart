// El cuadro que deja de manifiesto que algo salió hacia el celular: suena, se
// abre allá o no llegó, y qué se hace con cada cosa.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/phone_sent_dialog.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_phone_handoff.dart';
import '../support/frame_capture.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakePhoneHandoffs server;
  late PhoneHandoffSession desk;
  bool? here;

  /// Manda la foto (o el diagnóstico de [jobBikeId]) y abre el cuadro, como lo
  /// hace la tarjeta.
  Future<void> send(WidgetTester tester,
      {Brightness brightness = Brightness.light,
      Size size = const Size(1200, 760),
      String? jobBikeId,
      int? rang = 1,
      Object? failure,
      PhoneTarget? to,
      bool still = false}) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server = FakePhoneHandoffs()
      ..rang = rang
      ..failure = failure;
    desk = PhoneHandoffSession(gateway: server);
    addTearDown(desk.dispose);
    here = null;
    await desk.loadTargets();
    await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: brightness),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!),
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () async {
                      unawaited(desk.send(to ?? desk.target!,
                          bikeId: 'bici', jobBikeId: jobBikeId));
                      here = await showPhoneSent(context, desk);
                    },
                    child: const Text('Mandar'))))));
    await tester.tap(find.text('Mandar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Un `pump` sin cuadro pendiente sólo reparte la noticia: recién el siguiente
  /// dibuja.
  Future<void> hear(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    await hear(tester);
    await tester.pump(const Duration(seconds: 2));
  }

  final dialog = find.byType(PhoneSentDialog);

  testWidgets('dice que sale, que llegó, y se cierra solo cuando lo abren',
      (tester) async {
    await send(tester, rang: null);
    expect(find.text('Enviando notificación'), findsOneWidget);
    expect(find.text('Foto de la bici · Camila Rojas'), findsNothing,
        reason: 'todavía no se sabe si llegó');
    await captureFrame('celular-enviando');

    server.ring(desk.current!.id, 1);
    await hear(tester);
    await tester.pump(const Duration(milliseconds: 220));
    await captureFrame('celular-sonando');
    await settle(tester);
    expect(find.text('Notificación enviada'), findsOneWidget);
    expect(find.text('Galaxy S23'), findsOneWidget);
    expect(find.text('Foto de la bici · Camila Rojas'), findsOneWidget);
    await captureFrame('celular-enviada');

    await server.move(desk.current!.id, 'open');
    await hear(tester);
    expect(find.text('Abierto en el celular'), findsOneWidget);
    await captureFrame('celular-abierto');
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(here, isFalse);
    expect(desk.waiting, isTrue, reason: 'el celular sigue con ella');
    desk.close(saved: true);
  });

  testWidgets('si no llegó, el código queda a la vista', (tester) async {
    await send(tester, rang: 0, brightness: Brightness.dark);
    await settle(tester);
    expect(find.text('La notificación no llegó'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    await captureFrame('celular-no-llego-oscuro');

    // Otra vez: el anterior queda sin efecto, y eso no cierra nada.
    final first = desk.current!.id;
    server.rang = 1;
    await tester.tap(find.text('Enviar de nuevo'));
    await settle(tester);
    expect(server.sentTo, ['yo', 'yo']);
    expect(desk.current!.id, isNot(first));
    expect(find.text('Notificación enviada'), findsOneWidget);
    await captureFrame('celular-enviada-oscuro');

    await tester.tap(find.text('Código QR'));
    await settle(tester);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('La notificación no llegó'), findsNothing);
    await captureFrame('celular-codigo-oscuro');
    await tester.tap(find.text('Seguir aquí'));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(here, isTrue);
    desk.bringBack();
  });

  // El iPhone que entra por la página y no activó los avisos (2026-12-29).
  testWidgets(
      'a un celular que no recibe notificaciones se le muestra el código',
      (tester) async {
    await send(tester,
        rang: 0,
        to: const PhoneTarget(
            userId: 'otro',
            name: 'Braulio',
            device: 'iPhone',
            mine: false,
            rings: false,
            linkId: 'vinculo'));
    await settle(tester);
    expect(find.text('Código QR'), findsOneWidget);
    expect(find.text('iPhone'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('La notificación no llegó'), findsNothing);
    expect(find.text('Enviar de nuevo'), findsNothing,
        reason: 'no hay notificación que repetir');
    await captureFrame('celular-codigo-directo');

    await server.move(desk.current!.id, 'open');
    await hear(tester);
    expect(find.text('Abierto en el celular'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    desk.close(saved: true);
  });

  testWidgets('sin saber nada por doce segundos, no llegó', (tester) async {
    await send(tester, rang: null);
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('Enviando notificación'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(find.text('La notificación no llegó'), findsOneWidget);
    // Llegó tarde: manda lo que se sabe.
    server.ring(desk.current!.id, 1);
    await settle(tester);
    expect(find.text('Notificación enviada'), findsOneWidget);
    desk.bringBack();
    await tester.pumpAndSettle();
    expect(dialog, findsNothing, reason: 'ya no hay nada que esperar');
  });

  testWidgets('si no se pudo enviar no hay código, y se puede insistir',
      (tester) async {
    await send(tester, failure: StateError('sin red'));
    await settle(tester);
    expect(find.text('No se pudo enviar'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    await captureFrame('celular-no-se-pudo');
    server.failure = null;
    await tester.tap(find.text('Enviar de nuevo'));
    await settle(tester);
    expect(find.text('Notificación enviada'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('phone-sent-close')));
    await tester.pumpAndSettle();
    expect(here, isFalse);
    expect(desk.waiting, isTrue);
    desk.bringBack();
  });

  testWidgets('el código que se pidió no se va porque ya esté abierto',
      (tester) async {
    await send(tester);
    await server.move(desk.current!.id, 'open');
    await settle(tester);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    unawaited(
        showPhoneSent(tester.element(find.text('Mandar')), desk, code: true));
    await settle(tester);
    await settle(tester);
    expect(find.byType(QrImageView), findsOneWidget);
    // Llegó la foto: aquí hay algo mejor que mirar.
    await server.move(desk.current!.id, 'photo', setId: 'fotos');
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    desk.close(saved: true);
  });

  testWidgets('el diagnóstico se nombra solo, y sin animación llega puesto',
      (tester) async {
    await send(tester, jobBikeId: 'bici-del-trabajo', still: true);
    expect(find.text('Diagnóstico rápido · Camila Rojas'), findsOneWidget);
    await server.move(desk.current!.id, 'open');
    await hear(tester);
    await captureFrame('celular-abierto-diagnostico');
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    desk.close(saved: true);
  });

  for (final (name, size) in const [
    ('angosta', Size(384, 780)),
    ('baja', Size(1200, 520)),
  ]) {
    testWidgets('cabe entero en una ventana $name', (tester) async {
      await send(tester, size: size);
      await settle(tester);
      expect(tester.takeException(), isNull);
      for (final label in const ['Enviar de nuevo', 'Código QR']) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      await captureFrame('celular-$name');
      desk.bringBack();
      await tester.pumpAndSettle();
    });
  }
}
