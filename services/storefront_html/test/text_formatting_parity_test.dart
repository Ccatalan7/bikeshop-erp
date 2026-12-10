// What the editor's page draws while a text is formatted is what this server
// draws once it is written (owner, 2026-12-10: «los cambios igual deben
// verse inline en el momento»). The page draws it with `vbFmt`, a copy of
// `textFormattingCss` (`draftFormattingScript`); this runs that copy in Node
// against the server's function, case by case, for the presets the blocks
// draw their texts with.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_style.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_storefront_html/src/editor_draft_formatting.dart';
import 'package:vinabike_storefront_html/src/website_blocks_view.dart';
import 'package:vinabike_storefront_html/src/website_page_css.dart';

/// A preset as `BlockRenderContext.formatHint` tells it to the page.
typedef _Preset = ({
  String family,
  int weight,
  String fallback,
  double fontSize,
  double lineHeight,
  bool responsive,
  bool onlyFormatted,
  String extra,
});

const _presets = <_Preset>[
  // The hero's title.
  (
    family: 'Oswald',
    weight: 900,
    fallback: 'var(--head)',
    fontSize: 48,
    lineHeight: 1.12,
    responsive: true,
    onlyFormatted: true,
    extra: '',
  ),
  // A section's title (`_text`).
  (
    family: 'Oswald',
    weight: 500,
    fallback: 'var(--head)',
    fontSize: 48,
    lineHeight: 1.05,
    responsive: true,
    onlyFormatted: false,
    extra: '',
  ),
  // The products block's title.
  (
    family: 'Oswald',
    weight: 600,
    fallback: 'var(--head)',
    fontSize: 36,
    lineHeight: 1.1,
    responsive: false,
    onlyFormatted: true,
    extra: '',
  ),
  // A body text.
  (
    family: 'Barlow',
    weight: 400,
    fallback: 'var(--body)',
    fontSize: 16,
    lineHeight: 1.5,
    responsive: false,
    onlyFormatted: true,
    extra: '',
  ),
  // The text block's paragraph, narrowed.
  (
    family: 'Barlow',
    weight: 400,
    fallback: 'var(--body)',
    fontSize: 16,
    lineHeight: 1.5,
    responsive: false,
    onlyFormatted: false,
    extra: 'width:min(600px,100%)',
  ),
  // A subtitle at 600.
  (
    family: 'Barlow',
    weight: 600,
    fallback: 'var(--body)',
    fontSize: 18,
    lineHeight: 23 / 18,
    responsive: false,
    onlyFormatted: true,
    extra: '',
  ),
];

final _formattings = <Map<String, Object?>>[
  {},
  {'bold': true},
  {'italic': true, 'underline': true},
  {'fontSize': 30.0},
  {'fontSize': 18.5},
  {'lineHeight': 1.3},
  {'fontSize': 22.0, 'lineHeight': 1.4},
  {'textColor': 0xFF123F68},
  {'textColor': 0x80FF0000},
  {'textAlign': 'center'},
  {'textAlign': 'right'},
  {'textAlign': 'end'},
  {'textAlign': 'justify'},
  {'textAlign': 'left'},
  {'letterSpacing': 2.5},
  {'fontWeight': 2},
  {'fontWeight': 6},
  {'fontFamily': 'Barlow'},
  {'fontFamily': 'Oswald', 'bold': true},
  {'fontFamily': 'Bad"Family'},
  {'linkUrl': '/productos'},
  for (final role in WebsiteTextColorRole.values)
    {'colorRole': role.storageValue},
  {'colorRole': 'brand', 'textColor': 0xFF00FF00},
  for (final style in WebsiteTextStyle.values)
    {'textStyle': style.storageValue},
  for (final style in WebsiteTextStyle.values)
    {'textStyle': style.storageValue, 'bold': true, 'italic': true},
  {'textStyle': 'title2', 'fontSize': 40.0},
  {'textStyle': 'body', 'lineHeight': 1.8},
  {'textStyle': 'eyebrow', 'letterSpacing': 1.0},
  {'textStyle': 'title3', 'fontWeight': 3},
  {'textStyle': 'note', 'colorRole': 'muted', 'textAlign': 'center'},
  {'textStyle': 'unknown', 'colorRole': 'unknown'},
];

