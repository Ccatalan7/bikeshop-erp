part of '../public_store_layout.dart';

/// The pieces of the editor's command bar.
///
/// Three zones over the three columns under it (owner, 2026-12-10:
/// «ordénala… y sobre todo distribúyela mejor, que está centrada en un lugar
/// súper random»): where one is, on the left; the device, over the middle of
/// the canvas; what is done with the page, on the right. The zones are placed
/// by [_EditorBarZones], never by flexible gaps: the old row shared its free
/// space between a `Spacer` and the page's name, and the half the name did
/// not use stayed empty at its end.
enum _EditorBarZone { place, device, actions }

/// Lays the bar's zones out: the actions at the right edge, the device over
/// [canvasCenter] (in the bar's own coordinates) while nothing is in its
/// way, the place from the left edge with what is left.
class _EditorBarZones extends MultiChildLayoutDelegate {
  _EditorBarZones({required this.canvasCenter});

  final double canvasCenter;

  static const double gap = 16;

  @override
  void performLayout(Size size) {
    final actions = layoutChild(
      _EditorBarZone.actions,
      BoxConstraints.loose(size),
    );
    var device = Size.zero;
    if (hasChild(_EditorBarZone.device)) {
      device = layoutChild(
        _EditorBarZone.device,
        BoxConstraints.loose(
          Size(math.max(0, size.width - actions.width - gap), size.height),
        ),
      );
    }
    final taken =
        actions.width + gap + (device.width > 0 ? device.width + gap : 0);
    final place = layoutChild(
      _EditorBarZone.place,
      BoxConstraints.loose(
        Size(math.max(0, size.width - taken), size.height),
      ),
    );

    double middle(Size child) => (size.height - child.height) / 2;
    positionChild(_EditorBarZone.place, Offset(0, middle(place)));
    positionChild(
      _EditorBarZone.actions,
      Offset(size.width - actions.width, middle(actions)),
    );
    if (hasChild(_EditorBarZone.device)) {
      final first = place.width + gap;
      final last = size.width - actions.width - gap - device.width;
      positionChild(
        _EditorBarZone.device,
        Offset(
          math.max(first, math.min(last, canvasCenter - device.width / 2)),
          middle(device),
        ),
      );
    }
  }

  @override
  bool shouldRelayout(_EditorBarZones oldDelegate) =>
      canvasCenter != oldDelegate.canvasCenter;
}

/// One button of the bar: an icon, a word or both, quiet until it is pointed
/// at; [primary] fills it with the accent — one at a time in the bar.
class _EditorBarButton extends StatelessWidget {
  const _EditorBarButton({
    required this.buttonKey,
    required this.tooltip,
    required this.onPressed,
    this.icon,
    this.label,
    this.trailing,
    this.primary = false,
    this.strong = false,
    this.busy = false,
    this.minWidth = 0,
    this.disabledReason,
  });

  final Key buttonKey;

  /// What it does, for the pointer and for a screen reader when it has no
  /// word of its own.
  final String tooltip;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? label;
  final IconData? trailing;
  final bool primary;

  /// A name rather than a command: written in the main ink.
  final bool strong;
  final bool busy;
  final double minWidth;
  final String? disabledReason;

