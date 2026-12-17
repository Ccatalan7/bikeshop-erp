import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../models/stock_count.dart';

// Las piezas de «Contar» (`stock_count_view.dart`).

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Un número como lo dice el ERP, con su signo menos de verdad.
String stockCountNumber(int value) => value < 0 ? '−${-value}' : '$value';

/// De quién es la pieza que falta en el estante, o la que sobra.
String stockCountApartLabel(StockCountItem item, int count) {
  final jobs = item.jobsBehind(count);
  final many = item.apartOf(count).abs();
  final names = <String>{for (final job in jobs) job.who ?? job.number};
  final who = names.length < 2
      ? names.join()
      : '${names.take(names.length - 1).join(', ')} y ${names.last}';
  if (count < item.seen) {
    return names.length < 2
        ? '$many ya en la bici de $who'
        : '$many ya en las bicis de $who';
  }
  return many == 1
      ? '1 es de $who, ya con factura'
      : '$many son de $who, ya con factura';
}

/// Un producto del estante: su foto, su nombre y cuántos hay.
class StockCountRow extends StatelessWidget {
  const StockCountRow({
    super.key,
    required this.item,
    required this.count,
    required this.touch,
    required this.enabled,
    required this.focusNode,
    required this.onChanged,
    required this.onNext,
    required this.onPrevious,
    this.asking = false,
    this.far = false,
    this.apart = 0,
    this.onApart,
    this.onPhoto,
    this.autofocus = false,
    this.last = false,
  });

  final StockCountItem item;
  final int? count;

  /// Espera un segundo toque, por [far] o por lo que parece ser de un trabajo.
  final bool asking;

  /// El número quedó muy lejos de la ficha, y la muestra.
  final bool far;

  /// Cuánto de la diferencia se da por de un trabajo abierto.
  final int apart;
  final ValueChanged<bool>? onApart;
  final bool touch;
  final bool enabled;
  final FocusNode focusNode;
  final ValueChanged<int?> onChanged;
  final VoidCallback onNext;
  final VoidCallback onPrevious;
  final VoidCallback? onPhoto;
  final bool autofocus;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warning = VinabikeThemeRoles.of(context).warning;
    final count = this.count;
    final ofJob = asking && count != null && item.apartOf(count) != 0;
    return InkWell(
      // Tocar la fila es tocar su número.
      onTap: enabled ? focusNode.requestFocus : null,
      excludeFromSemantics: true,
      canRequestFocus: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(11, 9, touch ? 12 : 14, 9),
        child: Row(
          children: [
            StockCountPhoto(url: item.imageUrl, onTap: onPhoto),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: touch ? 15 : 14.5,
                      height: 1.28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (ofJob)
                    StockCountApart(
                      label: stockCountApartLabel(item, count),
                      value: apart != 0,
                      touch: touch,
                      onChanged: enabled ? onApart : null,
                    ),
                  if (asking && far) ...[
                    const SizedBox(height: 3),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        'El ERP tiene ${stockCountNumber(item.seen)}',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: warning.onContainer,
                          fontFeatures: _figures,
                        ),
                      ),
                    ),
                  ] else if (!ofJob && item.sku != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.sku!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: _figures,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            StockCountField(
              key: ValueKey('stock-count-field-${item.id}'),
              label: 'Cuántos hay de ${item.name}',
              count: count,
              asking: asking && (far || ofJob),
              touch: touch,
              enabled: enabled,
              focusNode: focusNode,
              autofocus: autofocus,
              last: last,
              onChanged: onChanged,
              onNext: onNext,
              onPrevious: onPrevious,
            ),
          ],
        ),
      ),
    );
  }
}

/// «1 ya en la bici de Ana»: viene marcado, y quien cuenta lo puede sacar.
class StockCountApart extends StatelessWidget {
  const StockCountApart({
    super.key,
    required this.label,
    required this.value,
    required this.touch,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final bool touch;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final toggle = onChanged == null ? null : () => onChanged!(!value);
    return Semantics(
      checked: value,
      enabled: onChanged != null,
      label: label,
      excludeSemantics: true,
      onTap: toggle,
      child: InkWell(
        onTap: toggle,
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: touch ? 48 : 32),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                value ? Icons.check_box : Icons.check_box_outline_blank,
                size: 20,
                color: value ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                    fontFeatures: _figures,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cuántos hay de algo: un número que se escribe de corrido, con el que sigue a
/// un Enter. Lo usan el conteo de la bodega y la caja de un proveedor.
class StockCountField extends StatefulWidget {
  const StockCountField({
    super.key,
    required this.label,
    required this.count,
    required this.touch,
    required this.enabled,
    required this.focusNode,
    required this.onChanged,
    required this.onNext,
    required this.onPrevious,
    this.asking = false,
    this.autofocus = false,
    this.last = false,
    this.hint,
  });

  static const double width = 72;

  /// Para quien lo escucha.
  final String label;
  final int? count;

  /// Lo que se espera, en claro mientras nadie escribe.
  final String? hint;

  /// Espera un segundo toque.
  final bool asking;
  final bool touch;
  final bool enabled;
  final FocusNode focusNode;
  final bool autofocus;
  final bool last;
  final ValueChanged<int?> onChanged;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  @override
  State<StockCountField> createState() => _StockCountFieldState();
}

class _StockCountFieldState extends State<StockCountField> {
  late final TextEditingController _text =
      TextEditingController(text: _shown(widget.count));

  static String _shown(int? count) => count == null ? '' : '$count';

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_selectAll);
  }

  @override
  void didUpdateWidget(StockCountField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_selectAll);
      widget.focusNode.addListener(_selectAll);
    }
    if (int.tryParse(_text.text) != widget.count) {
      _text.text = _shown(widget.count);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_selectAll);
    _text.dispose();
    super.dispose();
  }

