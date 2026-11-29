// A carousel's slides are the store's own promotions (2026-11-28): Google
// Analytics hears `view_promotion` for the slide on show and
// `select_promotion` when one of its links is opened. Until then nothing told
// whether anyone saw or touched a slide of the home: the only trace was a
// visit to the page a slide leads to, so «¿ya tienen visitas los banners
// nuevos?» could only be answered by elimination. This runs the page script
// itself in Node against a stub page with one carousel and drives it the way
// a visit does: the carousel comes into sight, turns to another slide, the
// tab is left and come back to, a link is opened. Every listener the script
// put on the document hears each click, as in a browser.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The page script, as the server sends it.
String _pageScript() {
  final source = File(
    'services/storefront_html/lib/src/storefront_script.dart',
  ).readAsStringSync();
  final start = source.indexOf("r'''") + 4;
  return source.substring(start, source.indexOf("'''", start));
}

/// The slides of the carousel, as `carouselSlidePromotion` names them
/// (`website_carousel_view.dart`). The first one is on show.
const _slides = [
  {
    'promoId': 'en-bici-a-lo-vasquez',
    'promoName': 'En bici a Lo Vásquez',
    'promoSlot': 'carrusel_1',
  },
  {
    'promoId': 'servicios-del-taller',
    'promoName': 'Servicios del taller',
    'promoSlot': 'carrusel_2',
  },
  {
    'promoId': 'neumaticos-maxxis',
    'promoName': 'Neumáticos Maxxis',
    'promoSlot': 'carrusel_3',
  },
];

/// How much of the carousel is in sight, as the browser reports it.
List<Object?> _sight(double ratio) => ['sight', ratio];

/// The carousel turns to the slide at [index] (`car:shown`).
List<Object?> _show(int index) => ['show', index];

/// The tab is left (`hidden`) or come back to (`visible`).
List<Object?> _tab(String state) => ['tab', state];

/// A link is opened: one of the slide at [slide], or one outside every slide.
List<Object?> _open(int? slide, String text, {String href = '/guias'}) => [
      'open',
      slide,
      text,
      href,
    ];

