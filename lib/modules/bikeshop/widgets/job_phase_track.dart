import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/job_phase.dart';
import '../models/workshop_operation_metrics.dart';

/// La línea de las fases (lienzo «Fases del trabajo», 2026-12-15): la fase
/// del trabajo abierta en sus tres pasos, con el botón entre lo hecho y lo que
/// sigue, y las otras dos plegadas. El mismo ancho en todas las filas: de
/// arriba abajo se lee en qué fase va cada trabajo.
class JobPhaseTrack extends StatelessWidget {
  const JobPhaseTrack({
    super.key,
    required this.board,
    this.width = fullWidth,
    this.hot = false,
    this.busy = false,
  });

  final JobPhaseBoard board;

  /// El ancho disponible; los pasos se encogen con él, el botón no.
  final double width;

  /// Señalada con el mouse, o con su panel abierto.
  final bool hot;

  /// Un paso de este trabajo está corriendo.
  final bool busy;

  static const double fullWidth = 288;

  /// Lo mínimo en que caben el botón y los pasos.
  static const double minWidth = 140;
  static const double height = 22;
  static const double _bar = 5;
  static const double _knob = 22;
  static const double _slot = 30;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final off = scheme.outlineVariant.withValues(alpha: 0.7);
    // 3 pasos de 50, 2 fases plegadas de 25 y 2 separaciones de 14, a escala
    // de lo que deje libre el par de huecos del botón.
    final scale = (math.max(width, minWidth) - 2 * _slot) / 228;
    final stepWidth = 50 * scale;
    final foldWidth = 25 * scale;
    final gapWidth = 14 * scale;

    Widget bar(double barWidth, {double fill = 0, Color? color}) => SizedBox(
          width: barWidth,
          height: _bar,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_bar / 2),
            child: ColoredBox(
              color: off,
              child: fill <= 0
                  ? null
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: math.min(fill, 1),
                        heightFactor: 1,
                        child: ColoredBox(color: color ?? scheme.primary),
                      ),
                    ),
            ),
          ),
        );

    Widget slot(int index) {
      final isKnob = board.knob != JobPhaseKnob.none && board.knobSlot == index;
      if (isKnob) {
        return SizedBox(
          width: _slot,
          child: Center(child: _Knob(kind: board.knob, hot: hot, busy: busy)),
        );
      }
      final passed = board.doneSteps[index] && board.doneSteps[index + 1];
      return SizedBox(
        width: _slot,
        child: Center(
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: passed ? scheme.primary : scheme.outlineVariant,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
    }

    final children = <Widget>[];
    for (final phase in JobPhase.values) {
      if (children.isNotEmpty) children.add(SizedBox(width: gapWidth));
      // Cancelado, o un estado sin etapa: las tres plegadas, sin avanzar.
      final open = board.phase == null
          ? phase == JobPhase.reception
          : phase == board.phase;
      if (open) {
        for (var step = 0; step < 3; step++) {
          if (step > 0) children.add(slot(step - 1));
          children.add(bar(stepWidth, fill: board.doneSteps[step] ? 1 : 0));
        }
        continue;
      }
      final fold = board.folds[phase];
      children.add(bar(
        foldWidth,
        fill: (fold?.done ?? 0) / 3,
        color: fold?.alert == true ? roles.danger.accent : null,
      ));
    }
    final line = SizedBox(
      height: height,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
    return ExcludeSemantics(
      child: width >= minWidth
          ? line
          : SizedBox(
              width: width,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: line,
              ),
            ),
    );
  }
}

class _Knob extends StatelessWidget {
  const _Knob({required this.kind, required this.hot, required this.busy});

  final JobPhaseKnob kind;
  final bool hot;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = kind == JobPhaseKnob.customer || kind == JobPhaseKnob.hold;
    final ring = hot
        ? [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.2),
              spreadRadius: 4,
            ),
          ]
        : null;
    if (busy) {
      return SizedBox(
        width: JobPhaseTrack._knob,
        height: JobPhaseTrack._knob,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: scheme.primary,
          ),
        ),
      );
    }
    if (quiet) {
      // Le toca al cliente, o está parado: un reloj o una pausa, sin relleno.
      return DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          shape: BoxShape.circle,
          boxShadow: ring,
        ),
        child: Icon(
          kind == JobPhaseKnob.customer
              ? Icons.schedule_rounded
              : Icons.pause_circle_outline_rounded,
          size: JobPhaseTrack._knob,
          color: hot ? scheme.primary : scheme.onSurfaceVariant,
        ),
      );
    }
    return Container(
      width: JobPhaseTrack._knob,
      height: JobPhaseTrack._knob,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primary,
        shape: BoxShape.circle,
        boxShadow: ring,
      ),
      child: Icon(
        Icons.chevron_right_rounded,
        size: 18,
        color: scheme.onPrimary,
      ),
    );
  }
}

/// La línea con lo que dice debajo: «**Taller**  En cola · 10,7 h».
class JobPhaseSummary extends StatelessWidget {
  const JobPhaseSummary({
    super.key,
    required this.board,
    this.tramo,
    this.width = JobPhaseTrack.fullWidth,
    this.hot = false,
    this.busy = false,
    this.fontSize = 12.5,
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

  String? get _hours {
    final current = tramo;
    if (current == null) return null;
    return formatOpenHours(current.hoursAt(now ?? DateTime.now()));
  }

  /// Lo mismo que se ve, dicho en una línea.
  String get semanticsLabel {
    final phase = board.phase;
    final hours = _hours;
    return [
      if (phase != null)
        'Fase ${phase.label}, ${phase.index + 1} de ${JobPhase.values.length}',
      if (board.situation.isNotEmpty) board.situation,
      if (hours != null) '$hours de taller abierto',
      if (board.alert) 'falta la aprobación',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final phase = board.phase;
    final hours = _hours;
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.3,
      fontWeight: FontWeight.w500,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JobPhaseTrack(board: board, width: width, hot: hot, busy: busy),
          const SizedBox(height: 4),
          SizedBox(
            width: width,
            // Si falta ancho se corta lo que se dice, nunca las horas.
            child: Row(
              children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (phase != null)
                          TextSpan(
                            text: '${phase.label}  ',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        TextSpan(text: board.situation),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                if (hours != null)
                  Text(
                    board.situation.isEmpty ? hours : ' · $hours',
                    maxLines: 1,
                    style: style,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
