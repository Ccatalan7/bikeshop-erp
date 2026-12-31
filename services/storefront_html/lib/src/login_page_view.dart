import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/customer_auth_forms.dart';

import 'login_page_css.dart';
import 'login_page_script.dart';
import 'material_icons.dart';
import 'portal_page_view.dart';
import 'site_layout.dart';

/// `/cuenta/login` (4c) as Flutter's `CustomerAuthPage` draws it in its two
/// plain modes, entering and creating an account: the card with the intro
/// beside the form (one above the other under 900 px), the notices, the
/// «¿Olvidaste tu contraseña?» dialog and the bars. The words and rules are
/// `customer_auth_forms.dart`'s.
///
/// The browser talks to Supabase Auth itself, as the Flutter store does (it
/// counts attempts by address), and keeps the session where
/// `supabase_flutter` keeps it; the server checks the fields first and,
/// once there is a session, makes it the store's customer
/// ([portalActionPath], `check`, `enter` and `set-password`). The page
/// redeems every link back from Auth itself: Google's return to
/// `/auth/callback`, an account's confirmation, and the links that set a
/// password (a recovery, an invitation), whose token the page reads from the
/// fragment before it paints. Only the editor's own Google return is
/// Flutter's ([loginAnsweredByFlutter]).
///
/// [entering]: the address brings a way in already used elsewhere (Google's
/// return, an account's confirmation), so the page starts at «Entrando…» and
/// the form shows only if it did not work.
Component loginPageDocument(PageContext page, {bool entering = false}) {
  final prefix = page.hidden ? '/_html' : '';
  return sitePage(
    context: page,
    meta: loginPageMeta(page),
    content: [
      if (!page.hidden)
        // Before anything paints: a token in the fragment leaves the
        // address and waits for the login's script.
        script(content: _fragmentCapture),
      div(
        classes: 'lg',
        attributes: {
          'data-login': '',
          'data-mode': 'login',
          if (entering) 'data-link': 'entering',
          'data-action-url': '$prefix$portalActionPath',
        },
        [
          div(classes: 'lg-card', [_intro(), _form()]),
          _resetDialog(),
          Component.element(
            tag: 'noscript',
            children: [
              p(classes: 'lg-noscript', [
                .text(
                  'Tu sesión se guarda en este navegador: activa '
                  'JavaScript para entrar a tu cuenta.',
                ),
              ]),
            ],
          ),
        ],
      ),
    ],
    pageScripts: [script(content: loginPageScript())],
  );
}

/// The login's head: never indexed, the same for every visitor.
PageMeta loginPageMeta(PageContext page) {
  final shell = page.shell;
  return PageMeta(
    title: 'Iniciar sesión | ${shell.storeName}',
    description:
        'Entra a tu cuenta de ${shell.storeName} para ver tus pedidos, tus '
        'bicicletas y tus datos.',
    canonicalUrl: '${page.storeUrl}/cuenta/login',
    indexable: false,
    styles: loginPageCss(WebsiteThemeRoles.resolve(shell.setting)),
  );
}

/// What in the address makes the login Flutter's: only `enlace`, which the
/// page adds to the editor's own Google return (its intent waits in the
/// browser) so that it reaches the editor. Every other link back from Auth
/// is redeemed by the page: a PKCE `code` (Google, a confirmation, a
/// recovery) since 2026-10-08, and a recovery's or an invitation's token
/// since the same day (until then, all of them loaded Flutter).
bool loginAnsweredByFlutter(Iterable<String> queryKeys) =>
    queryKeys.contains('enlace');

/// Before anything paints: a link that carries its token in the fragment
/// (`auth-action.html` sends recovery and invitation links so; Auth, its
/// errors) is read into `window.vinabikeAuthReturn` and leaves the address at
/// once, as `CustomerAccountService.captureInitialUrl` does. The login's
/// script redeems it.
final _fragmentCapture =
    '(function(){var h=location.hash;if(!h||h.length<2)return;'
    'var k=new URLSearchParams(h.slice(1)),o={},n=0;'
    '${jsonEncode(loginLinkKeys)}.forEach(function(x){if(k.has(x)){o[x]=k.get(x);n++}});'
    'if(!n)return;window.vinabikeAuthReturn=o;'
    'history.replaceState(history.state,"",location.pathname+location.search)})();';

// ================================================================== the intro

