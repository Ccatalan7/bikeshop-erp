import 'package:flutter/widgets.dart';

/// How much of a block's top the published header covers when it floats
/// over the page: its height over the page's first block, zero for every
/// other (`WebsiteHeaderOverlayGeometry.documentInset`, set by the page's
/// composition). A block that sets its words at its top — a hero «Arriba»,
/// 2026-12-10 — clears it, as the store does with `--top-h`.
class WebsiteBlockHeaderInset extends InheritedWidget {
  const WebsiteBlockHeaderInset({
    super.key,
    required this.inset,
    required super.child,
  });

  final double inset;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<WebsiteBlockHeaderInset>()
          ?.inset ??
      0;

  @override
  bool updateShouldNotify(WebsiteBlockHeaderInset oldWidget) =>
      oldWidget.inset != inset;
}
