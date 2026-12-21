import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// Esquema de la pregunta en la cabecera de la revisión, no una foto ni
/// una segunda ficha de la bicicleta. Los anclajes son los del lienzo v5.
class QuickReviewBike extends StatelessWidget {
  const QuickReviewBike({super.key, required this.part});
  final String? part;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          painter: _ReviewDrawing(VinabikeThemeRoles.of(context).shell, part),
          size: Size.infinite,
        ),
      );
}

class _ReviewDrawing extends CustomPainter {
  const _ReviewDrawing(this.shell, this.part);
  final VinabikeShellRoles shell;
  final String? part;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 460, size.height / 232);
    canvas.save();
    canvas.translate(
        (size.width - 460 * scale) / 2, (size.height - 232 * scale) / 2);
    canvas.scale(scale);
    Paint stroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void line(List<Offset> points, Color color, double width) => canvas
        .drawPath(Path()..addPolygon(points, false), stroke(color, width));
    final frame = shell.positive;
    final light = shell.foreground;
    final fine = shell.mutedForeground;
    for (var i = 0; i < 16; i++) {
      canvas.drawPath(
          Path()
            ..moveTo(i * 13, 227)
            ..quadraticBezierTo(105, 148, 270, 117 + i * 5)
            ..quadraticBezierTo(395, 91, 435 + i * 8, -5),
          stroke(shell.glyph.withValues(alpha: .13), 1));
    }
    for (final x in [106.0, 353.0]) {
      final center = Offset(x, 139);
      canvas.drawCircle(center, 73, stroke(fine, 2));
      canvas.drawCircle(center, 65, stroke(light, 3));
      for (var i = 0; i < 28; i++) {
        final a = i * math.pi / 14;
        canvas.drawLine(
            center + Offset.fromDirection(a + .4, 7),
            center + Offset.fromDirection(a, 63),
            stroke(fine.withValues(alpha: .68), 1.1));
      }
      canvas.drawCircle(center, 17, stroke(light, 3));
      canvas.drawCircle(center, 7, Paint()..color = fine);
    }
    line(const [Offset(156, 18), Offset(186, 98)], light, 5);
    line(const [
      Offset(314, 49),
      Offset(302, 20),
      Offset(326, 16),
      Offset(352, 16)
    ], light, 5);
    line(const [Offset(143, 19), Offset(177, 16)], fine, 10);
    line(const [Offset(170, 60), Offset(106, 139), Offset(208, 156)], frame, 7);
    line(const [
      Offset(175, 58),
      Offset(309, 44),
      Offset(319, 70),
      Offset(208, 156),
      Offset(175, 58)
    ], frame, 11);
    line(const [Offset(319, 66), Offset(337, 115), Offset(353, 139)], frame, 9);
    line(const [
      Offset(106, 130),
      Offset(208, 136),
      Offset(208, 176),
      Offset(106, 148)
    ], fine, 3);
    canvas.drawCircle(
        const Offset(208, 156), 19, Paint()..color = shell.canvas);
    canvas.drawCircle(const Offset(208, 156), 19, stroke(light, 4));
    line(const [
      Offset(181, 134),
      Offset(191, 134),
      Offset(225, 177),
      Offset(236, 177)
    ], light, 4);
    final pins = switch (part) {
      'drive' => const [Offset(207, 155)],
      'brake' || 'hub' => const [Offset(106, 139), Offset(353, 139)],
      'wheel' => const [Offset(65, 83), Offset(395, 84)],
      'chain' => const [Offset(149, 168)],
      'gears' => const [Offset(106, 139)],
      'shift' => const [Offset(101, 165)],
      _ => const <Offset>[],
    };
    for (final at in pins) {
      canvas.drawCircle(
          at, 21, Paint()..color = shell.attention.withValues(alpha: .34));
      canvas.drawCircle(at, 13, Paint()..color = shell.canvas);
      canvas.drawCircle(at, 10, Paint()..color = shell.attention);
      canvas.drawCircle(at, 4, Paint()..color = light);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ReviewDrawing oldDelegate) =>
      oldDelegate.part != part || oldDelegate.shell != shell;
}