/// Loads the script on a page with a carousel of [slides], lives [visit] and
/// returns what it sent to `gtag`.
Future<List<List<dynamic>>> _visit(
  List<List<Object?>> visit, {
  List<Map<String, String>> slides = _slides,
  bool allowed = true,
  bool observer = true,
}) async {
  final dir = await Directory.systemTemp.createTemp('promotion-contract');
  addTearDown(() => dir.delete(recursive: true));
  final page = File('${dir.path}/page.js')..writeAsStringSync(_pageScript());
  final harness = File('${dir.path}/harness.js')..writeAsStringSync('''
const noop = () => {};
const heard = (map) => (type, fn) => { (map[type] = map[type] || []).push(fn); };
const tell = (map, type, event) => (map[type] || []).forEach((fn) => fn(event));
const onCarousel = {};
const onDocument = {};
const observers = [];
const slides = ${jsonEncode(slides)}.map((dataset, index) => ({ dataset, on: index === 0 }));
const carousel = {
  dataset: {},
  addEventListener: heard(onCarousel),
  // The slide on show, as the script asks for it.
  querySelector: (selector) => selector === '.car-slide.on[data-promo-id]'
    ? slides.find((slide) => slide.on) || null
    : null,
  querySelectorAll: () => [],
};
const gtag = [];
globalThis.window = globalThis;
window.addEventListener = noop;
window.vinabikeMeasurementAllowed = ${jsonEncode(allowed)};
window.gtag = (...args) => gtag.push(args);
globalThis.location = { hash: '', href: 'https://vinabike.cl/', pathname: '/' };
globalThis.localStorage = { getItem: () => null, setItem: noop, removeItem: noop };
Object.defineProperty(globalThis, 'navigator', { value: { locks: {
  request: (name, fn) => Promise.resolve().then(fn),
} } });
if (${jsonEncode(observer)}) {
  globalThis.IntersectionObserver = class {
    constructor(fn) { observers.push(fn); }
    observe() {}
  };
}
globalThis.document = {
  visibilityState: 'visible',
  documentElement: { classList: { add: noop } },
  body: { dataset: { tenant: 't', cartKey: 'k' } },
  head: { appendChild: noop },
  createElement: () => ({}),
  addEventListener: heard(onDocument),
  getElementById: () => null,
  querySelector: () => null,
  querySelectorAll: (selector) => (selector === '[data-car]' ? [carousel] : []),
};
require(${jsonEncode(page.path)});
for (const [what, a, text, href] of ${jsonEncode(visit)}) {
  if (what === 'sight') {
    observers.forEach((fn) => fn([{ intersectionRatio: a }]));
  } else if (what === 'show') {
    slides.forEach((slide, index) => { slide.on = index === a; });
    tell(onCarousel, 'car:shown', { detail: a });
  } else if (what === 'tab') {
    document.visibilityState = a;
    tell(onDocument, 'visibilitychange', {});
  } else if (what === 'open') {
    const link = {
      dataset: {},
      textContent: text,
      getAttribute: (name) => (name === 'href' ? href : null),
      closest: (selector) =>
        selector === '.car-slide[data-promo-id]' && a !== null ? slides[a] : null,
    };
    tell(onDocument, 'click', {
      target: { closest: (selector) => (selector === 'a[href]' ? link : null) },
      defaultPrevented: false,
      button: 0,
      preventDefault: noop,
    });
  }
}
setTimeout(() => process.stdout.write(JSON.stringify(gtag)), 20);
''');
  final result = await Process.run('node', [harness.path]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return (jsonDecode(result.stdout as String) as List)
      .map((call) => (call as List).toList())
      .toList();
}

/// The parameters of each [name] event in [calls], in the order sent.
List<Map<String, dynamic>> _events(List<List<dynamic>> calls, String name) => [
      for (final call in calls)
        if (call.length > 2 && call[1] == name)
          Map<String, dynamic>.from(call[2] as Map),
    ];

List<String> _viewed(List<List<dynamic>> calls) => [
      for (final event in _events(calls, 'view_promotion'))
        event['promotion_id'] as String,
    ];

void main() {
  final hasNode = Process.runSync('which', ['node']).exitCode == 0;
  final skip = hasNode ? false : 'node is not installed';

  test(
    'the slide on show counts once the carousel is in sight',
    () async {
      // Before the browser says how much of it is in sight, nothing.
      expect(_viewed(await _visit([])), isEmpty);
      expect(_viewed(await _visit([_sight(0.2)])), isEmpty);

      final sent = await _visit([_sight(1)]);
      expect(_events(sent, 'view_promotion'), [
        {
          'promotion_id': 'en-bici-a-lo-vasquez',
          'promotion_name': 'En bici a Lo Vásquez',
          'creative_slot': 'carrusel_1',
          // What Analytics' promotions report counts.
          'items': [
            {
              'item_id': 'en-bici-a-lo-vasquez',
              'item_name': 'En bici a Lo Vásquez',
              'promotion_id': 'en-bici-a-lo-vasquez',
              'promotion_name': 'En bici a Lo Vásquez',
              'creative_slot': 'carrusel_1',
            },
          ],
        },
      ]);
      expect(_events(sent, 'select_promotion'), isEmpty);
    },
    skip: skip,
  );

  test(
    'each slide counts once a page, however many times it comes round',
    () async {
      final sent = await _visit([
        _sight(1),
        _show(1),
        _show(2),
        _show(0),
        _show(1),
        _sight(0),
        _sight(1),
      ]);
      expect(_viewed(sent), [
        'en-bici-a-lo-vasquez',
        'servicios-del-taller',
        'neumaticos-maxxis',
      ]);
    },
    skip: skip,
  );

  test(
    'two slides with the same title count each on its own',
    () async {
      // Two slides just added in the editor are both «Nuevo Slide»: the
      // report tells them apart by their place.
      final sent = await _visit(
        [_sight(1), _show(1), _show(0), _show(1)],
        slides: const [
          {
            'promoId': 'nuevo-slide',
            'promoName': 'Nuevo Slide',
            'promoSlot': 'carrusel_1',
          },
          {
            'promoId': 'nuevo-slide',
            'promoName': 'Nuevo Slide',
            'promoSlot': 'carrusel_2',
          },
        ],
      );
      expect(
        [
          for (final event in _events(sent, 'view_promotion'))
            event['creative_slot'],
        ],
        ['carrusel_1', 'carrusel_2'],
      );
    },
    skip: skip,
  );

  test(
    'a slide that turns while the carousel is out of sight is not counted',
    () async {
      // Scrolled past: the carousel keeps turning and nobody sees it.
      final sent = await _visit([
        _sight(1),
        _sight(0.1),
        _show(1),
        _show(2),
        _sight(0.8),
      ]);
      // Back in sight, the one on show counts; the one in between never did.
      expect(_viewed(sent), ['en-bici-a-lo-vasquez', 'neumaticos-maxxis']);
    },
    skip: skip,
  );

  test(
    'a slide that turns in a tab nobody is looking at is not counted',
    () async {
      final sent = await _visit([
        _sight(1),
        _tab('hidden'),
        _show(1),
        _tab('visible'),
        _show(2),
      ]);
      expect(_viewed(sent), [
        'en-bici-a-lo-vasquez',
        'servicios-del-taller',
        'neumaticos-maxxis',
      ]);
      final unseen =
          await _visit([_sight(1), _tab('hidden'), _show(1), _show(2)]);
      expect(_viewed(unseen), ['en-bici-a-lo-vasquez']);
    },
    skip: skip,
  );

  test(
    'opening a slide\'s link says which slide and which link',
    () async {
      final sent = await _visit([
        _sight(1),
        _show(1),
        _open(1, '  Agenda tu\n  hora  ', href: 'https://wa.me/56900000000'),
      ]);
      final selected = _events(sent, 'select_promotion');
      expect(selected, hasLength(1));
      expect(selected.single['promotion_id'], 'servicios-del-taller');
      expect(selected.single['promotion_name'], 'Servicios del taller');
      expect(selected.single['creative_slot'], 'carrusel_2');
      expect(selected.single['creative_name'], 'Agenda tu hora');
      expect((selected.single['items'] as List).single, {
        'item_id': 'servicios-del-taller',
        'item_name': 'Servicios del taller',
        'promotion_id': 'servicios-del-taller',
        'promotion_name': 'Servicios del taller',
        'creative_slot': 'carrusel_2',
      });
      // A slide's WhatsApp link is still a contact, as anywhere on the site.
      expect(_events(sent, 'contact'), [
        {'method': 'whatsapp'},
      ]);
    },
    skip: skip,
  );

  test(
    'a link outside every slide is no promotion',
    () async {
      final sent = await _visit([_sight(1), _open(null, 'Productos')]);
      expect(_events(sent, 'select_promotion'), isEmpty);
    },
    skip: skip,
  );

  test(
    'a browser that cannot tell what is in sight counts the slide on show',
    () async {
      final sent = await _visit([_show(1)], observer: false);
      expect(_viewed(sent), ['en-bici-a-lo-vasquez', 'servicios-del-taller']);
    },
    skip: skip,
  );

  test(
    'a browser marked not to be measured sends nothing',
    () async {
      final sent = await _visit([
        _sight(1),
        _show(1),
        _open(1, 'Agenda tu hora'),
      ], allowed: false);
      expect(sent, isEmpty);
    },
    skip: skip,
  );
}
