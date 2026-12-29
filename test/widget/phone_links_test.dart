// Vincular un computador con un celular: el código en el computador, el sí en el
// celular, y dónde se administran los dos.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bike_intake_photos.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/bike_intake_card.dart';
import 'package:vinabike_erp/modules/bikeshop/widgets/phone_sent_dialog.dart';
import 'package:vinabike_erp/modules/settings/pages/phone_link_accept_page.dart';
import 'package:vinabike_erp/modules/settings/pages/phone_links_page.dart';
import 'package:vinabike_erp/modules/settings/widgets/open_alone_switch.dart';
import 'package:vinabike_erp/shared/services/device_identity.dart';
import 'package:vinabike_erp/shared/services/phone_links.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/phone_link_dialog.dart';

import '../support/fake_bike_intake.dart';
import '../support/fake_phone_handoff.dart';
import '../support/fake_phone_links.dart';
import '../support/frame_capture.dart';

void main() {
  setUpAll(prepareFrameCapture);
  setUpAll(() => initializeDateFormatting('es'));

  late FakePhoneLinks links;
  late _Permission permission;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DeviceIdentity.forget();
    SupabasePhoneLinks.debugGateway = links = FakePhoneLinks();
    OpenAlonePermission.shared = permission = _Permission();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.vinabike.erp/android_update'),
            (call) async =>
                call.method == 'getDeviceName' ? 'Galaxy S23 Ultra' : null);
  });
  tearDown(() {
    SupabasePhoneLinks.debugGateway = null;
    OpenAlonePermission.shared = const OpenAlonePermission();
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> show(WidgetTester tester, Widget page,
      {bool phone = false,
      TargetPlatform on = TargetPlatform.android,
      Brightness brightness = Brightness.light}) async {
    debugDefaultTargetPlatformOverride = phone ? on : TargetPlatform.macOS;
    tester.view
      ..physicalSize = phone ? const Size(412, 892) : const Size(1200, 760)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.resolve(
            preset: AppearancePresets.all.first, brightness: brightness),
        home: page));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// La noticia llega, y el cuadro se dibuja.
  Future<void> hear(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  }

  Finder key(String value) => find.byKey(ValueKey(value));

  group('en el computador', () {
    testWidgets('el código se lee una vez y el cuadro se cierra solo',
        (tester) async {
      PhoneLink? linked;
      await show(
          tester,
          Builder(
              builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () async =>
                          linked = await showPhoneLinkCode(context),
                      child: const Text('Vincular')))));
      await tester.tap(find.text('Vincular'));
      await hear(tester);
      expect(find.text('Vincular celular'), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
      await captureFrame('vincular-codigo');

      // El código a la vista se cambia antes de que venza.
      await tester.pump(const Duration(minutes: 9));
      await hear(tester);
      expect(links.offers, 2);

      links.known('codigo-2');
      await hear(tester);
      expect(find.text('Vinculado'), findsOneWidget);
      expect(find.text('Galaxy S23 Ultra'), findsOneWidget);
      await captureFrame('vincular-listo');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byType(PhoneLinkDialog), findsNothing);
      expect(linked?.id, 'codigo-2');
      expect((await SharedPreferences.getInstance()).getString(lastPhoneKey),
          'codigo-2',
          reason: 'lo próximo que se mande va a ése');
      await finish(tester);
    });

    testWidgets('sin conexión se puede reintentar', (tester) async {
      links.failure = StateError('sin red');
      await show(tester, Scaffold(body: PhoneLinkDialog(onLinked: (_) {})));
      await hear(tester);
      expect(find.text('Sin conexión'), findsOneWidget);
      links.failure = null;
      await tester.tap(find.text('Reintentar'));
      await hear(tester);
      expect(find.byType(QrImageView), findsOneWidget);
      await finish(tester);
    });

    testWidgets('sin ningún celular, «Seguir en el celular» lo vincula y sigue',
        (tester) async {
      final server = FakePhoneHandoffs()..phones = const [];
      final desk = PhoneHandoffSession(gateway: server);
      final photos = BikeIntakeSession(gateway: FakeBikeIntake());
      await desk.loadTargets();
      await show(
          tester,
          Scaffold(
              body: Padding(
            padding: const EdgeInsets.all(40),
            child: BikeIntakeCard(
                session: photos,
                form: const {},
                roomy: true,
                onPick: () {},
                phone: desk,
                onPhone: (to) => desk.send(to, bikeId: 'bici')),
          )));
      expect(find.text('Vincular celular'), findsOneWidget);
      await captureFrame('ingreso-sin-celular');
      await tester.tap(key('bike-intake-phone'));
      await hear(tester);
      expect(find.byType(QrImageView), findsOneWidget);

      server.phones = [PhoneTarget.linked(links.known('codigo-1'))!];
      await hear(tester);
      await tester.pump(const Duration(seconds: 2));
      await hear(tester);
      await hear(tester);
      expect(server.sentTo, ['codigo-1'], reason: 'al recién vinculado');
      expect(
          find.descendant(
              of: find.byType(PhoneSentDialog),
              matching: find.text('Galaxy S23 Ultra')),
          findsOneWidget);
      await finish(tester);
      desk.dispose();
      photos.dispose();
    });

    testWidgets('en Configuración se ven y se desvinculan', (tester) async {
      links
        ..known('uno')
        ..known('dos',
            phone: 'Redmi Note 13', personName: 'Braulio', opens: false)
        ..known('tres', phone: 'Moto G', person: null, personName: null);
      await show(tester, const PhoneLinksPage());
      expect(find.text('Celulares vinculados'), findsOneWidget);
      expect(find.text('Camila · Apertura automática'), findsOneWidget);
      expect(find.text('Braulio · Notificación'), findsOneWidget);
      expect(find.text('Sin conexión'), findsOneWidget);
      await captureFrame('celulares-vinculados');

      await tester.tap(key('phone-link-unlink-dos'));
      await tester.pumpAndSettle();
      expect(find.text('Desvincular Redmi Note 13'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(links.changes, isEmpty);
      await tester.tap(key('phone-link-unlink-dos'));
      await tester.pumpAndSettle();
      await tester.tap(key('phone-link-end'));
      await tester.pumpAndSettle();
      expect(links.changes, ['fin dos']);
      expect(find.text('Redmi Note 13'), findsNothing);
      await finish(tester);
    });

    testWidgets('sin ninguno, ofrece vincular', (tester) async {
      await show(tester, const PhoneLinksPage(), brightness: Brightness.dark);
      expect(find.text('Sin celulares vinculados'), findsOneWidget);
      await captureFrame('celulares-vinculados-vacio-oscuro');
      await tester.tap(key('phone-link-new'));
      await hear(tester);
      expect(find.byType(PhoneLinkDialog), findsOneWidget);
      await finish(tester);
    });
  });

  group('en el celular', () {
    testWidgets('dice con qué computador, y si se abre sola', (tester) async {
      await links.offer('mac', 'iMac del taller');
      permission.has = false;
      await show(tester, const PhoneLinkAcceptPage(linkId: 'codigo-1'),
          phone: true);
      expect(find.text('iMac del taller'), findsOneWidget);
      expect(find.text('Galaxy S23 Ultra'), findsOneWidget);
      expect(
          tester.widget<SwitchListTile>(key('phone-link-opens')).value, true);
      expect(key('phone-link-allow'), findsNothing,
          reason: 'el permiso se pide cuando ya sirve');
      await captureFrame('aceptar-vinculo');

      await tester.tap(key('phone-link-accept'));
      await hear(tester);
      expect(links.rows['codigo-1']!.linked, isTrue);
      expect(links.rows['codigo-1']!.opens, isTrue);
      expect(find.text('Vinculado'), findsOneWidget);
      await captureFrame('vinculo-aceptado');

      // Android no lo dio: se destraba en los ajustes de la app.
      await tester.tap(key('phone-link-allow'));
      await hear(tester);
      expect(permission.asked, 1);
      expect(find.text('Si sale bloqueado: ⋮ › Permitir ajustes restringidos'),
          findsOneWidget);
      await tester.tap(key('phone-link-allow'));
      await hear(tester);
      expect(permission.opened, 1);
      expect(find.text('Permitir'), findsOneWidget,
          reason: 'destrabado, se pide otra vez');
      permission.has = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await hear(tester);
      expect(key('phone-link-allow'), findsNothing);

      // Y se puede cambiar de idea ahí mismo.
      await tester.tap(key('phone-link-opens'));
      await hear(tester);
      expect(links.changes, ['sola codigo-1 false']);
      await finish(tester);
    });

    // Un iPhone entra por la página, sin la app (2026-12-29).
    testWidgets('un iPhone se vincula, y lo que venía en camino se busca',
        (tester) async {
      await links.offer('mac', 'iMac del taller');
      await show(tester, const PhoneLinkAcceptPage(linkId: 'codigo-1'),
          phone: true, on: TargetPlatform.iOS);
      expect(find.text('Código vencido'), findsNothing);
      expect(find.text('iPhone'), findsOneWidget);
      expect(key('phone-link-opens'), findsNothing,
          reason: 'sólo Android abre una app sola');
      await captureFrame('aceptar-vinculo-iphone');
      phoneJustLinked.value = null;
      await tester.tap(key('phone-link-accept'));
      await hear(tester);
      expect(find.text('Vinculado'), findsOneWidget);
      expect(links.rows['codigo-1']!.opens, isFalse);
      expect(phoneJustLinked.value, 'codigo-1');
      await finish(tester);
    });

    testWidgets('un código vencido no vincula', (tester) async {
      await links.offer('mac', 'iMac del taller');
      await show(tester, const PhoneLinkAcceptPage(linkId: 'otro'),
          phone: true);
      expect(find.text('Código vencido'), findsOneWidget);
      expect(find.text('Listo'), findsOneWidget);

      // Otro celular lo leyó primero.
      await finish(tester);
      links.known('ajeno', key: 'otro-celular');
      await show(tester, const PhoneLinkAcceptPage(linkId: 'ajeno'),
          phone: true);
      expect(find.text('Código vencido'), findsOneWidget);

      // Venció mientras lo miraba.
      await finish(tester);
      await show(tester, const PhoneLinkAcceptPage(linkId: 'codigo-1'),
          phone: true);
      links.rows.clear();
      await tester.tap(key('phone-link-accept'));
      await hear(tester);
      expect(find.text('Código vencido'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('sus computadores, con «Abrir sola» en cada uno',
        (tester) async {
      links.known('uno', opens: false);
      await show(tester, const PhoneLinksPage(), phone: true);
      expect(find.text('Computadores vinculados'), findsOneWidget);
      expect(find.text('iMac del taller'), findsOneWidget);
      await tester.tap(key('phone-link-opens'));
      await hear(tester);
      expect(links.changes, ['sola uno true']);
      await captureFrame('computadores-vinculados');
      await finish(tester);
    });
  });

  test('el nombre del computador sale sin lo que le agrega la red', () {
    expect(DeviceIdentity.computerName('iMac-del-taller.local'),
        'iMac del taller');
    expect(DeviceIdentity.computerName('Mac.attlocal.net'), 'Mac');
    expect(DeviceIdentity.computerName('MacBookPro.lan'), 'MacBook Pro');
  });
}

class _Permission extends OpenAlonePermission {
  bool has = true;
  int asked = 0, opened = 0;

  @override
  Future<bool> granted() async => has;
  @override
  Future<bool> ask() async {
    asked++;
    return has;
  }

  @override
  Future<void> settings() async => opened++;
}
