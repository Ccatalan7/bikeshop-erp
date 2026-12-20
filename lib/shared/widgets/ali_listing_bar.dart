import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../modules/purchases/models/stock_cart.dart';
import '../../modules/purchases/models/stock_need.dart';
import '../../modules/purchases/models/stock_need_copy.dart';
import '../../modules/purchases/services/stock_needs_controller.dart';
import '../../modules/purchases/widgets/purchase_visual_language.dart';
import '../services/ali_listing_advisor.dart';
import '../services/aliexpress_listing.dart';
import '../themes/vinabike_theme_roles.dart';
import '../utils/row_search.dart';
import 'vb_overlay_surfaces.dart';

/// La página del vendedor no recibe el taller, las cantidades ni las decisiones.
/// En una variante nueva se descarta todo lo leído para la anterior.
class AliListingBar extends StatefulWidget {
  const AliListingBar({
    super.key,
    required this.listing,
    required this.verify,
    this.intent,
    this.controller,
    this.identify,
    this.advise,
    this.photo,
  });

  final AliExpressListing listing;
  final Future<bool> Function(AliExpressListing) verify;
  final AliListingIntent? intent;
  final StockNeedsController? controller;
  final Future<Map<String, dynamic>> Function(AliExpressListing)? identify;
  final Future<AliListingAdvice> Function(String?)? advise;
  final Future<Uint8List?> Function(Uri)? photo;

  @override
  State<AliListingBar> createState() => _AliListingBarState();
}

class _AliListingBarState extends State<AliListingBar> {
  late final _cart = widget.controller ?? StockNeedsController();
  AliExpressListing get _page => widget.listing;
  final _photos = <Uint8List>[];
  final _images = <String>[];
  String? _supplier, _needKey, _failure, _note;
  Map<String, dynamic> _match = {};
  AliListingAdvice? _advice;
  int? _packs, _baseRevision, _manualPack;
  int _request = 0;
  bool _reading = true, _saving = false, _collapsed = false;

  StockNeed? get _need => _cart.needFor(_needKey);
  StockCartLine? get _line => _supplier == null
      ? null
      : _cart.listingLine(_supplier!, _page.itemId, _page.variantKey);
  int? get _pack => _manualPack ?? _advice?.unitsPerPack ?? _line?.packSize;
  int get _step => _pack ?? 1;
  int get _amount =>
      _packs ?? (((_line?.quantity ?? 0) / _step).ceil().clamp(1, 100000));

  @override
  void initState() {
    super.initState();
    _cart.addListener(_changed);
    if (!_page.incomplete) unawaited(_load());
  }

