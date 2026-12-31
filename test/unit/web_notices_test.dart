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
    this.needsIcon = false,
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
  @override
  final bool needsIcon;
  @override
  ShareSpot get shareSpot => ShareSpot.bottom;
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

  bool sticks = false;

  @override
  Future<void> takeAway([String? tag]) async {
    log.add('takeAway ${tag ?? 'todos'}');
    if (sticks) throw StateError('no se dejó');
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

  /// A esta persona ya le suena otro teléfono.
  bool elsewhere = false;
  final said = <WebNoticesState>[];

  @override
  Future<bool> tell(WebNoticesState state) async {
    said.add(state);
    return elsewhere;
  }

  @override
  Future<void> prove() async => log.add('prove');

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

  var now = DateTime(2026, 12, 30, 11);
  setUp(() => now = DateTime(2026, 12, 30, 11));

  (WebNotices, _Browser, _Server) build(_Browser browser) {
    final server = _Server(browser.log);
    return (
      WebNotices(browser: browser, server: server, now: () => now),
      browser,
      server
    );
  }

  test('activarlos pide el permiso primero, y anota este navegador', () async {
    final (notices, browser, server) = build(_Browser());
    await notices.sync();
    expect(notices.state, WebNoticesState.off);
    expect(notices.offers(), isTrue);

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
    expect(notices.offers(), isFalse);
    // Quien le escribe lo sabe por esto.
    expect(server.said, [WebNoticesState.off, WebNoticesState.on]);
  });

  test('si los niega, quedan bloqueados y no se ofrecen más', () async {
    final (notices, browser, _) =
        build(_Browser(answer: NoticesPermission.denied));
    await notices.sync();
    expect(await notices.turnOn(), isFalse);
    expect(notices.state, WebNoticesState.blocked);
    expect(notices.offers(), isFalse);
    expect(browser.log, ['ask']);
    // Si le escriben, vuelve a decirlo: se cambia en los ajustes.
    expect(notices.offers(waitingSince: now), isTrue);
  });

  test('un iPhone en Safari no los tiene, y se dice', () async {
    final (notices, _, server) =
        build(_Browser(supported: false, onHomeScreen: false, needsIcon: true));
    await notices.sync();
    expect(notices.state, WebNoticesState.needsIcon);
    expect(server.said, [WebNoticesState.needsIcon]);
    expect(notices.offers(), isTrue);
    expect(await notices.turnOn(), isFalse);
    // Ahí no hay nada que pedir: la primera vez se abre desde el ícono.
    expect(notices.takeFirstOpening(), isFalse);
  });

  test('si ya le suena otro teléfono, en éste no se insiste', () async {
    final (notices, _, server) = build(_Browser());
    server.elsewhere = true;
    await notices.sync();
    expect(notices.offers(), isFalse);
    expect(notices.offers(waitingSince: now), isFalse);
    expect(notices.takeFirstOpening(), isFalse);
  });

  test('«Ahora no» dura ese día, o hasta que le escriban', () async {
    final (notices, _, _) = build(_Browser());
    await notices.sync();
    final before = now.subtract(const Duration(minutes: 5));
    await notices.notNow();
    expect(notices.offers(), isFalse);
    expect(notices.offers(waitingSince: before), isFalse);
    now = now.add(const Duration(hours: 2));
    expect(notices.offers(), isFalse);
    expect(notices.offers(waitingSince: now), isTrue);
    now = DateTime(2026, 12, 31, 9);
    expect(notices.offers(), isTrue);

    // Quien los escondió para siempre con la versión anterior los ve de nuevo.
    SharedPreferences.setMockInitialValues({'web_notices_later': true});
    final (old, _, _) = build(_Browser());
    await old.sync();
    expect(old.offers(), isTrue);
  });

  test('desde el ícono se abre sola una vez', () async {
    final (notices, _, _) = build(_Browser());
    expect(notices.takeFirstOpening(), isFalse, reason: 'todavía no se sabe');
    await notices.sync();
    expect(notices.takeFirstOpening(), isTrue);
    expect(notices.takeFirstOpening(), isFalse);
    await notices.sync();
    expect(notices.takeFirstOpening(), isFalse);
    expect(notices.offers(), isTrue, reason: 'la píldora sigue');
  });

  test('queda probado cuando tocan un aviso, no cuando se manda', () async {
    final (notices, browser, _) = build(_Browser());
    await notices.sync();
    await notices.turnOn();
    expect(notices.proved, isFalse);
    expect(await notices.tryOne(), isTrue);
    expect(browser.log.where((said) => said == 'confirm'), hasLength(2));
    await notices.prove();
    expect(notices.proved, isTrue);
    expect(browser.log.last, 'prove');
    // La página se carga de nuevo al tocarlo, y se acuerda.
    final (again, _, _) = build(_Browser(
        permission: NoticesPermission.granted, address: _Browser._made));
    await again.sync();
    expect(again.proved, isTrue);
  });

  test('un aviso cualquiera lo prueba: con la página abierta, al tiro',
      () async {
    final (notices, browser, _) = build(_Browser(
        permission: NoticesPermission.granted, address: _Browser._made));
    await notices.sync();
    expect(notices.proved, isFalse);
    final opened = <String>[];
    notices.start(opened.add);
    browser.open!('/chat?conversation=7&counterparty=internal&aviso=1');
    await pumpEventQueue();
    // La marca es para nosotros: la pantalla se abre sin ella.
    expect(opened, ['/chat?conversation=7&counterparty=internal']);
    expect(notices.proved, isTrue);
    expect(browser.log.last, 'prove');
  });

  test('con la página cerrada se anota al entrar, y una vez', () async {
    final (notices, browser, server) = build(_Browser(
        permission: NoticesPermission.granted, address: _Browser._made));
    notices.openedFromNotice();
    server.signedIn = false;
    await notices.sync();
    expect(browser.log, isEmpty, reason: 'todavía no se sabe de quién es');
    server.signedIn = true;
    await notices.sync();
    await notices.sync();
    expect(browser.log.where((said) => said == 'prove'), hasLength(1));
    expect(notices.proved, isTrue);
  });

  test('al volver se mira otra vez, y si andan no a cada rato', () async {
    final (notices, browser, server) = build(_Browser());
    await notices.cameBack();
    expect(server.said, isEmpty, reason: 'nunca se miró');
    await notices.sync();
    browser.permission = NoticesPermission.denied;
    await notices.cameBack();
    expect(notices.state, WebNoticesState.blocked);
    browser
      ..permission = NoticesPermission.granted
      ..address = _Browser._made;
    await notices.cameBack();
    expect(notices.state, WebNoticesState.on);
    final looked = server.said.length;
    await notices.cameBack();
    expect(server.said, hasLength(looked));
    now = now.add(const Duration(minutes: 11));
    await notices.cameBack();
    expect(server.said, hasLength(looked + 1));
  });

  test('dónde queda «Compartir» en cada navegador', () {
    const safari =
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/%v Mobile/15E148 Safari/604.1';
    expect(ShareSpot.of(safari.replaceFirst('%v', '18.7.7')), ShareSpot.bottom);
    expect(ShareSpot.of(safari.replaceFirst('%v', '26.1')), ShareSpot.more);
    expect(ShareSpot.of(safari.replaceFirst('%v', '27.0')), ShareSpot.page,
        reason: 'el sistema sigue diciendo 18: manda la versión de Safari');
    expect(
        ShareSpot.of('Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/148.0 Mobile/15E148 '
            'Safari/604.1'),
        ShareSpot.address);
    expect(
        ShareSpot.of('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15'),
        ShareSpot.address,
        reason: 'un iPad se presenta como Mac');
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
    // Sin avisos con nombres a la vista.
    expect(browser.log.reversed.take(2),
        ['forget https://web.push.apple.com/uno', 'takeAway todos']);
    // Sin cuenta no se anota nada.
    server.signedIn = false;
    final before = browser.log.length;
    await notices.sync();
    expect(browser.log.length, before);
  });

  test('leer un chat saca su aviso, y que no se deje no molesta', () async {
    final (notices, browser, _) = build(_Browser());
    await notices.drop('7');
    expect(browser.log, ['takeAway 7']);
    browser.sticks = true;
    await notices.drop('8');
    expect(browser.log.last, 'takeAway 8');

    final (none, nowhere, _) = build(_Browser(supported: false));
    await none.drop('7');
    expect(nowhere.log, isEmpty);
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

  Future<(WebNotices, List<String>)> pump(
    WidgetTester tester,
    _Browser browser, {
    TeamMessageWaiting? waiting,
  }) async {
    final (notices, _, _) = build(browser);
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: Scaffold(
        body: WebNoticesPrompt(
            notices: notices, waiting: waiting, open: opened.add),
      ),
    ));
    await tester.runAsync(notices.sync);
    await tester.pumpAndSettle();
    return (notices, opened);
  }

  testWidgets('la píldora: en Safari lleva a los pasos', (tester) async {
    final (_, opened) = await pump(tester,
        _Browser(supported: false, onHomeScreen: false, needsIcon: true));
    expect(find.textContaining('no suena', findRichText: true), findsOneWidget);
    for (final button in [
      find.widgetWithText(TextButton, 'Arreglar'),
      find.byTooltip('Ahora no'),
    ]) {
      final size = tester.getSize(button);
      expect(size.width >= 48 && size.height >= 48, isTrue, reason: '$button');
    }
    await tester.tap(find.text('Arreglar'));
    await tester.pumpAndSettle();
    expect(opened, ['/settings/avisos']);
    await tester.tap(find.byTooltip('Ahora no'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('web-notices-offer')), findsNothing);
  });

  testWidgets('la píldora: desde el ícono los pide con ese toque',
      (tester) async {
    SharedPreferences.setMockInitialValues({'web_notices_shown': true});
    final (notices, opened) = await pump(tester, _Browser());
    expect(opened, isEmpty);
    await tester.tap(find.text('Activar'));
    await tester.pumpAndSettle();
    expect(notices.state, WebNoticesState.on);
    expect(opened, ['/settings/avisos'], reason: 'a esperar el de prueba');
  });

  testWidgets('la primera vez desde el ícono la página se abre sola',
      (tester) async {
    final (_, opened) = await pump(tester, _Browser());
    expect(opened, ['/settings/avisos']);
  });

  testWidgets('un navegador que no es de la pantalla de inicio no molesta',
      (tester) async {
    await pump(tester, _Browser(onHomeScreen: false));
    expect(find.byKey(const ValueKey('web-notices-offer')), findsNothing);
  });

  testWidgets('dice quién escribió, y en un teléfono angosto se lee entera',
      (tester) async {
    final font = FontLoader('Roboto');
    for (final asset in ['Regular', 'Medium', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/Manrope-$asset.ttf'));
    }
    await font.load();
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester,
        _Browser(supported: false, onHomeScreen: false, needsIcon: true),
        waiting: (from: 'Aurora', at: now));
    expect(tester.takeException(), isNull);
    final title = tester.renderObject<RenderParagraph>(find.descendant(
      of: find.byType(WebNoticesPrompt),
      matching: find.textContaining('Te escribió Aurora y no sonó',
          findRichText: true),
    ));
    expect(title.didExceedMaxLines, isFalse);
  });

  test('la página muestra siempre algo y abre sólo el ERP', () {
    final worker = File('web/notices-sw.js').readAsStringSync();
    expect(worker, contains('self.registration.showNotification('));
    expect(worker, contains('target.origin === home.origin'));
    expect(worker, contains("'vinabike-notice-opened'"));
    expect(
      File('lib/shared/services/web_notices/notices_browser_web.dart')
          .readAsStringSync(),
      contains("'/notices-sw.js'"),
    );
  });
}
