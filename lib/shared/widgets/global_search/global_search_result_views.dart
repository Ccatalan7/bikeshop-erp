import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/rendering.dart' show FlexParentData, RenderFlex;

import '../../../modules/purchases/widgets/brand_mark.dart';
import '../../services/global_search/global_search_entry.dart';
import '../../services/global_search/global_search_previews.dart';
import '../../services/image_service.dart';
import '../../themes/vinabike_theme_roles.dart';

/// Las piezas que dibujan un resultado, compartidas por las dos formas en que
/// el buscador se presenta: el panel centrado de `⌘K` y la lista bajo el campo
/// del inicio.
///
/// Existen separadas por una razón medida, no por estética: mientras el inicio
/// abría el panel centrado, cada tecla escrita durante la transición de 200 ms
/// se perdía, porque el foco viajaba de un campo a otro. La lista del inicio
/// dejó de ser otra superficie y pasó a ser la **misma fila** bajo el campo que
/// ya tiene el foco, así que no hay traspaso que perder.
///
/// Valores: alto de fila 48 (objetivo táctil), radio de la marca 6. La fila
/// elegida no se pinta en la fila: la pinta [GlobalSearchSelectionList], una
/// sola marca que se desliza. Ningún hex entra acá.

/// Objetivo táctil.
const double kGlobalSearchRowHeight = 48;

/// Radio de la marca.
const double kGlobalSearchRowRadius = 6;

/// Dónde cae la marca dentro de cada fila de una [GlobalSearchSelectionList].
const EdgeInsets kGlobalSearchRowInset =
    EdgeInsets.symmetric(horizontal: 6, vertical: 1);

/// El ↵ que lleva la marca, y el hueco que cada fila le deja a la derecha.
const double kGlobalSearchReturnGlyphSize = 15;

/// `F-05` · `fast 120`.
const Duration kGlobalSearchFast = Duration(milliseconds: 120);

/// `F-05` · la única curva del ERP.
const Cubic kGlobalSearchCurve = Cubic(0.22, 1, 0.36, 1);

