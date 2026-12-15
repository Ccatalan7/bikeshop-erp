import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/app_button.dart';

/// El texto de un botón lleno se lee en todos los temas. En los oscuros el
/// acento es claro y «Guardar» salía blanco sobre blanco (2026-12-15).
void main() {
  double contrast(Color a, Color b) {
    final (first, second) = (a.computeLuminance(), b.computeLuminance());
    final (light, dark) = first > second ? (first, second) : (second, first);
    return (light + 0.05) / (dark + 0.05);
  }

  for (final preset in AppearancePresets.all) {
    for (final brightness in Brightness.values) {
      testWidgets('${preset.code} ${brightness.name}', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.resolve(preset: preset, brightness: brightness),
            home: Scaffold(
              body: Column(
                children: [
                  for (final type in [ButtonType.primary, ButtonType.secondary])
                    AppButton(
                      text: type.name,
                      icon: Icons.save_outlined,
                      type: type,
                      onPressed: () {},
                    ),
                ],
              ),
            ),
          ),
        );
        for (final type in [ButtonType.primary, ButtonType.secondary]) {
          final button = tester.widget<ElevatedButton>(
            find.ancestor(
              of: find.text(type.name),
              matching: find.byType(ElevatedButton),
            ),
          );
          final background = button.style!.backgroundColor!.resolve({})!;
          final text = button.style!.foregroundColor!.resolve({})!;
          expect(
            contrast(background, text),
            greaterThanOrEqualTo(4.5),
            reason: '$type: $text sobre $background',
          );
        }
      });
    }
  }
}
