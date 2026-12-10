import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/workshop_operation_metrics.dart';

/// Las marcas compartidas de las métricas del taller: de quién es una hora,
/// cuán confiable es un dato y lo inferido. Las usan la sección «Métricas del
/// taller», la celda «Etapa», su detalle y la tarjeta del teléfono.

/// El color de la marca de un dueño (barra, punto, leyenda).
Color workshopOwnerColor(VinabikeThemeRoles roles, WorkshopTimeOwner owner) {
  return switch (owner) {
    WorkshopTimeOwner.workshop => roles.chart.workshop,
    WorkshopTimeOwner.customer => roles.chart.customer,
    WorkshopTimeOwner.shared => roles.chart.shared,
  };
}

/// La tinta de un dueño para texto sobre la superficie.
Color workshopOwnerInk(
  VinabikeThemeRoles roles,
  ColorScheme scheme,
  WorkshopTimeOwner owner,
) {
  return switch (owner) {
    WorkshopTimeOwner.workshop => roles.chart.workshopInk,
    WorkshopTimeOwner.customer => roles.chart.customerInk,
    WorkshopTimeOwner.shared => scheme.onSurfaceVariant,
  };
}

String workshopOwnerLabel(WorkshopTimeOwner owner) => switch (owner) {
      WorkshopTimeOwner.workshop => 'Taller',
      WorkshopTimeOwner.customer => 'Cliente',
      WorkshopTimeOwner.shared => 'Taller y cliente',
    };

/// Un cuadrado chico del color del dueño.
class WorkshopOwnerSwatch extends StatelessWidget {
  const WorkshopOwnerSwatch({super.key, required this.owner, this.size = 10});

  final WorkshopTimeOwner owner;
  final double size;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: workshopOwnerColor(roles, owner),
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
      ),
    );
  }
}

/// «Taller» o «Cliente» con su cuadrado, en la tinta del dueño.
class WorkshopOwnerTag extends StatelessWidget {
  const WorkshopOwnerTag({
    super.key,
    required this.owner,
    this.label,
    this.fontSize = 13,
  });

  final WorkshopTimeOwner owner;
  final String? label;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        WorkshopOwnerSwatch(owner: owner, size: fontSize * 0.72),
        SizedBox(width: fontSize * 0.5),
        Flexible(
          child: Text(
            label ?? workshopOwnerLabel(owner),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: workshopOwnerInk(roles, scheme, owner),
            ),
          ),
        ),
      ],
    );
  }
}

/// Un círculo lleno a medias: el dato es inferido por una regla, no medido.
class WorkshopInferredMark extends StatelessWidget {
  const WorkshopInferredMark({super.key, this.size = 12, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    return Semantics(
      label: 'inferido',
      child: CustomPaint(
        size: Size.square(size),
        painter: _HalfCirclePainter(color ?? roles.warning.accent),
      ),
    );
  }
}

class _HalfCirclePainter extends CustomPainter {
  const _HalfCirclePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, size.shortestSide * 0.16);
    canvas.drawCircle(center, radius, stroke);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi,
      true,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_HalfCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Cuán confiable es un dato: medido, parcial o sin dato.
enum WorkshopDataQuality { measured, partial, missing }

/// «Medido», «Parcial» o «Sin dato», con su ícono: el estado nunca sólo por
/// color.
class WorkshopQualityLabel extends StatelessWidget {
  const WorkshopQualityLabel({
    super.key,
    required this.quality,
    this.fontSize = 13,
  });

  final WorkshopDataQuality quality;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (color, label) = switch (quality) {
      WorkshopDataQuality.measured => (scheme.onSurface, 'Medido'),
      WorkshopDataQuality.partial => (roles.warning.accent, 'Parcial'),
      WorkshopDataQuality.missing => (roles.danger.accent, 'Sin dato'),
    };
    final iconSize = fontSize * 1.2;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        switch (quality) {
          WorkshopDataQuality.measured => ExcludeSemantics(
              child: Icon(Icons.check_rounded, size: iconSize, color: color),
            ),
          WorkshopDataQuality.partial => ExcludeSemantics(
              child: WorkshopInferredMark(size: iconSize, color: color),
            ),
          WorkshopDataQuality.missing => ExcludeSemantics(
              child: Icon(Icons.close_rounded, size: iconSize, color: color),
            ),
        },
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// Las rayas de una barra que todavía no termina (la semana en curso).
class WorkshopHatchPainter extends CustomPainter {
  const WorkshopHatchPainter({required this.color, required this.background});

  final Color color;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndCorners(
        rect,
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      ),
    );
    canvas.drawRect(rect, Paint()..color = background);
    final stripe = Paint()
      ..color = color
      ..strokeWidth = 3;
    for (var x = -size.height; x < size.width + size.height; x += 7) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        stripe,
      );
    }
    canvas.restore();
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        rect.deflate(0.75),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      ),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(WorkshopHatchPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.background != background;
}