Component _intro() => section(classes: 'lg-intro', [
  p(classes: 'lg-eyebrow', [_x(customerAuthEyebrow)]),
  h1(classes: 'lg-headline', [
    for (final mode in _modes)
      span(
        attributes: {'data-only': mode.name},
        [.text(customerAuthHeadline(mode))],
      ),
  ]),
  p(classes: 'lg-lead', [
    for (final mode in _modes)
      span(
        attributes: {'data-only': mode.name},
        [.text(customerAuthLead(mode))],
      ),
  ]),
  ul(classes: 'lg-benefits', [
    for (final (icon, title, subtitle) in customerAuthBenefits)
      li([
        span(classes: 'lg-bicon', [
          RawText(
            materialIcon(_benefitIcons[icon] ?? mdCheckCircleOutline, size: 20),
          ),
        ]),
        div([
          strong([.text(title)]),
          span([.text(subtitle)]),
        ]),
      ]),
  ]),
  // return-contract: explicit-destination, as Flutter's (a labelled link to
  // the home, not a way back).
  a(href: '/', classes: 'lg-back', [
    RawText(materialIcon(mdArrowBack, size: 18)),
    span([.text(customerAuthBackHome)]),
  ]),
]);

/// Every mode the page draws; entering and creating an account are the two
/// a visitor switches between, the other two come from an e-mail's link.
const _modes = CustomerAuthMode.values;
const _entry = 'login register';
const _setup = 'recovery invitation';

const _benefitIcons = {
  'shopping_bag': mdShoppingBagOutlined,
  'pedal_bike': mdPedalBikeOutlined,
  'support_agent': mdSupportAgentOutlined,
};

// =================================================================== the form

