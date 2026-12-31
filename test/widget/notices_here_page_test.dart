import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vinabike_erp/modules/settings/pages/notices_here_page.dart';
import 'package:vinabike_erp/shared/services/web_notices/notices_browser.dart';
import 'package:vinabike_erp/shared/services/web_notices/web_notices.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';

/// Los pasos para que un iPhone suene: el ícono en la pantalla de inicio, el
/// permiso y el aviso que hay que tocar. Todo inventado.
class _Phone implements NoticesBrowser {
  _Phone({
    this.needsIcon = false,
    this.permission = NoticesPermission.ask,
    this.shareSpot = ShareSpot.bottom,
  });

  @override
  final bool needsIcon;
  @override
  NoticesPermission permission;
  @override
  final ShareSpot shareSpot;
  BrowserAddress? _address;

  @override
  bool get supported => !needsIcon;
  @override
  bool get onHomeScreen => !needsIcon;
  @override
  String get origin => 'https://erp.example';
  @override
  Future<NoticesPermission> ask() async =>
      permission = NoticesPermission.granted;
  @override
  Future<BrowserAddress?> current() async => _address;
  @override
  Future<BrowserAddress> subscribe(String publicKey) async =>
      _address = const BrowserAddress(
          endpoint: 'https://web.push.apple.com/uno', p256dh: 'p', auth: 'a');
  @override
  Future<void> unsubscribe() async => _address = null;
  @override
  Future<void> takeAway([String? tag]) async {}

  @override
  void onOpened(void Function(String route) open) {}
}

class _Server implements WebNoticesServer {
  int sent = 0;
  bool proved = false;
  @override
  bool get signedIn => true;
  @override
  Future<String?> publicKey() async => 'firma';
  @override
  Future<void> save(BrowserAddress address, String origin) async {}
  @override
  Future<bool> tell(WebNoticesState state) async => false;
  @override
  Future<void> confirm(String endpoint) async => sent++;
  @override
  Future<void> prove() async => proved = true;
  @override
  Future<void> forget(String endpoint) async {}
}

void main() {
  setUpAll(prepareFrameCapture);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(WebNotices, _Server)> pump(
    WidgetTester tester,
    _Phone phone, {
    Brightness brightness = Brightness.light,
    Size size = const Size(390, 700),
    bool arrived = false,
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final server = _Server();
    final notices = WebNotices(browser: phone, server: server);
    await tester.runAsync(notices.sync);
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
          preset: AppearancePresets.pacific, brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home:
          NoticesHerePage(key: UniqueKey(), notices: notices, arrived: arrived),
    ));
    await tester.pump();
    return (notices, server);
  }

  void done() => debugDefaultTargetPlatformOverride = null;

  testWidgets('en Safari: compartir, agregar a Inicio y entrar por el ícono',
      (tester) async {
    for (final (name, brightness, size) in [
      ('avisos-1-safari-light', Brightness.light, const Size(390, 700)),
      ('avisos-1-safari-dark', Brightness.dark, const Size(390, 700)),
      ('avisos-1-safari-chico-light', Brightness.light, const Size(375, 553)),
    ]) {
      await pump(tester, _Phone(needsIcon: true),
          brightness: brightness, size: size);
      expect(find.text('Avisos en este iPhone'), findsOneWidget);
      expect(find.text('Compartir'), findsOneWidget);
      expect(find.text('Agregar a Inicio'), findsNWidgets(2));
      expect(find.text('Entrar desde el ícono'), findsOneWidget);
      expect(find.byKey(const ValueKey('notices-here-main')), findsNothing,
          reason: 'aquí no hay nada que pedir');
      expect(tester.takeException(), isNull);
      await captureFrame(name);
    }
    done();
  });

  testWidgets('en los iPhone nuevos: otro botón, y como app', (tester) async {
    for (final (name, spot, where) in [
      (
        'avisos-1-safari26-light',
        ShareSpot.more,
        'en los tres puntos, abajo a la derecha'
      ),
      (
        'avisos-1-safari27-light',
        ShareSpot.page,
        'en el menú, al lado de la dirección'
      ),
    ]) {
      for (final size in [const Size(390, 700), const Size(375, 553)]) {
        await pump(tester, _Phone(needsIcon: true, shareSpot: spot),
            size: size);
        expect(find.text(where), findsOneWidget);
        expect(find.text('Dejar prendido'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(r'^3\. Abrir como app web')),
            findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(r'^4\. Entrar desde el ícono')),
            findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame(size.height > 600 ? name : '$name-chico');
      }
    }
    await pump(tester, _Phone(needsIcon: true));
    expect(find.text('Dejar prendido'), findsNothing,
        reason: 'hasta iOS 18 no lo pregunta');
    done();
  });

  testWidgets('desde el ícono: activar, tocar el que llega, y listo',
      (tester) async {
    final (notices, server) = await pump(tester, _Phone());
    await captureFrame('avisos-2-activar-light');
    await tester.tap(find.text('Activar avisos'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Toca el aviso que llegó'), findsOneWidget);
    expect(server.sent, 1);
    await captureFrame('avisos-3-toca-light');

    // No aparece: dónde mirar, y otro.
    await tester.pump(const Duration(seconds: 16));
    expect(find.text('Ajustes › Notificaciones › Viñabike'), findsOneWidget);
    await captureFrame('avisos-3-no-llega-light');
    await tester.tap(find.text('Mandar otro'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(server.sent, 2);
    expect(find.text('Mandar otro'), findsNothing);

    expect(notices.proved, isFalse);
    done();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('la abre el aviso: queda probado', (tester) async {
    final phone = _Phone(permission: NoticesPermission.granted);
    await phone.subscribe('firma');
    final (notices, server) = await pump(tester, phone, arrived: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(server.proved, isTrue);
    expect(notices.proved, isTrue);
    expect(find.text('Avisos activados'), findsOneWidget);
    expect(find.text('Listo'), findsOneWidget);
    expect(find.text('Mandar uno de prueba'), findsOneWidget);
    await captureFrame('avisos-4-listo-light');
    done();
  });

  testWidgets('si los negó, dice dónde se cambian', (tester) async {
    await pump(tester, _Phone(permission: NoticesPermission.denied));
    expect(find.text('Avisos bloqueados'), findsOneWidget);
    expect(find.text('Permitir notificaciones'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await captureFrame('avisos-5-bloqueados-light');
    done();
  });
}
