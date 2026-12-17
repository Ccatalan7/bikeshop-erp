import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// Cómo se ven los dibujos del asistente: un solo color para lo que se está
/// mirando y grises azulados para lo demás. Todo sale del tema, así que en
/// oscuro y con otra apariencia sigue valiendo.
@immutable
class AssistantDrawingLook {
  const AssistantDrawingLook._({
    required this.title,
    required this.figure,
    required this.body,
    required this.strongBody,
    required this.quiet,
    required this.tick,
    required this.surface,
    required this.panel,
    required this.track,
    required this.line,
    required this.axis,
    required this.ink,
    required this.quietInk,
    required this.strong,
    required this.rest,
    required this.second,
    required this.third,
    required this.faint,
    required this.bad,
    required this.badRest,
    required this.good,
    required this.heat,
    required this.touch,
  });

  factory AssistantDrawingLook.of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = DefaultTextStyle.of(context).style.copyWith(
      letterSpacing: 0,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    Color over(Color color, double amount) =>
        Color.lerp(scheme.surface, color, amount)!;
    // A mitad de camino entre claro y oscuro ninguna tinta se lee bien: ese
    // tramo se salta.
    Color legible(Color color, double amount) {
      var at = amount;
      while (at < 1 &&
          _best(over(color, at), scheme.onSurface, scheme.surface).$2 < 4.5) {
        at += 0.02;
      }
      return over(color, at);
    }

    final body = base.copyWith(
      fontSize: 13.8,
      height: 1.3,
      fontWeight: FontWeight.w500,
      color: scheme.onSurface,
    );
    return AssistantDrawingLook._(
      title: base.copyWith(
        fontSize: 15.4,
        height: 1.28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: scheme.onSurface,
      ),
      figure: base.copyWith(
        fontSize: 22,
        height: 1.15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.55,
        color: scheme.onSurface,
      ),
      body: body,
      strongBody: body.copyWith(fontWeight: FontWeight.w700),
      quiet: base.copyWith(
        fontSize: 13,
        height: 1.35,
        fontWeight: FontWeight.w400,
        color: scheme.onSurfaceVariant,
      ),
      tick: base.copyWith(
        fontSize: 11.4,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: scheme.onSurfaceVariant,
      ),
      surface: scheme.surface,
      panel: scheme.surfaceContainer,
      track: scheme.surfaceContainerHighest,
      line: roles.hairline,
      axis: Color.lerp(scheme.outlineVariant, scheme.onSurfaceVariant, 0.34)!,
      ink: scheme.onSurface,
      quietInk: scheme.onSurfaceVariant,
      strong: scheme.primary,
      rest: over(scheme.secondary, dark ? 0.44 : 0.44),
      second: over(scheme.secondary, dark ? 0.72 : 0.68),
      third: roles.chart.customer,
      faint: over(scheme.secondary, dark ? 0.34 : 0.3),
      bad: scheme.error,
      badRest: over(scheme.error, dark ? 0.46 : 0.4),
      good: roles.success.accent,
      heat: <Color>[
        Color.lerp(scheme.surface, scheme.surfaceContainerHighest, 0.55)!,
        for (final amount in dark
            ? const <double>[0.2, 0.34, 0.5, 0.7, 0.92]
            : const <double>[0.2, 0.36, 0.56, 0.78, 1])
          legible(dark ? scheme.primary : scheme.secondary, amount),
      ],
      touch: MediaQuery.sizeOf(context).width < 900,
    );
  }

  final TextStyle title;

  /// La cifra que se está mirando.
  final TextStyle figure;
  final TextStyle body;
  final TextStyle strongBody;
  final TextStyle quiet;
  final TextStyle tick;
  final Color surface;

  /// Lo que se abrió, un escalón más adentro.
  final Color panel;

  /// El carril vacío de una barra.
  final Color track;
  final Color line;

  /// La línea del cero.
  final Color axis;
  final Color ink;
  final Color quietInk;

  /// Lo elegido, o la serie de la que se habla.
  final Color strong;

  /// Las demás barras.
  final Color rest;
  final Color second;
  final Color third;
  final Color faint;

  /// Bajo cero.
  final Color bad;
  final Color badRest;
  final Color good;

  /// De nada a lo más cargado.
  final List<Color> heat;

  /// Con el dedo: las filas y los controles miden 48.
  final bool touch;

  double get rowHeight => touch ? 48 : 38;

  /// El color de la serie [index]: la primera es la protagonista.
  Color series(int index) => switch (index) {
        0 => strong,
        1 => second,
        2 => third,
        3 => rest,
        _ => faint,
      };

  Color bar({required bool negative, required bool selected}) =>
      negative ? (selected ? bad : badRest) : (selected ? strong : rest);

  /// En cuántas partes se gradúa un total: de más a menos oscuro.
  Color part(int index, int count) => Color.lerp(
        second,
        faint,
        count <= 1 ? 0 : (index / (count - 1)).clamp(0, 1),
      )!;

  /// La tinta que se lee sobre [color]: la del texto o la de la superficie.
  Color inkOn(Color color) => _best(color, ink, surface).$1;

  /// De las dos tintas, la que más contrasta, y cuánto.
  static (Color, double) _best(Color color, Color ink, Color surface) {
    double contrast(Color one) {
      final a = one.computeLuminance() + 0.05;
      final b = color.computeLuminance() + 0.05;
      return a > b ? a / b : b / a;
    }

    final onInk = contrast(ink);
    final onSurface = contrast(surface);
    return onInk >= onSurface ? (ink, onInk) : (surface, onSurface);
  }
}

/// Hasta dónde llega el eje: números redondos, y siempre desde el cero.
@immutable
class AssistantDrawingScale {
  const AssistantDrawingScale(this.low, this.high, this.step);

  factory AssistantDrawingScale.of(Iterable<double> values) {
    var low = 0.0;
    var high = 0.0;
    for (final value in values) {
      if (value < low) low = value;
      if (value > high) high = value;
    }
    final span = high - low == 0 ? 1.0 : high - low;
    // De dos a cuatro tramos redondos: gana el que deja menos aire arriba y,
    // si empatan, el de menos líneas.
    AssistantDrawingScale? best;
    for (final parts in const <int>[2, 3, 4]) {
      final step = _nice(span / parts);
      final one = AssistantDrawingScale(
        (low / step + 1e-9).floorToDouble() * step,
        (high / step - 1e-9).ceilToDouble() * step,
        step,
      );
      if (best == null || one.high - one.low < best.high - best.low) best = one;
    }
    return best!;
  }

  static double _nice(double rough) {
    var power = 1.0;
    while (power * 10 <= rough) {
      power *= 10;
    }
    while (power > rough) {
      power /= 10;
    }
    return const <double>[1, 2, 2.5, 5, 10]
            .firstWhere((nice) => nice * power >= rough * (1 - 1e-9)) *
        power;
  }

  final double low;
  final double high;
  final double step;

  double at(double value, double height) =>
      height - (value - low) / (high - low) * height;

  List<double> get ticks => <double>[
        for (var at = (low / step).round(); at * step <= high + step / 2; at++)
          at * step,
      ];
}