Component _form() => section(classes: 'lg-form', [
  // An e-mail's link while Auth checks it, or Google's return while it is
  // redeemed, and an invitation Auth no longer takes (Flutter's
  // `_buildRecoveryVerificationLoadingView` and
  // `_buildInvalidInvitationView`): the rest of the form waits hidden.
  div(
    classes: 'lg-wait',
    attributes: {'data-link-panel': 'checking', 'role': 'status'},
    [
      span(classes: 'lg-spin', [RawText(loginSpinner)]),
      p([
        span(attributes: {'data-only': 'login'}, [.text('Entrando…')]),
        for (final mode in const [
          CustomerAuthMode.recovery,
          CustomerAuthMode.invitation,
        ])
          span(
            attributes: {'data-only': mode.name},
            [.text(customerAuthLinkChecking(mode))],
          ),
      ]),
    ],
  ),
  div(
    classes: 'lg-bad',
    attributes: {'data-link-panel': 'invalid', 'role': 'alert'},
    [
      RawText(materialIcon(mdMarkEmailUnreadOutlined, size: 44)),
      h2([.text(customerInvitationInvalidTitle)]),
      p([.text(customerInvitationInvalidBody)]),
      button(
        classes: 'lg-submit',
        attributes: {'type': 'button', 'data-leave': ''},
        [
          span([.text(customerAuthBackToLogin.toUpperCase())]),
        ],
      ),
    ],
  ),
  h2(classes: 'lg-title', [
    for (final mode in _modes)
      span(
        attributes: {'data-only': mode.name},
        [.text(customerAuthFormTitle(mode))],
      ),
  ]),
  p(classes: 'lg-sub', [
    for (final mode in _modes)
      span(
        attributes: {'data-only': mode.name},
        [.text(customerAuthFormLead(mode))],
      ),
  ]),
  // `?confirmed=true`: the e-mail's link confirmed the account.
  div(
    classes: 'lg-note ok',
    attributes: {'data-confirmed': '', 'hidden': ''},
    [
      RawText(materialIcon(mdCheckCircleOutline)),
      p([.text(customerAuthConfirmedNotice)]),
    ],
  ),
  // After creating the account: where the confirmation went.
  div(
    classes: 'lg-note',
    attributes: {'data-verify': '', 'hidden': ''},
    [
      strong([.text(customerAuthVerifyTitle)]),
      p(
        attributes: {
          'data-verify-body': '',
          'data-template': customerAuthVerifyBody('{email}'),
        },
        const [],
      ),
      button(
        classes: 'lg-resend',
        attributes: {'type': 'button', 'data-resend': ''},
        [
          RawText(materialIcon(mdMarkEmailUnreadOutlined, size: 18)),
          span([.text(customerAuthResend)]),
        ],
      ),
    ],
  ),
  Component.element(
    tag: 'form',
    classes: 'lg-fields',
    // POST: the store's script leaves out a GET form's empty fields.
    attributes: {'data-login-form': '', 'method': 'post', 'novalidate': ''},
    children: [
      _field(
        'name',
        customerAuthNameLabel,
        hint: customerAuthNameHint,
        icon: mdPersonOutline,
        autocomplete: 'name',
        only: 'register',
      ),
      _field(
        'email',
        only: _entry,
        customerAuthEmailLabel,
        hint: customerAuthEmailHint,
        icon: mdEmailOutlined,
        type: 'email',
        autocomplete: 'email',
      ),
      _field(
        'phone',
        customerAuthPhoneLabel,
        hint: customerAuthPhoneHint,
        icon: mdPhoneOutlined,
        type: 'tel',
        autocomplete: 'tel',
        only: 'register',
      ),
      _field(
        'password',
        customerAuthPasswordLabel,
        labels: {
          _entry: customerAuthPasswordLabel,
          _setup: customerAuthNewPasswordLabel,
        },
        hints: {
          for (final mode in _modes) mode.name: customerAuthPasswordHint(mode),
        },
        icon: mdLockOutline,
        type: 'password',
        autocomplete: 'current-password',
        reveal: true,
      ),
      _field(
        'confirm',
        customerAuthConfirmLabel,
        hint: customerAuthConfirmHint,
        icon: mdLockResetOutlined,
        type: 'password',
        autocomplete: 'new-password',
        only: _setup,
      ),
      button(
        classes: 'lg-submit',
        attributes: {'type': 'submit'},
        [
          span(
            classes: 'lg-spin',
            attributes: {'hidden': ''},
            [RawText(loginSpinner)],
          ),
          for (final mode in _modes)
            span(
              attributes: {'data-only': mode.name},
              [.text(customerAuthSubmit(mode))],
            ),
        ],
      ),
    ],
  ),
  // A link that sets a password: Flutter's «Volver al inicio de sesión».
  button(
    classes: 'lg-leave',
    attributes: {'type': 'button', 'data-only': _setup, 'data-leave': ''},
    [.text(customerAuthBackToLogin)],
  ),
  div(
    classes: 'lg-or',
    attributes: {'data-only': _entry, 'data-or': ''},
    [
      span([.text(customerAuthOr)]),
    ],
  ),
  // Inside another app's browser, where Google refuses the button below.
  p(
    classes: 'lg-elsewhere',
    attributes: {'data-only': _entry, 'data-elsewhere': '', 'hidden': ''},
    [.text('Para entrar con Google, abre esta página en Safari o Chrome.')],
  ),
  button(
    classes: 'lg-google',
    attributes: {'type': 'button', 'data-google': '', 'data-only': _entry},
    [
      RawText(googleGlyph),
      for (final mode in _modes)
        span(
          attributes: {'data-only': mode.name},
          [.text(customerAuthGoogle(mode))],
        ),
    ],
  ),
  p(
    classes: 'lg-switch',
    attributes: {'data-only': _entry},
    [
      for (final mode in const [
        CustomerAuthMode.login,
        CustomerAuthMode.register,
      ]) ...[
        span(
          attributes: {'data-only': mode.name},
          [.text(customerAuthSwitchQuestion(mode))],
        ),
        button(
          attributes: {
            'type': 'button',
            'data-only': mode.name,
            'data-switch': '',
          },
          [.text(customerAuthSwitchAction(mode))],
        ),
      ],
    ],
  ),
  button(
    classes: 'lg-forgot',
    attributes: {'type': 'button', 'data-only': 'login', 'data-forgot': ''},
    [.text(customerAuthForgot)],
  ),
]);

