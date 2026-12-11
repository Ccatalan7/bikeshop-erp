import 'package:flutter/material.dart';

/// On a wide window a notice (a [SnackBar]) is a compact bar at its foot:
/// across the whole window, as Material draws a floating one, two words were
/// a strip of 1.900 px with its button at the other end. On a phone it keeps
/// the whole width.
///
/// It goes once, around the app's navigator.
class NoticeWidthScope extends StatefulWidget {
  const NoticeWidthScope({super.key, required this.child});

  final Widget child;

  static const double width = 440;

  /// From this width on there is room for it to be narrower.
  static const double from = 720;

  @override
  State<NoticeWidthScope> createState() => _NoticeWidthScopeState();
}

class _NoticeWidthScopeState extends State<NoticeWidthScope> {
  ThemeData? _of;
  ThemeData? _wide;

  /// The same [theme] with that width: one per theme, so resizing the window
  /// makes none.
  ThemeData _resolve(ThemeData theme) {
    if (identical(theme, _of)) return _wide!;
    _of = theme;
    return _wide = theme.copyWith(
      snackBarTheme: theme.snackBarTheme.copyWith(
        width: NoticeWidthScope.width,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= NoticeWidthScope.from;
    return Theme(data: wide ? _resolve(theme) : theme, child: widget.child);
  }
}
