import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/website/services/website_background_removal_processor.dart';
import 'package:vinabike_erp/shared/utils/readable_image_bytes.dart';

import '../support/fading_webp.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the transparency of a WebP is read as the screen shows it', () async {
    expect(
      worstOfFading(img.decodeImage(fadingWebp)!),
      greaterThan(200),
      reason: 'the day the package reads it right, this reader can go',
    );
    final readable = img.decodeImage(await readableImageBytes(fadingWebp))!;
    expect((readable.width, readable.height), (40, 40));
    expect(worstOfFading(readable), lessThanOrEqualTo(14));
  });

  test('any other photo comes back as it was', () async {
    final photo = img.Image(width: 20, height: 10);
    for (final bytes in <Uint8List>[
      img.encodeJpg(photo),
      img.encodePng(photo),
      Uint8List.fromList(utf8.encode('no es una imagen')),
      Uint8List(3),
      // Says it is a WebP and is cut: whoever reads it next reports it.
      Uint8List.sublistView(fadingWebp, 0, 40),
    ]) {
      expect(await readableImageBytes(bytes), same(bytes));
    }
  });

  test('whoever opens a photo in the app asks for it readable first', () {
    const exempt = {
      // It compares colors, and those are read right.
      'lib/modules/inventory/services/product_image_fingerprint_service.dart',
      // A courier's receipt: a camera photo has nothing transparent.
      'lib/modules/website/services/online_order_shipment_service.dart',
      // Its service asks, before `compute`.
      'lib/modules/website/services/website_background_removal_processor_io.dart',
    };
    final without = [
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart')))
        if (file.readAsStringSync() case final source
            when source.contains('img.decodeImage(') &&
                !source.contains('readableImageBytes('))
          file.path,
    ]..removeWhere(exempt.contains);
    expect(without, isEmpty, reason: 'see readable_image_bytes.dart');
  });

  test('taking the background out keeps the photo that has none', () async {
    final result = WebsiteBackgroundRemovalProcessor.process(
      await readableImageBytes(fadingWebp),
    );
    expect(result.alreadyTransparent, isTrue);
    expect(worstOfFading(img.decodeImage(result.pngBytes)!),
        lessThanOrEqualTo(14));
  });
}
