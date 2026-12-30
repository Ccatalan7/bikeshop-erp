import 'package:flutter/material.dart';

/// La franja de arriba de una lista: qué se busca y qué se hace.
///
/// En una línea cuando cabe. En un teléfono el buscador toma la línea entera y
/// los botones siguen debajo, cada uno completo: puestos en una fila fija se
/// montaban unos sobre otros (Categorías) o dejaban el buscador del ancho de su
/// lupa (Licencias).
///
/// No lleva el título de la página: ése lo pone el marco, y aquí saldría dos
/// veces.
class PageTools extends StatelessWidget {
  const PageTools({
    super.key,
    this.lead,
    this.search,
    this.tools = const <Widget>[],
    this.oneLineFrom = 640,
  });

  /// El dato de la lista («14 estados») o lo que elige qué muestra (la semana).
  final Widget? lead;
  final Widget? search;

  /// Filtros, vistas y, al final, el botón principal.
  final List<Widget> tools;

  /// Desde qué ancho entra todo en una línea.
  final double oneLineFrom;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth >= oneLineFrom ? _oneLine() : _stacked(),
        ),
      ),
    );
  }

  Widget _oneLine() => Row(
        children: [
          if (lead != null) ...[lead!, const SizedBox(width: 16)],
          if (search != null) Expanded(child: search!) else const Spacer(),
          for (final tool in tools) ...[const SizedBox(width: 8), tool],
        ],
      );

  Widget _stacked() {
    final rows = <Widget>[
      if (lead != null) lead!,
      if (search != null) search!,
      if (tools.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: tools,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: rows,
    );
  }
}
