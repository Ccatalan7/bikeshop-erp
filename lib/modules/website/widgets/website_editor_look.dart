import 'package:flutter/material.dart';

import '../../../shared/widgets/safe_layout_builder.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import 'website_editor_control_density.dart';
import 'website_editor_host_theme.dart';

/// How the editor's panel and its dialogs look: one owner for their labels,
/// their fields and their sliders, in the editor's theme
/// (`WebsiteEditorInspectorTheme`). A control that draws a label or a box of
/// its own takes it from here, so the editor reads as one instrument.
abstract final class WebsiteEditorLook {
  static const double radius = 8;

  /// The name of a window.
  static TextStyle title(BuildContext context) => TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      );

  static TextStyle label(BuildContext context) => TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      );

  static TextStyle value(BuildContext context) => TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 13,
      );

  static Color field(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface.withValues(alpha: .06);

  /// A field with words in it: its box shows its edge only while written.
  static InputDecoration input(BuildContext context, {String? hint}) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: color),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: Theme.of(context)
            .colorScheme
            .onSurfaceVariant
            .withValues(alpha: .6),
      ),
      filled: true,
      fillColor: field(context),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(websiteEditorAccent(context)),
    );
  }

  /// A field that looks for something.
  static InputDecoration search(BuildContext context, {String? hint}) =>
      input(context, hint: hint).copyWith(
        prefixIcon: Icon(
          Icons.search_rounded,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          size: 18,
        ),
      );

  /// A slider from edge to edge of its field: the accent once it holds a
  /// value of its own ([set]), plain while it is the design's.
  static SliderThemeData slider(BuildContext context, {bool set = true}) {
    final colors = Theme.of(context).colorScheme;
    final accent = websiteEditorAccent(context);
    return SliderTheme.of(context).copyWith(
      trackHeight: 3,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      activeTrackColor:
          set ? accent : colors.onSurfaceVariant.withValues(alpha: .6),
      inactiveTrackColor: colors.onSurface.withValues(alpha: .12),
      activeTickMarkColor: Colors.transparent,
      inactiveTickMarkColor: Colors.transparent,
      thumbColor: colors.onSurface,
      overlayColor: accent.withValues(alpha: .18),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 6,
        elevation: 0,
        pressedElevation: 0,
      ),
    );
  }
}

/// A row of a list of the editor: its sign, its name and, under the pointer
/// or while it is the one in hand, what can be done with it. Only the one in
/// hand has a ground: a list is not a pile of boxes.
class WebsiteEditorRow extends StatefulWidget {
  const WebsiteEditorRow({
    super.key,
    required this.title,
    this.leading,
    this.detail,
    this.detailStyle,
    this.detailKey,
    this.mark,
    this.selected = false,
    this.faded = false,
    this.receiving = false,
    this.actions = const <Widget>[],
    this.onTap,
  });

  final String title;
  final Widget? leading;

  /// A state of it, under its name (the dates of a slide).
  final String? detail;
  final TextStyle? detailStyle;
  final Key? detailKey;

  /// Always at its end.
  final Widget? mark;
  final bool selected;
  final bool faded;

  /// Something dragged would be dropped on it.
  final bool receiving;
  final List<Widget> actions;
  final VoidCallback? onTap;

  @override
  State<WebsiteEditorRow> createState() => _WebsiteEditorRowState();
}

class _WebsiteEditorRowState extends State<WebsiteEditorRow> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final touch = VbDensity.resolve(context).isTouch;
    final acting =
        widget.actions.isNotEmpty && (widget.selected || (!touch && _over));
    final name = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Opacity(
        opacity: widget.faded ? .55 : 1,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: widget.selected
                    ? colors.onSurface
                    : colors.onSurface.withValues(alpha: .86),
                fontSize: 13,
                height: 1.25,
                fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            if (widget.detail case final detail?)
              Text(
                detail,
                key: widget.detailKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                  height: 1.3,
                ).merge(widget.detailStyle),
              ),
          ],
        ),
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Semantics(
        selected: widget.selected,
        child: Material(
          color: widget.selected
              ? colors.onSurface.withValues(alpha: .08)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(WebsiteEditorLook.radius),
            side: widget.receiving
                ? BorderSide(color: websiteEditorAccent(context))
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: widget.onTap,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: touch ? 48 : 36),
                  child: Row(
                    children: [
                      widget.leading ?? const SizedBox(width: 10),
                      Expanded(child: name),
                      if (widget.mark case final mark?) ...[
                        const SizedBox(width: 6),
                        mark,
                      ],
                      if (acting && !touch) ...[
                        const SizedBox(width: 4),
                        ...widget.actions,
                      ],
                      SizedBox(width: acting && !touch ? 4 : 10),
                    ],
                  ),
                ),
              ),
              // Under a finger they need their own line.
              if (acting && touch)
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: widget.actions,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A choice of a list's that is on or off («Con stock»).
class WebsiteEditorChip extends StatelessWidget {
  const WebsiteEditorChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.semanticLabel,
  });

  final String label;
  final String? semanticLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = selected ? colors.onSurface : colors.onSurfaceVariant;
    return WebsiteEditorControlTarget(
      targetKey: ValueKey<String>('chip-$label'),
      semanticLabel: semanticLabel ?? label,
      selected: selected,
      minimumWidth: true,
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? colors.onSurface.withValues(alpha: .12)
              : WebsiteEditorLook.field(context),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 14, color: ink),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something that can be added: its sign and its name.
class WebsiteEditorTile extends StatelessWidget {
  const WebsiteEditorTile({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.targetKey,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Key? targetKey;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: WebsiteEditorLook.field(context),
        borderRadius: BorderRadius.circular(WebsiteEditorLook.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: targetKey,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: colors.onSurface, size: 20),
                const SizedBox(height: 8),
                SizedBox(
                  // Two lines for every name, so the tiles of a row are one.
                  height: 28,
                  child: Center(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: WebsiteEditorLook.value(context).copyWith(
                        fontSize: 11,
                        height: 1.2,
                        letterSpacing: -.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiles in rows of as many as fit at a width their names fit in.
class WebsiteEditorTiles extends StatelessWidget {
  const WebsiteEditorTiles({super.key, required this.children});

  final List<Widget> children;

  static const double _gap = 6;
  static const double _tile = 92;

  @override
  Widget build(BuildContext context) => ConstraintLayoutBuilder(
        builder: (context, constraints) {
          final columns = ((constraints.maxWidth + _gap) / (_tile + _gap))
              .floor()
              .clamp(2, 6);
          final width = (constraints.maxWidth - _gap * (columns - 1)) / columns;
          return Wrap(
            spacing: _gap,
            runSpacing: _gap,
            children: [
              for (final child in children)
                SizedBox(width: width.floorToDouble(), child: child),
            ],
          );
        },
      );
}
