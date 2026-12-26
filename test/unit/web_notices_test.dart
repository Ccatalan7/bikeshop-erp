import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vinabike_erp/shared/services/web_notices/notices_browser.dart';
import 'package:vinabike_erp/shared/services/web_notices/web_notices.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/web_notices_prompt.dart';

/// Los avisos con la página cerrada: el permiso sale del toque, el navegador
/// queda anotado para quien está ahora, y se ofrecen una sola vez.
class _Browser implements NoticesBrowser {
  _Browser({
    this.permission = NoticesPermission.ask,
    this.answer = NoticesPermission.granted,
    this.supported = true,
    this.onHomeScreen = true,
    this.address,
  });

  static const _made = BrowserAddress(
    endpoint: 'https://web.push.apple.com/uno',
    p256dh: 'p',
    auth: 'a',
  );

  @override
  NoticesPermission permission;
  NoticesPermission answer;
  @override
  final bool supported;
  @override
  final bool onHomeScreen;
  BrowserAddress? address;
  final log = <String>[];
  void Function(String route)? open;

  @override
  String get origin => 'https://erp.example';

  @override
  Future<NoticesPermission> ask() {
    log.add('ask');
    permission = answer;
    return Future.value(answer);
  }

  @override
  Future<BrowserAddress?> current() async => address;

  @override
  Future<BrowserAddress> subscribe(String publicKey) async {
    log.add('subscribe $publicKey');
    return address = _made;
  }

  @override
  Future<void> unsubscribe() async {
    log.add('unsubscribe');
    address = null;
  }

  @override
  void onOpened(void Function(String route) open) => this.open = open;
}

class _Server implements WebNoticesServer {
  _Server(this.log);

  final List<String> log;
  @override
  bool signedIn = true;
  bool fails = false;

  @override
  Future<String?> publicKey() async => 'firma';

  @override
  Future<void> save(BrowserAddress address, String origin) async {
    if (fails) throw StateError('sin red');
    log.add('save ${address.endpoint} $origin');
  }

  @override
  Future<void> confirm(String endpoint) async => log.add('confirm');

  @override
  Future<void> forget(String endpoint) async => log.add('forget $endpoint');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  (WebNotices, _Browser, _Server) build(_Browser browser) {
    final server = _Server(browser.log);
    return (WebNotices(browser: browser, server: server), browser, server);
  }

  test('activarlos pide el permiso primero, y anota este navegador', () async {
    final (notices, browser, _) = build(_Browser());
    await notices.sync();
    expect(notices.state, WebNoticesState.off);
    expect(notices.offers, isTrue);

    final turning = notices.turnOn();
    // Antes de cualquier espera: el navegador lo exige.
    expect(browser.log, ['ask']);
    expect(await turning, isTrue);
    expect(browser.log, [
      'ask',
      'subscribe firma',
      'save https://web.push.apple.com/uno https://erp.example',
      'confirm',
    ]);
    expect(notices.state, WebNoticesState.on);
    expect(notices.offers, isFalse);
  });

  test('si los niega, quedan bloqueados y no se ofrecen más', () async {
    final (notices, browser, _) =
        build(_Browser(answer: NoticesPermission.denied));
    await notices.sync();
    expect(await notices.turnOn(), isFalse);
    expect(notices.state, WebNoticesState.blocked);
    expect(notices.offers, isFalse);
    expect(browser.log, ['ask']);
  });

  test('si no se guardó, lo dice y se puede tocar de nuevo', () async {
    final (notices, _, server) = build(_Browser());
    await notices.sync();
    server.fails = true;
    expect(await notices.turnOn(), isFalse);
    expect(notices.failed, isTrue);
    expect(notices.state, WebNoticesState.off);
    server.fails = false;
    expect(await notices.turnOn(), isTrue);
    expect(notices.failed, isFalse);
  });