class GlobalSearchGroupHeader extends StatelessWidget {
  const GlobalSearchGroupHeader({super.key, required this.title, this.count});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
      child: Row(
        children: [
          Text(
            title.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color:
                  roles?.faintForeground ?? theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          if (count != null && count! > 0) ...[
            const SizedBox(width: 6),
            Text(
              '$count',
              style: theme.textTheme.labelSmall?.copyWith(
                color: roles?.faintForeground ??
                    theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// «Mostrando «darinka»»: lo escrito tenía una letra mal puesta y no
/// encontraba nada, y el servidor buscó la palabra del taller más parecida.
/// Va arriba de las filas y no se elige.
class GlobalSearchCorrectionLine extends StatelessWidget {
  const GlobalSearchCorrectionLine({super.key, required this.searched});

  final String searched;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    final faint = roles?.faintForeground ?? theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
      child: Row(
        children: [
          Icon(Icons.spellcheck_rounded, size: 15, color: faint),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Mostrando '),
                  TextSpan(
                    text: '«$searched»',
                    style: TextStyle(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: faint),
            ),
          ),
        ],
      ),
    );
  }
}

class GlobalSearchResultRow extends StatelessWidget {
  const GlobalSearchResultRow({
    super.key,
    required this.entry,
    required this.height,
    required this.transition,
    required this.isHighlighted,
    required this.onTap,
    this.previews,
    this.onHover,
  });

  final GlobalSearchEntry entry;
  final double height;

  /// Lo que tarda el icono en tomar el color de la fila elegida.
  final Duration transition;
  final bool isHighlighted;
  final VoidCallback onTap;

  /// El puntero se movió sobre la fila: pasa a ser la que abre Enter, como en
  /// cualquier lista de opciones.
  final VoidCallback? onHover;

  /// Quién resuelve la miniatura de un archivo recibido. `null` en pruebas y
  /// en superficies que no la necesitan: la fila cae al icono.
  final GlobalSearchPreviews? previews;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = entry.subtitle;
    final emphasis = entry.emphasis;

    return _GlobalSearchRowTarget(
      selected: isHighlighted,
      onTap: onTap,
      onHover: onHover,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              GlobalSearchThumbnail(
                entry: entry,
                previews: previews,
                selected: isHighlighted,
                transition: transition,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // El título no cambia de grosor al elegirse: el cambio de
                    // golpe de 500 a 600 hacía saltar las letras de dos filas
                    // cada vez que la marca pasaba.
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    if ((subtitle != null && subtitle.isNotEmpty) ||
                        emphasis != null)
                      Text.rich(
                        TextSpan(
                          children: [
                            // La plata va primero y con más peso: es lo que
                            // se busca con la vista en una lista de gastos.
                            if (emphasis != null)
                              TextSpan(
                                text: emphasis,
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            if (emphasis != null &&
                                subtitle != null &&
                                subtitle.isNotEmpty)
                              const TextSpan(text: ' · '),
                            if (subtitle != null && subtitle.isNotEmpty)
                              TextSpan(text: subtitle),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: kGlobalSearchReturnGlyphSize),
            ],
          ),
        ),
      ),
    );
  }
}

/// «12 más en gastos»: abre el grupo entero. Se recorre con el teclado como
/// cualquier fila y se abre con Enter.
class GlobalSearchMoreRow extends StatelessWidget {
  const GlobalSearchMoreRow({
    super.key,
    required this.label,
    required this.height,
    required this.onTap,
    this.isHighlighted = false,
    this.onHover,
  });

  final String label;
  final double height;
  final VoidCallback onTap;
  final bool isHighlighted;
  final VoidCallback? onHover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _GlobalSearchRowTarget(
      selected: isHighlighted,
      onTap: onTap,
      onHover: onHover,
      label: label,
      child: SizedBox(
        height: height - 8,
        child: Row(
          children: [
            const SizedBox(width: 44),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.expand_more_rounded,
              size: 16,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Lo que tienen en común todas las filas elegibles: el margen de la marca,
/// el clic, la semántica de «elegida» y el puntero que elige.
class _GlobalSearchRowTarget extends StatelessWidget {
  const _GlobalSearchRowTarget({
    required this.selected,
    required this.onTap,
    required this.onHover,
    required this.child,
    this.label,
  });

  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onHover;
  final Widget child;

  /// La etiqueta para el lector de pantalla cuando la fila no es texto suelto.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final onHover = this.onHover;
    return Padding(
      padding: kGlobalSearchRowInset,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        // `onHover` y no `onEnter`: sólo un movimiento del puntero elige la
        // fila. Al bajar con el teclado la lista se desplaza bajo un puntero
        // quieto, y con `onEnter` la fila que pasaba por debajo se llevaba la
        // marca de vuelta.
        onHover: onHover == null ? null : (_) => onHover(),
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Semantics(
            button: true,
            selected: selected,
            label: label,
            excludeSemantics: label != null,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Cómo se ve la marca de una [GlobalSearchSelectionList].
enum GlobalSearchSelectionStyle {
  /// La fila que abre Enter: relleno de selección, borde y ↵.
  choice,

  /// Sólo el puntero encima, en una lista que no se recorre con el teclado.
  hover,
}

/// Una lista de opciones con **una sola marca** que se desliza de la fila
/// elegida a la siguiente.
///
/// **Por qué (dueño, 2026-12-18: «la animación que hace al hacer hover entre
/// filas es un poco brusca»).** Cada fila pintaba su propio fondo: al pasar
/// de una a otra, una se apagaba mientras la otra se encendía en 120 ms, el
/// título cambiaba de grosor de golpe y el icono de color. Se veía un
/// parpadeo, no un movimiento. Ahora la marca es una pieza: la pinta la lista
/// detrás de las filas y sigue al puntero y al teclado con un resorte sin
/// rebote; si el destino cambia a medio camino, sigue desde donde va y con la
/// velocidad que llevaba. Las filas no pintan selección: le dejan el hueco
/// del ↵ ([kGlobalSearchReturnGlyphSize]).
///
/// La marca salta sin deslizarse con «reducir movimiento», y también cuando
/// cambian las filas (otra búsqueda, un grupo que se abre): deslizarla sobre
/// filas recién llegadas diría que viene de un lugar que ya no existe.
class GlobalSearchSelectionList extends StatefulWidget {
  const GlobalSearchSelectionList({
    super.key,
    required this.children,
    required this.selected,
    required this.rowsKey,
    this.controller,
    this.padding = const EdgeInsets.symmetric(vertical: 6),
    this.revealRequest = 0,
    this.style = GlobalSearchSelectionStyle.choice,
  });

  final List<Widget> children;

  /// Índice en [children] de la fila marcada; `null` sin marca.
  final int? selected;

  /// Identidad de las filas. Si cambia, la marca salta a su fila en vez de
  /// deslizarse.
  final Object rowsKey;

  final ScrollController? controller;
  final EdgeInsets padding;

  /// Cada vez que cambia, la fila marcada se trae a la vista: la movió el
  /// teclado. El puntero no la pide; la fila ya está bajo él.
  final int revealRequest;

  final GlobalSearchSelectionStyle style;

  @override
  State<GlobalSearchSelectionList> createState() =>
      GlobalSearchSelectionListState();
}

class GlobalSearchSelectionListState extends State<GlobalSearchSelectionList>
    with TickerProviderStateMixin {
  /// Sin rebote: llega al 90 % en unos 130 ms y se asienta antes de 200.
  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 900,
    ratio: 1,
  );

  /// Cuánto le falta a cada borde de la marca para llegar a su fila. Se
  /// anima hacia cero: si las filas se mueven, la marca va con ellas.
  late final AnimationController _top =
      AnimationController.unbounded(vsync: this);
  late final AnimationController _bottom =
      AnimationController.unbounded(vsync: this);

  /// Aparecer y apagarse, sin moverse.
  late final AnimationController _presence = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    value: widget.selected == null ? 0 : 1,
  );

  late final Listenable _repaint =
      Listenable.merge(<Listenable>[_top, _bottom, _presence]);

  ScrollController? _ownScroll;
  ScrollController get _scroll =>
      widget.controller ?? (_ownScroll ??= ScrollController());

  /// Dónde quedó cada fila en el último layout, en coordenadas de la columna.
  List<Rect> _rects = const <Rect>[];

  /// La fila de la marca: la elegida, o la última mientras se apaga.
  int? _target;

  bool _reduceMotion = false;

  /// Dónde está la marca en este momento, en coordenadas de la columna.
  @visibleForTesting
  Rect? get markRect => _presence.value > 0 ? _markRect() : null;

  /// Dónde termina la fila de [index], sin la marca.
  @visibleForTesting
  Rect? rowRect(int index) => index < _rects.length ? _rowRect(index) : null;

  @override
  void initState() {
    super.initState();
    _target = widget.selected;
  }

  @override
  void didUpdateWidget(covariant GlobalSearchSelectionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final rowsChanged = oldWidget.rowsKey != widget.rowsKey;
    final next = widget.selected;
    if (next == null) {
      if (rowsChanged || _reduceMotion) {
        _presence.value = 0;
        _target = null;
      } else if (_target != null) {
        unawaited(_presence.reverse());
      }
    } else if (next != _target || rowsChanged || _presence.value < 1) {
      final shown = _presence.value > 0 && _target != null;
      final from = shown && !rowsChanged ? _markRect() : null;
      _target = next;
      if (from != null && !_reduceMotion && next < _rects.length) {
        final to = _rowRect(next);
        _glide(_top, from.top - to.top);
        _glide(_bottom, from.bottom - to.bottom);
      } else {
        _top.value = 0;
        _bottom.value = 0;
      }
      if (_reduceMotion) {
        _presence.value = 1;
      } else if (_presence.value < 1) {
        unawaited(_presence.forward());
      }
    }
    if (widget.revealRequest != oldWidget.revealRequest) _scheduleReveal();
  }

  /// Sigue con la velocidad que llevaba: cambiar de destino a medio camino no
  /// frena la marca en seco.
  void _glide(AnimationController edge, double from) {
    final velocity = edge.velocity;
    unawaited(edge.animateWith(SpringSimulation(_spring, from, 0, velocity)));
  }

  Rect _rowRect(int index) => kGlobalSearchRowInset.deflateRect(_rects[index]);

  /// Dónde está la marca ahora, o `null` si no hay qué pintar.
  Rect? _markRect() {
    final index = _target;
    if (index == null || index >= _rects.length) return null;
    final row = _rowRect(index);
    return Rect.fromLTRB(
      row.left,
      row.top + _top.value,
      row.right,
      row.bottom + _bottom.value,
    );
  }

  void _scheduleReveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = widget.selected;
      final scroll = _scroll;
      if (index == null || index >= _rects.length || !scroll.hasClients) {
        return;
      }
      final position = scroll.position;
      final inset = widget.padding.top;
      var top = _rects[index].top + inset;
      // Al subir a la primera fila de un grupo, también su encabezado.
      if (index > 0 && _rects[index - 1].height < 36) {
        top = _rects[index - 1].top + inset;
      }
      if (index <= 1) top = 0;
      final bottom = _rects[index].bottom + inset + kGlobalSearchRowInset.top;
      double? target;
      if (top < position.pixels) {
        target = top;
      } else if (bottom > position.pixels + position.viewportDimension) {
        target = bottom - position.viewportDimension;
      }
      if (target == null) return;
      target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
      if (_reduceMotion) {
        position.jumpTo(target);
      } else {
        unawaited(
          position.animateTo(
            target,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _top.dispose();
    _bottom.dispose();
    _presence.dispose();
    _ownScroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    final selection =
        roles?.selectionContainer ?? theme.colorScheme.primaryContainer;
    final choice = widget.style == GlobalSearchSelectionStyle.choice;

    return SingleChildScrollView(
      controller: _scroll,
      padding: widget.padding,
      child: CustomPaint(
        painter: _SelectionMarkPainter(
          mark: _markRect,
          presence: _presence,
          repaint: _repaint,
          fill: choice ? selection : selection.withValues(alpha: 0.5),
          border:
              choice ? roles?.accentBorder ?? theme.colorScheme.primary : null,
          glyph: choice
              ? roles?.faintForeground ?? theme.colorScheme.onSurfaceVariant
              : null,
          textDirection: Directionality.of(context),
        ),
        // Las filas no se repintan mientras la marca se mueve.
        child: RepaintBoundary(
          child: _ReportingColumn(
            onLayout: (rects) => _rects = rects,
            children: widget.children,
          ),
        ),
      ),
    );
  }
}

/// Pinta la marca detrás de las filas: relleno, borde y ↵.
class _SelectionMarkPainter extends CustomPainter {
  _SelectionMarkPainter({
    required this.mark,
    required this.presence,
    required Listenable repaint,
    required this.fill,
    required this.border,
    required this.glyph,
    required this.textDirection,
  }) : super(repaint: repaint);

  final Rect? Function() mark;
  final Animation<double> presence;
  final Color fill;
  final Color? border;
  final Color? glyph;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = mark();
    final opacity = presence.value.clamp(0.0, 1.0);
    if (rect == null || opacity <= 0) return;

    final shape = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(kGlobalSearchRowRadius),
    );
    canvas.drawRRect(
      shape,
      Paint()..color = fill.withValues(alpha: fill.a * opacity),
    );
    final border = this.border;
    if (border != null) {
      canvas.drawRRect(
        shape.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = border.withValues(alpha: border.a * opacity),
      );
    }
    final glyph = this.glyph;
    if (glyph != null) {
      const icon = Icons.keyboard_return_rounded;
      final text = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            inherit: false,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
            fontSize: kGlobalSearchReturnGlyphSize,
            height: 1,
            color: glyph.withValues(alpha: glyph.a * opacity),
          ),
        ),
        textDirection: textDirection,
      )..layout();
      final dx = textDirection == TextDirection.rtl
          ? rect.left + 8
          : rect.right - 8 - text.width;
      text.paint(canvas, Offset(dx, rect.center.dy - text.height / 2));
      text.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _SelectionMarkPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.border != border ||
      oldDelegate.glyph != glyph ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.mark != mark;
}

/// Una columna que avisa dónde quedó cada fila después de su layout, para
/// que la marca se pinte en el mismo frame sin medir de nuevo.
class _ReportingColumn extends Flex {
  const _ReportingColumn({required this.onLayout, required super.children})
      : super(
          direction: Axis.vertical,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
        );

  final ValueChanged<List<Rect>> onLayout;

  @override
  RenderFlex createRenderObject(BuildContext context) => _RenderReportingFlex(
        onLayout: onLayout,
        direction: direction,
        mainAxisAlignment: mainAxisAlignment,
        mainAxisSize: mainAxisSize,
        crossAxisAlignment: crossAxisAlignment,
        textDirection: getEffectiveTextDirection(context),
        verticalDirection: verticalDirection,
        textBaseline: textBaseline,
        clipBehavior: clipBehavior,
        spacing: spacing,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderReportingFlex renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.onLayout = onLayout;
  }
}

class _RenderReportingFlex extends RenderFlex {
  _RenderReportingFlex({
    required this.onLayout,
    super.direction,
    super.mainAxisAlignment,
    super.mainAxisSize,
    super.crossAxisAlignment,
    super.textDirection,
    super.verticalDirection,
    super.textBaseline,
    super.clipBehavior,
    super.spacing,
  });

  ValueChanged<List<Rect>> onLayout;

  @override
  void performLayout() {
    super.performLayout();
    final rects = <Rect>[];
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as FlexParentData;
      rects.add(data.offset & child.size);
      child = data.nextSibling;
    }
    onLayout(rects);
  }
}

class GlobalSearchKeyCap extends StatelessWidget {
  const GlobalSearchKeyCap({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: roles?.hairline ?? theme.dividerColor),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: roles?.faintForeground ?? theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class GlobalSearchMessage extends StatelessWidget {
  const GlobalSearchMessage({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.action,
  });

  final IconData icon;
  final String title;

  /// Una línea más, sólo donde hace falta: la pantalla habla con etiquetas.
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 26,
            color: roles?.faintForeground ?? theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
          if (detail case final String detail) ...[
            const SizedBox(height: 4),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 10), action!],
        ],
      ),
    );
  }
}

/// Lo que identifica a la fila de un vistazo: la foto del producto, el logo del
/// proveedor, la primera página del PDF — y el icono cuando no hay ninguna.
///
/// El icono nunca desaparece del todo: es el estado de carga y es el respaldo
/// cuando la imagen no llega. Así la fila mide siempre lo mismo y la lista no
/// salta mientras las miniaturas aparecen.
class GlobalSearchThumbnail extends StatelessWidget {
  const GlobalSearchThumbnail({
    super.key,
    required this.entry,
    required this.selected,
    this.previews,
    this.size = 26,
    this.transition = kGlobalSearchFast,
  });

  final GlobalSearchEntry entry;
  final bool selected;
  final GlobalSearchPreviews? previews;
  final double size;

  /// Lo que tarda el icono en tomar el color de la fila elegida: se funde,
  /// no cambia de golpe.
  final Duration transition;

  @override
  Widget build(BuildContext context) {
    // Una marca tiene cara aunque no tenga logo: sus iniciales en su tono, la
    // misma que muestran la lista de Marcas y su página.
    if (entry.kind == GlobalSearchKind.brand) {
      return BrandMark(
        name: entry.title,
        logoUrl: entry.imageUrl,
        size: size,
        solid: true,
      );
    }

    final theme = Theme.of(context);
    final color = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final icon = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: transition,
      curve: Curves.easeOut,
      builder: (context, value, _) =>
          Icon(entry.resolvedIcon, size: 18, color: value),
    );

    final url = entry.imageUrl;
    if (url != null && url.isNotEmpty) {
      return _frame(
        context,
        ImageService.buildCachedImage(
          imageUrl: url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          placeholder: icon,
          errorWidget: icon,
        ),
      );
    }

    final attachment = entry.attachment;
    final previews = this.previews;
    if (attachment == null ||
        previews == null ||
        !GlobalSearchPreviews.canPreview(attachment)) {
      return SizedBox(width: size, height: size, child: Center(child: icon));
    }

    return FutureBuilder<Uint8List?>(
      future: previews.thumbnail(attachment),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return SizedBox(
            width: size,
            height: size,
            child: Center(child: icon),
          );
        }
        return _frame(
          context,
          Image.memory(
            bytes,
            width: size,
            height: size,
            // Una hoja se muestra por arriba: el membrete dice qué documento
            // es, el centro de la página no dice nada.
            fit: BoxFit.cover,
            alignment: entry.attachment!.isPdf
                ? Alignment.topCenter
                : Alignment.center,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => Center(child: icon),
          ),
        );
      },
    );
  }

  Widget _frame(BuildContext context, Widget child) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(kGlobalSearchRowRadius),
      child: Container(
        width: size,
        height: size,
        color: theme.colorScheme.surfaceContainerHighest,
        child: child,
      ),
    );
  }
}

