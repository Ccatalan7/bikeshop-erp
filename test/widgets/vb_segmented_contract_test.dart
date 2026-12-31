import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/themes/vinabike_theme_roles.dart';
import 'package:vinabike_erp/shared/widgets/vb_segmented.dart';

/// Contrato de `VbSegmented` en lo que no es aspecto: objetivo táctil,
/// selección con puntero y teclado, deshabilitados con su razón, semántica,
/// movimiento reducido y colores desde los roles del tema. Medidas, radios y
/// trazos son libres (`CLAUDE.md` «El diseño del ERP: sin reglas de aspecto»).
void main() {
  Widget host({
    required Widget child,
    Size size = const Size(1440, 900),
    AppearancePreset preset = AppearancePresets.pacific,
    Brightness brightness = Brightness.light,
    bool disableAnimations = false,
  }) {
    return MaterialApp(
      theme: AppTheme.resolve(preset: preset, brightness: brightness),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          disableAnimations: disableAnimations,
        ),
        child: Scaffold(body: Center(child: child)),
      ),
    );
  }

  List<VbSegmentedOption<String>> viewportOptions({
    bool desktopEnabled = true,
  }) {
    return [
      VbSegmentedOption<String>(
        value: 'desktop',
        label: 'Escritorio',
        enabled: desktopEnabled,
        disabledReason: desktopEnabled
            ? null
            : 'Escritorio es la base: aquí siempre se edita el valor común.',
      ),
      const VbSegmentedOption<String>(value: 'tablet', label: 'Tablet'),
      const VbSegmentedOption<String>(value: 'mobile', label: 'Móvil'),
    ];
  }

  double trackHeight(WidgetTester tester) {
    // The SizedBox that owns the segmented height sits inside the track
    // padding; its own box is the geometry under test.
    final sized = tester.widget<SizedBox>(
      find
          .descendant(
            of: find.byType(VbSegmented<String>),
            matching: find.byType(SizedBox),
          )
          .first,
    );
    return sized.height!;
  }

  group('objetivo táctil y densidad', () {
    testWidgets('touch 48 bajo 900 px lógicos, sin preguntar preferencia',
        (tester) async {
      await tester.pumpWidget(
        host(
          size: const Size(390, 844),
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: (_) {},
          ),
        ),
      );
      expect(trackHeight(tester), greaterThanOrEqualTo(48));
    });

    testWidgets('la densidad la decide el host, no el ancho de la caja local',
        (tester) async {
      // A 420 px inspector pane on a 1440 px desktop is a narrow box on a
      // pointer host: it keeps the desktop density.
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: (_) {},
          ),
        ),
      );
      final desktop = trackHeight(tester);
      await tester.pumpWidget(
        host(
          child: SizedBox(
            width: 420,
            child: VbSegmented<String>(
              options: viewportOptions(),
              value: 'desktop',
              onChanged: (_) {},
            ),
          ),
        ),
      );
      expect(trackHeight(tester), desktop);
    });

    testWidgets('rechaza conjuntos fuera de 2–5 opciones', (tester) async {
      for (final count in [1, 6]) {
        expect(
          () => VbSegmented<int>(
            options: [
              for (var index = 0; index < count; index++)
                VbSegmentedOption<int>(value: index, label: '$index'),
            ],
            value: 0,
            onChanged: (_) {},
          ),
          throwsAssertionError,
        );
      }
    });
  });

  group('selección con puntero', () {
    testWidgets('tocar un segmento habilitado emite su valor', (tester) async {
      final emitted = <String>[];
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: emitted.add,
          ),
        ),
      );

      await tester.tap(find.text('Móvil'));
      await tester.pumpAndSettle();
      expect(emitted, ['mobile']);
    });

    testWidgets('re-tocar el valor activo no emite', (tester) async {
      final emitted = <String>[];
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: emitted.add,
          ),
        ),
      );

      await tester.tap(find.text('Escritorio'));
      await tester.pumpAndSettle();
      expect(emitted, isEmpty);
    });

    testWidgets('un segmento deshabilitado no emite al tocarlo',
        (tester) async {
      final emitted = <String>[];
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(desktopEnabled: false),
            value: 'tablet',
            onChanged: emitted.add,
          ),
        ),
      );

      await tester.tap(find.text('Escritorio'));
      await tester.pumpAndSettle();
      expect(emitted, isEmpty);
    });
  });

  group('teclado', () {
    Future<void> pumpFocused(
      WidgetTester tester,
      List<String> emitted, {
      String value = 'tablet',
      bool desktopEnabled = true,
    }) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(desktopEnabled: desktopEnabled),
            value: value,
            onChanged: emitted.add,
          ),
        ),
      );
      final focusNode = tester
          .widget<Focus>(
            find
                .descendant(
                  of: find.byType(VbSegmented<String>),
                  matching: find.byType(Focus),
                )
                .first,
          )
          .focusNode!;
      focusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(focusNode.hasFocus, isTrue);
    }

    testWidgets('flecha derecha e izquierda cambian la selección',
        (tester) async {
      final emitted = <String>[];
      await pumpFocused(tester, emitted);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(emitted, ['mobile']);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(emitted, ['mobile', 'desktop']);
    });

    testWidgets('Home y End van a los extremos', (tester) async {
      final emitted = <String>[];
      await pumpFocused(tester, emitted);

      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(emitted.last, 'mobile');

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(emitted.last, 'desktop');
    });

    testWidgets('las flechas saltan los deshabilitados y no se salen del rango',
        (tester) async {
      final emitted = <String>[];
      await pumpFocused(
        tester,
        emitted,
        value: 'tablet',
        desktopEnabled: false,
      );

      // Escritorio está deshabilitado: la izquierda no tiene destino válido y
      // la selección no se sale del rango.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(emitted, isEmpty);

      // Home salta al primer habilitado, que es Tablet y ya está seleccionado.
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(emitted, isEmpty);

      // End sí tiene destino.
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(emitted, ['mobile']);
    });

    testWidgets('Enter y Espacio confirman sin duplicar emisión',
        (tester) async {
      final emitted = <String>[];
      await pumpFocused(tester, emitted);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(emitted, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(emitted, ['mobile']);
    });

    for (final (key, chosen) in [
      (LogicalKeyboardKey.arrowRight, 'desktop'),
      (LogicalKeyboardKey.arrowLeft, 'mobile'),
    ]) {
      testWidgets('sin elegir no marca ninguna, y ${key.keyLabel} parte',
          (tester) async {
        final handle = tester.ensureSemantics();
        final emitted = <String?>[];
        await tester.pumpWidget(host(
          child: VbSegmented<String?>(
            options: [
              for (final option in viewportOptions())
                VbSegmentedOption(value: option.value, label: option.label),
            ],
            value: null,
            onChanged: emitted.add,
          ),
        ));
        for (final label in ['Escritorio', 'Tablet', 'Móvil']) {
          expect(tester.getSemantics(find.text(label)),
              containsSemantics(isSelected: false),
              reason: label);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(emitted, isEmpty);
        await tester.sendKeyEvent(key);
        expect(emitted, [chosen]);
        handle.dispose();
      });
    }

    testWidgets('el grupo es un solo stop de Tab', (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: (_) {},
          ),
        ),
      );
      final focusables = tester
          .widgetList<Focus>(
            find.descendant(
              of: find.byType(VbSegmented<String>),
              matching: find.byType(Focus),
            ),
          )
          .where((focus) => focus.canRequestFocus)
          .toList();
      expect(focusables.length, 1);
    });
  });

  group('grupo deshabilitado', () {
    const groupReason =
        'Selecciona un bloque para elegir la vista que quieres editar.';

    testWidgets('onChanged nulo sin razón de grupo es un error de contrato',
        (tester) async {
      expect(
        () => VbSegmented<String>(
          options: viewportOptions(),
          value: 'desktop',
          onChanged: null,
        ),
        throwsAssertionError,
      );
    });

    testWidgets('una razón de grupo en blanco tampoco explica nada',
        (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: null,
            groupDisabledReason: '   ',
          ),
        ),
      );
      expect(tester.takeException(), isAssertionError);
    });

    testWidgets('la razón del grupo se muestra una sola vez', (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: null,
            groupDisabledReason: groupReason,
          ),
        ),
      );
      expect(find.text(groupReason), findsOneWidget);
    });

    testWidgets('ninguna semántica contiene la palabra null', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            groupLabel: 'Vista del sitio',
            options: viewportOptions(),
            value: 'desktop',
            onChanged: null,
            groupDisabledReason: groupReason,
          ),
        ),
      );

      for (final label in ['Escritorio', 'Tablet', 'Móvil']) {
        final node = tester.getSemantics(find.text(label));
        expect(
          node.label,
          isNot(contains('null')),
          reason: '$label no puede anunciar "null"',
        );
        expect(node.label, contains('No disponible'));
        expect(node.label, contains(groupReason));
        expect(node, containsSemantics(isEnabled: false));
      }
      handle.dispose();
    });

    testWidgets('el grupo inerte no toma foco ni responde al puntero',
        (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: null,
            groupDisabledReason: groupReason,
          ),
        ),
      );

      final focusNode = tester
          .widget<Focus>(
            find
                .descendant(
                  of: find.byType(VbSegmented<String>),
                  matching: find.byType(Focus),
                )
                .first,
          )
          .focusNode!;
      focusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(focusNode.hasFocus, isFalse);

      await tester.tap(find.text('Móvil'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('la razón por opción sobrevive cuando el grupo está activo',
        (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(desktopEnabled: false),
            value: 'tablet',
            onChanged: (_) {},
          ),
        ),
      );
      expect(find.textContaining('Escritorio es la base'), findsOneWidget);
      expect(find.text(groupReason), findsNothing);
    });
  });

  group('estado y semántica', () {
    testWidgets('el foco pinta el anillo desde VinabikeThemeRoles.focusRing',
        (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: (_) {},
          ),
        ),
      );
      final context = tester.element(find.byType(VbSegmented<String>));
      final roles = VinabikeThemeRoles.of(context);

      BoxDecoration trackDecoration() {
        return tester
            .widget<DecoratedBox>(
              find
                  .descendant(
                    of: find.byType(VbSegmented<String>),
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            )
            .decoration as BoxDecoration;
      }

      expect(
        (trackDecoration().border as Border).top.color,
        roles.neutral.border,
      );

      final focusNode = tester
          .widget<Focus>(
            find
                .descendant(
                  of: find.byType(VbSegmented<String>),
                  matching: find.byType(Focus),
                )
                .first,
          )
          .focusNode!;
      focusNode.requestFocus();
      await tester.pumpAndSettle();

      final border = trackDecoration().border as Border;
      expect(border.top.color, roles.focusRing);
      expect(border.top.width, VbSegmentedMetrics.focusRingWidth);
    });

    testWidgets('la razón del deshabilitado es texto, no sólo tooltip',
        (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(desktopEnabled: false),
            value: 'tablet',
            onChanged: (_) {},
          ),
        ),
      );
      expect(
        find.textContaining('Escritorio es la base'),
        findsOneWidget,
      );
      expect(find.byType(Tooltip), findsNothing);
    });

    testWidgets('exige razón para un segmento deshabilitado', (tester) async {
      expect(
        () => VbSegmentedOption<String>(
          value: 'x',
          label: 'X',
          enabled: false,
        ),
        throwsAssertionError,
      );
    });

    testWidgets('semántica anuncia grupo, seleccionado y deshabilitado',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            groupLabel: 'Vista del sitio',
            options: viewportOptions(desktopEnabled: false),
            value: 'tablet',
            onChanged: (_) {},
          ),
        ),
      );

      expect(find.bySemanticsLabel('Vista del sitio'), findsOneWidget);

      // `containsSemantics` verifica sólo lo declarado. `matchesSemantics` es
      // exhaustivo y fallaría por banderas que Flutter agrega entre versiones,
      // ajenas a este contrato.
      expect(
        tester.getSemantics(find.text('Tablet')),
        containsSemantics(
          label: 'Tablet',
          isButton: true,
          isSelected: true,
          isEnabled: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      );

      final disabled = tester.getSemantics(find.text('Escritorio'));
      expect(disabled, containsSemantics(isEnabled: false));
      expect(disabled.label, contains('No disponible'));
      expect(disabled.label, contains('Escritorio es la base'));
      handle.dispose();
    });

    testWidgets('el seleccionado se distingue sin depender del color',
        (tester) async {
      await tester.pumpWidget(
        host(
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'mobile',
            onChanged: (_) {},
          ),
        ),
      );
      final selected = tester.widget<Text>(find.text('Móvil'));
      final unselected = tester.widget<Text>(find.text('Tablet'));
      expect(selected.style!.fontWeight, FontWeight.w600);
      expect(
        unselected.style!.fontWeight,
        isNot(FontWeight.w600),
      );
    });

    testWidgets('disableAnimations acorta el motion a la duración reducida',
        (tester) async {
      await tester.pumpWidget(
        host(
          disableAnimations: true,
          child: VbSegmented<String>(
            options: viewportOptions(),
            value: 'desktop',
            onChanged: (_) {},
          ),
        ),
      );
      final container = tester
          .widgetList<AnimatedContainer>(
            find.descendant(
              of: find.byType(VbSegmented<String>),
              matching: find.byType(AnimatedContainer),
            ),
          )
          .first;
      expect(container.duration, VbSegmentedMetrics.motionReduced);
      expect(container.curve, VbSegmentedMetrics.motionCurve);
    });
  });

  group('matriz de roles · 6 presets × 2 brightness', () {
    testWidgets('la pista y el texto salen siempre de roles resueltos',
        (tester) async {
      for (final preset in AppearancePresets.all) {
        for (final brightness in Brightness.values) {
          await tester.pumpWidget(
            host(
              preset: preset,
              brightness: brightness,
              child: VbSegmented<String>(
                options: viewportOptions(),
                value: 'desktop',
                onChanged: (_) {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          final context = tester.element(find.byType(VbSegmented<String>));
          final roles = VinabikeThemeRoles.of(context);
          final scheme = Theme.of(context).colorScheme;

          final track = tester
              .widget<DecoratedBox>(
                find
                    .descendant(
                      of: find.byType(VbSegmented<String>),
                      matching: find.byType(DecoratedBox),
                    )
                    .first,
              )
              .decoration as BoxDecoration;
          expect(
            track.color,
            roles.neutral.container,
            reason: '${preset.code}/$brightness usa neutral.container',
          );

          final selected = tester.widget<Text>(find.text('Escritorio'));
          expect(
            selected.style!.color,
            scheme.onSurface,
            reason: '${preset.code}/$brightness usa onSurface',
          );
          final unselected = tester.widget<Text>(find.text('Tablet'));
          expect(
            unselected.style!.color,
            roles.neutral.accent,
            reason: '${preset.code}/$brightness usa neutral.accent',
          );
        }
      }
    });
  });
}
