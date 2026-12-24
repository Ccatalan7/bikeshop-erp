import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';

typedef _Dot = ({double x, double y});

/// Los trazos de una firma, en las medidas del recuadro donde se dibujó: con
/// esas mismas se guarda y se vuelve a dibujar en el documento.
class HandSignatureController extends ChangeNotifier {
  /// Lo mismo que exige la base (`hand_signature_internal`): un toque suelto no
  /// es una firma.
  static const minDots = 8;
  static const minWidth = .08;

  /// De ahí en adelante no suma trazos: nadie firma con más.
  static const _maxDots = 3000;
  static const _maxStrokes = 80;

  final _strokes = <List<_Dot>>[];
  Size _size = Size.zero;
  int _dots = 0;

  bool get isEmpty => _strokes.isEmpty;

  /// Ya tiene forma de firma.
  bool get isSigned {
    if (_dots < minDots || _size.width <= 0) return false;
    var left = double.infinity, right = double.negativeInfinity;
    for (final stroke in _strokes) {
      for (final dot in stroke) {
        left = math.min(left, dot.x);
        right = math.max(right, dot.x);
      }
    }
    return right - left >= _size.width * minWidth;
  }

  /// Nula mientras no tenga forma de firma.
  HandSignature? get value => !isSigned
      ? null
      : HandSignature(
          width: _size.width,
          height: _size.height,
          strokes: [
            for (final stroke in _strokes)
              // Un punto suelto —el de una «i»— se dibuja como un trazo mínimo.
              if (stroke.length == 1)
                [stroke.single, (x: stroke.single.x + 1, y: stroke.single.y)]
              else
                List.of(stroke),
          ],
        );

  void clear() {
    if (_strokes.isEmpty) return;
    _strokes.clear();
    _dots = 0;
    notifyListeners();
  }

  void _start(Offset at, Size size) {
    // El teléfono giró a media firma: lo dibujado era para otro recuadro.
    if (_size != size && _strokes.isNotEmpty) _strokes.clear();
    if (_strokes.isEmpty) _dots = 0;
    _size = size;
    if (_strokes.length >= _maxStrokes || _dots >= _maxDots) return;
    _strokes.add([_inside(at)]);
    _dots++;
    notifyListeners();
  }

  void _extend(Offset at) {
    if (_strokes.isEmpty || _dots >= _maxDots) return;
    final dot = _inside(at);
    final last = _strokes.last.last;
    if ((dot.x - last.x).abs() + (dot.y - last.y).abs() < 1.5) return;
    _strokes.last.add(dot);
    _dots++;
    notifyListeners();
  }

  _Dot _inside(Offset at) => (
        x: at.dx.clamp(0, _size.width).toDouble(),
        y: at.dy.clamp(0, _size.height).toDouble(),
      );
}

/// El recuadro donde el cliente firma con el dedo, con su nombre bajo la línea.
/// Quien firma no mueve la página: lo que parte aquí adentro es firma.
class HandSignaturePad extends StatefulWidget {
  const HandSignaturePad({
    super.key,
    required this.controller,
    this.signer,
    this.enabled = true,
    this.height = 210,
  });

  final HandSignatureController controller;
  final String? signer;
  final bool enabled;
  final double height;

  @override
  State<HandSignaturePad> createState() => _HandSignaturePadState();
}

