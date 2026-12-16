import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/service_price.dart';
import '../models/service_price_copy.dart';
import '../services/service_prices_controller.dart';
import 'service_price_controls.dart';
import 'service_prices_view.dart';

/// Lo que cobra otro taller, anotado de una vez: se pregunta por varios
/// servicios en la misma visita o llamada.
class ServiceMarketForm extends StatefulWidget {
  const ServiceMarketForm({
    super.key,
    required this.services,
    required this.draft,
    required this.onSave,
    required this.onClose,
    this.first,
    this.showsTitle = true,
  });

  final List<ServicePrice> services;

  /// El servicio desde donde se abrió: va primero.
  final ServicePrice? first;
  final ServiceMarketDraft draft;

  /// En el teléfono el título y «Volver» van en la barra de arriba.
  final bool showsTitle;

  /// Devuelve el error, o nulo si quedó.
  final Future<Object?> Function() onSave;
  final VoidCallback onClose;

  @override
  State<ServiceMarketForm> createState() => _ServiceMarketFormState();
}

class _ServiceMarketFormState extends State<ServiceMarketForm> {
  ServiceMarketDraft get _draft => widget.draft;

  late final TextEditingController _source =
      TextEditingController(text: _draft.source);
  late final TextEditingController _place =
      TextEditingController(text: _draft.place);
  late final TextEditingController _url =
      TextEditingController(text: _draft.url);
  bool _saving = false;
  bool _failed = false;

  late final List<ServicePrice> _services = [
    if (widget.first case final first?) first,
    for (final service in widget.services)
      if (service.id != widget.first?.id) service,
  ];

  late final List<ServiceMarketPrice> _shops = serviceShops(widget.services);

  @override
  void dispose() {
    _source.dispose();
    _place.dispose();
    _url.dispose();
    super.dispose();
  }

  bool get _badUrl {
    final url = _draft.url.trim();
    return url.isNotEmpty && !url.startsWith('https://');
  }

  bool get _ready =>
      _draft.source.trim().isNotEmpty && _draft.prices.isNotEmpty && !_badUrl;

  /// Lo que ya se sabía de ese taller: queda a la vista para ponerlo al día.
  double? _known(ServicePrice service) {
    final source = _draft.source.trim().toLowerCase();
    final place = _draft.place.trim().toLowerCase();
    for (final other in service.market) {
      if (other.source.toLowerCase() == source &&
          (other.place ?? '').toLowerCase() == place) {
        return other.price;
      }
    }
    return null;
  }

  void _pick(ServiceMarketPrice shop) => setState(() {
        _source.text = _draft.source = shop.source;
        _place.text = _draft.place = shop.place ?? '';
        _url.text = _draft.url = shop.url ?? '';
      });

  Future<void> _save() async {
    if (!_ready || _saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final error = await widget.onSave();
    // Si quedó, la lista ya volvió.
    if (!mounted || error == null) return;
    setState(() {
      _saving = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        final gutter = wide ? 24.0 : 20.0;
        final source = TextField(
          key: const ValueKey('service-market-source'),
          controller: _source,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Taller'),
          onChanged: (text) => setState(() => _draft.source = text),
        );
        final place = TextField(
          key: const ValueKey('service-market-place'),
          controller: _place,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Lugar (opcional)'),
          onChanged: (text) => setState(() => _draft.place = text),
        );
        return Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.showsTitle)
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter - 10, 8, gutter, 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 48,
                          height: 48,
                          child: IconButton(
                            tooltip: 'Volver a los precios',
                            onPressed: _saving ? null : widget.onClose,
                            icon: const Icon(Icons.arrow_back, size: 20),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              ServicePricesView.askingTitle,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 24),
                    children: [
                      if (_shops.isNotEmpty) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final shop in _shops)
                              ActionChip(
                                label: Text(shop.shop),
                                materialTapTargetSize: wide
                                    ? MaterialTapTargetSize.shrinkWrap
                                    : MaterialTapTargetSize.padded,
                                onPressed: _saving ? null : () => _pick(shop),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (wide)
                        Row(
                          children: [
                            Expanded(flex: 3, child: source),
                            const SizedBox(width: 12),
                            Expanded(flex: 2, child: place),
                          ],
                        )
                      else ...[
                        source,
                        const SizedBox(height: 12),
                        place,
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('service-market-url'),
                        controller: _url,
                        enabled: !_saving,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: 'Enlace (opcional)',
                          errorText: _badUrl ? 'Parte con https://' : null,
                        ),
                        onChanged: (text) => setState(() => _draft.url = text),
                      ),
                      const SizedBox(height: 18),
                      for (final (index, service) in _services.indexed)
                        _line(context, service, index, wide: wide),
                    ],
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(top: BorderSide(color: roles.hairline)),
                  ),
                  padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 10),
                  child: SafeArea(
                    top: false,
                    child: Row(
                      children: [
                        Expanded(
                          child: _failed
                              ? Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    'No se guardó',
                                    style: servicePriceCell(
                                      context,
                                      color: servicePriceLateInk(context),
                                      weight: FontWeight.w600,
                                      size: 13.5,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        VbButton(
                          key: const ValueKey('service-market-save'),
                          label: _draft.prices.isEmpty
                              ? 'Guardar'
                              : 'Guardar '
                                  '${servicePricesCount(_draft.prices.length)}',
                          busy: _saving,
                          onPressed: _ready ? _save : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _line(
    BuildContext context,
    ServicePrice service,
    int index, {
    required bool wide,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  service.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                Text(
                  'Aquí ${jobStepMoney(service.price)}',
                  style: servicePriceCell(context, size: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 120,
            child: ServicePriceField(
              key: ValueKey('service-market-price-${service.id}'),
              value: _draft.prices[service.id],
              hint: _known(service),
              label: 'otro taller por ${service.name}',
              enabled: !_saving,
              touch: !wide,
              last: index == _services.length - 1,
              onChanged: (price) => setState(() {
                if (price == null || price <= 0) {
                  _draft.prices.remove(service.id);
                } else {
                  _draft.prices[service.id] = price;
                }
              }),
            ),
          ),
        ],
      ),
    );
  }
}
