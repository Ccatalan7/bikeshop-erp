import 'package:flutter/material.dart';

/// Lo que se puede agregar en una celda vacía: aparece al pasar el mouse por
/// la celda o al llegar con el teclado, y mientras tanto no se ve nada. El
/// lector de pantalla lo encuentra siempre.
class RevealOnHover extends StatefulWidget {
  const RevealOnHover({
    super.key,
    required this.child,
    this.minHeight = 40,
  });

  final Widget child;

  /// El alto que reacciona al mouse, aunque lo que aparece sea más bajo.
  final double minHeight;

  @override
  State<RevealOnHover> createState() => _RevealOnHoverState();
}

class _RevealOnHoverState extends State<RevealOnHover> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: Container(
          constraints: BoxConstraints(minHeight: widget.minHeight),
          alignment: Alignment.centerLeft,
          child: AnimatedOpacity(
            opacity: _hovered || _focused ? 1 : 0,
            duration: const Duration(milliseconds: 90),
            alwaysIncludeSemantics: true,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