  static const double height = 32;
  static const double radius = 8;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onPressed != null;
    final quietInk = strong ? scheme.onSurface : scheme.onSurfaceVariant;
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(
        Size(label == null ? height : minWidth, height),
      ),
      maximumSize: const WidgetStatePropertyAll(Size(double.infinity, height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.only(
          left: label == null ? 0 : (icon == null ? 12 : 10),
          right: label == null ? 0 : (trailing == null ? 12 : 6),
        ),
      ),
      tapTargetSize: theme.materialTapTargetSize,
      visualDensity: VisualDensity.standard,
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      textStyle: WidgetStatePropertyAll(
        theme.textTheme.labelLarge?.copyWith(
          fontSize: 13,
          height: 1.2,
          letterSpacing: 0,
          fontWeight: primary || strong ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (primary) {
          return states.contains(WidgetState.disabled)
              ? scheme.onSurfaceVariant
              : scheme.onPrimary;
        }
        if (states.contains(WidgetState.disabled)) {
          return scheme.onSurfaceVariant.withValues(alpha: 0.4);
        }
        return states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)
            ? scheme.onSurface
            : quietInk;
      }),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (primary) {
          return states.contains(WidgetState.disabled)
              ? Colors.transparent
              : scheme.primary;
        }
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.pressed)) {
          return scheme.surfaceContainerHighest;
        }
        return states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)
            ? scheme.surfaceContainerHigh
            : Colors.transparent;
      }),
      overlayColor: WidgetStatePropertyAll(
        primary ? scheme.onPrimary.withValues(alpha: 0.1) : Colors.transparent,
      ),
      elevation: const WidgetStatePropertyAll(0),
    );
    return Tooltip(
      message: enabled ? tooltip : (disabledReason ?? tooltip),
      child: TextButton(
        key: buttonKey,
        onPressed: busy ? null : onPressed,
        style: style,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: scheme.onSurfaceVariant,
                ),
              )
            else if (icon != null)
              Icon(
                icon,
                size: 18,
                semanticLabel: label == null ? tooltip : null,
              ),
            if (label case final label?) ...[
              if (busy || icon != null) const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: 2),
              Icon(trailing, size: 18, color: scheme.onSurfaceVariant),
            ],
          ],
        ),
      ),
    );
  }
}

/// One of a few choices the bar shows at once: the device, or whom a change
/// reaches. A well with the chosen one raised.
class _EditorBarSegments<T> extends StatelessWidget {
  const _EditorBarSegments({
    super.key,
    required this.groupLabel,
    required this.value,
    required this.options,
    required this.onChanged,
    this.iconsOnly = false,
  });

  final String groupLabel;
  final T value;
  final List<({T value, String label, IconData? icon})> options;
  final ValueChanged<T> onChanged;

  /// Where the words do not fit: the icons, named by their tooltips.
  final bool iconsOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: groupLabel,
      child: Container(
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final option in options)
              Builder(
                builder: (context) {
                  final selected = option.value == value;
                  final ink =
                      selected ? scheme.onSurface : scheme.onSurfaceVariant;
                  final segment = Semantics(
                    button: true,
                    inMutuallyExclusiveGroup: true,
                    selected: selected,
                    label: option.label,
                    excludeSemantics: true,
                    onTap: selected ? null : () => onChanged(option.value),
                    child: Material(
                      color: selected
                          ? scheme.surfaceContainerHighest
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(7),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: selected ? null : () => onChanged(option.value),
                        mouseCursor: selected
                            ? SystemMouseCursors.basic
                            : SystemMouseCursors.click,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: iconsOnly ? 9 : 11,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (option.icon != null)
                                Icon(option.icon, size: 16, color: ink),
                              if (option.icon != null && !iconsOnly)
                                const SizedBox(width: 6),
                              if (!iconsOnly || option.icon == null)
                                Text(
                                  option.label,
                                  maxLines: 1,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontSize: 12.5,
                                    height: 1.2,
                                    letterSpacing: 0,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: ink,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                  return iconsOnly && option.icon != null
                      ? Tooltip(
                          message: option.label,
                          excludeFromSemantics: true,
                          child: segment,
                        )
                      : segment;
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// One line of a menu of the bar: a place of the editor, or something it
/// does.
class _EditorBarMenuItem extends StatelessWidget {
  const _EditorBarMenuItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.destructive = false,
    this.itemKey,
  });

  final IconData icon;
  final String label;

  /// `null`: there is nothing to do now.
  final VoidCallback? onPressed;
  final bool selected;
  final bool destructive;
  final Key? itemKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onPressed != null;
    final ink = !enabled
        ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
        : destructive
            ? scheme.error
            : scheme.onSurface;
    return Semantics(
      selected: selected,
      child: MenuItemButton(
        key: itemKey,
        onPressed: onPressed,
        leadingIcon: Icon(
          icon,
          size: 18,
          color: destructive || !enabled ? ink : scheme.onSurfaceVariant,
        ),
        trailingIcon: selected
            ? Icon(Icons.check_rounded, size: 18, color: scheme.primary)
            : null,
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(212, 40)),
          foregroundColor: WidgetStatePropertyAll(ink),
          textStyle: WidgetStatePropertyAll(
            theme.textTheme.labelLarge?.copyWith(
              fontSize: 13,
              letterSpacing: 0,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
        child: Text(label),
      ),
    );
  }
}
