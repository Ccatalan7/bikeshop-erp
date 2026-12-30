import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/pages/phone_sign_in_page.dart';
import 'package:vinabike_erp/modules/shop_computer/services/phone_lock/phone_lock.dart';
import 'package:vinabike_erp/modules/shop_computer/widgets/phone_sign_in_watch.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_shop_phone.dart';
import '../support/frame_capture.dart';

/// Confirmar en el teléfono la entrada al computador del taller. Todo inventado.
void main() {
  setUpAll(prepareFrameCapture);

  late FakePhoneBase base;
  late FakePhoneLock lock;
  late int closed;

  setUp(() {
    base = FakePhoneBase()..asked = fakeSignIn('uno');
    lock = FakePhoneLock();
    closed = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    Size size = const Size(390, 844),
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      home: PhoneSignInPage(
        signInId: 'uno',
        gateway: base,
        lock: lock,
        phoneName: () async => 'Teléfono de prueba',
        onClose: () => closed++,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder key(int number) => find.byKey(ValueKey('phone-sign-in-$number'));

  testWidgets('toca el número, pone la huella y se cierra sola',
      (tester) async {
    await pump(tester);
    expect(find.text('Entrar en el computador del taller'), findsOneWidget);
    expect(find.text('Hoy · 10:43'), findsOneWidget);
    expect(find.text('Huella'), findsOneWidget);
    for (final number in [12, 47, 83]) {
      expect(key(number), findsOneWidget);
      expect(tester.getSize(key(number)).height, greaterThanOrEqualTo(48));
    }
    await captureFrame('telefono-numero');

    await tap(tester, key(47));
    expect(lock.signed, [(id: 'uno', number: 47, activate: false)]);
    expect(base.answers.single, {
      'id': 'uno',
      'number': 47,
      'phone': 'Teléfono de prueba',
      'kind': 'android',
      'credential_id': 'llave-de-benito',
      'signature': 'firma-47',
    });
    expect(find.text('Listo'), findsOneWidget);
    await captureFrame('telefono-listo');
    expect(closed, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(closed, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('la huella se pide en el mismo toque: Safari no espera',
      (tester) async {
    await pump(tester);
    tester.widget<OutlinedButton>(key(47)).onPressed!();
    // Sin dar vuelta a nada pendiente, el teléfono ya la está pidiendo.
    expect(lock.signed, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('la primera vez se activa, y la llave nueva va con el número',
      (tester) async {
    lock
      ..known = false
      ..opensWith = PhoneLockKind.face;
    await pump(tester);
    expect(find.text('Entrar con Face ID'), findsOneWidget);
    expect(find.text('Una vez en este iPhone'), findsOneWidget);
    expect(key(47), findsNothing);
    await captureFrame('telefono-primera');

    await tap(tester, find.text('Activar'));
    expect(lock.signed, isEmpty, reason: 'la huella va con el número');
    await captureFrame('telefono-iphone');
    await tap(tester, key(47));
    expect(lock.signed.single.activate, isTrue);
    expect(base.answers.single['public_key'], 'llave-nueva');
    expect(find.text('Listo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('«Ahora no» no contesta nada', (tester) async {
    lock.known = false;
    await pump(tester);
    await tap(tester, find.text('Ahora no'));
    expect(closed, 1);
    expect(base.answers, isEmpty);
    expect(base.calls, isNot(contains('refuse uno')));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('otro número: el computador pide de nuevo y cambian solos',
      (tester) async {
    base.results = ['number', 'approved'];
    await pump(tester);
    await tap(tester, key(12));
    expect(find.text('Ese no era'), findsOneWidget);
    await captureFrame('telefono-otro-numero');

    base.asked = fakeSignIn('dos', choices: [31, 62, 90]);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(key(62), findsOneWidget);
    expect(key(47), findsNothing);
    await tap(tester, key(62));
    expect(base.answers.last['id'], 'dos');
    expect(find.text('Listo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('el segundo intento no vuelve a pedir que se active',
      (tester) async {
    lock.known = false;
    base.results = ['number', 'approved'];
    await pump(tester);
    await tap(tester, find.text('Activar'));
    await tap(tester, key(12));
    base.asked = fakeSignIn('dos', choices: [31, 62, 90]);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Activar'), findsNothing);
    await tap(tester, key(62));
    expect(lock.signed.last, (id: 'dos', number: 62, activate: true));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cerrar la huella no gasta el pedido', (tester) async {
    lock.trouble = PhoneLockTrouble.cancelled;
    await pump(tester);
    await tap(tester, key(47));
    expect(base.answers, isEmpty);
    expect(find.text('Huella'), findsOneWidget);

    lock.trouble = PhoneLockTrouble.failed;
    await tap(tester, key(47));
    expect(find.text('Huella · no se pudo confirmar'), findsOneWidget);
    expect(base.answers, isEmpty);

    lock.trouble = null;
    await tap(tester, key(47));
    expect(base.answers, hasLength(1));
    expect(find.text('Listo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('si el teléfono falla sin decir por qué, se toca de nuevo',
      (tester) async {
    lock.broken = StateError('sin llave');
    await pump(tester);
    await tap(tester, key(47));
    expect(find.text('Huella · no se pudo confirmar'), findsOneWidget);
    expect(base.answers, isEmpty);
    lock.broken = null;
    await tap(tester, key(47));
    expect(find.text('Listo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('si la llave del teléfono se perdió, se activa de nuevo',
      (tester) async {
    lock.trouble = PhoneLockTrouble.lost;
    await pump(tester);
    await tap(tester, key(47));
    expect(find.text('Activar'), findsOneWidget);
    lock.trouble = null;
    await tap(tester, find.text('Activar'));
    await tap(tester, key(47));
    expect(lock.signed.last.activate, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ya entra con otro teléfono: se reemplaza sin otra huella',
      (tester) async {
    lock.known = false;
    base
      ..results = ['no_key', 'approved']
      ..phones = [
        ShopPhone(
          id: 'viejo',
          person: 'Benito',
          mine: true,
          name: 'iPhone',
          addedAt: DateTime.utc(2026, 12, 20, 15),
        ),
        ShopPhone(
          id: 'ajeno',
          person: 'Aurora',
          mine: false,
          name: 'Galaxy',
          addedAt: DateTime.utc(2026, 12, 20, 15),
        ),
      ];
    await pump(tester);
    await tap(tester, find.text('Activar'));
    await tap(tester, key(47));
    expect(find.text('Ya entra con otro teléfono'), findsOneWidget);
    expect(find.text('iPhone'), findsOneWidget);
    expect(find.text('Galaxy'), findsNothing, reason: 'es de otra persona');
    await captureFrame('telefono-reemplazar');

    await tap(tester, find.text('Reemplazar'));
    expect(base.calls, contains('removePhone viejo'));
    expect(lock.signed, hasLength(1));
    expect(base.answers, hasLength(2));
    expect(base.answers.last['signature'], base.answers.first['signature']);
    expect(find.text('Listo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('llegó y se perdió la vuelta: queda listo, no en error',
      (tester) async {
    base
      ..results = [TimeoutException('corte')]
      ..onAnswer = () => base.asked = fakeSignIn('uno', state: 'approved');
    await pump(tester);
    await tap(tester, key(47));
    await tester.pump();
    expect(find.text('Listo'), findsOneWidget);
    expect(base.answers, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sin señal se manda de nuevo la misma firma, y después se dice',
      (tester) async {
    base.results = [TimeoutException('corte')];
    await pump(tester);
    await tap(tester, key(47));
    for (var turn = 0; turn < 6; turn++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(base.answers, hasLength(3));
    expect(lock.signed, hasLength(1), reason: 'la huella se pone una vez');
    base.results = ['approved'];
    await tap(tester, find.text('Reintentar'));
    expect(key(47), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('«No fui yo» rechaza y no manda ninguna firma', (tester) async {
    await pump(tester);
    await tap(tester, find.text('No fui yo'));
    expect(base.calls, contains('refuse uno'));
    expect(base.answers, isEmpty);
    expect(find.text('Rechazado'), findsOneWidget);
    await captureFrame('telefono-rechazado');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('se vence mientras se mira, y revive si lo piden otra vez',
      (tester) async {
    await pump(tester);
    base.asked = fakeSignIn('uno', state: 'expired');
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Ya no espera'), findsOneWidget);
    expect(key(47), findsNothing);
    base.asked = fakeSignIn('dos');
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(key(47), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sin bloqueo en el teléfono, se entra con la contraseña',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    lock.opensWith = null;
    await pump(tester);
    expect(find.text('Sin huella en este teléfono'), findsOneWidget);
    expect(find.text('En el computador: usar contraseña'), findsOneWidget);
    expect(key(47), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('para lo delicado dice que confirma, no que entra',
      (tester) async {
    base.asked = fakeSignIn('uno', confirms: true);
    await pump(tester, brightness: Brightness.dark);
    expect(find.text('Confirmar en el computador del taller'), findsOneWidget);
    await captureFrame('telefono-confirmar-oscuro');
    await tap(tester, key(47));
    expect(find.text('Confirmado en el computador'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('en un teléfono chico y con letra grande cabe todo',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, size: const Size(320, 568));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('No fui yo'), 80,
        scrollable: find.byType(Scrollable).first);
    await tester.pump();
    expect(find.text('No fui yo').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('la app abierta en el teléfono', () {
    late List<String> opened;
    VoidCallback? changed;

    Future<void> watch(WidgetTester tester) async {
      opened = [];
      changed = null;
      await tester.pumpWidget(PhoneSignInWatch(
        key: UniqueKey(),
        gateway: base,
        open: opened.add,
        listen: (heard) async {
          changed = heard;
          return () async => changed = null;
        },
      ));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('abre lo que espera, al entrar y cuando llega', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      base.asked = null;
      await watch(tester);
      expect(opened, isEmpty);
      base.asked = fakeSignIn('tres');
      changed!();
      await tester.pump();
      expect(opened, ['/settings/entrar/tres']);
      // Lo que ya se contestó no se abre.
      base.asked = fakeSignIn('tres', state: 'used');
      changed!();
      await tester.pump();
      expect(opened, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(changed, isNull, reason: 'deja de escuchar');
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('si la persona la cerró, no se abre sola otra vez',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      base.asked = fakeSignIn('uno');
      await pump(tester);
      expect(PhoneSignInPage.isOpen, isTrue);
      await watch(tester);
      expect(PhoneSignInPage.isOpen, isFalse);
      expect(opened, isEmpty);
      // El pedido siguiente, sí.
      base.asked = fakeSignIn('cuatro');
      changed!();
      await tester.pump();
      expect(opened, ['/settings/entrar/cuatro']);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('en un computador no pregunta', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await watch(tester);
      expect(base.calls, isEmpty);
      expect(changed, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
