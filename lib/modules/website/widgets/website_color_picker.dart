import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/widgets/vb_anchored_popover.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../providers/website_edit_mode_provider.dart';
import 'text_formatting_toolbar.dart' show WebsiteTextTheme;
import 'website_color_panel.dart';
import 'website_media_picker.dart';

typedef WebsiteTransactionalSliderBuilder = Widget Function(
  BuildContext context,
  double draftValue,
  Widget slider,
);

/// One transactional owner for Website sliders.
///
/// A drag is one change: one step of the history, and none when the pointer
/// is cancelled. A field that can be written as it goes
/// ([WebsiteAsyncFieldBinding.beginContinuous]) is, so the page shows the
/// drag; any other is written once, where the thumb is let go.
class WebsiteTransactionalSlider extends StatefulWidget {
  const WebsiteTransactionalSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onCommit,
    required this.transactionIdentity,
    this.asyncBinding,
    this.divisions,
    this.onStart,
    this.onCancel,
    this.builder,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onCommit;
  final WebsiteAsyncFieldBinding? asyncBinding;
  final VoidCallback? onStart;
  final VoidCallback? onCancel;

  /// Exact provider/block/owner/property identity of this transaction.
  ///
  /// This is required even when value/range stay equal: a retained State must
  /// cancel A's draft when rebuilt for B and must never send it to B's commit.
  final Object transactionIdentity;
  final WebsiteTransactionalSliderBuilder? builder;

  @override
  State<WebsiteTransactionalSlider> createState() =>
      _WebsiteTransactionalSliderState();
}

