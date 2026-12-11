import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_measures.dart';

/// The header's and the footer's sizes (owner, 2026-12-10: «¿por qué hay
/// tantas cosas fijas?»).
void main() {
  final fields = [
    for (final part in WebsiteSitePart.values) ...websiteSitePartFields(part),
  ];

  test('each size has a name, a property and a range with its design in it', () {
    expect(fields.map((f) => f.key).toSet().length, fields.length);
    expect(
      fields.map((f) => f.measure!.variable).toSet().length,
      fields.length,
    );
    for (final field in fields) {
      expect(field.measure!.unit, 'px', reason: field.key);
      final design = field.defaultValue as num;
      expect(design, inInclusiveRange(field.min!, field.max!));
      expect(field.step, greaterThan(0));
    }
  });

  test('a wide screen and a narrow one have sizes of their own', () {
    for (final part in WebsiteSitePart.values) {
      final wide = websiteSiteMeasures(part, narrow: false);
      final narrow = websiteSiteMeasures(part, narrow: true);
      expect(wide, isNotEmpty);
      expect(narrow, isNotEmpty);
      expect(
        {for (final f in wide) f.key}.intersection({
          for (final f in narrow) f.key,
        }),
        isEmpty,
      );
    }
    expect(WebsiteSitePart.of('header'), WebsiteSitePart.header);
    expect(WebsiteSitePart.of('footer'), WebsiteSitePart.footer);
    expect(WebsiteSitePart.of('b1'), isNull);
    expect(WebsiteSitePart.of(null), isNull);
  });

  test('the page gets only the sizes the site changed, inside their range', () {
    String css(Map<String, String> site) =>
        websiteSiteMeasuresCss((key) => site[key] ?? '');
    expect(css(const {}), '');
    expect(css(const {'header_height': ''}), '');
    expect(css(const {'header_height': 'alto'}), '');
    expect(css(const {'header_height': '80'}), '--hd-h:80px');
    expect(css(const {'header_height': '9000'}), '--hd-h:160px');
    expect(
      css(const {'header_logo_height': '60', 'footer_gap': '48'}),
      '--hd-logo:60px;--ft-gap:48px',
    );
    expect(
      websiteSiteMeasure(WebsiteSitePart.footer, 'footer_gap', (_) => ''),
      32,
    );
    expect(
      websiteSiteMeasure(WebsiteSitePart.footer, 'footer_gap', (_) => '40'),
      40,
    );
  });
}
