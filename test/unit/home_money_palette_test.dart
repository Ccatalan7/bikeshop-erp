import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';

/// La plata del Inicio sale del tema elegido (dueño, 2026-12-18): cada tema
/// trae a mano su pareja de ventas y gastos y las ocho categorías del anillo,
/// en claro y en oscuro.
void main() {
  double luminance(Color c) => c.computeLuminance();
  double contrast(Color a, Color b) {
    final la = luminance(a);
    final lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  for (final preset in AppearancePresets.all) {
    for (final brightness in Brightness.values) {
      test('${preset.name} ${brightness.name}: su propia plata', () {
        final theme = AppTheme.resolve(preset: preset, brightness: brightness);
        final roles = theme.extension<VinabikeThemeRoles>()!;
        final chart = roles.chart;
        final seed = preset.contentSeedFor(brightness).money!;

        expect(chart.sales, seed.sales);
        expect(chart.spend, seed.spend);
        expect(chart.categories, hasLength(8));
        expect(chart.sales, isNot(chart.spend));

        // Una barra se distingue de la tarjeta (WCAG 1.4.11: 3:1).
        final surface = theme.colorScheme.surface;
        expect(contrast(chart.sales, surface), greaterThanOrEqualTo(3),
            reason: 'ventas contra la tarjeta');
        expect(contrast(chart.salesDeep, surface), greaterThanOrEqualTo(3),
            reason: 'el pie de ventas contra la tarjeta');

        // Ventas y gastos no se confunden por luz: uno es claramente más
        // claro u oscuro, o de otro tono.
        final hueGap = (HSLColor.fromColor(chart.sales).hue -
                HSLColor.fromColor(chart.spend).hue)
            .abs();
        expect(math.min(hueGap, 360 - hueGap), greaterThan(60),
            reason: 'ventas y gastos van en tonos lejanos');

        // El ícono de la franja se lee sobre el menú del tema.
        expect(contrast(roles.shell.glyph, roles.shell.canvas),
            greaterThanOrEqualTo(4.5));
      });
    }
  }

  test('un tema sin plata propia usa la de Vinabike', () {
    final theme = AppTheme.resolve(
      preset: AppearancePresets.language,
      brightness: Brightness.light,
    );
    expect(
      theme.extension<VinabikeThemeRoles>()!.chart.sales,
      AppearancePresets.vinabike.light.money!.sales,
    );
  });
}
