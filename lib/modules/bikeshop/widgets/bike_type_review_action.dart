import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/bikeshop_models.dart';
import '../services/bike_type_review.dart';

typedef ReviewBikeType = Future<void> Function(Bike bike, BikeType type);

/// El tipo no calza con lo que dice la ficha: propone el que corresponde y se
/// arregla en un toque, sin abrir nada. El segundo botón deja el que está. En
/// los dos casos queda confirmado y no vuelve a aparecer.
class BikeTypeReviewAction extends StatefulWidget {
  const BikeTypeReviewAction(
      {super.key,
      required this.bike,
      required this.doubt,
      required this.onConfirm,
      this.detail = false});
  final Bike bike;
  final BikeTypeDoubt doubt;
  final ReviewBikeType? onConfirm;
  final bool detail;

  @override
  State<BikeTypeReviewAction> createState() => _BikeTypeReviewActionState();
}

class _BikeTypeReviewActionState extends State<BikeTypeReviewAction> {
  bool _busy = false;
  Future<void> _confirm(BikeType type) async {
    final save = widget.onConfirm;
    if (save == null || _busy) return;
    setState(() => _busy = true);
    try {
      await save(widget.bike, type);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Confirmación pendiente. Actualiza la ficha antes de reintentar.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context).warning;
    final id = widget.bike.id;
    final current = widget.bike.bikeType;
    final suggested = widget.doubt.suggested;
    final enabled = widget.onConfirm != null && !_busy;
    final heading = Text(
        suggested == null
            ? widget.doubt.reason
            : 'Sugerido: ${suggested.displayName}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700));
    final progress = SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
            strokeWidth: 2, color: roles.onContainer));
    final choices = PopupMenuButton<BikeType>(
        key: ValueKey('bike-type-change-$id'),
        enabled: enabled,
        tooltip: 'Elegir y confirmar tipo',
        onSelected: _confirm,
        itemBuilder: (_) => [
              for (final item in BikeType.values)
                if (item != current && item != suggested)
                  PopupMenuItem(
                      value: item, height: 48, child: Text(item.displayName))
            ],
        child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Center(
                widthFactor: 1,
                child: Text(suggested == null ? 'Elegir tipo' : 'Otro tipo',
                    style: const TextStyle(fontWeight: FontWeight.w600)))));

    // El segundo toque también lo recibe el botón y se descarta en _confirm.
    // Si se desactivara, abriría la fila.
    Widget quick(String key, String tooltip, IconData icon, BikeType type) =>
        IconButton(
            key: ValueKey('$key-$id'),
            tooltip: tooltip,
            style: IconButton.styleFrom(
                visualDensity: VisualDensity.standard,
                minimumSize: const Size.square(48),
                foregroundColor: roles.onContainer),
            onPressed: widget.onConfirm == null ? null : () => _confirm(type),
            icon: _busy ? progress : Icon(icon, size: 21));

    return Container(
        margin: EdgeInsets.only(top: widget.detail ? 12 : 6),
        padding: EdgeInsets.symmetric(
            horizontal: widget.detail ? 12 : 8,
            vertical: widget.detail ? 10 : 0),
        decoration: BoxDecoration(
            color: roles.container, borderRadius: BorderRadius.circular(12)),
        child: DefaultTextStyle(
            style: TextStyle(fontSize: 13, color: roles.onContainer),
            child: widget.detail
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        heading,
                        if (suggested != null) ...[
                          const SizedBox(height: 2),
                          Text(widget.doubt.reason),
                        ],
                        const SizedBox(height: 6),
                        Wrap(
                            spacing: 14,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (suggested != null)
                                FilledButton.icon(
                                    key: ValueKey('bike-type-accept-$id'),
                                    style: FilledButton.styleFrom(
                                        visualDensity: VisualDensity.standard,
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                        minimumSize: const Size(48, 48),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14)),
                                    onPressed: enabled
                                        ? () => _confirm(suggested)
                                        : null,
                                    icon: _busy
                                        ? progress
                                        : const Icon(Icons.check, size: 18),
                                    label: Text(
                                        'Cambiar a ${suggested.displayName}')),
                              if (current != null)
                                TextButton(
                                    key: ValueKey('bike-type-keep-$id'),
                                    style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.standard,
                                        minimumSize: const Size(48, 48),
                                        foregroundColor: roles.onContainer),
                                    onPressed: enabled
                                        ? () => _confirm(current)
                                        : null,
                                    child:
                                        Text('Dejar ${current.displayName}')),
                              choices
                            ])
                      ])
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                        child: Tooltip(
                            message: widget.doubt.reason, child: heading)),
                    if (suggested != null)
                      quick(
                          'bike-type-accept',
                          'Cambiar a ${suggested.displayName}',
                          Icons.check_circle_outline,
                          suggested)
                    else ...[
                      const SizedBox(width: 12),
                      choices,
                    ],
                    if (current != null)
                      quick('bike-type-keep', 'Dejar ${current.displayName}',
                          Icons.close, current),
                  ])));
  }
}
