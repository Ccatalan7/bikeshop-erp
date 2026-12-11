import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/website_block_registry.dart';
import 'package:vinabike_erp/modules/website/models/website_block_type.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_erp/modules/website/services/website_media_service.dart';

void main() {
  test('nested Canvas selection is transient and never dirties block data', () {
    final provider = WebsiteEditModeProvider();
    provider.enterEditMode(
      [
        {
          'id': 'canvas-1',
          'block_type': 'canvas',
          'block_data': {
            'elements': [
              {'id': 'image-1', 'type': 'image', 'imageUrl': 'image.png'},
            ],
          },
        },
      ],
      const {},
    );

    provider.selectCanvasElement('canvas-1', 'image-1');

    expect(provider.selectedBlockId, 'canvas-1');
    expect(provider.canvasElementSelection('canvas-1'), 'image-1');
    expect(provider.hasUnsavedChanges, isFalse);
    expect(
      (provider.blocks.single['block_data'] as Map)
          .containsKey('activeElementId'),
      isFalse,
    );
  });

  test('a block chosen anew is the block, not the layer it had in hand', () {
    final provider = WebsiteEditModeProvider();
    provider.enterEditMode(
      [
        {
          'id': 'carousel-1',
          'block_type': 'carousel',
          'block_data': {
            'slides': [
              {
                'elements': [
                  {'id': 'price', 'type': 'text', 'text': 'Desde'},
                  {'id': 'photo', 'type': 'image', 'imageUrl': 'photo.png'},
                ],
              },
            ],
          },
        },
        {'id': 'about-1', 'block_type': 'about', 'block_data': const {}},
      ],
      const {},
    );
    void holdPrice() => provider.selectCanvasElement('carousel-1', 'price',
        slideIndex: 0, slideCount: 1);

    holdPrice();
    provider.selectBlock('about-1');
    // Its photo is pressed: the block first, and then the photo. The price
    // it had in hand would have taken the photo's place.
    provider.selectBlock('carousel-1');
    expect(provider.selectedCanvasLayerTarget, isNull);

    holdPrice();
    provider.selectBlockFromOutline('carousel-1');
    expect(provider.selectedCanvasLayerTarget, isNull);

    // Pressed again where it is, it keeps what is in hand.
    holdPrice();
    provider.selectBlock('carousel-1');
    expect(provider.selectedCanvasLayerTarget?.layerId, 'price');
  });

  test('Canvas click-add keeps the new layer and selects it transiently', () {
    final provider = WebsiteEditModeProvider();
    provider.enterEditMode(
      [
        {
          'id': 'canvas-1',
          'block_type': 'canvas',
          'block_data': {
            'elements': [
              {'id': 'text-1', 'type': 'text', 'text': 'Existing'},
            ],
          },
        },
      ],
      const {},
    );
    provider.selectBlock('canvas-1');

    expect(provider.addCanvasElementToSelectedCanvas('image'), isTrue);

    final data = Map<String, dynamic>.from(
      provider.blocks.single['block_data'] as Map,
    );
    final elements = (data['elements'] as List).cast<Map>();
    expect(elements, hasLength(2));
    expect(elements.last['type'], 'image');
    expect(
      provider.canvasElementSelection('canvas-1'),
      elements.last['id'],
    );
    expect(data.containsKey('activeElementId'), isFalse);
    expect(provider.hasUnsavedChanges, isTrue);
  });

  test('Canvas click-add works inside the selected composed carousel slide',
      () {
    final provider = WebsiteEditModeProvider();
    provider.enterEditMode(
      [
        {
          'id': 'carousel-1',
          'block_type': 'carousel',
          'block_data': {
            'slides': [
              {
                'title': 'One',
                'useComposition': true,
                'elements': [
                  {'id': 'one', 'type': 'text', 'text': 'One'},
                ],
              },
              {
                'title': 'Two',
                'useComposition': true,
                'elements': [
                  {'id': 'two', 'type': 'text', 'text': 'Two'},
                ],
              },
            ],
          },
        },
      ],
      const {},
    );
    provider.selectCarouselSlide('carousel-1', 1, 2);

    expect(provider.addCanvasElementToSelectedCanvas('image'), isTrue);

    final data = Map<String, dynamic>.from(
      provider.blocks.single['block_data'] as Map,
    );
    final slides = (data['slides'] as List).cast<Map>();
    final firstElements = (slides.first['elements'] as List).cast<Map>();
    final secondElements = (slides.last['elements'] as List).cast<Map>();
    expect(firstElements, hasLength(1));
    expect(secondElements, hasLength(2));
    expect(secondElements.last['type'], 'image');
    expect(
      provider.canvasElementSelection('carousel-1', slideIndex: 1),
      secondElements.last['id'],
    );
    expect(slides.last.containsKey('activeElementId'), isFalse);
  });

  test('registered blocks are created from the canonical registry defaults',
      () {
    for (final type in WebsiteBlockType.values) {
      final provider = WebsiteEditModeProvider();
      provider.enterEditMode(const [], const {});

      provider.addBlock(type.name);

      final data = Map<String, dynamic>.from(
        provider.blocks.single['block_data'] as Map,
      );
      expect(
        data,
        equals(WebsiteBlockRegistry.definitionFor(type).defaultData),
        reason: '${type.name} must not use provider-local defaults',
      );
    }
  });

  test('product media keeps the catalog item visible and de-duplicates images',
      () {
    final products = WebsiteProductMediaItem.fromRows([
      {
        'id': 'product-1',
        'name': 'Cámara Maxxis 29',
        'sku': 'MAX-29',
        'brand': 'Maxxis',
        'category_name': 'Cámaras',
        'stock_quantity': 7,
        'is_active': true,
        'is_published': true,
        'website_image_url': 'https://cdn.example.com/maxxis-main.png',
        'image_url': 'https://cdn.example.com/inventory-main.png',
        'website_image_urls': [
          'https://cdn.example.com/maxxis-main.png',
          'https://cdn.example.com/maxxis-side.png',
        ],
      },
      {
        'id': 'product-2',
        'name': 'Producto sin foto',
        'sku': 'NO-PHOTO',
        'inventory_qty': 0,
      },
    ]);

    expect(products, hasLength(2));
    expect(products.first.imageUrls, [
      'https://cdn.example.com/maxxis-main.png',
      'https://cdn.example.com/maxxis-side.png',
    ]);
    expect(products.last.imageUrls, isEmpty);

    final linked = products.first.assetFor(
      products.first.imageUrls.last,
      linkProduct: true,
    );
    expect(linked.productId, 'product-1');
    expect(linked.linksProduct, isTrue);
    expect(linked.productImageIndex, 1);
    expect(linked.comesFromProduct, isTrue);
  });
}
