import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../purchases/widgets/stock_controls.dart'
    show StockLink, StockQuietButton;
import '../models/service_price.dart';
import '../models/service_price_copy.dart';
import 'service_price_controls.dart';

/// Lo que se puede hacer desde una fila. Lo cumple la página.
abstract interface class ServicePriceActions {
  bool get canDecide;
  bool get isBusy;
  DateTime get now;

  double? nextOf(ServicePrice service);
  bool changes(ServicePrice service);
  bool goesIn(ServicePrice service);

  void write(ServicePrice service, double? price);
  void toggle(ServicePrice service);
  void keep(ServicePrice service);
  void askOthers(ServicePrice service);
  void removeMarket(ServiceMarketPrice other);
  void openService(ServicePrice service);
  void openPage(String url, String title);
}

/// Los anchos de la tabla, para que el encabezado y las filas calcen.
abstract final class ServicePriceColumns {
  static const double opens = 26;
  static const double list = 76;
  static const double charged = 90;
  static const double next = 104;
  static const double gain = 108;
  static const double goes = 60;
  static const double bandGap = 30;
  static const double gutter = 24;
  static const double narrowGutter = 20;

  /// Bajo este ancho va la fila del teléfono.
  static const double wide = 900;

  static double gutterOf({required bool wide}) => wide ? gutter : narrowGutter;
}

/// Un servicio: lo que dice la lista, lo que se cobra, lo que cobran otros y
/// el precio nuevo. Tocarlo abre el porqué ahí mismo.
class ServicePriceRow extends StatelessWidget {
  const ServicePriceRow({
    super.key,
    required this.service,
    required this.actions,
    required this.open,
    required this.onToggle,
    required this.wide,
  });

  final ServicePrice service;
  final ServicePriceActions actions;
  final bool open;
  final VoidCallback onToggle;
  final bool wide;

