import 'package:flutter/material.dart';

import '../../../shared/widgets/fact_list.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/job_invoice_difference.dart';

/// La factura y su trabajo no suman lo mismo: con cuál total se cobra, en un toque.
/// [typed]: lo que la persona iba a cobrar. Nulo si lo deja.
Future<JobInvoiceTotal?> askJobInvoiceTotal(
  BuildContext context,
  JobInvoiceDifference difference, {
  required int typed,
}) =>
    showDialog<JobInvoiceTotal>(
      context: context,
      builder: (context) {
        String money(int pesos) => jobStepMoney(pesos.toDouble());
        String charge(JobInvoiceTotal from) =>
            money(difference.amountFrom(from, typed: typed));
        void pick(JobInvoiceTotal from) => Navigator.of(context).pop(from);
        return AlertDialog(
          scrollable: true,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          title: const Text('No suman lo mismo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FactList([
                Fact('Factura ${difference.invoiceNumber}',
                    money(difference.invoiceTotal)),
                Fact('Trabajo ${difference.jobNumber}',
                    money(difference.jobTotal)),
                if (difference.paid > 0)
                  Fact('Ya pagado', money(difference.paid)),
                if (!difference.canUpdate)
                  Fact('Para cobrar ${money(difference.jobTotal)}',
                      'Editar la factura'),
              ]),
              const SizedBox(height: 22),
              VbButton(
                key: const ValueKey('charge-as-invoice'),
                label: 'Cobrar ${charge(JobInvoiceTotal.invoice)}',
                density: VbDensity.touch,
                expand: true,
                onPressed: () => pick(JobInvoiceTotal.invoice),
              ),
              if (difference.canUpdate) ...[
                const SizedBox(height: 8),
                VbButton(
                  key: const ValueKey('charge-as-job'),
                  label:
                      'Factura al día y cobrar ${charge(JobInvoiceTotal.job)}',
                  variant: VbButtonVariant.secondary,
                  density: VbDensity.touch,
                  expand: true,
                  onPressed: () => pick(JobInvoiceTotal.job),
                ),
              ],
              const SizedBox(height: 8),
              VbButton(
                label: 'Cancelar',
                variant: VbButtonVariant.text,
                density: VbDensity.touch,
                expand: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        );
      },
    );