/// Una opción elegible del buscador que no es un resultado del índice: una
/// acción rápida, una persona, un trabajo. Es la anatomía de
/// [GlobalSearchResultRow] con alto mínimo 48 en vez de fijo, para que una
/// fila pueda mostrar señales debajo sin cortarlas. Va dentro de una
/// [GlobalSearchSelectionList], que pinta la marca.
class GlobalSearchChoiceRow extends StatelessWidget {
  const GlobalSearchChoiceRow({
    super.key,
    required this.title,
    required this.leading,
    required this.highlighted,
    required this.onTap,
    this.subtitle,
    this.badges = const [],
    this.onHover,
  });

  final String title;
  final String? subtitle;
  final Widget leading;
  final List<Widget> badges;
  final bool highlighted;
  final VoidCallback onTap;

  /// El puntero encima mueve la selección, como el teclado.
  final VoidCallback? onHover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = this.subtitle;

    return _GlobalSearchRowTarget(
      selected: highlighted,
      onTap: onTap,
      onHover: onHover,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kGlobalSearchRowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (badges.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: badges,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: kGlobalSearchReturnGlyphSize),
            ],
          ),
        ),
      ),
    );
  }
}

/// El icono de una [GlobalSearchChoiceRow], del tamaño de la miniatura.
class GlobalSearchChoiceIcon extends StatelessWidget {
  const GlobalSearchChoiceIcon({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 26,
      height: 26,
      child: Center(
        child: Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
