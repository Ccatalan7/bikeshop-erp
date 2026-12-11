import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../shared/widgets/safe_layout_builder.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import 'website_color_picker.dart';
import 'website_editor_look.dart';

/// What a color is chosen with: its shades, its hue, how much of it is
/// seen, its code, and the ones at hand. Every touch of it is the color.
class WebsiteColorPanel extends StatefulWidget {
  const WebsiteColorPanel({
    super.key,
    required this.color,
    required this.onChanged,
    this.groups = const <(String, List<Color>)>[],
    this.allowAlpha = true,
    this.noneLabel,
  });

  final Color color;
  final ValueChanged<Color> onChanged;

  /// The colors at hand, under what each group of them is.
  final List<(String, List<Color>)> groups;
  final bool allowAlpha;

  /// What having no color is called, where that is one of the choices.
  final String? noneLabel;

  @override
  State<WebsiteColorPanel> createState() => _WebsiteColorPanelState();
}

class _WebsiteColorPanelState extends State<WebsiteColorPanel> {
  /// Kept by its hue: a gray has none of its own, and dragging through it
  /// lost the one that was chosen.
  late HSVColor _color = HSVColor.fromColor(widget.color);
  late final TextEditingController _code =
      TextEditingController(text: _codeOf(_color.toColor()));

  static String _codeOf(Color color) =>
      serializeWebsiteEditorColor(color, includeAlpha: false);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _pick(HSVColor color, {bool written = false}) {
    setState(() => _color = color);
    if (!written) _code.text = _codeOf(color.toColor());
    widget.onChanged(color.toColor());
  }

  /// [color] as chosen: one that was not seen at all is seen.
  HSVColor _seen(HSVColor color) =>
      color.withAlpha(_color.alpha == 0 ? 1 : _color.alpha);

  void _write(String text) {
    final parsed = tryParseWebsiteEditorColor(text);
    if (parsed == null) return;
    _pick(_seen(HSVColor.fromColor(parsed)), written: true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final touch = VbDensity.resolve(context).isTouch;
    final pure = HSVColor.fromAHSV(1, _color.hue, 1, 1).toColor();
    final solid = _color.withAlpha(1).toColor();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Shades(
          color: _color,
          height: touch ? 190 : 150,
          onChanged: (saturation, value) => _pick(
            _seen(_color.withSaturation(saturation).withValue(value)),
          ),
        ),
        SizedBox(height: touch ? 6 : 10),
        _Strip(
          key: const ValueKey('website_color_hue'),
          label: 'Tono',
          value: _color.hue / 360,
          touch: touch,
          thumb: pure,
          colors: [
            for (var hue = 0; hue <= 360; hue += 60)
              HSVColor.fromAHSV(1, hue % 360, 1, 1).toColor(),
          ],
          onChanged: (at) =>
              _pick(_seen(_color.withHue(math.min(at * 360, 359.9)))),
        ),
        if (widget.allowAlpha) ...[
          SizedBox(height: touch ? 0 : 6),
          _Strip(
            key: const ValueKey('website_color_opacity'),
            label: 'Opacidad',
            value: _color.alpha,
            touch: touch,
            thumb: _color.toColor(),
            checkered: true,
            colors: [solid.withValues(alpha: 0), solid],
            onChanged: (at) => _pick(_color.withAlpha(at)),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            WebsiteColorSwatch(color: _color.toColor(), size: 32),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('website_color_code'),
                controller: _code,
                style: WebsiteEditorLook.value(context),
                decoration: WebsiteEditorLook.input(context).copyWith(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
                onChanged: _write,
              ),
            ),
            if (widget.allowAlpha) ...[
              const SizedBox(width: 10),
              SizedBox(
                width: 42,
                child: Text(
                  '${(_color.alpha * 100).round()} %',
                  textAlign: TextAlign.end,
                  style: WebsiteEditorLook.value(context),
                ),
              ),
            ],
          ],
        ),
        for (final (label, group) in widget.groups)
          if (group.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(label, style: WebsiteEditorLook.label(context)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final color in group)
                  _Dot(
                    color: color,
                    size: touch ? 34 : 24,
                    chosen: _color.alpha > 0 &&
                        _codeOf(color) == _codeOf(_color.toColor()),
                    onTap: () => _pick(_seen(HSVColor.fromColor(color))),
                  ),
              ],
            ),
          ],
        if (widget.noneLabel case final none?) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('website_color_none'),
              style: TextButton.styleFrom(
                foregroundColor: _color.alpha == 0
                    ? colors.onSurface
                    : colors.onSurfaceVariant,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => _pick(_color.withAlpha(0)),
              icon: const Icon(Icons.block_rounded, size: 15),
              label: Text(none),
            ),
          ),
        ],
      ],
    );
  }
}

/// The shades of a hue: from white to it, and from it to black.
class _Shades extends StatelessWidget {
  const _Shades({
    required this.color,
    required this.height,
    required this.onChanged,
  });

  final HSVColor color;
  final double height;
  final void Function(double saturation, double value) onChanged;