/// A field as the login draws it: its label above, the hint inside, the
/// icon at the start, and the message under it when it does not pass.
/// [labels] and [hints] are the label and the hint by mode when they change
/// with it ([labels] keyed by `data-only`'s list of modes).
Component _field(
  String name,
  String label, {
  Map<String, String>? labels,
  String? hint,
  Map<String, String>? hints,
  required String icon,
  String type = 'text',
  String? autocomplete,
  String? only,
  bool reveal = false,
}) {
  final id = 'lg-f-$name';
  return div(
    classes: 'lg-field',
    attributes: {'data-field': name, 'data-only': ?only},
    [
      Component.element(
        tag: 'label',
        attributes: {'for': id},
        children: labels == null
            ? [.text(label)]
            : [
                for (final MapEntry(key: modes, value: text) in labels.entries)
                  span(attributes: {'data-only': modes}, [.text(text)]),
              ],
      ),
      div(classes: 'lg-box', [
        RawText(materialIcon(icon, classes: 'lg-ic')),
        input(
          attributes: {
            'id': id,
            'name': name,
            'type': type,
            'placeholder': hint ?? hints?.values.first ?? '',
            'data-hints': ?(hints == null ? null : jsonEncode(hints)),
            'autocomplete': ?autocomplete,
            if (type == 'email') 'autocapitalize': 'none',
            'spellcheck': 'false',
            'aria-describedby': '$id-m',
          },
        ),
        if (reveal)
          button(
            classes: 'lg-eye',
            attributes: {
              'type': 'button',
              'data-reveal': '',
              'aria-label': 'Mostrar contraseña',
              'aria-pressed': 'false',
            },
            [
              RawText(materialIcon(mdVisibilityOutlined, classes: 'show')),
              RawText(materialIcon(mdVisibilityOffOutlined, classes: 'hide')),
            ],
          ),
      ]),
      p(classes: 'lg-msg', attributes: {'id': '$id-m'}, const []),
    ],
  );
}

/// «¿Olvidaste tu contraseña?»: Flutter's `AlertDialog` with the e-mail
/// typed so far.
Component _resetDialog() => Component.element(
  tag: 'dialog',
  id: 'lg-reset',
  classes: 'lg-dlg',
  attributes: {'aria-labelledby': 'lg-reset-t', 'tabindex': '-1'},
  children: [
    div(classes: 'lg-scrim', attributes: {'data-close': ''}, const []),
    Component.element(
      tag: 'form',
      classes: 'lg-alert',
      attributes: {'data-reset-form': '', 'method': 'post', 'novalidate': ''},
      children: [
        h2(attributes: {'id': 'lg-reset-t'}, [.text(customerResetTitle)]),
        p([.text(customerResetBody)]),
        div(
          classes: 'lg-ff',
          attributes: {'data-field': 'email'},
          [
            RawText(materialIcon(mdEmailOutlined, classes: 'lg-ic')),
            input(
              attributes: {
                'id': 'lg-r-email',
                'name': 'email',
                'type': 'email',
                'placeholder': ' ',
                'autocomplete': 'email',
                'autocapitalize': 'none',
                'spellcheck': 'false',
                'aria-describedby': 'lg-r-email-m',
              },
            ),
            Component.element(
              tag: 'label',
              attributes: {'for': 'lg-r-email'},
              children: [.text(customerAuthEmailLabel)],
            ),
            Component.element(
              tag: 'fieldset',
              attributes: {'aria-hidden': 'true'},
              children: [
                Component.element(
                  tag: 'legend',
                  children: [
                    span([.text(customerAuthEmailLabel)]),
                  ],
                ),
              ],
            ),
            p(classes: 'lg-msg', attributes: {'id': 'lg-r-email-m'}, const []),
          ],
        ),
        div(classes: 'lg-actions', [
          button(
            classes: 'lg-text',
            attributes: {'type': 'button', 'data-close': ''},
            [.text(customerResetCancel)],
          ),
          button(
            classes: 'lg-fill',
            attributes: {'type': 'submit'},
            [.text(customerResetSend)],
          ),
        ]),
      ],
    ),
  ],
);

/// A letter-spaced text, moved right by half its spacing as SkParagraph
/// draws it.
Component _x(String text) => span(classes: 'lg-x', [.text(text)]);

/// The login's spinner, also the QR page's.
const loginSpinner =
    '<svg viewBox="0 0 18 18" width="18" height="18" aria-hidden="true">'
    '<circle cx="9" cy="9" r="8" fill="none" stroke="currentColor" '
    'stroke-width="2"/></svg>';

/// Google's «G» in its colors, as Google asks of a button that signs in with
/// it (developers.google.com/identity/branding-guidelines), on the login, the
/// QR page and the checkout: the one the ERP's way in draws
/// (`assets/icons/google_g.svg`).
const googleGlyph =
    '<svg viewBox="0 0 48 48" width="20" height="20" aria-hidden="true">'
    '<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 '
    '2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 '
    '17.74 9.5 24 9.5z"/><path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09'
    '-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 '
    '7.09-10.36 7.09-17.65z"/><path fill="#FBBC05" d="M10.53 28.59c-.48-1.45'
    '-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 '
    '3.88.92 7.54 2.56 10.78l7.97-6.19z"/><path fill="#34A853" d="M24 48c6.48 '
    '0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57'
    '-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/></svg>';