class _HandSignaturePadState extends State<HandSignaturePad> {
  /// El dedo que firma; otro que se apoye no cuenta.
  int? _pointer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final signer = widget.signer;
    return LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, widget.height);
      return Container(
        height: widget.height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.primary, width: 1.5),
        ),
        child: Stack(children: [
          Positioned.fill(
            child: Semantics(
              label: signer == null ? 'Firma' : 'Firma de $signer',
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  if (widget.enabled)
                    EagerGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                            EagerGestureRecognizer>(
                      EagerGestureRecognizer.new,
                      (_) {},
                    ),
                },
                child: Listener(
                  key: const ValueKey('hand-signature-pad'),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) {
                    if (!widget.enabled || _pointer != null) return;
                    _pointer = event.pointer;
                    widget.controller._start(event.localPosition, size);
                  },
                  onPointerMove: (event) {
                    if (event.pointer != _pointer) return;
                    widget.controller._extend(event.localPosition);
                  },
                  onPointerUp: _lift,
                  onPointerCancel: _lift,
                  child: CustomPaint(
                    painter: _InkPainter(
                      widget.controller,
                      ink: scheme.onSurface,
                      line: scheme.outlineVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 22,
            bottom: 8,
            right: 96,
            height: 36,
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  signer ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          Positioned(
            right: 6,
            bottom: 2,
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) => TextButton(
                key: const ValueKey('hand-signature-clear'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(64, 48),
                  textStyle: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                onPressed: !widget.enabled || widget.controller.isEmpty
                    ? null
                    : widget.controller.clear,
                child: const Text('Borrar'),
              ),
            ),
          ),
        ]),
      );
    });
  }

  void _lift(PointerEvent event) {
    if (event.pointer == _pointer) _pointer = null;
  }
}

/// Una firma ya hecha, en su proporción.
class HandSignatureView extends StatelessWidget {
  const HandSignatureView(this.signature, {super.key, this.height = 96});

  final HandSignature signature;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _SignedPainter(
                signature, Theme.of(context).colorScheme.onSurface),
          ),
        ),
      );
}

/// Una línea suave por los puntos: cada tramo va de medio a medio.
Path _smooth(List<_Dot> dots, Offset Function(_Dot) at) {
  final path = Path();
  final first = at(dots.first);
  path.moveTo(first.dx, first.dy);
  for (var i = 1; i < dots.length - 1; i++) {
    final dot = at(dots[i]), next = at(dots[i + 1]);
    path.quadraticBezierTo(
        dot.dx, dot.dy, (dot.dx + next.dx) / 2, (dot.dy + next.dy) / 2);
  }
  final last = at(dots.last);
  path.lineTo(last.dx, last.dy);
  return path;
}

Paint _pen(Color ink, double width) => Paint()
  ..color = ink
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

class _InkPainter extends CustomPainter {
  _InkPainter(this.controller, {required this.ink, required this.line})
      : super(repaint: controller);

  final HandSignatureController controller;
  final Color ink, line;

  @override
  void paint(Canvas canvas, Size size) {
    final base = size.height - 46;
    canvas.drawLine(Offset(22, base), Offset(size.width - 22, base),
        _pen(line, 1)..strokeCap = StrokeCap.butt);
    final pen = _pen(ink, 2.6);
    for (final stroke in controller._strokes) {
      if (stroke.length == 1) {
        canvas.drawCircle(Offset(stroke.single.x, stroke.single.y), 1.6,
            Paint()..color = ink);
      } else {
        canvas.drawPath(_smooth(stroke, (dot) => Offset(dot.x, dot.y)), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_InkPainter old) =>
      old.controller != controller || old.ink != ink || old.line != line;
}

class _SignedPainter extends CustomPainter {
  const _SignedPainter(this.signature, this.ink);

  final HandSignature signature;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    var left = double.infinity, top = double.infinity;
    var right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (final stroke in signature.strokes) {
      for (final dot in stroke) {
        left = math.min(left, dot.x);
        right = math.max(right, dot.x);
        top = math.min(top, dot.y);
        bottom = math.max(bottom, dot.y);
      }
    }
    final width = math.max(right - left, 1), height = math.max(bottom - top, 1);
    // Nunca más grande que como se hizo.
    final scale = [
      1.0,
      (size.width - 8) / width,
      (size.height - 8) / height,
    ].reduce(math.min);
    Offset at(_Dot dot) =>
        Offset(4 + (dot.x - left) * scale, 4 + (dot.y - top) * scale);
    final pen = _pen(ink, 2.4 * math.max(scale, .6));
    for (final stroke in signature.strokes) {
      canvas.drawPath(_smooth(stroke, at), pen);
    }
  }

  @override
  bool shouldRepaint(_SignedPainter old) =>
      old.signature != signature || old.ink != ink;
}
