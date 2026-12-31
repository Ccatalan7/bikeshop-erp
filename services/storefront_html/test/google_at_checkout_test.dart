import 'dart:convert';
import 'dart:io';

import 'package:jaspr/server.dart';
import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/customer_auth_forms.dart';
import 'package:vinabike_storefront_html/src/checkout_page_css.dart';
import 'package:vinabike_storefront_html/src/claim_page_view.dart';
import 'package:vinabike_storefront_html/src/shared_files.dart';
import 'package:vinabike_storefront_html/storefront_html.dart';

/// «Continuar con Google» at the checkout (2026-12-30): who sees it, what
/// goes with the visitor to Google and what comes back, entered or not; and
/// the login and the QR page, which leave the same way. The pages are the
/// store's own and `support/google_at_checkout.js` walks them in Node, each
/// walk a test here.
void main() {
  setUpAll(Jaspr.initializeApp);

  test('the button comes hidden, above the fields, the same for everyone; '
      'only its way back starts at «Entrando…»', () async {
    final html = await _checkout();
    final button = html.indexOf('data-act="google"');
    expect(html, matches(RegExp(r'class="co-google"[^>]* hidden')));
    expect(html, contains('<span>Continuar con Google</span>'));
    expect(html, contains('<span>o completa tus datos</span>'));
    expect(button, greaterThan(html.indexOf('1. Información de contacto')));
    expect(button, lessThan(html.indexOf('name="name"')));
    // Google's «G» in its four colors.
    for (final color in ['#EA4335', '#4285F4', '#FBBC05', '#34A853']) {
      expect(html, contains('fill="$color"'));
    }

    expect(await _login(), isNot(contains('data-link="entering"')));
    expect(await _login(entering: true), contains('data-link="entering"'));
  });

  test('what is chosen is not drawn with a gradient, which Safari leaves out '
      'on coming back from Google', () {
    final css = checkoutPageCss(WebsiteThemeRoles.resolve((_) => ''));
    final chosen = RegExp(
      r'\.co-opt input:checked\+\.co-radio::before\{([^}]*)\}',
    ).firstMatch(css)!.group(1)!;
    expect(chosen, contains('background:var(--k-prim)'));
    expect(chosen, isNot(contains('gradient')));
  });

  group('a visitor', () {
    late File pages;
    setUpAll(() async {
      final dir = await Directory.systemTemp.createTemp('google-checkout');
      addTearDown(() => dir.delete(recursive: true));
      pages = File('${dir.path}/pages.json')
        ..writeAsStringSync(
          jsonEncode({
            'tenant': _tenant,
            'words': {'googleFailed': customerAuthGoogleFailed},
            'checkout': _page(await _checkout()),
            'claim': _page(
              await _html(claimPageDocument(_context('/cuenta/vincular'))),
            ),
            'login': _page(await _login()),
            'entering': _page(await _login(entering: true)),
          }),
        );
    });

    for (final walk in const [
      'only without a session',
      'never inside another app',
      'leaves for Google with what is written',
      'comes back entered, with the account',
      'keeps an address written before',
      'cancelled at Google, as it was',
      'a failure says so at the checkout',
      'never waits for good',
      'an empty cart says only that',
      "the browser's way back",
      'the login page goes on as before',
      'the QR page comes back to itself',
    ]) {
      test(walk, () async {
        final result = await Process.run('node', [
          'test/support/google_at_checkout.js',
          pages.path,
          walk,
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
      });
    }
  }, skip: _hasNode ? false : 'node is not installed');
}

const _tenant = '5443b130-cc28-45af-a420-cd500b288890';

/// CI sets Node up before `dart test`: there a missing Node fails instead of
/// skipping.
final _hasNode =
    Platform.environment['CI'] == 'true' ||
    Process.runSync('which', ['node']).exitCode == 0;

PageContext _context(String path) => PageContext(
  shell: StorefrontShell.fromJson(const {
    'settings': {'store_name': 'Tienda', 'contact_address': 'Calle 1, Viña'},
  }),
  tenantId: _tenant,
  fallbackOrigin: 'https://tienda.example',
  path: path,
  hidden: false,
  supabaseUrl: 'https://base.example',
  publishableKey: 'llave',
  now: DateTime.utc(2026, 12, 30),
);

Future<String> _checkout() => _html(
  checkoutPageDocument(
    CheckoutPageData(
      page: _context('/checkout'),
      methods: CheckoutPageData.capabilitiesOf(const {
        'schemaVersion': 1,
        'methods': [
          {'code': 'mercadopago', 'available': true, 'reasonCode': 'available'},
          {'code': 'transfer', 'available': true, 'reasonCode': 'available'},
        ],
      })!.availableMethods,
      methodsKnown: true,
      supabaseUrl: 'https://base.example',
      publishableKey: 'llave',
    ),
  ),
);

Future<String> _login({bool entering = false}) =>
    _html(loginPageDocument(_context('/cuenta/login'), entering: entering));

Future<String> _html(Component document) async =>
    utf8.decode((await renderComponent(document)).body);

/// [html] and the scripts it runs after its content, in their order: the
/// page's own, and the store's shared one without the search box's and the
/// menu's, which belong to the header.
Map<String, Object> _page(String html) => {
  'html': html,
  'scripts': [
    for (final script in RegExp(
      r'<script([^>]*)>(.*?)</script>',
      dotAll: true,
    ).allMatches(html.substring(html.indexOf('</main>'))))
      ?_scriptText(script.group(1)!, script.group(2)!),
  ],
};

String? _scriptText(String attributes, String inline) {
  final file = RegExp(r'src="/_a/([a-z-]+)\.').firstMatch(attributes)?.group(1);
  if (file == null) return attributes.contains('type=') ? null : inline;
  if (pageScriptNames.contains(file)) return sharedPageScript(file).text;
  return file == 'store-script' ? sharedScripts(menus: false).first.text : null;
}
