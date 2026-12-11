import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_button_look.dart';

void main() {
  test('a button is named by its spec and read back from it', () {
    for (final fields in WebsiteButtonFields.values) {
      final spec = fields.spec(3);
      final parsed = WebsiteButtonFields.parse(spec);
      expect(parsed?.fields, fields, reason: spec);
      expect(parsed?.index, fields.collection.isEmpty ? 0 : 3, reason: spec);
    }
    expect(WebsiteButtonFields.cta.spec(), 'cta');
    expect(WebsiteButtonFields.plan.spec(2), 'plan#2');
  });

  test('a spec the editor does not know names no button', () {
    for (final spec in [
      '',
      'title',
      'cta#1',
      'plan',
      'plan#',
      'plan#-1',
      'plan#99999',
      'plan#1#2',
      'slide#x',
      'Cta',
    ]) {
      expect(WebsiteButtonFields.parse(spec), isNull, reason: spec);
    }
  });

  test('only the main buttons mirror the block primary action', () {
    expect(WebsiteButtonFields.cta.actionsKey, 'actions');
    expect(WebsiteButtonFields.ctaSecondary.actionsKey, isNull);
    expect(WebsiteButtonFields.ctaSecondary.variant, isEmpty);
    expect(WebsiteButtonFields.button.variant, ['style']);
    expect(WebsiteButtonFields.plan.collection.first, 'plans');
  });

  test('a button is edited as stored: empty stays empty, the look by the '
      'block default, a block written before the fields by its actions', () {
    expect(
      WebsiteButtonFields.hero.storedIn({'ctaText': 'Agendar', 'ctaLink': ''}),
      isA<WebsiteActionValue>()
          .having((a) => a.label, 'label', 'Agendar')
          .having((a) => a.href, 'href', '')
          .having((a) => a.variant, 'variant', WebsiteActionVariant.outline),
    );
    final cta = WebsiteButtonFields.cta.storedIn({
      'actions': [
        {'type': 'navigate', 'label': 'Escríbenos', 'to': '/contacto'},
      ],
    });
    expect(cta.label, 'Escríbenos');
    expect(cta.href, '/contacto');
    expect(cta.variant, WebsiteActionVariant.filled);
    final second = WebsiteButtonFields.ctaSecondary.storedIn({
      'secondaryText': 'Cómo llegar',
      'actions': [
        {'type': 'navigate', 'label': 'Escríbenos', 'to': '/contacto'},
      ],
    });
    expect(second.label, 'Cómo llegar');
    expect(second.href, '');
    expect(second.variant, WebsiteActionVariant.outline);
    expect(
      WebsiteButtonFields.button.storedIn({
        'label': 'Ver',
        'link': '/productos',
        'style': 'text',
      }).variant,
      WebsiteActionVariant.text,
    );
  });

  test('a button keeps its look beside its words, and only its own', () {
    const look = {'scale': 1.4, 'width': 220, 'fill': '#c5202b'};
    final hero = WebsiteButtonFields.hero.storedIn({
      'ctaText': 'Agendar',
      'ctaLink': '/contacto',
      'actionLook': look,
    });
    expect(
      hero.look,
      const WebsiteButtonLook(scale: 1.4, width: 220, fill: '#C5202B'),
    );
    expect(
      WebsiteButtonFields.ctaSecondary.lookIn(const {'actionLook': look}),
      WebsiteButtonLook.none,
    );
    expect(
      WebsiteButtonFields.ctaSecondary.lookIn(const {'secondaryLook': look}),
      isNot(WebsiteButtonLook.none),
    );
    expect(
      {for (final f in WebsiteButtonFields.values) f.lookKey},
      {'look', 'actionLook', 'secondaryLook', 'viewAllLook'},
    );
    // A button that is the same but for its look is another one.
    expect(hero.sameAs(hero.withLook(WebsiteButtonLook.none)), isFalse);
    expect(hero.sameAs(hero.withLook(hero.look!)), isTrue);
  });

  test('a look is read inside its limits and drawn as a style', () {
    expect(WebsiteButtonLook.fromStorage(null).isDesign, isTrue);
    expect(WebsiteButtonLook.fromStorage('grande').isDesign, isTrue);
    expect(
      WebsiteButtonLook.fromStorage(const {
        'scale': 99,
        'width': -4,
        'fill': 'red;}',
        'ink': '#fff',
      }),
      const WebsiteButtonLook(scale: 3),
    );
    expect(WebsiteButtonLook.none.css, '');
    expect(WebsiteButtonLook.none.toStorage(), isNull);
    const look = WebsiteButtonLook(
      scale: 2,
      width: 300,
      fill: '#C5202B',
      ink: '#FFFFFF',
    );
    expect(
      look.css,
      'zoom:2;width:150px;max-width:100%;box-sizing:border-box;'
      '--bk:#C5202B;--bt:#FFFFFF',
    );
    expect(WebsiteButtonLook.fromStorage(look.toStorage()), look);
  });
}