  @override
  Widget build(BuildContext context) => ConstraintLayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, height);
          void at(Offset place) => onChanged(
                (place.dx / size.width).clamp(0.0, 1.0),
                1 - (place.dy / size.height).clamp(0.0, 1.0),
              );
          return Semantics(
            label: 'Matiz',
            child: _Pad(
              key: const ValueKey('website_color_shades'),
              onMove: at,
              child: CustomPaint(
                size: size,
                painter: _ShadesPainter(color),
              ),
            ),
          );
        },
      );
}

class _ShadesPainter extends CustomPainter {
  const _ShadesPainter(this.color);

  final HSVColor color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(WebsiteEditorLook.radius),
    );
    final pure = HSVColor.fromAHSV(1, color.hue, 1, 1).toColor();
    canvas
      ..drawRRect(
        box,
        Paint()
          ..shader = LinearGradient(colors: [Colors.white, pure])
              .createShader(Offset.zero & size),
      )
      ..drawRRect(
        box,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black],
          ).createShader(Offset.zero & size),
      );
    _thumb(
      canvas,
      Offset(
        (color.saturation * size.width).clamp(7, size.width - 7),
        ((1 - color.value) * size.height).clamp(7, size.height - 7),
      ),
      color.withAlpha(1).toColor(),
      7,
    );
  }

  @override
  bool shouldRepaint(_ShadesPainter old) => old.color != color;
}

void _thumb(Canvas canvas, Offset at, Color color, double radius) => canvas
  ..drawCircle(at, radius + 1, Paint()..color = const Color(0x40000000))
  ..drawCircle(at, radius, Paint()..color = Colors.white)
  ..drawCircle(at, radius - 2.5, Paint()..color = color);

/// Says where the pointer is on it, from the moment it touches it: a drag
/// that starts here is its own, never of a list it is in.
class _Pad extends StatelessWidget {
  const _Pad({super.key, required this.onMove, required this.child});

  final ValueChanged<Offset> onMove;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          _EagerPan: GestureRecognizerFactoryWithHandlers<_EagerPan>(
            _EagerPan.new,
            (pan) => pan
              ..dragStartBehavior = DragStartBehavior.down
              ..onDown = ((details) => onMove(details.localPosition))
              ..onUpdate = (details) => onMove(details.localPosition),
          ),
        },
        child: child,
      );
}

class _EagerPan extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// One number of a color, from one end of its strip to the other.
class _Strip extends StatelessWidget {
  const _Strip({
    super.key,
    required this.label,
    required this.value,
    required this.colors,
    required this.thumb,
    required this.touch,
    required this.onChanged,
    this.checkered = false,
  });

  final String label;
  final double value;
  final List<Color> colors;
  final Color thumb;
  final bool touch;
  final bool checkered;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => ConstraintLayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, touch ? 40 : 18);
          void at(Offset place) =>
              onChanged(((place.dx - 8) / (size.width - 16)).clamp(0.0, 1.0));
          void step(double by) => onChanged((value + by).clamp(0.0, 1.0));
          return Semantics(
            slider: true,
            label: label,
            value: '${(value * 100).round()} %',
            increasedValue: '${((value + .05).clamp(0, 1) * 100).round()} %',
            decreasedValue: '${((value - .05).clamp(0, 1) * 100).round()} %',
            onIncrease: () => step(.05),
            onDecrease: () => step(-.05),
            child: _Pad(
              onMove: at,
              child: CustomPaint(
                size: size,
                painter: _StripPainter(value, colors, thumb, checkered),
              ),
            ),
          );
        },
      );
}

class _StripPainter extends CustomPainter {
  const _StripPainter(this.value, this.colors, this.thumb, this.checkered);

  final double value;
  final List<Color> colors;
  final Color thumb;
  final bool checkered;

  @override
  void paint(Canvas canvas, Size size) {
    final track = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width,
      height: 10,
    );
    final box = RRect.fromRectAndRadius(track, const Radius.circular(5));
    if (checkered) {
      canvas
        ..save()
        ..clipRRect(box)
        ..translate(track.left, track.top);
      paintWebsiteCheckerboard(canvas, track.size);
      canvas.restore();
    }
    canvas.drawRRect(
      box,
      Paint()..shader = LinearGradient(colors: colors).createShader(track),
    );
    _thumb(
      canvas,
      Offset(8 + value.clamp(0, 1) * (size.width - 16), size.height / 2),
      thumb,
      8,
    );
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.value != value || old.thumb != thumb || old.colors != colors;
}

/// One of the colors at hand.
class _Dot extends StatelessWidget {
  const _Dot({
    required this.color,
    required this.size,
    required this.chosen,
    required this.onTap,
  });

  final Color color;
  final double size;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final code = serializeWebsiteEditorColor(color, includeAlpha: false);
    return Tooltip(
      message: websiteEditorColorName(color),
      child: InkWell(
        key: ValueKey('website_color_swatch_$code'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: chosen
                  ? colors.onSurface
                  : colors.onSurface.withValues(alpha: .18),
              width: chosen ? 2 : 1,
            ),
          ),
        ),
      ),
    );
  }
}