class _WebsiteTransactionalSliderState
    extends State<WebsiteTransactionalSlider> {
  double? _draft;
  bool _active = false;
  WebsiteAsyncFieldArm? _arm;
  WebsiteAsyncFieldBinding? _openingBinding;

  /// The change in hand of a field that is written as it goes, what was
  /// last written of it and the next write: a drag gives sixty values a
  /// second, and the page shows a few of them.
  WebsiteContinuousFieldArm? _live;
  double? _written;
  Timer? _tick;
  static const _every = Duration(milliseconds: 60);

  double get _visibleValue => (_draft ?? widget.value).clamp(
        widget.min,
        widget.max,
      );

  @override
  void didUpdateWidget(covariant WebsiteTransactionalSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_active) return;
    final ownerChanged =
        oldWidget.transactionIdentity != widget.transactionIdentity ||
            oldWidget.min != widget.min ||
            oldWidget.max != widget.max ||
            oldWidget.divisions != widget.divisions ||
            // (Written as it goes, its value is the drag's own.)
            _live == null && oldWidget.value != widget.value;
    if (ownerChanged) {
      _active = false;
      _draft = null;
      _letGo(liveBinding: widget.asyncBinding);
      _rejectArm(liveBinding: widget.asyncBinding);
      oldWidget.onCancel?.call();
    }
  }

  @override
  void dispose() {
    final live = _live;
    _tick?.cancel();
    if (live != null) {
      (widget.asyncBinding ?? _openingBinding)?.finishContinuous?.call(live);
    }
    super.dispose();
  }

  void _start(double value) {
    final binding = widget.asyncBinding;
    final begin = binding?.beginContinuous;
    if (begin != null) {
      final live = begin(widget.value);
      if (live == null) {
        widget.onCancel?.call();
        return;
      }
      _live = live;
      _written = widget.value;
      _active = true;
      _draft = value;
      _openingBinding = binding;
      widget.onStart?.call();
      setState(() {});
      return;
    }
    final arm = binding?.capture();
    if (binding != null && arm == null) {
      widget.onCancel?.call();
      return;
    }
    _active = true;
    _draft = value;
    _arm = arm;
    _openingBinding = binding;
    widget.onStart?.call();
    setState(() {});
  }

  void _update(double value) {
    if (!_active) {
      _start(value);
      if (!_active) return;
    }
    setState(() => _draft = value);
    if (_live != null) _tick ??= Timer(_every, _write);
  }

  /// Writes what the thumb is at now.
  void _write() {
    _tick?.cancel();
    _tick = null;
    final live = _live;
    final value = _draft?.clamp(widget.min, widget.max).toDouble();
    if (live == null || value == null || value == _written) return;
    _written = value;
    final result = widget.asyncBinding?.updateContinuous?.call(
          live,
          value,
          () {
            widget.onCommit(value);
            return WebsiteInlineMutationResult.committed;
          },
        ) ??
        WebsiteInlineMutationResult.rejected;
    if (result.accepted) return;
    // It is no longer this drag's to write (it was undone, or another
    // control took the block): the thumb goes back to what there is.
    _active = false;
    _draft = null;
    _live = null;
    _openingBinding = null;
    if (mounted) setState(() {});
    widget.onCancel?.call();
  }

  /// Leaves the field as it was before the drag.
  void _letGo({required WebsiteAsyncFieldBinding? liveBinding}) {
    _tick?.cancel();
    _tick = null;
    final live = _live;
    if (live == null) return;
    final binding = liveBinding ?? _openingBinding;
    _live = null;
    _openingBinding = null;
    binding?.cancelContinuous?.call(live);
  }

  void _end(double value) {
    if (!_active) return;
    if (_live != null) {
      _draft = value;
      _write();
      final live = _live;
      if (live == null) return;
      _active = false;
      _live = null;
      _openingBinding = null;
      widget.asyncBinding?.finishContinuous?.call(live);
      // Until the field's own value comes back, where it was let go.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_active) setState(() => _draft = null);
      });
      setState(() {});
      return;
    }
    final committed = (_draft ?? value).clamp(widget.min, widget.max);
    final arm = _arm;
    final openingBinding = _openingBinding;
    _active = false;
    _draft = null;
    _arm = null;
    _openingBinding = null;
    setState(() {});
    if (committed == widget.value) {
      _consumeWithoutWrite(
        arm: arm,
        openingBinding: openingBinding,
        liveBinding: widget.asyncBinding,
      );
      widget.onCancel?.call();
      return;
    }
    if (arm != null) {
      final liveBinding = widget.asyncBinding;
      if (liveBinding == null) {
        openingBinding?.commit(
          arm,
          () => WebsiteInlineMutationResult.rejected,
        );
        widget.onCancel?.call();
        return;
      }
      final result = liveBinding.commit(arm, () {
        widget.onCommit(committed);
        return WebsiteInlineMutationResult.committed;
      });
      if (!result.accepted) widget.onCancel?.call();
      return;
    }
    if (widget.asyncBinding != null) {
      widget.onCancel?.call();
      return;
    }
    widget.onCommit(committed);
  }

  void _cancel() {
    if (!_active) return;
    _active = false;
    _draft = null;
    _letGo(liveBinding: widget.asyncBinding);
    _rejectArm(liveBinding: widget.asyncBinding);
    setState(() {});
    widget.onCancel?.call();
  }

  void _consumeWithoutWrite({
    required WebsiteAsyncFieldArm? arm,
    required WebsiteAsyncFieldBinding? openingBinding,
    required WebsiteAsyncFieldBinding? liveBinding,
  }) {
    if (arm == null) return;
    (liveBinding ?? openingBinding)?.commit(
      arm,
      () => WebsiteInlineMutationResult.unchanged,
    );
  }

  void _rejectArm({required WebsiteAsyncFieldBinding? liveBinding}) {
    final arm = _arm;
    final openingBinding = _openingBinding;
    _arm = null;
    _openingBinding = null;
    if (arm == null) return;
    (liveBinding ?? openingBinding)?.commit(
      arm,
      () => WebsiteInlineMutationResult.rejected,
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = _visibleValue;
    final slider = Listener(
      onPointerCancel: (_) => _cancel(),
      child: Slider(
        value: value,
        min: widget.min,
        max: widget.max,
        divisions: widget.divisions,
        onChangeStart: _start,
        onChanged: _update,
        onChangeEnd: _end,
      ),
    );
    return widget.builder?.call(context, value, slider) ?? slider;
  }
}

/// Canonical visual color control for the Website Builder.
///
/// The normal workflow is visual: preview, named color, palette, and opacity.
/// The serialized hexadecimal value remains available only inside the advanced
/// section of the picker for compatibility and precise interchange.
class WebsiteColorPickerField extends StatefulWidget {
  const WebsiteColorPickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.allowAlpha = true,
    this.allowTransparent = false,
    this.showInlineOpacity = true,
    this.showLabel = true,
    this.name,
    this.unsetLabel,
    this.unsetColor,
    this.helperText,
    this.palette = websiteEditorColorPalette,
    this.asyncBinding,
    this.transactionIdentity,
  }) : assert(
          !showInlineOpacity ||
              asyncBinding != null ||
              transactionIdentity != null,
          'Inline opacity needs an exact transactionIdentity.',
        );

  final String label;

  /// `false` where what holds it already says the label.
  final bool showLabel;

  /// The color's name, where it has one (the theme's «Marca»): what it looks
  /// like otherwise.
  final String? name;

  /// What it says while it has no color of its own (an empty [value]), and
  /// the color there is meanwhile, where it is known.
  final String? unsetLabel;
  final Color? unsetColor;
  final String value;
  final ValueChanged<String> onChanged;

  final bool allowAlpha;
  final bool allowTransparent;

  /// Whether how opaque it is has a slider of its own under the field.
  final bool showInlineOpacity;
  final String? helperText;
  final List<String> palette;

  /// What writes the color as it is chosen: all of it one step of the
  /// history, and none if it is left as it was.
  final WebsiteAsyncFieldBinding? asyncBinding;

  /// Whose color it is, where there is no [asyncBinding].
  final Object? transactionIdentity;

  @override
  State<WebsiteColorPickerField> createState() =>
      _WebsiteColorPickerFieldState();
}

