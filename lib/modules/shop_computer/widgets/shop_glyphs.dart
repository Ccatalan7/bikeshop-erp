import 'package:flutter/material.dart';

import '../services/phone_lock/phone_lock.dart';

/// El dibujo de con qué se confirma: el de Face ID no está en los íconos de Material.
class PhoneLockGlyph extends StatelessWidget {
  const PhoneLockGlyph({
    super.key,
    required this.kind,
    required this.size,
    required this.color,
  });

  final PhoneLockKind kind;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: switch (kind) {
          PhoneLockKind.face => CustomPaint(
              size: Size.square(size),
              painter: _FacePainter(color),
            ),
          PhoneLockKind.touch ||
          PhoneLockKind.finger =>
            Icon(Icons.fingerprint_rounded, size: size, color: color),
          PhoneLockKind.code =>
            Icon(Icons.dialpad_rounded, size: size, color: color),
        },
      );
}

class _FacePainter extends CustomPainter {
  const _FacePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const turn = Radius.circular(2.5);
    canvas.drawPath(
      Path()
        // Las cuatro esquinas del marco.
        ..moveTo(8, 3.5)
        ..lineTo(6, 3.5)
        ..arcToPoint(const Offset(3.5, 6), radius: turn, clockwise: false)
        ..lineTo(3.5, 8)
        ..moveTo(16, 3.5)
        ..lineTo(18, 3.5)
        ..arcToPoint(const Offset(20.5, 6), radius: turn)
        ..lineTo(20.5, 8)
        ..moveTo(8, 20.5)
        ..lineTo(6, 20.5)
        ..arcToPoint(const Offset(3.5, 18), radius: turn)
        ..lineTo(3.5, 16)
        ..moveTo(16, 20.5)
        ..lineTo(18, 20.5)
        ..arcToPoint(const Offset(20.5, 18), radius: turn, clockwise: false)
        ..lineTo(20.5, 16)
        // Los ojos, la nariz y la boca.
        ..moveTo(8.5, 9)
        ..lineTo(8.5, 10.6)
        ..moveTo(15.5, 9)
        ..lineTo(15.5, 10.6)
        ..moveTo(12, 9)
        ..lineTo(12, 13)
        ..lineTo(11, 13)
        ..moveTo(8.8, 15.3)
        ..quadraticBezierTo(12, 18.1, 15.2, 15.3),
      line,
    );
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.color != color;
}
