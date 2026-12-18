import 'dart:typed_data';

import 'package:flutter/material.dart';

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
/// Valores: alto de fila `F-06` 48, radio de fila `S-05` 6, movimiento `F-05`
/// `fast 120` con `cubic-bezier(.22,1,.36,1)`. Ningún hex entra acá.

/// `F-06` · objetivo táctil.
const double kGlobalSearchRowHeight = 48;

/// `S-05` · radio de la opción.
const double kGlobalSearchRowRadius = 6;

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

class GlobalSearchResultRow extends StatefulWidget {
  const GlobalSearchResultRow({
    super.key,
    required this.entry,
    required this.height,
    required this.radius,
    required this.transition,
    required this.isHighlighted,
    required this.onTap,
    this.previews,
    this.onHover,
  });

  final GlobalSearchEntry entry;
  final double height;
  final double radius;
  final Duration transition;
  final bool isHighlighted;
  final VoidCallback onTap;

  /// El mouse pasó por encima: la fila pasa a ser la que abre Enter, como en
  /// cualquier lista de opciones.
  final VoidCallback? onHover;

  /// Quién resuelve la miniatura de un archivo recibido. `null` en pruebas y
  /// en superficies que no la necesitan: la fila cae al icono.
  final GlobalSearchPreviews? previews;

  @override
  State<GlobalSearchResultRow> createState() => GlobalSearchResultRowState();
}

class GlobalSearchResultRowState extends State<GlobalSearchResultRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    final entry = widget.entry;
    final selected = widget.isHighlighted;

    // `S-05`, opción elegida: contenedor de selección + borde teñido de la
    // misma familia. El hover es el mismo contenedor a media presencia, que es
    // lo que distingue «el teclado está acá» de «el mouse pasa por encima».
    final background = selected
        ? roles?.selectionContainer ?? theme.colorScheme.primaryContainer
        : _hovered
            ? (roles?.selectionContainer ?? theme.colorScheme.primaryContainer)
                .withValues(alpha: 0.5)
            : Colors.transparent;

    final subtitle = entry.subtitle;
    final emphasis = entry.emphasis;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          setState(() => _hovered = true);
          widget.onHover?.call();
        },
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: widget.transition,
            curve: const Cubic(0.22, 1, 0.36, 1),
            height: widget.height,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(
                color: selected
                    ? roles?.accentBorder ?? theme.colorScheme.primary
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                GlobalSearchThumbnail(
                  entry: entry,
                  previews: widget.previews,
                  selected: selected,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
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
                AnimatedOpacity(
                  duration: widget.transition,
                  opacity: selected ? 1 : 0,
                  child: Icon(
                    Icons.keyboard_return_rounded,
                    size: 15,
                    color: roles?.faintForeground ??
                        theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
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
    required this.radius,
    required this.onTap,
    this.isHighlighted = false,
  });

  final String label;
  final double height;
  final double radius;
  final VoidCallback onTap;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(radius),
          child: AnimatedContainer(
            duration: kGlobalSearchFast,
            curve: kGlobalSearchCurve,
            height: height - 8,
            decoration: BoxDecoration(
              color: isHighlighted
                  ? roles?.selectionContainer ??
                      theme.colorScheme.primaryContainer
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: isHighlighted
                    ? roles?.accentBorder ?? theme.colorScheme.primary
                    : Colors.transparent,
              ),
            ),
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
        ),
      ),
    );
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
  });

  final GlobalSearchEntry entry;
  final bool selected;
  final GlobalSearchPreviews? previews;
  final double size;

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
    final icon = Icon(
      entry.resolvedIcon,
      size: 18,
      color: selected
          ? theme.colorScheme.primary
          : theme.colorScheme.onSurfaceVariant,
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
/// [GlobalSearchResultRow] (`S-05`) con alto mínimo 48 en vez de fijo, para
/// que una fila pueda mostrar señales debajo sin cortarlas.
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

  /// El mouse encima mueve la selección, como el teclado.
  final VoidCallback? onHover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    final selection =
        roles?.selectionContainer ?? theme.colorScheme.primaryContainer;
    final subtitle = this.subtitle;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => onHover?.call(),
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Semantics(
            button: true,
            selected: highlighted,
            child: AnimatedContainer(
              duration: kGlobalSearchFast,
              curve: kGlobalSearchCurve,
              constraints:
                  const BoxConstraints(minHeight: kGlobalSearchRowHeight),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: highlighted ? selection : Colors.transparent,
                borderRadius: BorderRadius.circular(kGlobalSearchRowRadius),
                border: Border.all(
                  color: highlighted
                      ? roles?.accentBorder ?? theme.colorScheme.primary
                      : Colors.transparent,
                ),
              ),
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
                            fontWeight:
                                highlighted ? FontWeight.w600 : FontWeight.w500,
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
                  AnimatedOpacity(
                    duration: kGlobalSearchFast,
                    opacity: highlighted ? 1 : 0,
                    child: Icon(
                      Icons.keyboard_return_rounded,
                      size: 15,
                      color: roles?.faintForeground ??
                          theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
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
