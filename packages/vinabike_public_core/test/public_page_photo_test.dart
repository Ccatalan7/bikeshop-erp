import 'package:test/test.dart';
import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';
import 'package:vinabike_public_core/public_store/models/storefront_logo_source.dart';
import 'package:vinabike_public_core/public_store/seo/public_page_structured_data.dart';

/// The photo that stands for a page in Google's results (2026-12-28).
void main() {
  const url = 'https://tienda.example/productos/categoria/cascos';
  const photo = 'https://fotos.example/casco.jpg';

  List<Map<String, dynamic>> told(List<Map<String, dynamic>> nodes) =>
      withPublicPagePhoto(
        nodes,
        pageUrl: url,
        pageName: 'Cascos',
        photoUrl: photo,
      );

  test('the page\'s own node says it, wherever it is', () {
    final category = told([
      {
        '@context': 'https://schema.org',
        '@graph': [
          {'@type': 'CollectionPage', 'url': url, 'name': 'Cascos'},
          {'@type': 'BreadcrumbList'},
        ],
      },
    ]);
    expect(category, hasLength(1));
    expect(
      ((category.single['@graph'] as List).first as Map)['primaryImageOfPage'],
      photo,
    );
    expect((category.single['@graph'] as List).last, {
      '@type': 'BreadcrumbList',
    });

    final contact = told([
      {'@type': 'ContactPage', 'url': url},
    ]);
    expect(contact.single['primaryImageOfPage'], photo);
  });

  test('a page that only declares a product gets a node that says it', () {
    final product = told([
      {
        '@graph': [
          {'@type': 'Product', 'url': url},
          // Another page's node is not this one's.
          {'@type': 'WebPage', 'url': 'https://tienda.example/'},
        ],
      },
    ]);
    expect(product, hasLength(2));
    expect(product.last, {
      '@context': 'https://schema.org',
      '@type': 'WebPage',
      'url': url,
      'name': 'Cascos',
      'primaryImageOfPage': photo,
    });
    expect('$product'.split('primaryImageOfPage'), hasLength(2));
  });

  test('without a photo nothing is said', () {
    final nodes = [
      {'@type': 'WebPage', 'url': url},
    ];
    expect(
      withPublicPagePhoto(nodes, pageUrl: url, pageName: 'x', photoUrl: ' '),
      same(nodes),
    );
  });

  test('a logo\'s file is not a photo', () {
    for (final logo in [
      'https://fotos.example/shared/vinabike_logo.png',
      'https://fotos.example/company/1763_Logo-tienda_ai_to_png.png',
      'https://fotos.example/logo.webp?v=2',
    ]) {
      expect(isStorefrontLogoFile(logo), isTrue, reason: logo);
    }
    for (final other in [
      'https://fotos.example/logos/cadena.jpg',
      'https://fotos.example/analogo-29.jpg',
      'https://fotos.example/cuadro.jpg',
      '',
    ]) {
      expect(isStorefrontLogoFile(other), isFalse, reason: other);
    }
  });

  test('a stamp or a strip does not stand for a page', () {
    PublicImageThumbnail sized(int width, int height) => PublicImageThumbnail(
      sourceUrl: photo,
      sourceWidth: width,
      sourceHeight: height,
      variants: const [],
    );
    expect(sized(1200, 1200).standsForAPage, isTrue);
    expect(sized(600, 1200).standsForAPage, isTrue);
    expect(sized(1200, 600).standsForAPage, isTrue);
    expect(sized(599, 800).standsForAPage, isFalse);
    expect(sized(2400, 640).standsForAPage, isFalse);
  });
}
