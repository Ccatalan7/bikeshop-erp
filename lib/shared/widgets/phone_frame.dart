import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/route_share_service.dart';

/// Un teléfono dibujado a 224 × 406 (lámina 5 de GPT); [child] es la pantalla.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child, this.bar = Colors.white});
  final Widget child;
  final Color bar;

  /// La carcasa. Un teléfono se ve igual en claro y en oscuro.
  static const body = Color(0xFF0C1A35);

  static Widget _button(double top, double height, {required bool left}) =>
      Positioned(
        top: top,
        left: left ? 0 : null,
        right: left ? null : 0,
        child: Container(
            width: 5,
            height: height,
            decoration: BoxDecoration(
                color: body, borderRadius: BorderRadius.circular(2))),
      );

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        // Es un dibujo: con la letra grande del sistema no crece por dentro.
        child: MediaQuery.withNoTextScaling(
            child: DefaultTextStyle.merge(
          style: const TextStyle(letterSpacing: 0),
          child: SizedBox(
            width: 230,
            height: 406,
            child: Stack(children: [
              _button(66, 27, left: true),
              _button(100, 27, left: true),
              _button(90, 46, left: false),
              Positioned(
                left: 3,
                right: 3,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: body,
                      borderRadius: BorderRadius.circular(35),
                      border: Border.all(color: const Color(0xFF2B3C5E))),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: ClipRRect(
                        borderRadius: BorderRadius.circular(29), child: child),
                  ),
                ),
              ),
              Positioned(
                top: 14,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                          color: Colors.black,
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: const Color(0xFF22304C), width: 2))),
                ),
              ),
              Positioned(
                bottom: 17,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                      width: 72,
                      height: 4,
                      decoration: BoxDecoration(
                          color: bar, borderRadius: BorderRadius.circular(2))),
                ),
              ),
            ]),
          ),
        )),
      );
}

/// Un código QR que abre [route] en la app de cualquier celular del taller.
class ScanCode extends StatelessWidget {
  const ScanCode({super.key, required this.route});
  final String route;

  @override
  Widget build(BuildContext context) {
    // El enlace con que el ERP se abre en el teléfono, sin el título: mientras
    // más corto, más grandes los cuadros del código.
    final link = Uri(
        scheme: RouteShareService.publicScheme,
        host: RouteShareService.publicHost,
        path: RouteShareService.publicOpenPath,
        query: 'route=$route');
    return CustomPaint(
      painter: FrameCorners(Theme.of(context).colorScheme.primary,
          length: 38, radius: 18, stroke: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        // Siempre negro sobre blanco: en oscuro la cámara no lo lee.
        child: Container(
          width: 268,
          height: 268,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(10)),
          child: QrImageView(
              data: link.toString(),
              padding: EdgeInsets.zero,
              semanticsLabel: 'Código para abrirlo en el celular'),
        ),
      ),
    );
  }
}

/// Las esquinas de un marco.
class FrameCorners extends CustomPainter {
  const FrameCorners(this.color,
      {required this.length, required this.radius, required this.stroke});
  final Color color;
  final double length, radius, stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final corner = Path()
      ..moveTo(0, length)
      ..lineTo(0, radius)
      ..arcToPoint(Offset(radius, 0), radius: Radius.circular(radius))
      ..lineTo(length, 0);
    for (final (x, y) in const [(0, 0), (1, 0), (0, 1), (1, 1)]) {
      canvas
        ..save()
        ..translate(x * size.width, y * size.height)
        ..scale(1 - 2.0 * x, 1 - 2.0 * y)
        ..drawPath(corner, brush)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(FrameCorners old) => old.color != color;
}

/// El cuadro del computador que habla de un teléfono: qué pasa, con cuál, y un dibujo al
/// medio. Sin [icon] muestra que todavía trabaja. [picture] lleva una llave por dibujo.
class PhoneDialog extends StatelessWidget {
  const PhoneDialog({
    super.key,
    required this.title,
    required this.icon,
    required this.detail,
    required this.picture,
    this.actions = const [],
    this.onClose,
  });

  final String title, detail;
  final IconData? icon;
  final Widget picture;
  final List<Widget> actions;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      backgroundColor: scheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 464,
        height: 624,
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(56, 24, 56, 14),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Column(children: [
                  Text(title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 26,
                          height: 1.2,
                          letterSpacing: 0,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface)),
                  const SizedBox(height: 8),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (icon == null)
                      const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.5))
                    else
                      Icon(icon, size: 23, color: scheme.primary),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 19,
                              letterSpacing: 0,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary)),
                    ),
                  ]),
                ]),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                child: FittedBox(
                    key: picture.key, fit: BoxFit.scaleDown, child: picture),
              ),
            ),
            const SizedBox(height: 18),
            if (actions.isNotEmpty)
              DecoratedBox(
                decoration: BoxDecoration(
                    border:
                        Border(top: BorderSide(color: scheme.outlineVariant))),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 18),
                  child: LayoutBuilder(builder: (context, box) {
                    final narrow = box.maxWidth <
                        MediaQuery.textScalerOf(context).scale(380);
                    return narrow
                        ? Column(children: [
                            for (final (i, action) in actions.indexed) ...[
                              if (i > 0) const SizedBox(height: 8),
                              action,
                            ],
                          ])
                        : Row(children: [
                            for (final (i, action) in actions.indexed) ...[
                              if (i > 0) const SizedBox(width: 12),
                              Expanded(child: action),
                            ],
                          ]);
                  }),
                ),
              ),
          ]),
          if (onClose != null)
            Positioned(
              top: 6,
              right: 6,
              child: IconButton(
                key: const ValueKey('phone-sent-close'),
                tooltip: 'Cerrar',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded, size: 26),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Un botón de [PhoneDialog]: todos del mismo ancho y alto.
class PhoneDialogAction extends StatelessWidget {
  const PhoneDialogAction(
      {super.key,
      required this.icon,
      required this.label,
      required this.onPressed});
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 48),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            textStyle: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
            side: BorderSide(
                width: 1.5,
                color: onPressed == null
                    ? Theme.of(context).colorScheme.outlineVariant
                    : Theme.of(context).colorScheme.primary),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12))),
        onPressed: onPressed,
        icon: Icon(icon, size: 21),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
}