  /// Al llegar con el teclado, escribir reemplaza.
  void _selectAll() {
    if (!widget.focusNode.hasFocus) return;
    _text.selection =
        TextSelection(baseOffset: 0, extentOffset: _text.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warning = VinabikeThemeRoles.of(context).warning;
    final radius = BorderRadius.circular(12);
    OutlineInputBorder line(Color color, double width) => OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: color, width: width),
        );
    final rest = line(
      widget.asking ? warning.accent : scheme.outline,
      widget.asking ? 2 : 1.4,
    );
    return SizedBox(
      width: StockCountField.width,
      height: widget.touch ? 50 : 44,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): widget.onNext,
          const SingleActivator(LogicalKeyboardKey.arrowUp): widget.onPrevious,
        },
        child: Semantics(
          label: widget.label,
          child: TextField(
            controller: _text,
            focusNode: widget.focusNode,
            autofocus: widget.autofocus,
            readOnly: !widget.enabled,
            expands: true,
            maxLines: null,
            textAlign: TextAlign.center,
            textAlignVertical: TextAlignVertical.center,
            keyboardType: TextInputType.number,
            textInputAction:
                widget.last ? TextInputAction.done : TextInputAction.next,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            onChanged: (text) => widget.onChanged(int.tryParse(text)),
            onSubmitted: (_) => widget.onNext(),
            // El que sigue lo decide la lista.
            onEditingComplete: () {},
            style: TextStyle(
              fontSize: 19,
              height: 1.2,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: scheme.onSurface,
              fontFeatures: _figures,
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              hintText: widget.hint,
              hintStyle: TextStyle(
                fontSize: 19,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
                fontFeatures: _figures,
              ),
              border: rest,
              enabledBorder: rest,
              focusedBorder: line(scheme.primary, 2.2),
            ),
          ),
        ),
      ),
    );
  }
}

/// La foto de la caja. Tocarla la abre en grande.
class StockCountPhoto extends StatelessWidget {
  const StockCountPhoto({super.key, required this.url, this.onTap});

  static const double size = 50;

  final String? url;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(11),
      side: BorderSide(color: roles.hairline),
    );
    final without = Icon(
      Icons.inventory_2_outlined,
      size: 19,
      color: roles.faintForeground,
    );
    final url = this.url;
    return SizedBox.square(
      dimension: size,
      child: Material(
        // Las fotos vienen sobre blanco, o recortadas para ponerlas en él.
        color: url == null ? scheme.surfaceContainerHigh : Colors.white,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: url == null
            ? ExcludeSemantics(child: without)
            : Semantics(
                button: onTap != null,
                label: 'Ver la foto',
                excludeSemantics: true,
                onTap: onTap,
                child: InkWell(
                  onTap: onTap,
                  canRequestFocus: false,
                  child: CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.contain,
                    memCacheWidth: (size * 3).round(),
                    errorWidget: (_, __, ___) => without,
                  ),
                ),
              ),
      ),
    );
  }
}

/// Por qué no se guardó, sobre el botón para reintentar.
class StockCountFailure extends StatelessWidget {
  const StockCountFailure({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.error_outline, size: 18, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lo que quedó guardado: cuántos hay, y cuántos decía el ERP.
class StockCountCard extends StatelessWidget {
  const StockCountCard({super.key, required this.saved, this.label});

  final StockCountSaved saved;

  /// De qué grupo es.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final shell = roles.shell;
    final dark = roles.brightness == Brightness.dark;
    final small = TextStyle(
      fontSize: 13.5,
      height: 1.35,
      color: shell.mutedForeground,
      fontFeatures: _figures,
    );
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? shell.raised : shell.canvas,
          borderRadius: BorderRadius.circular(17),
          border: dark ? Border.all(color: shell.edge) : null,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 17, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.check, size: 18, color: shell.positive),
                  const SizedBox(width: 7),
                  Text(
                    'Guardado',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: shell.positive,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: stockCountNumber(saved.after),
                    style: const TextStyle(
                      fontSize: 41,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.4,
                    ),
                  ),
                  const TextSpan(
                    text: '\u2002en la bodega',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ]),
                style: TextStyle(
                  height: 1.12,
                  color: shell.foreground,
                  fontFeatures: _figures,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (label case final label?) label,
                  saved.changed.isEmpty
                      ? 'igual que en el ERP'
                      : 'el ERP decía ${stockCountNumber(saved.before)}',
                ].join(' · '),
                style: small,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Uno que no estaba como decía la ficha.
class StockCountChangeRow extends StatelessWidget {
  const StockCountChangeRow({super.key, required this.change, this.imageUrl});

  final StockCountChange change;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(11, 9, 18, 9),
        child: Row(
          children: [
            ExcludeSemantics(child: StockCountPhoto(url: imageUrl)),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    change.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Decía ${stockCountNumber(change.seen)}',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: _figures,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${change.count}',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: scheme.onSurface,
                fontFeatures: _figures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un dato del resultado, con su cuenta a la derecha.
class StockCountFact extends StatelessWidget {
  const StockCountFact({
    super.key,
    required this.icon,
    required this.title,
    required this.count,
  });

  final IconData icon;
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AISurface.inset, 14, 18, 14),
        child: Row(
          children: [
            Icon(icon, size: 19, color: scheme.onSurfaceVariant),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: scheme.onSurface,
                fontFeatures: _figures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Otro grupo, para contarlo ahora.
class StockCountGroupRow extends StatelessWidget {
  const StockCountGroupRow({
    super.key,
    required this.group,
    required this.onTap,
  });

  final StockCountGroup group;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AISurface.inset, 12, 10, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    group.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  group.products == 1
                      ? '1 producto'
                      : '${group.products} productos',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: _figures,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
