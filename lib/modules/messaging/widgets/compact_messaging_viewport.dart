import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One surface/IME/system-inset boundary for the routed conversation and the
/// right-toolbar inbox on phones. Inherited app-bar ink must not cross it.
class CompactMessagingViewport extends StatelessWidget {
  const CompactMessagingViewport({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    // La tinta de los iconos del sistema sale del MISMO lienzo semántico que
    // pinta la franja; anotar un estilo que no corresponda al color de abajo es
    // lo que deja iconos claros sobre superficie clara.
    final canvasIsDark = colorScheme.surface.computeLuminance() < 0.5;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            canvasIsDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: canvasIsDark ? Brightness.dark : Brightness.light,
      ),
      child: IconButtonTheme(
        data: theme.iconButtonTheme,
        child: IconTheme(
          data: theme.iconTheme,
          child: Scaffold(
            // El Scaffold pinta la franja del sistema con la misma superficie del
            // encabezado, así no queda una costura de otro color arriba.
            backgroundColor: colorScheme.surface,
            body: SafeArea(
              // The embedded ChatWindow owns no system inset. Scaffold handles
              // the IME; SafeArea handles the status and gesture bars once.
              top: true,
              bottom: true,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
