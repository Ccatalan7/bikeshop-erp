import 'package:flutter/material.dart';

import '../../../shared/utils/responsive_breakpoints.dart';
import '../../../shared/widgets/form_draft_scope.dart';
import '../../../shared/widgets/vb_anchored_popover.dart';
import '../config/bike_colors.dart';

/// El color de una bici donde se muestre: sus círculos y su nombre.
class BikeColorLabel extends StatelessWidget {
  const BikeColorLabel(this.text, {super.key, this.style, this.dot = 18});

  final String? text;
  final TextStyle? style;
  final double dot;

  @override
  Widget build(BuildContext context) {
    final label = bikeColorLabel(text);
    if (label == null) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _Dots(BikeColors.read(text).all, size: dot),
      Flexible(
        child: Text(label,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      ),
    ]);
  }
}

class _Dots extends StatelessWidget {
  const _Dots(this.colors, {this.size = 18});
  final List<BikeColor> colors;
  final double size;

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (final color in colors)
          Padding(
            padding: EdgeInsets.only(right: color == colors.last ? 8 : 4),
            child: _Dot(color, size: size),
          ),
      ]);
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, {required this.size, this.child});
  final BikeColor color;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.swatch,
          shape: BoxShape.circle,
          // Un blanco sobre blanco, o un negro sobre la noche, se ve por su borde.
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: child,
      );
}

/// Elige el color de una bici: uno o varios, el principal primero.
///
/// Lo que el taller escribió antes de que hubiera paleta se sigue viendo entero
/// («Negro con letras verdes»), con sus círculos, hasta que alguien elija otro.
class BikeColorField extends StatefulWidget {
  const BikeColorField({
    super.key,
    required this.value,
    required this.onChanged,
    this.decoration = const InputDecoration(border: OutlineInputBorder()),
    this.icon,
    this.style,
    this.enabled = true,
  });

  final String? value;
  final ValueChanged<String?> onChanged;
  final InputDecoration decoration;

  /// Adelante mientras no hay color; después van ahí sus círculos.
  final IconData? icon;
  final TextStyle? style;
  final bool enabled;

  @override
  State<BikeColorField> createState() => _BikeColorFieldState();
}

class _BikeColorFieldState extends State<BikeColorField> {
  bool _open = false, _focused = false;

  Future<void> _choose() async {
    setState(() => _open = true);
    Widget palette(BuildContext context, {bool touch = false}) => _Palette(
        value: widget.value, touch: touch, onChanged: widget.onChanged);
    if (MediaQuery.sizeOf(context).width < ResponsiveBreakpoints.desktopMin) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (context) => palette(context, touch: true),
      );
    } else {
      await showVbAnchoredPopover<void>(
        anchorContext: context,
        builder: (context) =>
            VbPopoverSurface(width: _Palette.wide, child: palette(context)),
      );
    }
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final label = bikeColorLabel(widget.value);
    final colors = BikeColors.read(widget.value).all;
    final icon = widget.icon;
    return FormDraftValue(
      label: 'Color',
      value: widget.value,
      editing: _open,
      onRestore: widget.onChanged,
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        expanded: _open,
        label: 'Color',
        value: label ?? 'Sin color',
        onTap: widget.enabled ? _choose : null,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: widget.enabled ? _choose : null,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: InputDecorator(
            decoration: widget.decoration.copyWith(
              enabled: widget.enabled,
              prefixIcon: colors.isNotEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: _Dots(colors))
                  : icon == null
                      ? null
                      : Icon(icon),
              prefixIconConstraints:
                  colors.isEmpty ? null : const BoxConstraints(minHeight: 38),
              suffixIcon: const Icon(Icons.arrow_drop_down),
              suffixIconConstraints:
                  const BoxConstraints(minWidth: 36, minHeight: 38),
            ),
            isEmpty: label == null,
            isFocused: _open || _focused,
            child: label == null
                ? null
                : Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        widget.style ?? Theme.of(context).textTheme.bodyLarge),
          ),
        ),
      ),
    );
  }
}

class _Palette extends StatefulWidget {
  const _Palette(
      {required this.value, required this.onChanged, required this.touch});
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool touch;

  static const _cell = 90.0, _side = 14.0;
  static const wide = _cell * 7 + _side * 2 + 2;

  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  late String? _text = widget.value;
  late List<BikeColor> _picked =
      BikeColors.read(widget.value).all.take(BikeColors.most).toList();

  void _pick(List<BikeColor> picked) {
    setState(() {
      _picked = picked;
      _text = picked.isEmpty ? null : BikeColors(picked).text;
    });
    widget.onChanged(_text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final columns = widget.touch ? 4 : 7;
    final first = _picked.firstOrNull ?? kBikeColors.first;
    return Padding(
      padding: EdgeInsets.fromLTRB(_Palette._side, widget.touch ? 0 : 12,
          _Palette._side, widget.touch ? 20 : 12),
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 8),
              child: Row(children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: bikeColorLabel(_text) == null
                        ? Text('Sin color',
                            style: theme.textTheme.titleMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant))
                        : BikeColorLabel(_text,
                            dot: 22,
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ),
                if (_picked.length > 1)
                  IconButton(
                    key: const ValueKey('bike-color-order'),
                    tooltip: 'Cambiar orden',
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () => _pick([..._picked.skip(1), _picked.first]),
                    icon: const Icon(Icons.swap_horiz_rounded),
                  ),
                const SizedBox(width: 4),
                FilledButton(
                  key: const ValueKey('bike-color-done'),
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(88, 48)),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Listo'),
                ),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: LayoutBuilder(
                  builder: (context, box) => Wrap(children: [
                    for (final color in kBikeColors)
                      SizedBox(
                        width: (box.maxWidth / columns).floorToDouble(),
                        child: _Swatch(
                          color,
                          picked: _picked.contains(color),
                          autofocus: color == first,
                          large: widget.touch,
                          onTap: _picked.contains(color)
                              ? () => _pick([
                                    for (final other in _picked)
                                      if (other != color) other
                                  ])
                              : _picked.length < BikeColors.most
                                  ? () => _pick([..._picked, color])
                                  : null,
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ]),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.color,
      {required this.picked,
      required this.autofocus,
      required this.large,
      required this.onTap});
  final BikeColor color;
  final bool picked, autofocus, large;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onColor =
        ThemeData.estimateBrightnessForColor(color.swatch) == Brightness.dark
            ? Colors.white
            : Colors.black;
    return Semantics(
      button: true,
      selected: picked,
      enabled: onTap != null,
      label: color.name,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('bike-color-${color.name}'),
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .35 : 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      width: 2.5,
                      color: picked ? scheme.primary : Colors.transparent),
                ),
                child: _Dot(color,
                    size: large ? 44 : 34,
                    child: picked
                        ? Icon(Icons.check_rounded,
                            size: large ? 26 : 20, color: onColor)
                        : null),
              ),
              const SizedBox(height: 3),
              Text(color.name,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: picked ? FontWeight.w700 : FontWeight.w500)),
            ]),
          ),
        ),
      ),
    );
  }
}
