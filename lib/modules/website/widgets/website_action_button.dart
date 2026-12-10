import 'package:flutter/material.dart';

import '../../../public_store/widgets/public_link_semantics.dart';
import '../models/website_action.dart';

typedef WebsiteActionLabelPresenter = Widget Function(
  BuildContext context,
  WebsiteActionValue action,
  TextStyle? textStyle,
);

/// Canonical storefront renderer for every navigational website action.
///
/// It intentionally sets only semantic colors. Shape, padding, minimum size,
/// and typography come from [WebsiteThemeBuilder]'s global button themes.
class WebsiteActionButton extends StatelessWidget {
  const WebsiteActionButton({
    super.key,
    required this.action,
    required this.onPressed,
    this.backgroundColor,
    this.foregroundColor,
    this.outlineColor,
    this.textStyle,
    this.style,
    this.labelPresenter,
    this.uppercase = false,
    this.expand = false,
  });

  final WebsiteActionValue action;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? outlineColor;
  final TextStyle? textStyle;
  final ButtonStyle? style;
  final WebsiteActionLabelPresenter? labelPresenter;
  final bool uppercase;
  final bool expand;

  /// The theme's padding and least size for a button of its own [size]
  /// (`WebsiteThemeBuilder`'s three, as the store's `.w-btn.sz-*`);
  /// `null` keeps the theme's.
  static ButtonStyle? sizeStyle(WebsiteActionSize? size) {
    final (padding, minimum) = switch (size) {
      null => (null, null),
      WebsiteActionSize.small => (
          const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          const Size(56, 36),
        ),
      WebsiteActionSize.medium => (
          const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          const Size(64, 44),
        ),
      WebsiteActionSize.large => (
          const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          const Size(80, 52),
        ),
    };
    if (padding == null || minimum == null) return null;
    return ButtonStyle(
      padding: WidgetStatePropertyAll(padding),
      minimumSize: WidgetStatePropertyAll(minimum),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = uppercase ? action.label.toUpperCase() : action.label;
    // Its own size first, then what the block sets for every button of it.
    final sized = sizeStyle(action.size)?.merge(style) ?? style;
    final presentedAction = uppercase ? action.copyWith(label: label) : action;
    final child = labelPresenter?.call(
          context,
          presentedAction,
          textStyle,
        ) ??
        Text(label, style: textStyle);
    // A site button without [onPressed] is the editor's inert copy (an
    // ineligible destination hides the button instead): it keeps the colors
    // its block gives it, so the canvas shows the button the visitor gets
    // rather than Material's grey disabled one (white on a dark banner had
    // read as dark on dark until 2026-10-07).
    final button = switch (action.variant) {
      WebsiteActionVariant.outline => OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: foregroundColor,
            disabledForegroundColor: foregroundColor,
            side:
                outlineColor == null ? null : BorderSide(color: outlineColor!),
          ).merge(sized),
          child: child,
        ),
      WebsiteActionVariant.text => TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: foregroundColor,
            disabledForegroundColor: foregroundColor,
          ).merge(sized),
          child: child,
        ),
      WebsiteActionVariant.filled => ElevatedButton(
          onPressed: onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: backgroundColor,
            foregroundColor: foregroundColor,
            disabledBackgroundColor: backgroundColor,
            disabledForegroundColor: foregroundColor,
          ).merge(sized),
          child: child,
        ),
    };
    final linked = PublicLinkSemantics(
      href: action.href,
      enabled: onPressed != null,
      child: button,
    );
    return expand ? SizedBox(width: double.infinity, child: linked) : linked;
  }
}
