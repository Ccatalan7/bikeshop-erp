import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/job_phase.dart';
import '../models/workshop_operation_metrics.dart';

/// Las tres etapas de la fase del trabajo: tres líneas iguales, cada una con su
/// nombre debajo, y el botón siempre a la derecha (dueño, 2026-12-15: «todas
/// las fases deberían mostrar 3 líneas… con las mismas dimensiones»). Las otras
/// dos fases se ven al abrir el panel. El mismo ancho en todas las filas: las
/// líneas y el botón caen en la misma columna de arriba abajo.
class JobPhaseTrack extends StatelessWidget {
  const JobPhaseTrack({
    super.key,
    required this.board,
    this.width = fullWidth,
    this.hot = false,
    this.busy = false,
  });

  final JobPhaseBoard board;

  /// El ancho disponible; las líneas se encogen con él, el botón no.
  final double width;

  /// Señalada con el mouse, o con su panel abierto.
  final bool hot;

  /// Un paso de este trabajo está corriendo.
  final bool busy;

  static const double fullWidth = 288;
  static const double height = 22;
  static const double _bar = 5;
  static const double _gap = 6;
  static const double _knob = 22;
  static const double _knobGap = 10;

  /// Bajo este ancho el nombre no se lee: quedan las líneas solas.
  static const double _minLabelWidth = 54;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final lineWidth = math.max(0.0, (width - _knob - _knobGap - 2 * _gap) / 3);
    final labels = board.stepLabels;
    final showLabels = labels.isNotEmpty && lineWidth >= _minLabelWidth;

    Widget step(int index) {
      final state = board.stepStates[index];
      final (line, text) = switch (state) {
        JobPhaseStepState.done => (scheme.primary, scheme.onSurfaceVariant),
        JobPhaseStepState.next => (
            scheme.primary.withValues(alpha: 0.35),
            scheme.onSurface
          ),
        JobPhaseStepState.waiting => (roles.warning.accent, scheme.onSurface),
        JobPhaseStepState.missing => (roles.danger.accent, scheme.onSurface),
        JobPhaseStepState.pending => (
            scheme.outlineVariant,
            scheme.onSurfaceVariant
          ),
      };
      final current =
          state != JobPhaseStepState.done && state != JobPhaseStepState.pending;
      return SizedBox(
        width: lineWidth,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: line,
                borderRadius: BorderRadius.circular(_bar / 2),
              ),
              child: SizedBox(width: lineWidth, height: _bar),
            ),
            if (showLabels) ...[
              const SizedBox(height: 3),
              Text(
                labels[index],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler:
                    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.1),
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: current ? FontWeight.w700 : FontWeight.w500,
                  color: text,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: height,
        child: Row(
          children: [
            for (var index = 0; index < 3; index++) ...[
              if (index > 0) const SizedBox(width: _gap),
              step(index),
            ],
            const SizedBox(width: _knobGap),
            SizedBox(
              width: _knob,
              child: board.knob == JobPhaseKnob.none
                  ? null
                  : _Knob(kind: board.knob, hot: hot, busy: busy),
            ),
          ],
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

/// Lo que dice la fase, con sus tres líneas debajo: «**Taller**  En cola ·
/// 10,7 h».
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
          SizedBox(
            width: width,
            // Si falta ancho se corta lo que se dice, nunca las horas.
            child: Row(
              children: [
                // Falta la aprobación de una fase que ya pasó.
                if (board.alert) ...[
                  Icon(
                    Icons.error_outline_rounded,
                    size: 14,
                    color: VinabikeThemeRoles.of(context).danger.accent,
                  ),
                  const SizedBox(width: 4),
                ],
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
          const SizedBox(height: 4),
          JobPhaseTrack(board: board, width: width, hot: hot, busy: busy),
        ],
      ),
    );
  }
}
