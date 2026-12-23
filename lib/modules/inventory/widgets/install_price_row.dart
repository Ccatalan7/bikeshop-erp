import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/service_price.dart';
import 'service_price_controls.dart';
import 'service_price_row.dart' show ServicePriceColumns;

/// Lo que se suma al precio de un repuesto por ponerlo, en las columnas de la
/// lista de servicios: lo de hoy, lo que se ha cobrado y el monto nuevo.
class InstallPriceRow extends StatelessWidget {
  const InstallPriceRow({
    super.key,
    required this.install,
    required this.next,
    required this.onWrite,
    required this.wide,
    this.enabled = true,
  });

  final InstallPrice install;
  final double? next;

  /// Nulo si quien mira no aprueba los precios.
  final ValueChanged<double?>? onWrite;
  final bool wide;
  final bool enabled;

  static String _more(double? amount) =>
      amount == null || amount == 0 ? '—' : '+${jobStepMoney(amount)}';

  String get _times => install.times == 0
      ? 'Sin ventas'
      : '${install.usualTimes} de ${install.times} veces';
  static const _included = 'Incluida al regular el freno';

  @override
  Widget build(BuildContext context) {
    final onWrite = this.onWrite;
    final field = onWrite == null
        ? null
        : ServicePriceField(
            key: ValueKey('install-price-field-${install.key}'),
            value: next,
            hint: null,
            label: 'la instalación de ${install.part.toLowerCase()}',
            onChanged: onWrite,
            enabled: enabled,
            touch: !wide,
          );
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
          ),
        ),
        child: wide ? _buildWide(context, field) : _buildNarrow(context, field),
      ),
    );
  }

  Widget _name(BuildContext context, double size) => Text(
        install.part,
        style: TextStyle(
          fontSize: size,
          height: 1.25,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      );

  Widget _buildWide(BuildContext context, Widget? field) {
    final today = servicePriceCell(context,
        color: Theme.of(context).colorScheme.onSurface,
        weight: FontWeight.w700);
    Widget figure(double width, String text, TextStyle style) => SizedBox(
          width: width,
          child: Text(text, textAlign: TextAlign.right, style: style),
        );
    return SizedBox(
      height: 60,
      child: Row(
        children: [
          const SizedBox(width: ServicePriceColumns.opens),
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _name(context, 14),
                const SizedBox(height: 2),
                Text(_times, style: servicePriceCell(context, size: 12.5)),
              ],
            ),
          ),
          figure(ServicePriceColumns.list, _more(install.amount), today),
          figure(ServicePriceColumns.charged, _more(install.usual),
              servicePriceCell(context)),
          const SizedBox(width: ServicePriceColumns.bandGap),
          Expanded(
            flex: 6,
            child: install.unlessServiced
                ? Text(_included, style: servicePriceCell(context, size: 12.5))
                : const SizedBox.shrink(),
          ),
          if (field != null) ...[
            const SizedBox(width: ServicePriceColumns.bandGap),
            SizedBox(width: ServicePriceColumns.next, child: field),
            const SizedBox(
                width: ServicePriceColumns.gain + ServicePriceColumns.goes),
          ],
        ],
      ),
    );
  }

  Widget _buildNarrow(BuildContext context, Widget? field) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _name(context, 15),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (install.usual case final usual?)
                        'se cobra ${_more(usual)} · $_times'
                      else
                        _times,
                      if (install.unlessServiced) _included,
                    ].join('\n'),
                    style: servicePriceCell(context, size: 13)
                        .copyWith(height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (field == null)
              Text(
                _more(install.amount),
                style: servicePriceCell(
                  context,
                  color: Theme.of(context).colorScheme.onSurface,
                  weight: FontWeight.w700,
                  size: 16,
                ),
              )
            else
              SizedBox(width: 112, child: field),
          ],
        ),
      );
}
