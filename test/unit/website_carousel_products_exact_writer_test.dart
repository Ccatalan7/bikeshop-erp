import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final carousel = File(
    'lib/modules/website/widgets/editor_panel/carousel_controls.dart',
  ).readAsStringSync();
  final products = File(
    'lib/modules/website/widgets/editor_panel/products_controls.dart',
  ).readAsStringSync();
  final canvas = File(
    'lib/modules/website/widgets/editor_panel/canvas_controls.dart',
  ).readAsStringSync();

  test('custom inspectors contain no legacy productive block-data writer', () {
    for (final source in <String>[carousel, products]) {
      expect(source, isNot(contains('.updateBlockData(')));
      expect(source, isNot(contains('.updateBlockDataMultiple(')));
      expect(source, contains('captureInlineMutationLease'));
      expect(source, contains('commitInlineMutation'));
    }
  });

  test('the sliders of a block are written as they go, by one owner', () {
    final fields = File(
      'lib/modules/website/widgets/editor_panel/shared_field_widgets.dart',
    ).readAsStringSync();
    final sliderStart = fields.indexOf('class _NumberSlider');
    expect(sliderStart, greaterThanOrEqualTo(0));
    final slider = fields.substring(sliderStart);
    expect(products, contains('_NumberSlider('));

    expect(slider, contains('WebsiteTransactionalSlider('));
    expect(slider, contains('asyncBinding: binding'));
    expect(slider, isNot(contains('updateBlockData')));
  });

  test('Products picker captures authority before await and never recaptures',
      () {
    final buildCapture = products.indexOf(
      'final pickerLease = _captureSharedLease(selectionProperties);',
    );
    final openCallback = products.indexOf(
      'onOpenPicker: () => _showProductPicker(',
    );
    final methodStart = products.indexOf('Future<void> _showProductPicker(');
    final awaitDialog = products.indexOf('await pickProducts(', methodStart);
    final commit = products.indexOf(
      'widget.provider.commitInlineMutation(',
      awaitDialog,
    );
    final methodEnd = products.indexOf(
      '// Shared by the Products inspector',
      methodStart,
    );

    expect(buildCapture, greaterThanOrEqualTo(0));
    expect(openCallback, greaterThan(buildCapture));
    expect(awaitDialog, greaterThan(methodStart));
    expect(commit, greaterThan(awaitDialog));
    final completion = products.substring(awaitDialog, methodEnd);
    expect(completion, isNot(contains('_captureSharedLease(')));
  });

  test('Products mirrors and action companions are declared atomically', () {
    expect(
      products,
      contains('WebsiteProductsBlockContract.legacySelectedProductsKey'),
    );
    for (final key in <String>[
      "_sharedProperty('viewAllText')",
      "_sharedProperty('viewAllLink')",
      "_sharedProperty('actionVariant')",
      "_sharedProperty('actions')",
    ]) {
      expect(products, contains(key));
    }
  });

  test('Products and Canvas read the catalog through one exact owner', () {
    for (final source in <String>[products, canvas]) {
      expect(source, contains('with _ChoosesProducts<'));
      // Neither reads it on its own: the owner asks for the tenant and for
      // the document in hand.
      expect(source, isNot(contains(".from('products')")));
    }
    final reads = File(
      'lib/modules/website/widgets/editor_panel/chosen_products.dart',
    ).readAsStringSync();
    expect(reads, contains('productsBinding.readOwnerIdentity'));
    expect(reads, contains('websiteRemoteAuthorityResolver('));
    expect(reads, contains('tenantId: authority.tenantId'));
    expect(reads, contains('guard: authority.claimForWrite()'));

    final catalog = File(
      'lib/modules/website/services/website_editor_catalog.dart',
    ).readAsStringSync();
    expect(
      ".eq('tenant_id', tenantId)".allMatches(catalog),
      hasLength(".from('".allMatches(catalog).length),
      reason: 'every read of the catalog is of one shop',
    );
    expect(catalog, isNot(contains('.limit(2000)')));

    final canvasSelectors = canvas.substring(
      canvas.indexOf('class _CanvasProductSelector'),
    );
    expect(canvasSelectors, isNot(contains('_resolveTenantId')));
    expect(
      products,
      contains("_asyncFieldBinding('root.productsCatalogRead')"),
    );
  });

  test('Carousel root commands are exact and duration owns its companion', () {
    final rootStart = carousel.indexOf(
      'final autoPlayProperties = <WebsiteInlineManipulationProperty>[',
    );
    expect(rootStart, greaterThanOrEqualTo(0));
    // The rest of the file: the list of slides and the carousel's own groups.
    final root = carousel.substring(rootStart);

    expect(root, contains('_sharedRootBinding('));
    expect(root, contains('_NumberSlider('));
    expect(
        root, contains("companionKeys: const <String>['transitionDuration']"));
    expect(root, contains("'animationDurationMs': value.toInt()"));
    expect(root, isNot(contains('_EditorSlider(')));
  });

  test('Carousel upload captures exact slide intent before every await', () {
    final methodStart = carousel.indexOf('Future<void> _uploadSlideVideoFile(');
    final capture = carousel.indexOf(
      'captureRepeaterMutationLease(target)',
      methodStart,
    );
    final slideRef =
        carousel.indexOf('_slideRef(slide, slideIndex)', methodStart);
    final firstAwait = carousel.indexOf(
      'await FilePicker.platform.pickFiles',
      methodStart,
    );
    final commit = carousel.indexOf(
      'commitRepeaterMutation(',
      firstAwait,
    );
    expect(methodStart, greaterThanOrEqualTo(0));
    expect(capture, greaterThan(methodStart));
    expect(slideRef, greaterThan(capture));
    expect(firstAwait, greaterThan(slideRef));
    expect(commit, greaterThan(firstAwait));
  });
}
