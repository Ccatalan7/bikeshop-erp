import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/job_phase.dart';
import '../models/workshop_operation_metrics.dart';

Color _phaseAccentOf(
  JobPhaseBoard board,
  ColorScheme scheme,
  VinabikeThemeRoles roles,
) {
  if (board.knob == JobPhaseKnob.hold) return roles.warning.accent;
  return switch (board.phase) {
    JobPhase.reception => scheme.secondary,
    JobPhase.workshop => scheme.primary,
    JobPhase.handover => roles.success.accent,
    null => scheme.onSurfaceVariant,
  };
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.radius,
  });

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rrect = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(0.5),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    const dash = 3.5;
    const gap = 2.5;
    for (final ui.PathMetric metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// Riel segmentado con los tres pasos de la fase actual del trabajo (Opción 1,
/// 2026-12-15): un único contenedor uniforme por fila, sin barras sueltas, en
/// que los pasos hechos quedan planos con visto, los futuros quedan tenues y
/// sólo el paso actual se eleva como ficha.
class JobPhaseTrack extends StatelessWidget {
  const JobPhaseTrack({
    super.key,
    required this.board,
    this.width = fullWidth,
    this.hot = false,
    this.busy = false,
  });

  final JobPhaseBoard board;

  /// El ancho disponible; el riel y sus tres segmentos se ajustan sin
  /// desbordarse.
  final double width;

  /// Señalada con el mouse, enfocada con teclado, o con su panel abierto.
  final bool hot;

  /// Un paso de este trabajo está corriendo.
  final bool busy;

  static const double fullWidth = 318;
  static const double height = 31;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _phaseAccentOf(board, scheme, roles);
    final labels = board.stepLabels;

    final railBg = isDark
        ? Color.alphaBlend(
            Colors.black.withValues(alpha: 0.26),
            scheme.surfaceContainerLow,
          )
        : Color.alphaBlend(
            scheme.onSurface.withValues(alpha: hot ? 0.062 : 0.044),
            scheme.surface,
          );
    final railBorder = hot ? scheme.outline : scheme.outlineVariant;

    if (board.phase == null || labels.length < 3) {
      return ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: railBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: railBorder),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            board.situation.isEmpty ? '—' : board.situation,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final states = board.stepStates;
    final segmentWidth = math.max(0.0, (width - 8) / 3);
    final showIcons = segmentWidth >= 48;
    final textScaler =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.1);
    final baseCardBg = isDark
        ? Color.alphaBlend(
            scheme.onSurface.withValues(alpha: 0.08),
            scheme.surfaceContainerHigh,
          )
        : scheme.surface;

    Widget segment(int index) {
      final label = labels[index];
      final state = states[index];

      if (state == JobPhaseStepState.done) {
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (showIcons) ...[
                    Icon(Icons.check_rounded, size: 12.5, color: accent),
                    const SizedBox(width: 3),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: textScaler,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.15,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      if (state == JobPhaseStepState.pending ||
          state == JobPhaseStepState.skipped) {
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: textScaler,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.15,
                  fontWeight: FontWeight.w400,
                  color: scheme.onSurfaceVariant
                      .withValues(alpha: isDark ? 0.52 : 0.58),
                ),
              ),
            ),
          ),
        );
      }

      // Paso activo: next, waiting o missing.
      final isPause =
          board.knob == JobPhaseKnob.hold && state == JobPhaseStepState.waiting;
      final isCustomer = board.knob == JobPhaseKnob.customer &&
          state == JobPhaseStepState.waiting;
      final isMissing = state == JobPhaseStepState.missing;

      final cardBg = isPause
          ? Color.alphaBlend(
              roles.warning.container.withValues(alpha: isDark ? 0.72 : 0.65),
              baseCardBg,
            )
          : isMissing
              ? Color.alphaBlend(
                  roles.danger.container
                      .withValues(alpha: isDark ? 0.65 : 0.60),
                  baseCardBg,
                )
              : isCustomer
                  ? Color.alphaBlend(
                      scheme.secondaryContainer
                          .withValues(alpha: isDark ? 0.40 : 0.50),
                      baseCardBg,
                    )
                  : baseCardBg;

      final borderColor = isPause
          ? roles.warning.border
          : isMissing
              ? roles.danger.border
              : hot
                  ? accent.withValues(alpha: 0.58)
                  : scheme.outline.withValues(alpha: isDark ? 0.55 : 0.75);

      final textColor = isPause
          ? roles.warning.accent
          : isMissing
              ? roles.danger.accent
              : scheme.onSurface;

      final glyph = isPause
          ? Icon(Icons.pause_rounded, size: 12, color: roles.warning.accent)
          : isCustomer
              ? Icon(
                  Icons.schedule_rounded,
                  size: 11.5,
                  color: scheme.onSurfaceVariant,
                )
              : isMissing
                  ? Icon(
                      Icons.priority_high_rounded,
                      size: 12,
                      color: roles.danger.accent,
                    )
                  : Container(
                      width: 5.5,
                      height: 5.5,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    );

      final inner = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showIcons) ...[
                glyph,
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: textScaler,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.15,
                    fontWeight: isCustomer ? FontWeight.w600 : FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      if (isCustomer) {
        return Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: CustomPaint(
              foregroundPainter: _DashedRRectPainter(
                color: hot
                    ? accent
                    : scheme.outline.withValues(alpha: isDark ? 0.65 : 0.85),
                radius: 6,
              ),
              child: SizedBox(height: double.infinity, child: inner),
            ),
          ),
        );
      }

      return Expanded(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: roles.shadow.withValues(alpha: isDark ? 0.26 : 0.07),
                blurRadius: 2.5,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: SizedBox(height: double.infinity, child: inner),
        ),
      );
    }

    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: railBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: railBorder),
        ),
        child: Row(
          children: [
            segment(0),
            const SizedBox(width: 2),
            segment(1),
            const SizedBox(width: 2),
            segment(2),
          ],
        ),
      ),
    );
  }
}

