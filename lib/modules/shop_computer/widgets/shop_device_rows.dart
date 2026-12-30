import 'package:flutter/material.dart';

import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import 'shop_buttons.dart';

/// Filas de equipos en una tarjeta con borde: su nombre, en qué está y su botón, todos del
/// mismo ancho.
class ShopDeviceCard extends StatelessWidget {
  const ShopDeviceCard({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final line = Theme.of(context).colorScheme.outlineVariant;
    return Material(
      type: MaterialType.transparency,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: line),
            row,
          ],
        ],
      ),
    );
  }
}

class ShopDeviceRow extends StatelessWidget {
  const ShopDeviceRow({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.action,
  });

  final IconData icon;
  final String title, detail;
  final Widget action;

  /// El mismo ancho para todos los botones de la página.
  static double actionWidth(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600 ? 96 : 148;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 23, color: scheme.onSurface),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            action,
          ],
        ),
      ),
    );
  }
}

/// Los teléfonos con que se entra al computador del taller, cada uno con «Quitar».
class ShopPhoneCard extends StatelessWidget {
  const ShopPhoneCard({
    super.key,
    required this.phones,
    required this.now,
    required this.onRemove,
    this.busy,
  });

  final List<ShopPhone> phones;
  final DateTime now;
  final ValueChanged<ShopPhone> onRemove;

  /// El que se está quitando.
  final String? busy;

  static String nameOf(ShopPhone phone) =>
      '${phone.name ?? 'Teléfono'} de ${phone.person}';

  @override
  Widget build(BuildContext context) => ShopDeviceCard(rows: [
        for (final phone in phones)
          ShopDeviceRow(
            icon: Icons.smartphone_rounded,
            title: nameOf(phone),
            detail:
                'Usado ${ShopCopy.moment(phone.usedAt ?? phone.addedAt, now)}',
            action: ShopQuietButton(
              key: ValueKey('shop-phone-remove-${phone.id}'),
              label: 'Quitar',
              width: ShopDeviceRow.actionWidth(context),
              busy: busy == phone.id,
              onPressed: busy == null ? () => onRemove(phone) : null,
            ),
          ),
      ]);
}

/// ¿Se quita de verdad?
Future<bool> confirmShopRemoval(BuildContext context, String title) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey('shop-device-remove'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    ) ??
    false;
