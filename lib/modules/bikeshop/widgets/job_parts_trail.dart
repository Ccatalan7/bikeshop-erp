import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../purchases/widgets/stock_controls.dart' show stockUrgentInk;
import '../models/job_parts_copy.dart';

/// El recorrido de un repuesto, de arriba abajo: el día, un punto y qué pasó. Lo
/// que ya pasó va lleno; lo que viene, vacío.
class JobPartsTrail extends StatelessWidget {
  const JobPartsTrail({super.key, required this.moments, required this.now});

  final List<JobPartMoment> moments;
  final DateTime now;

  static const double _dates = 46;
  static const double _rail = 13;

  static const TextStyle _dayStyle = TextStyle(
    fontSize: 12.8,
    height: 1.4,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// La columna mide lo que mide el día más ancho, con la letra de la persona:
  /// con un ancho fijo, «mar 15» no cabía y el número se perdía.
  double _datesWidth(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(_dayStyle);
    final scaler = MediaQuery.textScalerOf(context);
    var width = _dates;
    for (final moment in moments) {
      final at = moment.at;
      if (at == null) continue;
      final painter = TextPainter(
        text: TextSpan(text: jobPartShortDay(at, now: now), style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      width = math.max(width, painter.width.ceilToDouble());
      painter.dispose();
    }
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final dates = _datesWidth(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, moment) in moments.indexed)
          _Moment(
            moment: moment,
            now: now,
            dates: dates,
            before: index == 0 ? null : moments[index - 1].state,
            last: index == moments.length - 1,
          ),
      ],
    );
  }
}

class _Moment extends StatelessWidget {
  const _Moment({
    required this.moment,
    required this.now,
    required this.dates,
    required this.before,
    required this.last,
  });

  final JobPartMoment moment;
  final DateTime now;
  final double dates;
  final JobPartMomentState? before;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final state = moment.state;
    final late = state == JobPartMomentState.late;
    final ahead = state == JobPartMomentState.next;
    final current = state == JobPartMomentState.now;
    final urgent = stockUrgentInk(context);
    final ink = late
        ? urgent
        : current
            ? scheme.primary
            : ahead
                ? scheme.onSurfaceVariant
                : scheme.onSurface;
    final day = moment.at == null ? '' : jobPartShortDay(moment.at!, now: now);
    return Semantics(
      label: [
        if (day.isNotEmpty) day,
        moment.label,
        if (moment.detail case final detail?) detail,
      ].join(', '),
      excludeSemantics: true,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: dates,
              child: Text(
                day,
                textAlign: TextAlign.right,
                maxLines: 1,
                softWrap: false,
                style: JobPartsTrail._dayStyle.copyWith(
                  color: current || late ? ink : scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 11),
            SizedBox(
              width: JobPartsTrail._rail,
              child: CustomPaint(
                painter: _RailPainter(
                  state: state,
                  ink: late
                      ? roles.warning.accent
                      : current
                          ? scheme.primary
                          : ahead
                              ? scheme.outline
                              : scheme.onSurface,
                  ground: scheme.surface,
                  above: before == null
                      ? null
                      : before == JobPartMomentState.done
                          ? scheme.onSurface
                          : scheme.outlineVariant,
                  below: last
                      ? null
                      : state == JobPartMomentState.done
                          ? scheme.onSurface
                          : scheme.outlineVariant,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      moment.label,
                      style: TextStyle(
                        fontSize: 13.8,
                        height: 1.3,
                        fontWeight: ahead ? FontWeight.w500 : FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    if (moment.detail case final detail?)
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.35,
                          fontWeight: late ? FontWeight.w700 : null,
                          color: late ? urgent : scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailPainter extends CustomPainter {
  const _RailPainter({
    required this.state,
    required this.ink,
    required this.ground,
    required this.above,
    required this.below,
  });

  final JobPartMomentState state;
  final Color ink;
  final Color ground;
  final Color? above;
  final Color? below;

  /// A la altura de la primera línea del texto.
  static const double _center = 9;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = Offset(size.width / 2, _center);
    Paint line(Color color) => Paint()
      ..color = color
      ..strokeWidth = 1.6;
    if (above case final color?) {
      canvas.drawLine(Offset(middle.dx, 0), middle, line(color));
    }
    if (below case final color?) {
      canvas.drawLine(middle, Offset(middle.dx, size.height), line(color));
    }
    switch (state) {
      case JobPartMomentState.done:
        canvas.drawCircle(middle, 4.6, Paint()..color = ink);
      case JobPartMomentState.late:
        canvas
          ..drawCircle(middle, 6.4, Paint()..color = ground)
          ..drawCircle(middle, 5.4, Paint()..color = ink);
      case JobPartMomentState.now:
        canvas
          ..drawCircle(middle, 6.4, Paint()..color = ink)
          ..drawCircle(middle, 3.6, Paint()..color = ground);
      case JobPartMomentState.next:
        canvas
          ..drawCircle(middle, 5.2, Paint()..color = ink)
          ..drawCircle(middle, 3.7, Paint()..color = ground);
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.state != state ||
      old.ink != ink ||
      old.ground != ground ||
      old.above != above ||
      old.below != below;
}