/// The element's `style` as the server writes it for [preset]: a formatted
/// one (`formattedStyle`) has none until it has a formatting; the others
/// always draw it after what comes before ([_Preset.extra]).
String _serverStyle(
  WebsiteThemeRoles theme,
  _Preset preset,
  Map<String, Object?> formatting,
) {
  if (preset.onlyFormatted && formatting.isEmpty) return '';
  return [
    if (preset.extra.isNotEmpty) preset.extra,
    ...textFormattingCss(
      Map<String, dynamic>.from(formatting),
      theme: theme,
      family: preset.family,
      weight: preset.weight,
      fallback: preset.fallback,
      fontSize: preset.fontSize,
      lineHeight: preset.lineHeight,
      responsiveSize: preset.responsive,
    ),
  ].join(';');
}

void main() {
  final hasNode = Process.runSync('which', ['node']).exitCode == 0;
  // It runs in CI («ERP Integrity Gate» sets Node up before `dart test`) and
  // never skips there: without Node it fails, since a skip would let the
  // page's copy and the server drift apart unseen.
  final ci = Platform.environment['CI'] == 'true';

  test(
    'the page draws every formatting as the server does',
    () async {
      final theme = WebsiteThemeRoles.resolve((_) => '');
      final cases = [
        for (final preset in _presets)
          for (final formatting in _formattings)
            (preset: preset, formatting: formatting),
      ];
      final dir = await Directory.systemTemp.createTemp('fmt-parity');
      addTearDown(() => dir.delete(recursive: true));
      final script = File('${dir.path}/parity.js')
        ..writeAsStringSync('''
$draftFormattingScript
var cases = ${jsonEncode([
          for (final c in cases) {
              'f': c.formatting,
              'p': {
                'f': c.preset.family,
                'w': c.preset.weight,
                'b': c.preset.fallback,
                's': c.preset.fontSize,
                'h': c.preset.lineHeight,
                if (c.preset.responsive) 'r': 1,
                if (c.preset.onlyFormatted) 'o': 1,
                if (c.preset.extra.isNotEmpty) 'x': c.preset.extra,
                't': [theme.headingFont, theme.bodyFont],
              },
            },
        ])};
process.stdout.write(JSON.stringify(cases.map(function (c) { return vbFmt.style(c.f, c.p); })));
''');
      final result = await Process.run('node', [script.path]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final drawn = (jsonDecode(result.stdout as String) as List)
          .cast<String>();
      expect(drawn, hasLength(cases.length));
      for (var i = 0; i < cases.length; i++) {
        expect(
          drawn[i],
          _serverStyle(theme, cases[i].preset, cases[i].formatting),
          reason:
              'preset ${cases[i].preset}, formatting ${cases[i].formatting}',
        );
      }
    },
    skip: hasNode || ci ? false : 'node is not installed',
  );

  test('a theme style is drawn from the page variables, by the band', () {
    final theme = WebsiteThemeRoles.resolve((_) => '');
    final vars = websiteTextStyleVars(theme);
    expect(vars, contains('--ts-title2:48px;--ts-title2-lh:50px'));
    expect(vars, contains('@media (max-width:1023.98px){:root{'));
    expect(vars, contains('--ts-title2:42px'));
    expect(vars, contains('--ts-title2:36px'));
    expect(vars, contains('--ts-eyebrow:12px'));
    expect(
      textFormattingCss(
        {'textStyle': 'title2'},
        theme: theme,
        family: 'Barlow',
        weight: 400,
        fallback: 'var(--body)',
        fontSize: 16,
        lineHeight: 1.5,
      ),
      [
        'font-family:var(--head)',
        'font-weight:400',
        '-webkit-text-stroke:0',
        'font-size:var(--ts-title2)',
        'line-height:var(--ts-title2-lh)',
        'text-transform:uppercase',
        'letter-spacing:0',
      ],
    );
  });
}
