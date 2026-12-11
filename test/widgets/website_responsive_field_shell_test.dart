import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/website/models/website_block_definition.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_erp/modules/website/models/website_responsive_field_state.dart';
import 'package:vinabike_erp/modules/website/widgets/responsive_field_shell.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_segmented.dart';
import 'package:vinabike_erp/shared/widgets/vb_status_badge.dart';

/// `ResponsiveFieldShell` contract.
///
/// The shell is the visible authority per field: the device being previewed
/// only supplies a default and can never hide which values the next change
/// writes. It says so with one button and with what it reads out, never with
/// a sentence under each control (owner, 2026-12-06).
void main() {
  const responsiveSchema = WebsiteBlockFieldSchema(
    key: 'blockHeight',
    label: 'Altura del bloque',
    type: WebsiteBlockFieldType.number,
    helpText: 'Alto visible de la sección.',
    responsivePolicy: WebsiteResponsivePropertyPolicy.perViewportGeometry,
  );

  const sharedSchema = WebsiteBlockFieldSchema(
    key: 'ctaHref',
    label: 'Destino del botón',
    type: WebsiteBlockFieldType.link,
    responsivePolicy: WebsiteResponsivePropertyPolicy.sharedOnly,
  );

  WebsiteAuthoringContext contextFor(
    WebsiteViewport viewport, {
    WebsiteAuthoringHostClass host = WebsiteAuthoringHostClass.desktop,
    WebsiteWriteScope scope = WebsiteWriteScope.viewport,
  }) {
    return WebsiteAuthoringContext(
      hostClass: host,
      previewViewport: viewport,
      writeScope: viewport == WebsiteViewport.desktop
          ? WebsiteWriteScope.shared
          : scope,
    );
  }

  WebsiteResolvedResponsiveValue<double> resolved({
    required WebsiteViewport viewport,
    bool isOverride = false,
    bool isLegacyOverride = false,
  }) {
    return WebsiteResolvedResponsiveValue<double>(
      shared: 420,
      value: isOverride ? 260 : 420,
      viewport: viewport,
      isOverride: isOverride,
      isLegacyOverride: isLegacyOverride,
    );
  }

  WebsiteResponsiveFieldState<double> stateFor({
    required WebsiteViewport viewport,
    WebsiteBlockFieldSchema schema = responsiveSchema,
    bool isOverride = false,
    bool isLegacyOverride = false,
    String? unavailableReason,
  }) {
    return WebsiteResponsiveFieldState<double>.resolve(
      schema: schema,
      context: contextFor(viewport),
      resolved: resolved(
        viewport: viewport,
        isOverride: isOverride,
        isLegacyOverride: isLegacyOverride,
      ),
      unavailableReason: unavailableReason,
    );
  }

  Widget host({
    required WebsiteResponsiveFieldState<double> state,
    VoidCallback? onCustomize,
    VoidCallback? onReset,
    Size size = const Size(1440, 900),
    bool disableAnimations = false,
    double? width,
  }) {
    return MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: Brightness.light,
      ),
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: disableAnimations),
        child: Scaffold(
          body: SizedBox(
            width: width ?? 420,
            child: ResponsiveFieldShell<double>(
              state: state,
              onCustomize: onCustomize,
              onReset: onReset,
              child: const SizedBox(height: 34, child: Text('control')),
            ),
          ),
        ),
      ),
    );
  }

  /// The words the panel shows: what the field is, its control and nothing
  /// else, for a state nobody has to act on.
  void expectsOnlyItsLabel(WidgetTester tester) {
    expect(
      tester.widgetList<Text>(find.byType(Text)).map((text) => text.data),
      unorderedEquals(<String>['Altura del bloque', 'control']),
    );
  }

  String readOut(WidgetTester tester) =>
      tester.getSemantics(find.byType(ResponsiveFieldShell<double>)).label;

  IconButton deviceButton(WidgetTester tester, Key key) =>
      tester.widget<IconButton>(find.byKey(key));

  group('los seis estados', () {
    testWidgets('Común en escritorio: sólo su nombre, y escribe el común',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.desktop),
          onCustomize: () {},
          onReset: () {},
        ),
      );

      expectsOnlyItsLabel(tester);
      expect(readOut(tester), contains('Común'));
      expect(readOut(tester), contains('los valores comunes'));
      expect(find.byKey(ResponsiveFieldShell.customizeActionKey), findsNothing);
      expect(find.byKey(ResponsiveFieldShell.resetActionKey), findsNothing);
      handle.dispose();
    });

    testWidgets('Heredado en móvil: un botón del teléfono, sin relleno',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.mobile),
          onCustomize: () {},
          onReset: () {},
        ),
      );

      expectsOnlyItsLabel(tester);
      expect(readOut(tester), contains('Heredado'));
      expect(readOut(tester), contains('la vista móvil'));
      final button = deviceButton(
        tester,
        ResponsiveFieldShell.customizeActionKey,
      );
      expect(button.tooltip, 'Sólo en Móvil');
      expect(button.style?.backgroundColor?.resolve(const {}), isNull);
      expect(find.byKey(ResponsiveFieldShell.resetActionKey), findsNothing);
      handle.dispose();
    });

    testWidgets('Personalizado: el mismo botón, relleno, lo deshace',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            isOverride: true,
          ),
          onCustomize: () {},
          onReset: () {},
        ),
      );

      expectsOnlyItsLabel(tester);
      expect(readOut(tester), contains('Personalizado para Móvil'));
      final button = deviceButton(tester, ResponsiveFieldShell.resetActionKey);
      expect(button.tooltip, 'Igual que en los demás');
      expect(button.style?.backgroundColor?.resolve(const {}), isNotNull);
      expect(find.byKey(ResponsiveFieldShell.customizeActionKey), findsNothing);
      handle.dispose();
    });

    testWidgets('Siempre común: nunca ofrece uno propio', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            schema: sharedSchema,
          ),
          onCustomize: () {},
          onReset: () {},
        ),
      );

      expect(readOut(tester), contains('Siempre común'));
      // Aunque se mire el teléfono, lo que cambia es de todos.
      expect(readOut(tester), contains('los valores comunes'));
      expect(find.text('Siempre común'), findsNothing);
      expect(find.byKey(ResponsiveFieldShell.customizeActionKey), findsNothing);
      expect(find.byKey(ResponsiveFieldShell.resetActionKey), findsNothing);
      handle.dispose();
    });

    testWidgets(
        'Configuración móvil anterior: explica y no escribe en silencio',
        (tester) async {
      await tester.pumpWidget(
        host(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            isOverride: true,
            isLegacyOverride: true,
          ),
          onCustomize: () {},
          onReset: () {},
        ),
      );

      expect(find.text('Configuración móvil anterior'), findsOneWidget);
      // La salida es explícita: quitarla, nunca una escritura implícita.
      expect(find.byKey(ResponsiveFieldShell.resetActionKey), findsOneWidget);
      expect(find.byKey(ResponsiveFieldShell.customizeActionKey), findsNothing);
    });

    testWidgets('No disponible: da la razón y no ofrece escritura',
        (tester) async {
      await tester.pumpWidget(
        host(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            unavailableReason: 'Este bloque no tiene imagen todavía.',
          ),
          onCustomize: () {},
          onReset: () {},
        ),
      );

      expect(find.text('Este bloque no tiene imagen todavía.'), findsOneWidget);
      expect(find.byKey(ResponsiveFieldShell.customizeActionKey), findsNothing);
      expect(find.byKey(ResponsiveFieldShell.resetActionKey), findsNothing);
    });

    testWidgets('la ayuda va en un toque, no debajo del control',
        (tester) async {
      await tester.pumpWidget(
        host(state: stateFor(viewport: WebsiteViewport.desktop)),
      );

      expect(find.text('Alto visible de la sección.'), findsNothing);
      final help = tester.widget<Tooltip>(
        find.descendant(
          of: find.byType(ResponsiveFieldHelp),
          matching: find.byType(Tooltip),
        ),
      );
      expect(help.message, 'Alto visible de la sección.');
      await tester.tap(find.byType(ResponsiveFieldHelp));
      await tester.pumpAndSettle();
      expect(find.text('Alto visible de la sección.'), findsOneWidget);
    });
  });

  group('callbacks exactos', () {
    testWidgets('personalizar llama sólo onCustomize', (tester) async {
      var customize = 0;
      var reset = 0;
      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.mobile),
          onCustomize: () => customize++,
          onReset: () => reset++,
        ),
      );

      await tester.tap(find.byKey(ResponsiveFieldShell.customizeActionKey));
      await tester.pumpAndSettle();
      expect(customize, 1);
      expect(reset, 0);
    });

    testWidgets('restablecer llama sólo onReset', (tester) async {
      var customize = 0;
      var reset = 0;
      await tester.pumpWidget(
        host(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            isOverride: true,
          ),
          onCustomize: () => customize++,
          onReset: () => reset++,
        ),
      );

      await tester.tap(find.byKey(ResponsiveFieldShell.resetActionKey));
      await tester.pumpAndSettle();
      expect(reset, 1);
      expect(customize, 0);
    });

    testWidgets('sin callback no se pinta una acción muerta', (tester) async {
      await tester.pumpWidget(
        host(state: stateFor(viewport: WebsiteViewport.mobile)),
      );
      expect(find.byType(IconButton), findsNothing);
    });
  });

  group('escritorio, tablet y móvil', () {
    testWidgets('Común y Móvil nunca se ven ni se anuncian igual',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.desktop),
          onCustomize: () {},
        ),
      );
      final desktop = readOut(tester);
      expect(find.byType(IconButton), findsNothing);

      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.mobile),
          onCustomize: () {},
        ),
      );
      await tester.pumpAndSettle();

      expect(readOut(tester), isNot(desktop));
      expect(find.byType(IconButton), findsOneWidget);
      handle.dispose();
    });

    testWidgets('lo que se va a cambiar sólo en el teléfono lleva el acento',
        (tester) async {
      Color? colorOf(WidgetTester tester) => deviceButton(
            tester,
            ResponsiveFieldShell.customizeActionKey,
          ).style?.foregroundColor?.resolve(const {});

      WebsiteResponsiveFieldState<double> arming(WebsiteWriteScope scope) =>
          WebsiteResponsiveFieldState<double>.resolve(
            schema: responsiveSchema,
            context: contextFor(WebsiteViewport.mobile, scope: scope),
            resolved: resolved(viewport: WebsiteViewport.mobile),
          );

      await tester.pumpWidget(
        host(state: arming(WebsiteWriteScope.shared), onCustomize: () {}),
      );
      final everyone = colorOf(tester);
      await tester.pumpWidget(
        host(state: arming(WebsiteWriteScope.viewport), onCustomize: () {}),
      );
      expect(colorOf(tester), isNot(everyone));
    });

    testWidgets('tablet lleva su propio botón', (tester) async {
      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.tablet),
          onCustomize: () {},
        ),
      );
      final button = deviceButton(
        tester,
        ResponsiveFieldShell.customizeActionKey,
      );
      expect(button.tooltip, 'Sólo en Tablet');
      expect((button.icon as Icon).icon, Icons.tablet_mac_rounded);
    });
  });

  group('composición compacta', () {
    testWidgets('no desborda a 320 px con el estado más largo', (tester) async {
      await tester.pumpWidget(
        host(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            isOverride: true,
            isLegacyOverride: true,
          ),
          onReset: () {},
          size: const Size(320, 720),
          width: 320,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Configuración móvil anterior'), findsOneWidget);
      expect(find.byKey(ResponsiveFieldShell.resetActionKey), findsOneWidget);
    });

    testWidgets('bajo 900 la acción alcanza el target táctil de 48',
        (tester) async {
      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.mobile),
          onCustomize: () {},
          size: const Size(390, 844),
          width: 390,
        ),
      );
      final size = tester.getSize(
        find.byKey(ResponsiveFieldShell.customizeActionKey),
      );
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
    });

    testWidgets('en escritorio no agranda la línea de su nombre',
        (tester) async {
      await tester.pumpWidget(
        host(state: stateFor(viewport: WebsiteViewport.desktop)),
      );
      final line = tester.getSize(find.byType(ResponsiveFieldShell<double>));
      await tester.pumpWidget(
        host(
          state: stateFor(viewport: WebsiteViewport.mobile),
          onCustomize: () {},
        ),
      );
      expect(
        tester.getSize(find.byType(ResponsiveFieldShell<double>)).height,
        line.height,
      );
    });
  });

  group('estados que no permiten escritura silenciosa', () {
    /// A real interactive control, not a placeholder: the contract is about
    /// what the user can actually operate.
    Widget interactiveHost({
      required WebsiteResponsiveFieldState<double> state,
      required VoidCallback onChildPressed,
      required FocusNode childFocus,
      VoidCallback? onReset,
    }) {
      return MaterialApp(
        theme: AppTheme.resolve(
          preset: AppearancePresets.pacific,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 420,
            child: ResponsiveFieldShell<double>(
              state: state,
              onReset: onReset,
              child: ElevatedButton(
                focusNode: childFocus,
                onPressed: onChildPressed,
                child: const Text('editar valor'),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('No disponible: ni puntero ni teclado alcanzan el control',
        (tester) async {
      var childTaps = 0;
      final childFocus = FocusNode();
      addTearDown(childFocus.dispose);

      await tester.pumpWidget(
        interactiveHost(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            unavailableReason: 'Este bloque no tiene imagen todavía.',
          ),
          onChildPressed: () => childTaps++,
          childFocus: childFocus,
        ),
      );

      // El valor sigue visible: es la evidencia para decidir.
      expect(find.text('editar valor'), findsOneWidget);

      await tester.tap(find.text('editar valor'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(childTaps, 0);

      childFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(childFocus.hasFocus, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(childTaps, 0);

      // Y no ofrece ninguna acción propia.
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('Configuración móvil anterior: sólo Restablecer opera',
        (tester) async {
      var childTaps = 0;
      var resets = 0;
      final childFocus = FocusNode();
      addTearDown(childFocus.dispose);

      await tester.pumpWidget(
        interactiveHost(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            isOverride: true,
            isLegacyOverride: true,
          ),
          onChildPressed: () => childTaps++,
          childFocus: childFocus,
          onReset: () => resets++,
        ),
      );

      expect(find.text('editar valor'), findsOneWidget);

      await tester.tap(find.text('editar valor'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(childTaps, 0);

      childFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(childFocus.hasFocus, isFalse);

      await tester.tap(find.byKey(ResponsiveFieldShell.resetActionKey));
      await tester.pumpAndSettle();
      expect(resets, 1);
      expect(childTaps, 0);
    });

    testWidgets('el control bloqueado no anuncia una acción que no hace nada',
        (tester) async {
      final handle = tester.ensureSemantics();
      final childFocus = FocusNode();
      addTearDown(childFocus.dispose);

      await tester.pumpWidget(
        interactiveHost(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            unavailableReason: 'Este bloque no tiene imagen todavía.',
          ),
          onChildPressed: () {},
          childFocus: childFocus,
        ),
      );

      final node = tester.getSemantics(
        find.byType(ResponsiveFieldShell<double>),
      );
      expect(node.label, contains('No disponible'));
      expect(node.label, isNot(contains('editar valor')));
      handle.dispose();
    });

    testWidgets('Común, Heredado y Personalizado dejan el control operable',
        (tester) async {
      for (final state in <WebsiteResponsiveFieldState<double>>[
        stateFor(viewport: WebsiteViewport.desktop),
        stateFor(viewport: WebsiteViewport.mobile),
        stateFor(viewport: WebsiteViewport.mobile, isOverride: true),
        stateFor(viewport: WebsiteViewport.mobile, schema: sharedSchema),
      ]) {
        var childTaps = 0;
        final childFocus = FocusNode();

        await tester.pumpWidget(
          interactiveHost(
            state: state,
            onChildPressed: () => childTaps++,
            childFocus: childFocus,
            onReset: () {},
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('editar valor'));
        await tester.pumpAndSettle();
        expect(childTaps, 1, reason: '${state.status.name} debe ser operable');

        childFocus.requestFocus();
        await tester.pumpAndSettle();
        expect(
          childFocus.hasFocus,
          isTrue,
          reason: '${state.status.name} debe aceptar foco',
        );
        childFocus.dispose();
      }
    });
  });

  group('semántica y motion', () {
    testWidgets('la semántica contiene label, estado y scope', (tester) async {
      final handle = tester.ensureSemantics();
      final state = stateFor(
        viewport: WebsiteViewport.mobile,
        isOverride: true,
      );
      await tester.pumpWidget(host(state: state, onReset: () {}));

      final node =
          tester.getSemantics(find.byType(ResponsiveFieldShell<double>));
      expect(node.label, contains('Altura del bloque'));
      expect(node.label, contains('Personalizado para Móvil'));
      expect(node.label, contains('la vista móvil'));
      // El resumen del shell encabeza el nodo; la semántica propia del control
      // hijo se suma después y debe seguir anunciándose.
      expect(node.label, startsWith(state.semanticSummary));
      expect(node.label, contains('control'));
      handle.dispose();
    });

    testWidgets('la semántica del estado no disponible lleva su razón',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          state: stateFor(
            viewport: WebsiteViewport.mobile,
            unavailableReason: 'Este bloque no tiene imagen todavía.',
          ),
        ),
      );
      final node =
          tester.getSemantics(find.byType(ResponsiveFieldShell<double>));
      expect(node.label, contains('No disponible'));
      expect(node.label, contains('Este bloque no tiene imagen todavía.'));
      handle.dispose();
    });

    testWidgets('el motion del estado usa 120 ms, o 80 sin animaciones',
        (tester) async {
      for (final (still, duration) in [
        (false, VbSegmentedMetrics.motionFast),
        (true, VbSegmentedMetrics.motionReduced),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.resolve(
              preset: AppearancePresets.pacific,
              brightness: Brightness.light,
            ),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: still),
              child: Scaffold(
                body: ResponsiveFieldAttribution<double>(
                  state: stateFor(
                    viewport: WebsiteViewport.mobile,
                    isOverride: true,
                  ),
                ),
              ),
            ),
          ),
        );
        final switcher = tester.widget<AnimatedSwitcher>(
          find.byType(AnimatedSwitcher),
        );
        expect(switcher.duration, duration);
        expect(switcher.switchInCurve, VbSegmentedMetrics.motionCurve);
      }
    });

    testWidgets('el estado que es de todos no pone una etiqueta',
        (tester) async {
      for (final (state, label) in [
        (stateFor(viewport: WebsiteViewport.desktop), null),
        (stateFor(viewport: WebsiteViewport.mobile), null),
        (
          stateFor(viewport: WebsiteViewport.mobile, schema: sharedSchema),
          null
        ),
        (
          stateFor(viewport: WebsiteViewport.mobile, isOverride: true),
          'Personalizado para Móvil'
        ),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.resolve(
              preset: AppearancePresets.pacific,
              brightness: Brightness.light,
            ),
            home: Scaffold(
              body: ResponsiveFieldAttribution<double>(state: state),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (label == null) {
          expect(find.byType(VbStatusBadge), findsNothing);
        } else {
          expect(find.text(label), findsOneWidget);
        }
      }
    });
  });
}
