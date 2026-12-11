import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';

import 'photo_sources.dart';

/// A product photo as its page draws it.
///
/// Every published photo is one optimized JPG of ~1,200 px
/// (`image_url_optimized`, written by the ERP's image pipeline). Until
/// 2026-12-10 the page brought it whole wherever it showed: 137 KB for the
/// main photo of a phone, and again for the 56 px one of the question.
class ProductImage {
  const ProductImage(this.src, {this.srcset, this.sizes, String? small})
    : small = small ?? src;

  /// The photo, with the copies and the size the gallery shows it at
  /// (`public_image_thumbnails`), once the job has made them.
  final String src;
  final String? srcset;
  final String? sizes;

  /// Where it shows as small as a stamp.
  final String small;
}

/// How the gallery shows a photo: whole, inside 88 % of its stage
/// (`.stage`), which is the window's width on a phone and around 60 % of
/// it on a wider screen.
const _stage = [
  PhotoPlace.window(0.88, tall: 0.72, upTo: 767),
  PhotoPlace.window(0.5, height: 420, upTo: 1099),
  PhotoPlace.window(0.55, height: 669),
];

/// The gallery of a product page: the projection's photos, in order, with
/// what [copies] there are of each.
List<ProductImage> productPhotos(
  List<String> imageUrls, {
  Map<String, PublicImageThumbnail> copies = const {},
}) => [
  for (final url in imageUrls)
    if (copies[url] case final photo? when photo.variants.isNotEmpty)
      ProductImage(
        url,
        srcset: photo.srcset,
        sizes: photoSizes(
          _stage,
          shape: photo.sourceWidth / photo.sourceHeight,
          contain: true,
        ),
        small: photo.smallestUrl,
      )
    else
      ProductImage(url),
];
