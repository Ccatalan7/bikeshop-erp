import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/generate_product_seo_snapshots.dart' as snapshots;

/// The hidden products Google still shows go to `sitemap-retirados.xml`
/// (20261211201500): their pages answer 410, and the list brings Google back
/// to them soon instead of in weeks.
void main() {
  const store = 'https://taller-norte.example';

  test(
      'it lists the store\'s product pages as Google has them, once each, '
      'none that is for sale', () {
    final urls = snapshots.buildSeoRetiredSitemapUrls(
      storeUrl: '$store/',
      retired: [
        snapshots.SeoRetiredProductUrl(
          url: '$store/productos/horquilla-xct30/H616',
          lastmod: DateTime.utc(2026, 11, 21),
        ),
        snapshots.SeoRetiredProductUrl(
          url: '$store/productos/horquilla-xct30/H616',
          lastmod: DateTime.utc(2026, 11, 22),
        ),
        // A SKU with a space, as the store writes it in its links.
        snapshots.SeoRetiredProductUrl(
          url: '$store/productos/cambio-trasero/RDM37%20SD',
          lastmod: DateTime.utc(2026, 11, 26),
        ),
        // Not product pages of this store.
        const snapshots.SeoRetiredProductUrl(
          url: '$store/productos/categoria/horquillas',
        ),
        const snapshots.SeoRetiredProductUrl(
          url: 'https://www.taller-norte.example/productos/x/H1',
        ),
        const snapshots.SeoRetiredProductUrl(
          url: '$store/productos/x/H2?utm_source=google',
        ),
        const snapshots.SeoRetiredProductUrl(
            url: '$store/productos/x/H3#fotos'),
        const snapshots.SeoRetiredProductUrl(url: '$store/productos/H4'),
        const snapshots.SeoRetiredProductUrl(url: '$store/pagina/guia/frenos'),
        // For sale again: it is in sitemap.xml.
        const snapshots.SeoRetiredProductUrl(
            url: '$store/productos/en-venta/H5'),
      ],
      listedLocs: const {'$store/productos/en-venta/H5'},
    );
    expect([
      for (final url in urls) url.loc
    ], [
      '$store/productos/cambio-trasero/RDM37%20SD',
      '$store/productos/horquilla-xct30/H616',
    ]);
    expect(urls.last.lastmod, DateTime.utc(2026, 11, 21));
    final xml = snapshots.buildSeoSitemapXml(urls);
    expect(xml, contains('<lastmod>2026-11-21</lastmod>'));
    expect(
        xml, contains('<loc>$store/productos/cambio-trasero/RDM37%20SD</loc>'));
  });

  test(
      'the read keeps Google\'s address and the day it was hidden; a read '
      'that fails lists nothing and never stops the build', () async {
    final read = await snapshots.fetchSeoRetiredProductUrls(
      supabaseUrl: 'https://example.invalid',
      tenantId: 'tenant',
      serviceRoleKey: 'key',
      loader: () async => [
        {
          'url': '$store/productos/horquilla-xct30/H616',
          'lastmod': '2026-11-21'
        },
        {'url': '   ', 'lastmod': '2026-11-21'},
      ],
    );
    expect(read, hasLength(1));
    expect(read.single.url, '$store/productos/horquilla-xct30/H616');
    // The day itself in UTC, whatever the machine's zone.
    expect(read.single.lastmod, DateTime.utc(2026, 11, 21));

    final failed = await snapshots.fetchSeoRetiredProductUrls(
      supabaseUrl: 'https://example.invalid',
      tenantId: 'tenant',
      serviceRoleKey: 'key',
      loader: () async => throw const HttpException('down'),
    );
    expect(failed, isEmpty);
  });

  group('the build\'s check', () {
    late Directory buildDir;

    setUp(() async {
      buildDir = await Directory.systemTemp.createTemp('storefront-retired-');
      await File('${buildDir.path}/sitemap.xml').writeAsString('''
<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url><loc>$store/productos/en-venta/H5</loc></url>
</urlset>
''');
    });
    tearDown(() async {
      if (await buildDir.exists()) await buildDir.delete(recursive: true);
    });

    Future<void> robots({required bool retired}) =>
        File('${buildDir.path}/robots.txt').writeAsString('''
User-agent: *
Allow: /

Sitemap: $store/sitemap.xml
${retired ? 'Sitemap: $store/sitemap-retirados.xml\n' : ''}''');

    Future<void> retiredSitemap(List<String> locs) =>
        File('${buildDir.path}/sitemap-retirados.xml').writeAsString(
          snapshots.buildSeoSitemapXml([
            for (final loc in locs) snapshots.SeoSitemapUrl(loc: loc),
          ]),
        );

    /// What the check says of the retired sitemap; the fixture has no other
    /// page, so the check always fails for other reasons too.
    Future<List<String>> report() async {
      try {
        await snapshots.validateGeneratedSeoArtifacts(
          buildDir: buildDir,
          storeUrl: store,
          staticTrustPagePaths: const {},
        );
      } on StateError catch (error) {
        return [
          for (final line in error.message.split('\n'))
            if (line.contains('retirados')) line,
        ];
      }
      fail('the fixture has no pages, so the check must fail');
    }

    test('robots.txt names the file exactly when it exists', () async {
      await robots(retired: true);
      expect(await report(), [
        '- robots.txt declara /sitemap-retirados.xml y no existe.',
      ]);
      await robots(retired: false);
      await retiredSitemap(const []);
      expect(await report(), [
        '- /sitemap-retirados.xml existe y robots.txt no lo declara.',
      ]);
      await robots(retired: true);
      expect(await report(), isEmpty);
    });

    test('it holds only this store\'s product pages, none from sitemap.xml',
        () async {
      await robots(retired: true);
      await retiredSitemap([
        '$store/productos/horquilla-xct30/H616',
        '$store/productos/categoria/horquillas',
        'https://otra-tienda.example/productos/x/H1',
        '$store/productos/en-venta/H5',
      ]);
      expect(await report(), [
        '- sitemap-retirados.xml contiene una URL que no es una ficha de la '
            'tienda: $store/productos/categoria/horquillas.',
        '- sitemap-retirados.xml contiene una URL que no es una ficha de la '
            'tienda: https://otra-tienda.example/productos/x/H1.',
        '- $store/productos/en-venta/H5 está a la vez en sitemap.xml y en '
            'sitemap-retirados.xml.',
      ]);
    });
  });
}
