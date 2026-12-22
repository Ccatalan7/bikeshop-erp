import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/bikeshop_models.dart';

typedef ReviewBikeType = Future<void> Function(Bike bike, BikeType type);

/// La etiqueta abre la ficha con la fila. Sólo el botón de confirmación
/// guarda el tipo actual. La ficha también permite elegir otro.
class BikeTypeReviewAction extends StatefulWidget {
  const BikeTypeReviewAction(
      {super.key,
      required this.bike,
      required this.reason,
      required this.onConfirm,
      this.detail = false});
  final Bike bike;
  final String reason;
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
    final type = widget.bike.bikeType;
    final enabled = widget.onConfirm != null && !_busy;
    const heading = Text('Tipo por revisar',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700));
    final status =
        Icon(Icons.fact_check_outlined, color: roles.onContainer, size: 18);
    final progress = SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
            strokeWidth: 2, color: roles.onContainer));
    final choices = PopupMenuButton<BikeType>(
        key: ValueKey('bike-type-change-${widget.bike.id}'),
        enabled: enabled,
        tooltip: 'Elegir y confirmar tipo',
        onSelected: _confirm,
        itemBuilder: (_) => [
              for (final item in BikeType.values)
                if (item != type)
                  PopupMenuItem(
                      value: item, height: 48, child: Text(item.displayName))
            ],
        child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Center(
                widthFactor: 1,
                child: Text(type == null ? 'Elegir tipo' : 'Cambiar',
                    style: const TextStyle(fontWeight: FontWeight.w600)))));
    final label =
        type == null ? 'Elegir tipo' : 'Confirmar ${type.displayName}';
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
                        Row(children: [
                          status,
                          const SizedBox(width: 6),
                          const Expanded(child: heading)
                        ]),
                        const SizedBox(height: 4),
                        Text(widget.reason),
                        const SizedBox(height: 6),
                        Wrap(
                            spacing: 14,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (type != null)
                                FilledButton.icon(
                                    key: ValueKey(
                                        'bike-type-confirm-${widget.bike.id}'),
                                    style: FilledButton.styleFrom(
                                        visualDensity: VisualDensity.standard,
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                        minimumSize: const Size(48, 48),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14)),
                                    onPressed:
                                        enabled ? () => _confirm(type) : null,
                                    icon: _busy
                                        ? progress
                                        : const Icon(Icons.check, size: 18),
                                    label: Text(label)),
                              choices
                            ])
                      ])
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                        child: Tooltip(message: widget.reason, child: heading)),
                    if (type != null)
                      IconButton(
                          key: ValueKey('bike-type-confirm-${widget.bike.id}'),
                          tooltip: label,
                          style: IconButton.styleFrom(
                              visualDensity: VisualDensity.standard,
                              minimumSize: const Size.square(48),
                              foregroundColor: roles.onContainer),
                          // El segundo toque también lo recibe el botón y se
                          // descarta en _confirm. Si se desactiva, abre la fila.
                          onPressed: widget.onConfirm == null
                              ? null
                              : () => _confirm(type),
                          icon: _busy
                              ? progress
                              : const Icon(Icons.check_circle_outline,
                                  size: 21))
                    else
                      choices,
                  ])));
  }
}