const List<String> websiteEditorColorPalette = [
  '#FFFFFF',
  '#F7F7F5',
  '#E8E6DF',
  '#B9B8B2',
  '#5B625F',
  '#202725',
  '#08100D',
  '#000000',
  '#123F68',
  '#0F4C5C',
  '#2F6B4F',
  '#D96B3B',
  '#F0642F',
  '#D9A441',
  '#A33A32',
  '#66507A',
];

class _WebsiteColorPickerFieldState extends State<WebsiteColorPickerField> {
  static final LinkedHashSet<String> _recentColors = LinkedHashSet<String>();

  Color get _currentColor => parseWebsiteEditorColor(widget.value);

  /// It has no color of its own.
  bool get _unset => widget.unsetLabel != null && widget.value.trim().isEmpty;

  void _remember(Color color) {
    final serialized = serializeWebsiteEditorColor(
      color,
      includeAlpha: widget.allowAlpha,
    );
    _recentColors.remove(serialized);
    _recentColors.add(serialized);
    while (_recentColors.length > 8) {
      _recentColors.remove(_recentColors.first);
    }
  }

  void _commitOpacity(double opacity) {
    final next = _currentColor.withValues(alpha: opacity.clamp(0.0, 1.0));
    final code = _codeOf(next);
    if (code == widget.value) return;
    _remember(next);
    widget.onChanged(code);
  }

  /// The panel that is open.
  bool _open = false;
  ModalRoute<Object?>? _panel;

  /// The color in hand, what was last written of it and the next write: a
  /// drag gives sixty a second, and the page shows a few of them.
  WebsiteContinuousFieldArm? _live;
  WebsiteAsyncFieldBinding? _liveBinding;
  Color? _picked;
  String? _written;
  Timer? _tick;
  static const _every = Duration(milliseconds: 60);

  Object? get _identity =>
      widget.asyncBinding?.identity ?? widget.transactionIdentity;

  @override
  void didUpdateWidget(covariant WebsiteColorPickerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before =
        oldWidget.asyncBinding?.identity ?? oldWidget.transactionIdentity;
    if (before != _identity) _shut();
  }

  @override
  void dispose() {
    _shut();
    super.dispose();
  }

