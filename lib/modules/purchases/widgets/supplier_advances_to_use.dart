import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../models/supplier_transfer.dart';
import '../models/supplier_transfer_copy.dart';
import '../services/supplier_dues_service.dart';
import '../services/supplier_transfer_service.dart';

/// Antes de anotar otro pago: lo que ya se le transfirió a ese proveedor y
/// ninguna compra ha usado. «Usar» paga esta compra con eso, sin mover la caja
/// ni el banco otra vez. Sin nada no ocupa lugar.
class SupplierAdvancesToUse extends StatefulWidget {
  const SupplierAdvancesToUse({
    super.key,
    required this.supplierId,
    required this.invoiceId,
    required this.onUsed,
  });

  final String? supplierId;
  final String invoiceId;
  final VoidCallback onUsed;

  @override
  State<SupplierAdvancesToUse> createState() => _SupplierAdvancesToUseState();
}

class _SupplierAdvancesToUseState extends State<SupplierAdvancesToUse> {
  String? _busy;

  @override
  void initState() {
    super.initState();
    SupplierDuesService.shared.follow();
  }

  Future<void> _use(SupplierAdvance advance) async {
    if (_busy != null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = advance.id);
    try {
      await SupplierTransferService.shared
          .use(advance.id, invoiceId: widget.invoiceId);
      if (mounted) widget.onUsed();
    } on SupplierTransferException catch (error) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.problem.label)));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: SupplierDuesService.shared,
        builder: (context, _) {
          final advances =
              SupplierDuesService.shared.advancesOf(widget.supplierId);
          if (advances.isEmpty) return const SizedBox.shrink();
          final tone = VinabikeThemeRoles.of(context).warning;
          final now = DateTime.now().toUtc();
          return Container(
            key: const ValueKey('supplier-advances-to-use'),
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            decoration: BoxDecoration(
              color: tone.container,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  advances.length == 1
                      ? 'Transferencia sin compra'
                      : 'Transferencias sin compra',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tone.onContainer,
                  ),
                ),
                for (final advance in advances)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(
                              text: cashMoney(advance.amount),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(
                              text: [
                                '',
                                if (advance.ref case final ref?) ref,
                                supplierAdvanceDetail(advance, now: now),
                              ].join(' · '),
                            ),
                          ]),
                          style: TextStyle(
                            fontSize: 14.5,
                            color: tone.onContainer,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      VbButton(
                        key: ValueKey('supplier-advance-use-${advance.id}'),
                        label: 'Usar',
                        semanticLabel: 'Pagar esta compra con '
                            '${cashMoney(advance.amount)} ya transferidos',
                        variant: VbButtonVariant.secondary,
                        busy: _busy == advance.id,
                        onPressed: () => unawaited(_use(advance)),
                      ),
                    ]),
                  ),
              ],
            ),
          );
        },
      );
}