  bool get _changes => actions.changes(service);

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    final spoken = [
      service.name,
      'lista ${jobStepMoney(service.price)}',
      if (service.charged case final charged?)
        'se cobra ${jobStepMoney(charged)}',
      if (service.marketPrice case final others?)
        'otros ${jobStepMoney(others)}',
      servicePerMonth(service),
    ].join(', ');
    return ColoredBox(
      color: open ? scheme.surfaceContainerLow : Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              Positioned.fill(
                child: Semantics(
                  button: true,
                  expanded: open,
                  label: spoken,
                  excludeSemantics: true,
                  onTap: onToggle,
                  child: InkWell(onTap: onToggle),
                ),
              ),
              wide ? _buildWide(context) : _buildNarrow(context),
            ],
          ),
          if (open)
            ServicePriceDetail(service: service, actions: actions, wide: wide)
          else
            Container(
              height: 1,
              margin: EdgeInsets.symmetric(
                horizontal: ServicePriceColumns.gutterOf(wide: wide),
              ),
              color: roles.hairline,
            ),
        ],
      ),
    );
  }

  Widget _buildWide(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final next = actions.nextOf(service);
    return SizedBox(
      height: 60,
      child: Padding(
        padding:
            const EdgeInsets.symmetric(horizontal: ServicePriceColumns.gutter),
        child: Row(
          children: [
            IgnorePointer(child: _opens(context)),
            Expanded(
              flex: 5,
              child: IgnorePointer(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _name(context, 14),
                    const SizedBox(height: 2),
                    Text(servicePerMonth(service),
                        style: servicePriceCell(context, size: 12.5)),
                  ],
                ),
              ),
            ),
            _figure(
              ServicePriceColumns.list,
              jobStepMoney(service.price),
              servicePriceCell(context,
                  color: scheme.onSurface, weight: FontWeight.w700),
            ),
            _figure(
              ServicePriceColumns.charged,
              service.charged == null ? '—' : jobStepMoney(service.charged!),
              _chargedStyle(context),
            ),
            const SizedBox(width: ServicePriceColumns.bandGap),
            Expanded(
              flex: 6,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: ServiceMarketBand(service: service, next: next),
                ),
              ),
            ),
            if (actions.canDecide) ...[
              const SizedBox(width: ServicePriceColumns.bandGap),
              SizedBox(
                width: ServicePriceColumns.next,
                child: _next(touch: false),
              ),
              _figure(
                ServicePriceColumns.gain,
                _changes ? servicePriceGain(service, next!) : '—',
                _gainStyle(context, size: 13.5),
              ),
              SizedBox(
                width: ServicePriceColumns.goes,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _goes(touch: false),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNarrow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final next = actions.nextOf(service);
    final muted = servicePriceCell(context, size: 13);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ServicePriceColumns.narrowGutter,
        12,
        ServicePriceColumns.narrowGutter,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IgnorePointer(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _name(context, 15, lines: 2)),
                const SizedBox(width: 12),
                _opens(context),
              ],
            ),
          ),
          const SizedBox(height: 3),
          IgnorePointer(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: servicePerMonth(service)),
                if (service.charged case final charged?) ...[
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: 'se cobra ${jobStepMoney(charged)}',
                    style: service.outgrewList
                        ? _chargedStyle(context).copyWith(fontSize: 13)
                        : null,
                  ),
                ],
                if (service.marketPrice case final others?)
                  TextSpan(text: ' · otros ${jobStepMoney(others)}'),
              ]),
              style: muted.copyWith(height: 1.4),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IgnorePointer(
                child: Text(
                  jobStepMoney(service.price),
                  style: servicePriceCell(
                    context,
                    color: scheme.onSurface,
                    weight: FontWeight.w700,
                    size: 16,
                  ),
                ),
              ),
              if (actions.canDecide) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: Icon(Icons.arrow_forward,
                      size: 16, color: scheme.onSurfaceVariant),
                ),
                SizedBox(width: 112, child: _next(touch: true)),
              ],
              const SizedBox(width: 10),
              Expanded(
                child: IgnorePointer(
                  child: !_changes
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              servicePriceGain(service, next!),
                              maxLines: 2,
                              textAlign: TextAlign.right,
                              style: _gainStyle(context, size: 13.5),
                            ),
                            if (service.gainAt(next) != 0)
                              Text(
                                'al mes',
                                style: servicePriceCell(context, size: 12),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(width: 6),
              _goes(touch: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _figure(double width, String text, TextStyle style) => IgnorePointer(
        child: SizedBox(
          width: width,
          child: Text(
            text,
            maxLines: 1,
            textAlign: TextAlign.right,
            style: style,
          ),
        ),
      );

  TextStyle _chargedStyle(BuildContext context) => service.outgrewList
      ? servicePriceCell(context,
          color: servicePriceLateInk(context), weight: FontWeight.w700)
      : servicePriceCell(context);

  TextStyle _gainStyle(BuildContext context, {required double size}) {
    final sums = actions.goesIn(service) &&
        service.gainAt(actions.nextOf(service)!) != 0;
    return servicePriceCell(
      context,
      color: sums ? Theme.of(context).colorScheme.onSurface : null,
      weight: sums ? FontWeight.w700 : FontWeight.w500,
      size: size,
    );
  }

  Widget _opens(BuildContext context) => SizedBox(
        width: wide ? ServicePriceColumns.opens : 20,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Icon(
            open ? Icons.expand_less : Icons.expand_more,
            size: wide ? 18 : 20,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );

  Widget _name(BuildContext context, double size, {int lines = 1}) => Text(
        service.name,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: size,
          height: 1.25,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      );

  Widget _next({required bool touch}) => ServicePriceField(
        key: ValueKey('service-price-field-${service.id}'),
        value: actions.nextOf(service),
        hint: service.price,
        label: service.name,
        enabled: !actions.isBusy,
        touch: touch,
        onChanged: (price) => actions.write(service, price),
      );

  Widget _goes({required bool touch}) {
    if (!actions.canDecide || !_changes) {
      // El lugar queda: al escribir un precio, el campo no se mueve.
      return actions.canDecide && touch
          ? const SizedBox(width: 56, height: 48)
          : const SizedBox.shrink();
    }
    return ServicePriceSwitch(
      key: ValueKey('service-price-goes-${service.id}'),
      value: actions.goesIn(service),
      label: 'Cambiar ${service.name} '
          'a ${jobStepMoney(actions.nextOf(service)!)}',
      touch: touch,
      onChanged: actions.isBusy ? null : () => actions.toggle(service),
    );
  }
}

/// El porqué del precio propuesto y lo que cobran los demás, con el nuestro en
/// su lugar.
class ServicePriceDetail extends StatelessWidget {
  const ServicePriceDetail({
    super.key,
    required this.service,
    required this.actions,
    required this.wide,
  });

  final ServicePrice service;
  final ServicePriceActions actions;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final gutter = ServicePriceColumns.gutterOf(wide: wide);
    final why = _buildWhy(context);
    final others = _buildOthers(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        wide ? gutter + ServicePriceColumns.opens : gutter,
        2,
        gutter,
        20,
      ),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: why),
                const SizedBox(width: 48),
                Expanded(flex: 6, child: others),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [why, const SizedBox(height: 20), others],
            ),
    );
  }

  Widget _buildWhy(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final changed = service.changed;
    final proposal = service.proposal;
    final facts = [
      if (serviceOverList(service) case final over?) over,
      if (changed != null)
        'Cambió el ${serviceDay(changed.at, now: actions.now)}, '
            'antes ${jobStepMoney(changed.from)}',
      if (service.onWeb) 'También en la tienda web',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (proposal != null && proposal.reason.isNotEmpty) ...[
          Text(
            proposal.reason,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 10),
        ],
        for (final fact in facts)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(fact, style: servicePriceCell(context, size: 13)),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (proposal != null && actions.canDecide)
              StockQuietButton(
                key: ValueKey('service-price-keep-${service.id}'),
                label: 'Queda igual',
                touch: !wide,
                onPressed: actions.isBusy ? null : () => actions.keep(service),
              ),
            if (proposal == null && changed != null && actions.canDecide)
              StockQuietButton(
                label: 'Volver a ${jobStepMoney(changed.from)}',
                touch: !wide,
                onPressed: actions.isBusy
                    ? null
                    : () => actions.write(service, changed.from),
              ),
            StockLink(
              label: 'Abrir servicio',
              touch: !wide,
              onPressed: () => actions.openService(service),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildOthers(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final next = actions.changes(service) ? actions.nextOf(service) : null;
    final warning = VinabikeThemeRoles.of(context).warning;
    final rows = <(double, Widget)>[
      for (final other in service.market) (other.price, _other(context, other)),
      (
        service.price,
        _ours(
          context,
          label: 'Lista de hoy',
          price: service.price,
          mark: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: next == null ? scheme.onSurface : warning.accent,
            ),
          ),
          ink: scheme.onSurface,
        ),
      ),
      if (next != null)
        (
          next,
          _ours(
            context,
            label: 'Precio nuevo',
            price: next,
            mark: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.primary, width: 2.4),
              ),
            ),
            ink: scheme.primary,
          ),
        ),
    ];
    // Del más barato al más caro; a igual precio, primero los otros.
    final ordered = [
      for (final (index, (price, row)) in rows.indexed) (price, index, row),
    ]..sort((a, b) {
        final byPrice = a.$1.compareTo(b.$1);
        return byPrice != 0 ? byPrice : a.$2.compareTo(b.$2);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Otros talleres',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
            StockLink(
              key: ValueKey('service-price-ask-${service.id}'),
              label: 'Anotar otro',
              touch: !wide,
              onPressed:
                  actions.isBusy ? null : () => actions.askOthers(service),
            ),
          ],
        ),
        for (final (_, _, row) in ordered) row,
      ],
    );
  }

  Widget _ours(
    BuildContext context, {
    required String label,
    required double price,
    required Widget mark,
    required Color ink,
  }) =>
      SizedBox(
        height: wide ? 30 : 40,
        child: Row(
          children: [
            SizedBox(width: 20, child: Center(child: mark)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: servicePriceCell(context,
                    color: ink, weight: FontWeight.w700, size: 13.5),
              ),
            ),
            Text(
              jobStepMoney(price),
              style: servicePriceCell(context,
                  color: ink, weight: FontWeight.w700, size: 13.5),
            ),
            SizedBox(width: wide ? 124 : 96),
          ],
        ),
      );

  Widget _other(BuildContext context, ServiceMarketPrice other) {
    final scheme = Theme.of(context).colorScheme;
    final url = other.url;
    final note = other.note;
    final shop = url == null
        ? Text(
            other.shop,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                servicePriceCell(context, color: scheme.onSurface, size: 13.5),
          )
        : Semantics(
            link: true,
            label: '${other.shop}, abrir su página',
            excludeSemantics: true,
            onTap: () => actions.openPage(url, other.source),
            child: InkWell(
              onTap: () => actions.openPage(url, other.source),
              borderRadius: BorderRadius.circular(5),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        other.shop,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: servicePriceCell(
                          context,
                          color: scheme.primary,
                          weight: FontWeight.w600,
                          size: 13.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Icon(Icons.open_in_new, size: 13, color: scheme.primary),
                  ],
                ),
              ),
            ),
          );
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: wide ? 30 : 48),
      child: Row(
        children: [
          const SizedBox(width: 28),
          Expanded(
            child: wide
                ? Row(
                    children: [
                      Flexible(child: shop),
                      if (note != null) ...[
                        const SizedBox(width: 10),
                        Flexible(child: _note(context, note)),
                      ],
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      shop,
                      if (note != null) _note(context, note),
                    ],
                  ),
          ),
          const SizedBox(width: 10),
          Text(
            jobStepMoney(other.price),
            style: servicePriceCell(
              context,
              color: scheme.onSurface,
              weight: FontWeight.w600,
              size: 13.5,
            ),
          ),
          SizedBox(
            width: wide ? 88 : 48,
            child: other.readOn == null
                ? null
                : Text(
                    serviceDay(other.readOn!, now: actions.now),
                    maxLines: 1,
                    textAlign: TextAlign.right,
                    style: servicePriceCell(context, size: 12.5),
                  ),
          ),
          SizedBox(
            width: wide ? 36 : 48,
            height: wide ? 30 : 48,
            child: IconButton(
              tooltip: 'Quitar ${other.shop}',
              padding: EdgeInsets.zero,
              iconSize: 15,
              visualDensity: VisualDensity.standard,
              icon: const Icon(Icons.close),
              color: scheme.onSurfaceVariant,
              onPressed:
                  actions.isBusy ? null : () => actions.removeMarket(other),
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, String note) => Text(
        note,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: servicePriceCell(context, size: 12.5),
      );
}
