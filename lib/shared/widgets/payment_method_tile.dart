import 'package:flutter/material.dart';

import '../models/payment_method.dart';
import '../themes/vinabike_theme_roles.dart';

/// Un medio de pago que se elige tocándolo: el mismo en «Cobrar» y al anotar un
/// gasto.
class PaymentMethodTile extends StatelessWidget {
  const PaymentMethodTile({
    super.key,
    this.tapKey,
    required this.method,
    required this.label,
    required this.isChosen,
    required this.onTap,
  });

  final Key? tapKey;
  final PaymentMethod method;

  /// Como se dice en el mesón: «Débito», «Tarjeta».
  final String label;
  final bool isChosen;
  final VoidCallback? onTap;

  static IconData _icon(PaymentMethod method) => switch (method.code) {
        'cash' => Icons.payments_outlined,
        'transfer' => Icons.swap_horiz,
        'check' => Icons.receipt_outlined,
        _ when method.isCardInstrument => Icons.credit_card,
        _ => Icons.account_balance_wallet_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final ink = isChosen ? roles.onSelectionContainer : scheme.onSurface;
    final name = Text(label,
        style: theme.textTheme.bodyLarge?.copyWith(
            color: ink, fontWeight: FontWeight.w600, letterSpacing: 0));
    return Semantics(
      button: true,
      selected: isChosen,
      child: Material(
        color: isChosen ? roles.selectionContainer : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
              color: isChosen ? scheme.primary : scheme.outlineVariant,
              width: isChosen ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: tapKey,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                Icon(isChosen ? Icons.check_circle : _icon(method),
                    size: 20, color: isChosen ? scheme.primary : ink),
                const SizedBox(width: 8),
                Expanded(
                  // Una palabra sola no se parte: salía «Transferenci/a» en un
                  // teléfono de 384.
                  child: label.contains(' ')
                      ? name
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: name),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
