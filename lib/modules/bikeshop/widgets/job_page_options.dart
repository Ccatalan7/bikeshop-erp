import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/job_glance.dart' show jobLineName;
import '../models/job_next_step.dart' show jobStepMoney;
import '../services/bike_pending_work.dart';
import 'job_gap_options.dart';
import 'job_page_text.dart';

/// Con qué se hace algo que pidió el cliente o el diagnóstico: se abre en su
/// misma fila, y un toque lo agrega. Se ve como lo que encuentra «Agregar».
class JobPageOptions extends StatelessWidget {
  const JobPageOptions({
    super.key,
    required this.item,
    required this.inset,
    required this.wide,
    required this.load,
    required this.onPick,
    required this.actions,
  });

  final BikePendingWork item;
  final double inset;
  final bool wide;
  final Future<List<JobDiagnosisOption>> Function() load;

  /// Nulo mientras algo corre.
  final ValueChanged<JobDiagnosisOption>? onPick;

  /// `Buscar otro`, `No hace falta`.
  final List<JobPageAct> actions;

  @override
  Widget build(BuildContext context) =>
      JobGapOptions(load: load, builder: _list);

  Widget _list(BuildContext context, List<JobDiagnosisOption>? options,
      VoidCallback? retry) {
    final hair = VinabikeThemeRoles.of(context).hairline;
    final rule =
        Divider(height: 1, indent: inset, endIndent: inset, color: hair);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // El mismo alto mientras llega: lo de abajo no salta.
        if (options == null && retry == null)
          const SizedBox(
            height: 48,
            child: Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(minHeight: 2),
            ),
          ),
        for (final option in options ?? const <JobDiagnosisOption>[]) ...[
          rule,
          _option(option),
        ],
        if (options?.isEmpty ?? false) ...[
          rule,
          JobPageRow(inset: inset, wide: wide, name: 'No hay en el catálogo'),
        ],
        if (retry != null) ...[
          rule,
          JobPageRow(
            key: const ValueKey('job-page-options-again'),
            inset: inset,
            wide: wide,
            name: 'No se pudo leer el catálogo',
            detail: TextSpan(
              text: 'Reintentar',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600),
            ),
            onTap: retry,
          ),
        ],
        if (options != null || retry != null) rule,
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Wrap(children: actions),
        ),
      ],
    );
  }

  Widget _option(JobDiagnosisOption option) {
    final each = item.gap?.priceWith(option) ?? option.price;
    final many = item.quantity != 1;
    return JobPageRow(
      key: ValueKey('job-page-option-${option.productId}'),
      inset: inset,
      wide: wide,
      name: jobLineName(option.name),
      adds: true,
      detail: switch ([
        if (many) '${jobStepMoney(each)} c/u',
        if (each > option.price) 'con instalación',
        if (option.stock case final stock?) bikePendingStock(stock),
      ].join(' · ')) {
        '' => null,
        final facts =>
          TextSpan(text: '${facts[0].toUpperCase()}${facts.substring(1)}'),
      },
      amount: jobStepMoney(each * item.quantity),
      onTap: onPick == null ? null : () => onPick!(option),
    );
  }
}
