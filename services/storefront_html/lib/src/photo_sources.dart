import 'dart:math' as math;

import 'package:vinabike_public_core/public_store/models/public_image_thumbnail.dart';

/// A place a photo of the site is drawn in, on windows up to [upTo] pixels
/// wide (the last place has no limit): [width] pixels or a [share] of the
/// window, and as tall as [height] pixels or the share [tall] of the
/// window's width, when it has a height of its own.
class PhotoPlace {
  const PhotoPlace.pixels(double this.width, {this.height, this.upTo})
    : share = null,
      tall = null;

  const PhotoPlace.window(
    double this.share, {
    this.height,
    this.tall,
    this.upTo,
  }) : width = null;

  final double? upTo;
  final double? width;
  final double? share;
  final double? height;
  final double? tall;
}

/// What an `<img>` of [url] takes to bring the copy its [places] need
/// instead of the whole photo (`srcset`, `sizes`), or nothing while there
/// are none ([copies], `StorefrontShell.photoCopies`): its `src` stays the
/// photo itself.
///
/// The photo covers its place, so a wide one in a tall place is drawn wider
/// than it; with [contain] it fits inside. [deferred] names the candidates
/// in `data-srcset`, for a photo a script brings when it is about to show.
Map<String, String> photoSources(
  Map<String, PublicImageThumbnail> copies,
  String url,
  List<PhotoPlace> places, {
  bool contain = false,
  bool deferred = false,
}) {
  final photo = copies[url];
  if (photo == null) return const {};
  return {
    deferred ? 'data-srcset' : 'srcset': photo.srcset,
    'sizes': photoSizes(
      places,
      shape: photo.sourceWidth / photo.sourceHeight,
      contain: contain,
    ),
  };
}

/// How wide a photo of [shape] (its width over its height) is drawn in
/// [places], as an `<img>`'s `sizes` says it.
String photoSizes(
  List<PhotoPlace> places, {
  required double shape,
  bool contain = false,
}) {
  final sizes = <String>[];
  for (final place in places) {
    final limit = place.upTo == null
        ? null
        : '(max-width: ${_number(place.upTo!)}px)';
    void say(String size, [String? when]) =>
        sizes.add([?_both(when, limit), size].join(' '));
    double drawn(double width, double tallest) =>
        contain ? math.min(width, tallest) : math.max(width, tallest);

    final share = place.share;
    if (share == null) {
      final height = place.height;
      say(
        _pixels(
          height == null ? place.width! : drawn(place.width!, height * shape),
        ),
      );
      continue;
    }
    if (place.tall case final tall?) {
      say(_window(drawn(share, tall * shape)));
      continue;
    }
    final height = place.height;
    if (height == null) {
      say(_window(share));
      continue;
    }
    // The window where the photo is as wide by its height as by the
    // window's share: past it one rules, before it the other.
    final byHeight = height * shape;
    final meet = byHeight / share;
    final wider = place.upTo == null || meet < place.upTo!;
    if (contain) {
      if (!wider) {
        say(_window(share));
      } else {
        sizes.add('(max-width: ${meet.floor()}px) ${_window(share)}');
        say(_pixels(byHeight));
      }
    } else {
      if (wider) say(_window(share), '(min-width: ${meet.ceil()}px)');
      say(_pixels(byHeight));
    }
  }
  return sizes.join(', ');
}

String? _both(String? one, String? other) {
  final all = [?one, ?other];
  return all.isEmpty ? null : all.join(' and ');
}

String _pixels(double value) => '${value.ceil()}px';
String _window(double share) => '${_number((share * 1000).ceil() / 10)}vw';
String _number(double value) => value == value.roundToDouble()
    ? value.round().toString()
    : value.toString();
