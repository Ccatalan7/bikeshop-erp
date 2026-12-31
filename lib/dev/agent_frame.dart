import 'package:flutter/material.dart';

/// El tamaño con que se dibuja la app de prueba, sin mover su ventana.
///
/// La ventana es del dueño, y con la pantalla del Mac bloqueada macOS no la deja
/// achicar: el 30-12-2026 no se pudo revisar un teléfono por eso. Sólo va en la
/// app de prueba (`main.dart`); lo cambia `app_control.sh view`.
class AgentFrame extends StatelessWidget {
  const AgentFrame({super.key, required this.child});

  final Widget child;

  /// Sin valor, el de la ventana.
  static final size = ValueNotifier<Size?>(null);

  /// Cuánto se achica [size] para entrar en [window]; nunca se agranda.
  static double scaleIn(Size window) => switch (size.value) {
        null => 1,
        final wanted => [
            1.0,
            window.width / wanted.width,
            window.height / wanted.height,
          ].reduce((a, b) => a < b ? a : b),
      };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Size?>(
        valueListenable: size,
        child: child,
        // Lo mismo con y sin tamaño: si cambiara lo que envuelve a la app, se
        // perdería la página abierta.
        builder: (context, wanted, child) {
          final window = MediaQuery.of(context);
          return MediaQuery(
            data: wanted == null
                ? window
                : window.copyWith(
                    size: wanted,
                    padding: EdgeInsets.zero,
                    viewPadding: EdgeInsets.zero,
                    viewInsets: EdgeInsets.zero,
                  ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: SizedBox.fromSize(
                size: wanted ?? window.size,
                child: child,
              ),
            ),
          );
        },
      );
}