  /// The color is not this field's any more: what was written of it stays,
  /// and its panel goes.
  void _shut() {
    _letGo();
    _picked = null;
    final panel = _panel;
    _panel = null;
    if (panel == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (panel.isActive) panel.navigator?.removeRoute(panel);
    });
  }

  /// A color without opacity: none at all, where none may be chosen.
  bool _isNone(Color color) =>
      widget.allowTransparent && websiteEditorColorOpacity(color) == 0;

  String _codeOf(Color color) => serializeWebsiteEditorColor(
        color,
        includeAlpha: widget.allowAlpha || _isNone(color),
      );

  /// Writes the color in hand, so the page shows it.
  void _write() {
    _tick?.cancel();
    _tick = null;
    final live = _live;
    final picked = _picked;
    if (live == null || picked == null) return;
    final code = _codeOf(picked);
    if (code == _written) return;
    _written = code;
    final result = widget.asyncBinding?.updateContinuous?.call(live, code, () {
          widget.onChanged(code);
          return WebsiteInlineMutationResult.committed;
        }) ??
        WebsiteInlineMutationResult.rejected;
    // It is no longer this field's to write (it was undone, or another
    // control took the block).
    if (!result.accepted) _live = null;
  }

  /// Ends the color in hand: as it is, or as it was.
  void _letGo({bool restore = false}) {
    _tick?.cancel();
    _tick = null;
    final live = _live;
    final binding = _liveBinding;
    _live = null;
    _liveBinding = null;
    if (live == null) return;
    if (restore) {
      binding?.cancelContinuous?.call(live);
    } else {
      binding?.finishContinuous?.call(live);
    }
  }

  /// Opens the color's panel by its field ([anchor]). What is chosen in it
  /// is the color, and the page shows it at once. Escape leaves the color as
  /// it was.
  Future<void> _openPicker(BuildContext anchor) async {
    if (_open) return;
    final binding = widget.asyncBinding;
    final live = binding?.beginContinuous?.call(widget.value);
    // The block it belongs to is not the one in hand.
    if (binding != null && live == null) return;
    final opening = _identity;
    _open = true;
    _live = live;
    _liveBinding = binding;
    _picked = null;
    _written = widget.value;
    var color = _unset
        ? widget.unsetColor ?? const Color(0x00FFFFFF)
        : parseWebsiteEditorColor(widget.value);
    if (!widget.allowAlpha && !_isNone(color)) {
      color = color.withValues(alpha: 1);
    }

    final kept = await _showColorPanel(
      anchor,
      onOpen: (route) => _panel = route,
      panel: WebsiteColorPanel(
        color: color,
        allowAlpha: widget.allowAlpha,
        noneLabel:
            !widget.allowTransparent ? null : widget.unsetLabel ?? 'Sin color',
        groups: [
          ('Del sitio', _siteColors(anchor)),
          ('Usados', _recent()),
          (
            'Más',
            [for (final raw in widget.palette) parseWebsiteEditorColor(raw)],
          ),
        ],
        onChanged: (color) {
          _picked = widget.allowAlpha || _isNone(color)
              ? color
              : color.withValues(alpha: 1);
          if (_live != null) _tick ??= Timer(_every, _write);
        },
      ),
    );
    _open = false;
    _panel = null;
    if (!mounted || opening != _identity) return;
    final picked = kept ? _picked : null;
    if (picked == null) {
      _letGo(restore: true);
      return;
    }
    _remember(picked);
    if (live != null) {
      _write();
      _letGo();
    } else if (_codeOf(picked) != widget.value) {
      widget.onChanged(_codeOf(picked));
    }
  }

  List<Color> _recent() => [
        for (final raw in _recentColors.toList().reversed)
          parseWebsiteEditorColor(raw),
      ];

  /// The site's own colors, as its theme has them now.
  List<Color> _siteColors(BuildContext context) {
    final site = WebsiteTextTheme.ofSite(context);
    return {
      for (final color in [site.brand, site.accent, site.text, site.muted])
        color.withValues(alpha: 1),
    }.toList();
  }

  @override
  Widget build(BuildContext context) {
    final unset = _unset;
    final color =
        unset ? widget.unsetColor ?? const Color(0x00000000) : _currentColor;
    final opacity = websiteEditorColorOpacity(color);
    final helperText = widget.helperText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showLabel) ...[
          Text(
            widget.label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
        ],
        Builder(
          builder: (field) => Semantics(
            button: true,
            label: 'Elegir ${widget.label}',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey('website_color_picker_${widget.label}'),
                onTap: () => unawaited(_openPicker(field)),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: .06),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      WebsiteColorSwatch(color: color, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          unset
                              ? widget.unsetLabel!
                              : widget.name ?? websiteEditorColorName(color),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (widget.allowAlpha &&
                          !widget.showInlineOpacity &&
                          opacity > 0 &&
                          opacity < 1)
                        Text(
                          '${(opacity * 100).round()} %',
                          style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.expand_more_rounded,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.allowAlpha && widget.showInlineOpacity) ...[
          const SizedBox(height: 4),
          _OpacityLine(
            opacity: opacity,
            slider: WebsiteTransactionalSlider(
              key: ValueKey(
                'website_color_opacity_${widget.label}',
              ),
              value: opacity,
              min: 0,
              max: 1,
              transactionIdentity:
                  widget.asyncBinding?.identity ?? widget.transactionIdentity!,
              asyncBinding: widget.asyncBinding,
              onCommit: _commitOpacity,
            ),
          ),
        ],
        if (helperText != null && helperText.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            helperText,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }
}

/// How opaque a color is: its name, its slider and its figure, in a line.
class _OpacityLine extends StatelessWidget {
  const _OpacityLine({required this.opacity, required this.slider});

  final double opacity;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 62,
          child: Text(
            'Opacidad',
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              activeTrackColor: colors.primary,
              inactiveTrackColor: colors.onSurface.withValues(alpha: .12),
              thumbColor: colors.onSurface,
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 6,
                elevation: 0,
                pressedElevation: 0,
              ),
            ),
            child: slider,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '${(opacity * 100).round()} %',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// A color as it is, over a checkered ground that shows how much of it is
/// seen.
class WebsiteColorSwatch extends StatelessWidget {
  const WebsiteColorSwatch({
    super.key,
    required this.color,
    required this.size,
  });

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: const _CheckerboardPainter(),
            child: ColoredBox(color: color),
          ),
        ),
      );
}

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter();

  @override
  void paint(Canvas canvas, Size size) =>
      paintWebsiteCheckerboard(canvas, size);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// What is seen through a color that does not cover.