  test('al abrir, el navegador queda para la cuenta de ahora', () async {
    final (notices, browser, _) = build(_Browser(
      permission: NoticesPermission.granted,
      address: _Browser._made,
    ));
    await notices.sync();
    expect(notices.state, WebNoticesState.on);
    expect(browser.log,
        ['save https://web.push.apple.com/uno https://erp.example']);
  });

  test('si Safari soltó la dirección, pide otra; si los apagaron, no',
      () async {
    SharedPreferences.setMockInitialValues({'web_notices_wanted': true});
    final (kept, browser, _) =
        build(_Browser(permission: NoticesPermission.granted));
    await kept.sync();
    expect(kept.state, WebNoticesState.on);
    expect(browser.log.first, 'subscribe firma');

    await kept.turnOff();
    expect(kept.state, WebNoticesState.off);
    expect(browser.log.sublist(browser.log.length - 2),
        ['forget https://web.push.apple.com/uno', 'unsubscribe']);
    await kept.sync();
    expect(kept.state, WebNoticesState.off);
  });

  test('al cerrar la sesión deja de sonar para esa cuenta', () async {
    final (notices, browser, server) = build(_Browser(
      permission: NoticesPermission.granted,
      address: _Browser._made,
    ));
    await notices.sync();
    await notices.leave();
    expect(browser.log.last, 'forget https://web.push.apple.com/uno');
    // Sin cuenta no se anota nada.
    server.signedIn = false;
    final before = browser.log.length;
    await notices.sync();
    expect(browser.log.length, before);
  });

  test('sin soporte no hace nada', () async {
    final (notices, browser, _) = build(_Browser(supported: false));
    notices.start((_) {});
    await notices.sync();
    expect(await notices.turnOn(), isFalse);
    expect(notices.state, WebNoticesState.unavailable);
    expect(browser.log, isEmpty);
    expect(browser.open, isNull);
  });

  testWidgets('se ofrecen sólo en la pantalla de inicio y una vez',
      (tester) async {
    Future<WebNotices> pump(_Browser browser) async {
      final (notices, _, _) = build(browser);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.pacific,
          brightness: Brightness.light,
        ),
        home: Scaffold(body: WebNoticesPrompt(notices: notices)),
      ));
      await tester.runAsync(notices.sync);
      await tester.pumpAndSettle();
      return notices;
    }

    await pump(_Browser(onHomeScreen: false));
    expect(find.text('Recibir avisos'), findsNothing);

    await pump(_Browser());
    expect(find.text('Recibir avisos'), findsOneWidget);
    for (final button in [
      find.widgetWithText(TextButton, 'Activar'),
      find.byTooltip('Ahora no'),
    ]) {
      final size = tester.getSize(button);
      expect(size.width >= 48 && size.height >= 48, isTrue, reason: '$button');
    }
    await tester.tap(find.byTooltip('Ahora no'));
    await tester.pumpAndSettle();
    expect(find.text('Recibir avisos'), findsNothing);

    // Al volver otro día, tampoco.
    await pump(_Browser());
    expect(find.text('Recibir avisos'), findsNothing);
  });

  testWidgets('en un teléfono angosto se lee entera', (tester) async {
    final font = FontLoader('Roboto');
    for (final asset in ['Regular', 'Medium', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/Manrope-$asset.ttf'));
    }
    await font.load();
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (notices, _, _) = build(_Browser());
    await tester.runAsync(notices.sync);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: Scaffold(body: WebNoticesPrompt(notices: notices)),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final title = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(WebNoticesPrompt),
        matching: find.textContaining('Recibir', findRichText: true),
      ),
    );
    expect(title.didExceedMaxLines, isFalse);
  });

  test('la página muestra siempre algo y abre sólo el ERP', () {
    final worker = File('web/notices-sw.js').readAsStringSync();
    expect(worker, contains('event.waitUntil(\n    self.registration'));
    expect(worker, contains('target.origin === home.origin'));
    expect(worker, contains("'vinabike-notice-opened'"));
    expect(
      File('lib/shared/services/web_notices/notices_browser_web.dart')
          .readAsStringSync(),
      contains("'/notices-sw.js'"),
    );
  });
}
