import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../../shared/widgets/main_layout.dart';
import '../services/shop_computer_controller.dart';
import 'shop_buttons.dart';

/// Sueldos, banco, contabilidad y usuarios en el computador del taller: se abren cuando
/// el dueño de la cuenta confirmó que es él, no con un toque en su nombre
/// ([ShopComputerController.opensSensitive]).
///
/// Lo que ya estaba abierto se tapa, no se bota: un pago a medio anotar sigue ahí al
/// confirmarse de nuevo. En cualquier otro equipo devuelve la página tal cual.
///
/// Cuida que nadie lea de pasada lo ajeno; lo que cada cuenta puede leer lo decide la
/// base.
class ShopPrivateGate extends StatefulWidget {
  const ShopPrivateGate({
    super.key,
    required this.location,
    required this.builder,
    this.frame,
  });

  final String location;
  final WidgetBuilder builder;

  /// El armazón de la página. Lo reemplaza una prueba.
  final Widget Function(String title, Widget child)? frame;

  @override
  State<ShopPrivateGate> createState() => _ShopPrivateGateState();
}

class _ShopPrivateGateState extends State<ShopPrivateGate> {
  /// La página conserva lo suyo aunque el cambio de cuenta se prenda con ella abierta.
  final _page = GlobalKey();
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopComputerController?>();
    final opens = shop?.opensSensitive ?? true;
    _opened = _opened || opens;
    final page = KeyedSubtree(
      key: _page,
      child: Builder(builder: widget.builder),
    );
    if (shop == null || opens && !shop.works) return page;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_opened)
          Offstage(
            offstage: !opens,
            child: TickerMode(
              enabled: opens,
              child: ExcludeFocus(excluding: !opens, child: page),
            ),
          ),
        if (!opens) _closed(shop),
      ],
    );
  }

  Widget _closed(ShopComputerController shop) {
    final title = getRouteTitle(widget.location);
    // Recién partiendo no se sabe todavía: la página, en blanco.
    final page = shop.works
        ? _Closed(title: title, shop: shop)
        : const SizedBox.expand();
    return widget.frame?.call(title, page) ??
        MainLayout(title: title, child: page);
  }
}

class _Closed extends StatelessWidget {
  const _Closed({required this.title, required this.shop});

  final String title;
  final ShopComputerController shop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final person = shop.atDesk;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Icon(Icons.lock_outline_rounded,
                size: 42, color: scheme.onSurface),
          ),
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 28,
                height: 1.15,
                letterSpacing: -.6,
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (person != null) ...[
            const SizedBox(height: 8),
            Text(
              'Se abre con la huella de ${person.firstName}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                letterSpacing: 0,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 300,
              child: ShopButton(
                key: const ValueKey('shop-private-ask'),
                label: 'Pedir a su teléfono',
                onPressed: () => unawaited(shop.ask(person, confirms: true)),
              ),
            ),
            const SizedBox(height: 6),
            ShopLink(
              key: const ValueKey('shop-private-password'),
              label: 'Usar contraseña',
              onPressed: () => shop.usePassword(person, confirms: true),
            ),
          ],
        ]),
      ),
    );
  }
}