  @override
  void dispose() {
    _cart.removeListener(_changed);
    if (widget.controller == null) _cart.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<Map<String, dynamic>> _identify(AliExpressListing page) async {
    final raw =
        await Supabase.instance.client.rpc('stock_cart_identify_v1', params: {
      'p_item_id': page.itemId,
      'p_variant_key': page.variantKey,
      'p_title': page.title,
      'p_variant': page.variant,
    });
    return Map<String, dynamic>.from(raw as Map);
  }

  Future<void> _load() async {
    final id = ++_request;
    setState(() {
      _failure = null;
      _reading = true;
    });
    try {
      await _cart.load();
      if (!mounted || id != _request) return;
      if (_cart.error != null || _cart.isStale) {
        throw StateError('sin conexión');
      }
      final found = await (widget.identify ?? _identify)(_page);
      if (!mounted || id != _request) return;
      final candidates = _cart.suppliers.where((s) => s.ali).toList();
      _match = found;
      _supplier = found['supplier_id'] as String? ??
          (candidates.length == 1 ? candidates.single.id : null);
      final intent = widget.intent;
      final hint = intent?.itemId == null || intent?.itemId == _page.itemId
          ? intent?.needKey
          : null;
      final purchase =
          found['match'] == 'purchase' ? found['need_key'] as String? : null;
      final line = _line;
      _needKey = [
        if (line != null && line.quantity > 0) line.needKey,
        purchase,
        hint,
      ].map(_cart.needFor).nonNulls.firstOrNull?.key;
      setState(() {});
      final urls = _page.photos;
      final photos =
          await Future.wait(urls.map(widget.photo ?? aliProductPhoto));
      if (!mounted || id != _request) return;
      _photos.clear();
      _images.clear();
      for (final (index, photo) in photos.indexed) {
        if (photo == null) continue;
        _photos.add(photo);
        _images.add(urls[index].toString());
      }
      await _read(_needKey);
    } catch (_) {
      if (mounted && id == _request) {
        setState(() {
          _failure = 'Carro sin conexión';
          _reading = false;
        });
      }
    }
  }

  Future<void> _read(String? key) async {
    final id = ++_request;
    setState(() {
      _needKey = key;
      _reading = true;
      _advice = null;
      _note = null;
    });
    try {
      final advice = await (widget.advise?.call(key) ??
          const AliListingAdvisor().read(
            title: _page.title,
            variant: _page.variant,
            properties: _page.properties,
            photos: _photos,
            needs: _cart.needs ?? const [],
            detail: _cart.detail,
            needKey: key,
            group: _match['group'] as Map?,
            fallbackNeedKey: _match['match'] == 'purchase'
                ? null
                : _match['need_key'] as String?,
          ));
      if (!mounted || id != _request) return;
      _advice = advice;
      _needKey = key ?? _cart.needFor(advice.needKey)?.key;
    } catch (_) {
      if (!mounted || id != _request) return;
      _note = 'Ficha sin confirmar';
    }
    if (mounted && id == _request) setState(() => _reading = false);
  }

  Future<void> _choose(BuildContext anchor, {required bool supplier}) async {
    final choices = supplier
        ? [for (final s in _cart.suppliers) (s.id, s.name)]
        : [
            for (final n in _cart.needs ?? const <StockNeed>[]) (n.key, n.label)
          ];
    final selected = await showVbSurface<String>(
      anchorContext: anchor,
      title: supplier ? 'Proveedor' : 'Qué necesitas',
      builder: (_) => _ListingChoices(choices),
    );
    if (!mounted || selected == null) return;
    if (supplier) {
      setState(() {
        _supplier = selected;
        _packs = null;
        _baseRevision = null;
        _note = null;
      });
    } else {
      await _read(selected);
    }
  }

  Future<void> _changePack(BuildContext anchor) async {
    final size = await showVbSurface<int>(
        anchorContext: anchor,
        title: 'Unidades por paquete',
        builder: (_) => _PackEditor(_pack));
    if (!mounted || size == null) return;
    setState(() {
      _manualPack = size;
      _baseRevision = _line?.revision ?? 0;
      _packs = null;
      _note = null;
    });
  }

  void _stepBy(int delta) {
    setState(() {
      _baseRevision ??= _line?.revision ?? 0;
      _packs = _amount + delta;
      _note = null;
    });
  }

  // Capturar la revisión que efectivamente se mostró. Un cambio que aún no
  // se dibujó obliga a confirmar otra vez, incluso durante la verificación.
  Future<void> _save(int revision) async {
    if (_saving || _supplier == null || _reading) return;
    final supplier = _supplier!;
    final page = _page;
    final quantity = _amount * _step;
    setState(() {
      _saving = true;
      _note = null;
    });
    try {
      if (!await widget.verify(page) ||
          !mounted ||
          page.offerKey != _page.offerKey) {
        if (mounted) _note = 'Cambió la publicación · revisa el total';
        return;
      }
      final listing = {
        ...page.toLine(),
        if (_pack != null) 'pack_size': _pack,
        'verdict': _advice?.verdict ?? 'unknown',
        'reason': _advice?.reason ?? 'Sin confirmar',
        'evidence': {
          ...?_advice?.toJson(),
          'images': _images,
          if (_manualPack != null) 'pack_source': 'operator',
        },
      };
      final current = await _cart.saveListing(
        supplierId: supplier,
        listing: listing,
        quantity: quantity,
        revision: revision,
        needKey: _advice?.assortment == true ? null : _needKey,
        productId: _advice?.assortment != true &&
                _needKey == _match['need_key'] &&
                supplier == _match['supplier_id']
            ? _match['product_id'] as String?
            : null,
      );
      if (!mounted) return;
      _baseRevision = current == null ? null : revision;
      if (current == null) {
        _packs = null;
        _note = 'Guardado';
      } else {
        _packs = quantity ~/ _step;
      }
    } catch (_) {
      if (mounted) _note = 'Sin guardar · reintenta';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _details(BuildContext anchor) async {
    final line = _page.toLine();
    final advice = _advice;
    String citation(Map<String, dynamic> fact) {
      final tag = fact['source']?.toString() ?? '';
      final label = switch (tag) {
        'variant' => 'Variante',
        'title' => 'Título',
        _ when tag.startsWith('photo:') => 'Foto ${tag.split(':').last}',
        _ when tag.startsWith('property:') =>
          'Propiedad ${tag.split(':').last}',
        _ => 'Sin leer',
      };
      return [label, if (fact['quote'] != null) '«${fact['quote']}»']
          .join(' · ');
    }

    await showVbSurface<void>(
        anchorContext: anchor,
        title: advice?.label ?? 'Ficha',
        builder: (context) {
          final theme = Theme.of(context);
          return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_page.title, style: theme.textTheme.titleSmall),
                if (_page.variant.isNotEmpty) Text(_page.variant),
                if (_photos.isNotEmpty)
                  Wrap(spacing: 8, children: [
                    for (final (index, photo) in _photos.indexed)
                      Image.memory(photo,
                          width: 84,
                          height: 84,
                          semanticLabel: 'Foto ${index + 1}',
                          cacheWidth: 256,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink())
                  ]),
                if (advice != null) ...[
                  const Divider(),
                  Text(advice.reason, style: theme.textTheme.titleSmall),
                  for (final choice in advice.choices) Text(choice.description),
                  for (final fact in advice.facts)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: Icon(switch (fact['state']) {
                          'match' => Icons.check_circle_outline,
                          'conflict' => Icons.cancel_outlined,
                          _ => Icons.help_outline
                        }),
                        title: Text(
                            '${fact['label']} · ${fact['value'] ?? 'Sin leer'} ${fact['unit'] ?? ''}'),
                        subtitle: Text([
                          citation(fact),
                          if (fact['brand_evidence']
                              case final Map<String, dynamic> brand)
                            'Marca · ${citation(brand)}',
                        ].join('\n'))),
                  if (advice.groupEvidence case final group?)
                    Text("${group['label']} · ${citation(group)}"),
                  if (advice.groupEvidence?['valve_quote']
                      case final String quote)
                    Text("Válvula · ${citation({
                          'source': advice.groupEvidence!['valve_source'],
                          'quote': quote
                        })}"),
                  if (advice.packEvidence case final pack?)
                    Text('Paquete · ${citation(pack)}'),
                  if (advice.needEvidence case final need?)
                    Text('Necesidad · ${citation(need)}'),
                ],
                const Divider(),
                Text([
                  'Paquete ${_money(_page.price)}',
                  'Envío ${_money(_page.shipping)}'
                ].join(' · ')),
                if (line['delivery'] != null) Text(line['delivery']),
                Text([
                  line['store'] ?? 'Tienda sin leer',
                  if (line['rating'] != null) '★ ${line['rating']}',
                  if (line['sold'] != null) line['sold']
                ].join(' · ')),
              ]);
        });
  }

  String _money(num? amount) {
    if (amount == null || _page.currency == null) return '—';
    return PurchaseMoney.format(amount.toDouble(), _page.currency!);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final need = _need;
    final line = _line;
    final target = widget.intent;
    final requested = target?.itemId == _page.itemId ? target?.variant : null;
    final different =
        requested != null && requested.isNotEmpty && requested != _page.variant;
    final advice = _advice;
    final tone = switch (advice?.verdict) {
      'match' => roles.success,
      'conflict' => roles.danger,
      _ => roles.warning,
    };
    final total = _page.price != null && _page.shipping != null
        ? _page.price! * _amount + _page.shipping!
        : null;
    final each = AliListingAdvisor.unitPrice(
        price: _page.price,
        shipping: _page.shipping,
        unitsPerPack: _pack,
        packages: _amount);
    final itemTitle = need?.label ?? _page.title;
    final selected = _page.variant;
    final pending =
        _baseRevision != null && _baseRevision != (_line?.revision ?? 0);
    final existing = line != null && line.quantity > 0;
    final titleStyle =
        theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    Widget button(
            String text, IconData icon, void Function(BuildContext)? action) =>
        Builder(
            builder: (anchor) => TextButton.icon(
                  onPressed: action == null ? null : () => action(anchor),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  label:
                      Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
                  icon: Icon(icon, size: 17),
                ));
    return Material(
      color: colors.surface,
      child: SafeArea(
          top: false,
          child: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 1040 &&
                MediaQuery.textScalerOf(context).scale(14) <= 17;
            final compact = _collapsed || _page.incomplete || _failure != null;
            final summary = Row(children: [
              if (_photos.isNotEmpty && !compact) ...[
                ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(_photos.first,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        cacheWidth: 136,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink())),
                const SizedBox(width: 10),
              ],
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(itemTitle,
                        style: titleStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    if (selected.isNotEmpty)
                      Text(different ? 'Elegida · $selected' : selected,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall),
                    if (_page.incomplete)
                      const Text('Elige la variante en AliExpress'),
                    if (different)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: roles.warning.container,
                              borderRadius: BorderRadius.circular(6)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Text('Buscas $requested',
                                style: theme.textTheme.labelLarge?.copyWith(
                                    color: roles.warning.onContainer,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ),
                    if (_failure != null) Text(_failure!),
                  ])),
              if (_failure != null)
                IconButton(
                    tooltip: 'Reintentar',
                    onPressed: _load,
                    icon: const Icon(Icons.refresh))
              else if (!_page.incomplete)
                IconButton(
                    tooltip: _collapsed ? 'Ver carro' : 'Ocultar carro',
                    onPressed: () => setState(() => _collapsed = !_collapsed),
                    icon: Icon(
                        _collapsed ? Icons.expand_less : Icons.expand_more)),
            ]);
            Widget stat(String label, String v) => Expanded(
                    child: Column(children: [
                  Text(v,
                      style: titleStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(label, style: theme.textTheme.bodySmall),
                ]));
            final stats = Row(children: [
              stat(
                  'Hay',
                  need == null
                      ? '—'
                      : need.byEye
                          ? 'A ojo'
                          : '${need.have}'),
              stat('Al mes', need == null ? '—' : stockNumber(need.perMonth)),
              stat('Alcanza', stockLasts(need?.months) ?? '—'),
            ]);
            final controls = Wrap(spacing: 8, children: [
              button(
                  need == null ? 'Elegir necesidad' : 'Cambiar',
                  Icons.search,
                  _saving || _reading
                      ? null
                      : (anchor) => _choose(anchor, supplier: false)),
              button(
                  _supplier == null
                      ? 'Proveedor'
                      : _cart.supplier(_supplier!)?.name ?? 'Proveedor',
                  Icons.storefront_outlined,
                  _saving || _reading
                      ? null
                      : (anchor) => _choose(anchor, supplier: true)),
              button(
                  advice?.assortment == true
                      ? '1 juego por paquete'
                      : _pack == null
                          ? '¿Cuántas por paquete?'
                          : '$_pack por paquete',
                  Icons.inventory_2_outlined,
                  _saving || _reading || advice?.assortment == true
                      ? null
                      : _changePack),
            ]);
            final verdict = Builder(
                builder: (anchor) => InkWell(
                    onTap: _reading ? null : () => _details(anchor),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          vertical: 9, horizontal: 10),
                      decoration: BoxDecoration(
                          color: tone.container,
                          borderRadius: BorderRadius.circular(9)),
                      child: Row(children: [
                        if (_reading)
                          const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                        else
                          Icon(
                              switch (advice?.verdict) {
                                'match' => Icons.check_circle_outline,
                                'conflict' => Icons.cancel_outlined,
                                _ => Icons.help_outline,
                              },
                              size: 17,
                              color: tone.onContainer),
                        const SizedBox(width: 7),
                        Expanded(
                            child: Text(
                                _reading
                                    ? 'Leyendo ficha'
                                    : advice?.reason ?? 'Sin datos',
                                style: TextStyle(
                                    fontSize: 12, color: tone.onContainer))),
                        if (!_reading) ...[
                          const SizedBox(width: 6),
                          Text(advice?.label ?? 'Falta saber',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: tone.onContainer)),
                          Icon(Icons.chevron_right,
                              size: 16, color: tone.onContainer),
                        ],
                      ]),
                    )));
            final fit = advice == null || advice.choices.isEmpty
                ? verdict
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      verdict,
                      for (final choice in advice.choices)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text.rich(
                              TextSpan(children: [
                                TextSpan(text: choice.description),
                                if (choice.confirm case final value?)
                                  TextSpan(
                                      text: '  ·  $value por confirmar',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: roles.warning.accent)),
                              ]),
                              style: theme.textTheme.bodySmall),
                        )
                    ],
                  );
            final previous = Text(
                [
                  if (existing) 'Ya está · ${line.quantity} · ${line.actor}',
                  if (pending) 'Cambió el total',
                  if (_note != null) _note!,
                ].join('   '),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: roles.info.accent));
            final quantity = Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                      child: Text(_pack == null
                          ? 'Unidades en total'
                          : _pack == 1
                              ? 'Llevar en total'
                              : 'Paquetes · ${_amount * _step} u.')),
                  IconButton(
                      tooltip: 'Sacar uno',
                      onPressed: !_saving && !_reading && _amount > 1
                          ? () => _stepBy(-1)
                          : null,
                      icon: const Icon(Icons.remove)),
                  Text('$_amount', style: titleStyle),
                  IconButton(
                      tooltip: 'Sumar uno',
                      onPressed: !_saving &&
                              !_reading &&
                              (_amount + 1) * _step <= 100000
                          ? () => _stepBy(1)
                          : null,
                      icon: const Icon(Icons.add)),
                ]);
            final amount = Row(children: [
              Expanded(
                  child: Text(
                _page.price == null
                    ? 'Precio sin leer'
                    : _page.shipping == null
                        ? '${_money(_page.price)} · envío sin leer'
                        : each == null
                            ? '${_money(_page.price)} / paquete'
                            : '${_money(each)} c/u · con envío',
                style: theme.textTheme.bodySmall,
              )),
              Text(_pack == null ? '—' : _money(total), style: titleStyle),
            ]);
            final save = FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(116, 48)),
              onPressed: _reading ||
                      _saving ||
                      _supplier == null ||
                      _cart.error != null ||
                      _cart.isStale
                  ? null
                  : () => _save(line?.revision ?? 0),
              child: Text(_saving
                  ? 'Guardando'
                  : pending
                      ? 'Confirmar total'
                      : existing
                          ? 'Cambiar total'
                          : 'Al carro'),
            );
            return ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: box.maxHeight.isFinite
                      ? box.maxHeight
                      : MediaQuery.sizeOf(context).height *
                          (compact
                              ? 0.22
                              : wide
                                  ? 0.28
                                  : 0.53)),
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: compact
                    ? summary
                    : wide
                        ? Row(children: [
                            Expanded(
                                flex: 5,
                                child: Column(children: [summary, controls])),
                            const SizedBox(width: 16),
                            Expanded(
                                flex: 4,
                                child: Column(children: [
                                  stats,
                                  const SizedBox(height: 6),
                                  fit
                                ])),
                            const SizedBox(width: 16),
                            Expanded(
                                flex: 3,
                                child: Column(children: [
                                  quantity,
                                  amount,
                                  if (existing || pending || _note != null)
                                    previous
                                ])),
                            const SizedBox(width: 16),
                            save,
                          ])
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                                summary,
                                controls,
                                stats,
                                const SizedBox(height: 10),
                                fit,
                                if (existing || pending || _note != null)
                                  Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: previous),
                                quantity,
                                amount,
                                const SizedBox(height: 10),
                                save,
                              ]),
              ),
            );
          })),
    );
  }
}