void paintWebsiteCheckerboard(Canvas canvas, Size size) {
  const cell = 6.0;
  final light = Paint()..color = const Color(0xFFE7E7E7);
  final dark = Paint()..color = const Color(0xFFBDBDBD);
  for (var y = 0.0; y < size.height; y += cell) {
    for (var x = 0.0; x < size.width; x += cell) {
      final even = ((x / cell).floor() + (y / cell).floor()).isEven;
      canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), even ? light : dark);
    }
  }
}

/// Opens a color's [panel]: by its field ([anchor]) on a computer, where
/// the page stays in sight, and at the foot of a phone. `false` when it was
/// left with Escape.
Future<bool> _showColorPanel(
  BuildContext anchor, {
  required Widget panel,
  required ValueChanged<ModalRoute<Object?>?> onOpen,
}) async {
  final theme = Theme.of(anchor);
  Widget content(BuildContext context) {
    onOpen(ModalRoute.of(context));
    return Theme(
      data: theme,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.of(context).pop(false),
        },
        child: Focus(autofocus: true, child: panel),
      ),
    );
  }

  final bool? kept;
  if (VbDensity.resolve(anchor).isTouch) {
    kept = await showModalBottomSheet<bool>(
      context: anchor,
      useRootNavigator: true,
      isScrollControlled: true,
      // Its strips are dragged: a drag never takes the sheet away.
      enableDrag: false,
      barrierColor: Colors.transparent,
      backgroundColor: theme.colorScheme.surface,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            18 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: content(context),
        ),
      ),
    );
  } else {
    kept = await showVbAnchoredPopover<bool>(
      anchorContext: anchor,
      builder: (context) => Theme(
        data: theme,
        child: VbPopoverSurface(
          width: 288,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: content(context),
          ),
        ),
      ),
    );
  }
  return kept ?? true;
}

Color parseWebsiteEditorColor(String? raw) =>
    tryParseWebsiteEditorColor(raw) ?? const Color(0xFF808080);

Color? tryParseWebsiteEditorColor(String? raw) {
  if (raw == null) return null;
  var value = raw.trim().replaceFirst('#', '');
  if (value.length == 3) {
    value = value.split('').map((part) => '$part$part').join();
  }
  if (value.length == 6) value = 'FF$value';
  if (value.length != 8) return null;
  final parsed = int.tryParse(value, radix: 16);
  return parsed == null ? null : Color(parsed);
}

String serializeWebsiteEditorColor(
  Color color, {
  bool includeAlpha = true,
}) {
  final argb = color.toARGB32();
  final alpha = (argb >> 24) & 0xFF;
  if (includeAlpha && alpha < 255) {
    return '#${argb.toRadixString(16).padLeft(8, '0').toUpperCase()}';
  }
  final rgb = argb & 0x00FFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

double websiteEditorColorOpacity(Color color) =>
    ((color.toARGB32() >> 24) & 0xFF) / 255;

String websiteEditorColorName(Color color) {
  final opacity = websiteEditorColorOpacity(color);
  if (opacity == 0) return 'Transparente';

  final hsv = HSVColor.fromColor(color);
  if (hsv.saturation < .08) {
    if (hsv.value > .94) return 'Blanco';
    if (hsv.value > .72) return 'Gris claro';
    if (hsv.value > .35) return 'Gris';
    if (hsv.value > .12) return 'Gris oscuro';
    return 'Negro';
  }

  final hue = hsv.hue;
  if (hue < 15 || hue >= 345) return 'Rojo';
  if (hue < 45) return 'Naranja';
  if (hue < 70) return 'Amarillo';
  if (hue < 155) return 'Verde';
  if (hue < 190) return 'Turquesa';
  if (hue < 255) return 'Azul';
  if (hue < 290) return 'Violeta';
  if (hue < 345) return 'Rosa';
  return 'Color personalizado';
}
