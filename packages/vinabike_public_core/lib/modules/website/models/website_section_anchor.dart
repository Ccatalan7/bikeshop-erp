/// Where a link goes inside a page: each of its sections has a mark of its
/// own, made from the block's id, so it stays that section's wherever it is
/// moved and whatever its title says.
abstract final class WebsiteSectionAnchor {
  /// The start of the page: a browser knows it by itself.
  static const String top = 'top';

  /// The mark of the block with this id; `null` for one without it.
  static String? of(Object? blockId) {
    final id = (blockId?.toString() ?? '')
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]'), '');
    if (id.isEmpty) return null;
    return 's-${id.length > 10 ? id.substring(0, 10) : id}';
  }
}