class _ListingChoices extends StatefulWidget {
  const _ListingChoices(this.options);
  final List<(String, String)> options;
  @override
  State<_ListingChoices> createState() => _ListingChoicesState();
}

class _ListingChoicesState extends State<_ListingChoices> {
  RowSearch query = RowSearch('');
  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
            decoration: const InputDecoration(
                labelText: 'Buscar', prefixIcon: Icon(Icons.search)),
            onChanged: (s) => setState(() => query = RowSearch(s))),
        for (final option in widget.options.where((o) => query.matches([o.$2])))
          ListTile(
              title: Text(option.$2),
              onTap: () => Navigator.pop(context, option.$1)),
      ]);
}

class _PackEditor extends StatefulWidget {
  const _PackEditor(this.size);
  final int? size;
  @override
  State<_PackEditor> createState() => _PackEditorState();
}

class _PackEditorState extends State<_PackEditor> {
  late int? _size = widget.size;
  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(
            initialValue: _size?.toString(),
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Unidades'),
            onChanged: (v) => setState(() => _size = int.tryParse(v.trim()))),
        const SizedBox(height: 10),
        FilledButton(
            onPressed: _size != null && _size! > 0 && _size! <= 10000
                ? () => Navigator.pop(context, _size)
                : null,
            child: const Text('Usar cantidad')),
      ]);
}