/// Encabezado limpio de la fase («Taller 2/3» y las horas abiertas a la
/// derecha) con el riel segmentado de sus tres pasos debajo.
class JobPhaseSummary extends StatelessWidget {
  const JobPhaseSummary({
    super.key,
    required this.board,
    this.tramo,
    this.width = JobPhaseTrack.fullWidth,
    this.hot = false,
    this.busy = false,
    this.fontSize = 12,
    this.now,
  });

  final JobPhaseBoard board;

  /// El tramo en curso, para las horas de taller abierto que lleva ahí.
  final JobTramo? tramo;
  final double width;
  final bool hot;
  final bool busy;
  final double fontSize;

  /// Costura de pruebas: la hora con que corren las horas.
  final DateTime? now;

  double? get _openHours {
    final current = tramo;
    if (current == null) return null;
    return current.hoursAt(now ?? DateTime.now());
  }

  String? get _hours {
    final value = _openHours;
    if (value == null) return null;
    return formatOpenHours(value);
  }

  String? get _headerNote {
    if (board.phase == null) return null;
    if (board.knob == JobPhaseKnob.hold) return board.situation;
    if (board.knob == JobPhaseKnob.customer) {
      return board.situation == 'Esperando aprobación'
          ? 'Esperando cliente'
          : board.situation;
    }
    if (board.situation == 'No aceptó' ||
        board.situation == 'Sin servicio' ||
        board.situation == 'Contactar') {
      return board.situation;
    }
    return null;
  }

  /// Lo mismo que se ve, dicho en una línea para lectores de pantalla.
  String get semanticsLabel {
    final phase = board.phase;
    final hours = _hours;
    return [
      if (phase != null)
        'Fase ${phase.label}, ${phase.index + 1} de ${JobPhase.values.length}',
      if (board.situation.isNotEmpty) board.situation,
      if (hours != null) '$hours de taller abierto',
      if (board.alert) 'falta la aprobación',
      for (final (i, state) in board.stepStates.indexed)
        if (state == JobPhaseStepState.skipped)
          '${board.stepLabels[i]} saltado',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final phase = board.phase;
    final accent = _phaseAccentOf(board, scheme, roles);
    final openHours = _openHours;
    final hours = openHours == null ? null : formatOpenHours(openHours);
    final isAged =
        openHours != null && openHours >= 72 && board.knob != JobPhaseKnob.none;
    final showHours = hours != null && width >= 118;
    final note = width >= 185 ? _headerNote : null;
    final noteColor = board.knob == JobPhaseKnob.hold
        ? roles.warning.accent
        : board.situation == 'No aceptó'
            ? roles.danger.accent
            : scheme.onSurfaceVariant;

    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5.5),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: phase?.label ?? board.situation,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: phase == null
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                            ),
                          ),
                          if (phase != null && width >= 160)
                            TextSpan(
                              text: '  ${phase.index + 1}/3',
                              style: TextStyle(
                                fontWeight: FontWeight.w500,
                                color: scheme.onSurfaceVariant
                                    .withValues(alpha: 0.72),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          if (note != null && note.isNotEmpty)
                            TextSpan(
                              text: ' · $note',
                              style: TextStyle(
                                fontWeight: board.knob == JobPhaseKnob.hold
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: noteColor,
                              ),
                            ),
                          if (board.alert)
                            TextSpan(
                              text: width < 150
                                  ? ' · !'
                                  : board.plan != null
                                      ? ' · ${board.plan!.missing.firstOrNull?.label ?? 'Falta aprobación'}'
                                      : ' · ! Sin sí',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: roles.danger.accent,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: fontSize,
                        height: 1.25,
                      ),
                    ),
                  ),
                  if (showHours) ...[
                    const SizedBox(width: 6),
                    Text(
                      hours,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: fontSize,
                        height: 1.25,
                        fontWeight: isAged ? FontWeight.w700 : FontWeight.w500,
                        color: isAged
                            ? roles.warning.accent
                            : scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                  if (busy) ...[
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 5),
          JobPhaseTrack(board: board, width: width, hot: hot, busy: busy),
        ],
      ),
    );
  }
}
