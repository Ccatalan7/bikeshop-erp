import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A red square of 40 × 40 that goes from transparent to solid, corner to
/// corner: `cwebp -alpha_q 50`. `package:image` reads four of every five
/// points wrong (4.5.4 and 4.13.1), without saying so.
final Uint8List fadingWebp = base64Decode(
  'UklGRs4AAABXRUJQVlA4WAoAAAAQAAAAJwAAJwAAQUxQSHAAAAARX0CQbRu6xLZH'
  'RCz1mdzAILJtET8CEYhABCIQgQhEIAIRiEDBE+GeiP63oKTWpk16HUadk5Sq1jbp'
  'eh11mpMFXdEVFRUVFd3QHd3RoEGDBj3QEz1RUVFR0Qu90RsNGjRo0Ad90RcVFRUV'
  '/dAf/dEAVlA4IDgAAABwAwCdASooACgAP3G41WM0ryqmI4gCkC4JZwAW30DmoSFU'
  'rAAA/t+APoPi5f/6iewjvvmAAAAAAA==',
);

/// How far [photo] is from what [fadingWebp] shows, in its worst point
/// (0–255). Saved with 12 levels, it is 12 already.
int worstOfFading(img.Image photo) {
  var worst = 0;
  for (final pixel in photo) {
    final right = 255 * (pixel.x + pixel.y) / (2 * photo.width);
    final wrong = (pixel.a - right).abs().round();
    if (wrong > worst) worst = wrong;
  }
  return worst;
}
