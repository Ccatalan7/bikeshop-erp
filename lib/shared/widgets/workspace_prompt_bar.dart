import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

/// El armazón del ERP con sus avisos al pie.
///
/// En una pantalla táctil la página termina donde empiezan los avisos, aunque
/// coincidan dos o cambie su alto: ninguno tapa un botón. En el computador
/// flotan sobre la página: un corte de internet no mueve la tabla debajo del
/// mouse. Sin avisos, la página llega al borde en los dos.
class WorkspacePromptScaffold extends StatelessWidget {
  const WorkspacePromptScaffold({
    super.key,
    required this.body,
    required this.prompts,
  });

  final Widget body;
  final List<Widget> prompts;

  @override
  Widget build(BuildContext context) {
    final touch = switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    // Lo que la página recibe cuando no hay pie: con uno, aunque esté vacío,
    // el Scaffold le quita la zona de gestos y deja una franja sin pintar.
    final bare = MediaQuery.of(context).removeViewInsets(removeBottom: true);
    return Scaffold(
      extendBody: true,
      body: Builder(
        builder: (context) {
          final inner = MediaQuery.of(context);
          // Con `extendBody`, el alto del pie llega como borde inferior.
          final foot = inner.padding.bottom;
          final reserved = touch && foot > bare.padding.bottom ? foot : 0.0;
          return Padding(
            padding: EdgeInsets.only(bottom: reserved),
            child: MediaQuery(
              data: inner.copyWith(
                padding: inner.padding.copyWith(
                  bottom: reserved > 0 ? 0 : bare.padding.bottom,
                ),
                viewPadding: inner.viewPadding.copyWith(
                  bottom: reserved > 0 ? 0 : bare.viewPadding.bottom,
                ),
              ),
              child: body,
            ),
          );
        },
      ),
      bottomNavigationBar:
          WorkspacePromptBar(floating: !touch, children: prompts),
    );
  }
}

/// Los avisos del armazón, uno sobre otro.
class WorkspacePromptBar extends StatelessWidget {
  const WorkspacePromptBar({
    super.key,
    required this.children,
    this.floating = false,
  });

  final List<Widget> children;

  /// Sobre la página: lo que no es aviso deja pasar el clic.
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final prompts = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
    // El Scaffold descuenta el teclado del body. En bottomNavigationBar
    // todavía llega el inset real. Conservar los observadores mientras se
    // escribe para que el teclado no reinicie las comprobaciones de versión.
    return Visibility(
      visible: MediaQuery.viewInsetsOf(context).bottom == 0,
      maintainState: true,
      child: SafeArea(
        top: false,
        child: AnimatedSize(
          // Centrar conserva el botón al crecer el mensaje de instalación.
          alignment: Alignment.center,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: floating
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: prompts,
                )
              // En horizontal o con letra muy grande siempre queda página útil.
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height / 2,
                  ),
                  child: SingleChildScrollView(primary: false, child: prompts),
                ),
        ),
      ),
    );
  }
}
