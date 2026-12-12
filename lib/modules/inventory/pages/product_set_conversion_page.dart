import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_money_text.dart';
import '../models/product_set_conversion.dart';
import '../services/product_set_conversion_service.dart';

/// Ruta de «Convertir en juego» de una ficha. Con [setId] abre «Unir a un
/// juego que ya existe» con ese juego elegido.
String productSetConversionRoute(String productId, {String? setId}) {
  final base =
      '/inventory/products/${Uri.encodeComponent(productId)}/convert-to-set';
  return setId == null ? base : '$base?set=${Uri.encodeQueryComponent(setId)}';
}

/// «Convertir en juego» (R-76, lienzo aprobado el 2026-12-12): una ficha que
/// era un juego sin desglosar pasa a ser el juego con sus piezas, o entrega
/// sus unidades a un juego que ya existe. Todo lo hace
/// `convert_product_to_set_v1`: traspaso a costo, sin asiento.
class ProductSetConversionPage extends StatefulWidget {
  const ProductSetConversionPage({
    super.key,
    required this.productId,
    this.initialSetId,
    this.service,
    this.includeWorkspaceShell = true,
  });

  final String productId;
  final String? initialSetId;
  final ProductSetConversionService? service;

  /// false sólo en las pruebas: la página sin el cromo del ERP.
  final bool includeWorkspaceShell;

  static const Key backKey = Key('product-set-conversion-back');
  static const Key confirmKey = Key('product-set-conversion-confirm');
  static const Key cancelKey = Key('product-set-conversion-cancel');
  static const Key buildModeKey = Key('product-set-conversion-mode-build');
  static const Key joinModeKey = Key('product-set-conversion-mode-join');
  static const Key addPieceKey = Key('product-set-conversion-add-piece');
  static const Key searchKey = Key('product-set-conversion-search');
  static Key layoutKey(ProductSetPieceLayout layout) =>
      Key('product-set-conversion-layout-${layout.name}');
  static Key pieceNameKey(int index) =>
      Key('product-set-conversion-piece-name-$index');
  static Key pieceSkuKey(int index) =>
      Key('product-set-conversion-piece-sku-$index');
  static Key pieceLabelKey(int index) =>
      Key('product-set-conversion-piece-label-$index');
  static Key pieceQuantityKey(int index) =>
      Key('product-set-conversion-piece-quantity-$index');
  static Key piecePercentKey(int index) =>
      Key('product-set-conversion-piece-percent-$index');
  static Key piecePriceKey(int index) =>
      Key('product-set-conversion-piece-price-$index');
  static Key pieceRemoveKey(int index) =>
      Key('product-set-conversion-piece-remove-$index');
  static Key setKey(String setId) => Key('product-set-conversion-set-$setId');

  @override
  State<ProductSetConversionPage> createState() =>
      _ProductSetConversionPageState();
}

class _PieceFields {
  _PieceFields({
    required String label,
    required String name,
    required String sku,
    int quantity = 1,
    double? percent,
    double? price,
  })  : label = TextEditingController(text: label),
        name = TextEditingController(text: name),
        sku = TextEditingController(text: sku),
        quantity = TextEditingController(text: '$quantity'),
        percent = TextEditingController(
            text: percent == null ? '' : _formatPercent(percent)),
        price = TextEditingController(
            text: price == null ? '' : price.round().toString());

  final TextEditingController label;
  final TextEditingController name;
  final TextEditingController sku;
  final TextEditingController quantity;
  final TextEditingController percent;
  final TextEditingController price;

  int get quantityValue {
    final value = int.tryParse(quantity.text.trim()) ?? 1;
    return value.clamp(1, 99);
  }

  double? get percentValue {
    final text = percent.text.replaceAll(',', '.').trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    return value?.clamp(0, 100).toDouble();
  }

  double? get priceValue {
    final digits = price.text.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.isEmpty ? null : double.parse(digits);
  }

  void dispose() {
    label.dispose();
    name.dispose();
    sku.dispose();
    quantity.dispose();
    percent.dispose();
    price.dispose();
  }
}

String _formatPercent(double value) {
  final rounded = (value * 10).round() / 10;
  return rounded == rounded.roundToDouble()
      ? rounded.round().toString()
      : rounded.toStringAsFixed(1).replaceAll('.', ',');
}

String _money(num value) => VbMoneyText.formatClp(value);

/// Costo por unidad: entero cuando lo es, con dos decimales cuando no.
String _unitMoney(double value) {
  if ((value - value.roundToDouble()).abs() < 0.005) return _money(value);
  final whole = value.truncate();
  final cents = ((value - whole) * 100).round().toString().padLeft(2, '0');
  return '${_money(whole)},$cents';
}

String _units(int value) => value < 0 ? '−${value.abs()}' : '$value';

/// «Izquierdo» → «izquierdos»; una etiqueta de varias palabras queda igual.
String _plural(String label) {
  final word = label.trim().toLowerCase();
  if (word.isEmpty || word.contains(' ')) return word;
  return RegExp(r'[aeiouáéíóú]$').hasMatch(word) ? '${word}s' : '${word}es';
}

final RegExp _setPrefix =
    RegExp(r'^(juego|set|kit|par|pack)\s+(de\s+)?', caseSensitive: false);

String _defaultPieceName(String productName, String label) {
  final rest = productName.trim().replaceFirst(_setPrefix, '').trim();
  final base = rest.isEmpty ? productName.trim() : rest;
  return '$base - $label';
}

class _ProductSetConversionPageState extends State<ProductSetConversionPage> {
  late final ProductSetConversionService _service =
      widget.service ?? ProductSetConversionService();
  final String _operationKey = 'erp_set_conversion:${const Uuid().v4()}';
  final TextEditingController _search = TextEditingController();
  final List<_PieceFields> _pieces = [];

  ProductSetConversionPreview? _preview;
  ProductSetConversionMode _mode = ProductSetConversionMode.buildHere;
  ProductSetPieceLayout _layout = ProductSetPieceLayout.leftRight;
  String? _selectedSetId;
  SetConversionCandidate? _selectedSet;
  List<SetConversionCandidate>? _searchResults;
  Set<String> _skuConflicts = const {};
  Timer? _searchDebounce;
  Timer? _skuDebounce;
  bool _loading = true;
  bool _selecting = false;
  bool _searching = false;
  bool _converting = false;
  String? _loadError;
  String? _error;
  int _selectGeneration = 0;
  int _searchGeneration = 0;
  int _skuGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _skuDebounce?.cancel();
    _search.dispose();
    for (final piece in _pieces) {
      piece.dispose();
    }
    super.dispose();
  }

  void _close([ProductSetConversionResult? result]) => ReturnNavigation.close(
        context,
        fallbackRoute:
            '/inventory/products/${Uri.encodeComponent(widget.productId)}/edit',
        result: result,
      );

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final preview = await _service.preview(
        productId: widget.productId,
        setId: widget.initialSetId,
      );
      if (!mounted) return;
      final same = preview.sameSet;
      setState(() {
        _preview = preview;
        _layout = ProductSetPieceLayout.fromStored(preview.product.setType);
        _resetPieces();
        _selectedSet = preview.selectedSet;
        _selectedSetId = preview.selectedSet?.id ??
            same?.id ??
            preview.candidates.firstOrNull?.id;
        _mode = widget.initialSetId != null
            ? ProductSetConversionMode.joinExisting
            : ProductSetConversionMode.buildHere;
        _loading = false;
      });
      if (_selectedSet == null && _selectedSetId != null) {
        unawaited(_selectSet(_selectedSetId!));
      }
      _checkSkus();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'No se pudo leer la ficha.';
      });
    }
  }

  void _resetPieces() {
    final product = _preview?.product;
    if (product == null) return;
    for (final piece in _pieces) {
      piece.dispose();
    }
    _pieces.clear();
    final defaults = _layout.defaults;
    final share = 100 / defaults.length;
    for (final item in defaults) {
      _pieces.add(_PieceFields(
        label: item.label,
        name: _defaultPieceName(product.name, item.label),
        sku: '${product.sku}-${item.suffix}',
        percent: share,
        price: (product.price ?? 0) / defaults.length,
      ));
    }
  }

  void _changeLayout(ProductSetPieceLayout layout) {
    if (_converting || layout == _layout) return;
    setState(() {
      _layout = layout;
      _resetPieces();
      _error = null;
    });
    _checkSkus();
  }

  void _addPiece() {
    final product = _preview?.product;
    if (product == null || _converting || _pieces.length >= 12) return;
    setState(() {
      final number = _pieces.length + 1;
      _pieces.add(_PieceFields(
        label: 'Pieza $number',
        name: _defaultPieceName(product.name, 'Pieza $number'),
        sku: '${product.sku}-$number',
        price: 0,
      ));
      _evenPercents();
      _error = null;
    });
    _checkSkus();
  }

  void _removePiece(int index) {
    if (_converting || _pieces.length <= 1) return;
    setState(() {
      _pieces.removeAt(index).dispose();
      _evenPercents();
      _error = null;
    });
    _checkSkus();
  }

  void _evenPercents() {
    final share = 100 / _pieces.length;
    for (final piece in _pieces) {
      piece.percent.text = _formatPercent(share);
    }
  }

  /// Al cambiar el % de una pieza, el resto se reparte entre las demás en la
  /// proporción que tenían, para que sumen 100.
  void _onPercentChanged(int index) {
    final value = _pieces[index].percentValue;
    if (value == null || _pieces.length < 2) {
      setState(() {});
      return;
    }
    final others = [
      for (var i = 0; i < _pieces.length; i++)
        if (i != index) i,
    ];
    final remaining = 100 - value;
    final current = [for (final i in others) _pieces[i].percentValue ?? 0];
    final sum = current.fold<double>(0, (a, b) => a + b);
    var assigned = 0.0;
    for (var k = 0; k < others.length; k++) {
      final i = others[k];
      double share;
      if (k == others.length - 1) {
        share = remaining - assigned;
      } else {
        share =
            sum > 0 ? remaining * current[k] / sum : remaining / others.length;
        share = (share * 10).round() / 10;
        assigned += share;
      }
      _pieces[i].percent.text = _formatPercent(share < 0 ? 0 : share);
    }
    setState(() {});
  }

  List<double> get _unitCosts {
    final product = _preview?.product;
    if (product == null) return const [];
    return splitSetCost(product.averageCost, [
      for (final piece in _pieces)
        (quantityInSet: piece.quantityValue, ratio: piece.percentValue),
    ]);
  }

  List<Map<String, dynamic>> _draftJson() {
    final shares = [
      for (final piece in _pieces)
        (piece.priceValue ?? 0) * piece.quantityValue,
    ];
    final total = shares.fold<double>(0, (a, b) => a + b);
    return [
      for (var i = 0; i < _pieces.length; i++)
        SetPieceDraft(
          label: _pieces[i].label.text,
          name: _pieces[i].name.text,
          sku: _pieces[i].sku.text,
          quantityInSet: _pieces[i].quantityValue,
          costPercent: _pieces[i].percentValue,
          price: _pieces[i].priceValue,
        ).toJson(priceRatio: total > 0 ? shares[i] / total : null),
    ];
  }

  void _checkSkus() {
    _skuDebounce?.cancel();
    if (_mode != ProductSetConversionMode.buildHere) return;
    _skuDebounce = Timer(const Duration(milliseconds: 400), () async {
      final generation = ++_skuGeneration;
      try {
        final preview = await _service.preview(
          productId: widget.productId,
          pieces: _draftJson(),
        );
        if (!mounted || generation != _skuGeneration) return;
        setState(() => _skuConflicts = preview.skuConflicts);
      } catch (_) {
        // La base vuelve a revisar los códigos al convertir.
      }
    });
  }

  Future<void> _selectSet(String setId) async {
    final generation = ++_selectGeneration;
    setState(() {
      _selectedSetId = setId;
      _selecting = true;
      _error = null;
    });
    try {
      final preview =
          await _service.preview(productId: widget.productId, setId: setId);
      if (!mounted || generation != _selectGeneration) return;
      setState(() {
        _selectedSet = preview.selectedSet;
        _selecting = false;
      });
    } catch (_) {
      if (!mounted || generation != _selectGeneration) return;
      setState(() {
        _selecting = false;
        _error = 'No se pudo leer el juego.';
      });
    }
  }

  void _onSearchChanged(String text) {
    _searchDebounce?.cancel();
    if (text.trim().isEmpty) {
      setState(() {
        _searchResults = null;
        _searching = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      final generation = ++_searchGeneration;
      setState(() => _searching = true);
      try {
        final preview =
            await _service.preview(productId: widget.productId, query: text);
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _searchResults = preview.candidates;
          _searching = false;
        });
      } catch (_) {
        if (!mounted || generation != _searchGeneration) return;
        setState(() => _searching = false);
      }
    });
  }

  void _setMode(ProductSetConversionMode mode) {
    if (_converting || mode == _mode) return;
    setState(() {
      _mode = mode;
      _error = null;
    });
    if (mode == ProductSetConversionMode.buildHere) _checkSkus();
  }

  String? _draftProblem() {
    final seen = <String>{};
    for (var i = 0; i < _pieces.length; i++) {
      final piece = _pieces[i];
      final number = i + 1;
      if (piece.label.text.trim().isEmpty) {
        return 'Falta cómo se llama la pieza $number en el juego';
      }
      if (piece.name.text.trim().isEmpty) {
        return 'Falta el nombre de la pieza $number';
      }
      final sku = piece.sku.text.trim();
      if (sku.isEmpty) return 'Falta el código de la pieza $number';
      if (!seen.add(sku.toLowerCase())) {
        return 'Dos piezas tienen el código $sku';
      }
      if (_skuConflicts.contains(sku)) {
        return 'El código $sku ya está en uso';
      }
    }
    return null;
  }

  Future<void> _convert() async {
    final preview = _preview;
    if (preview == null || _converting || preview.blocker != null) return;
    final build = _mode == ProductSetConversionMode.buildHere;
    final set = _selectedSet;
    final problem = build
        ? _draftProblem()
        : (set == null ? 'Elija el juego' : set.blocker);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _converting = true;
      _error = null;
    });
    try {
      final result = build
          ? await _service.buildHere(
              productId: widget.productId,
              setType: _layout.stored,
              pieces: _draftJson(),
              operationKey: _operationKey,
              expectedUpdatedAt: preview.product.updatedAt,
            )
          : await _service.joinExisting(
              productId: widget.productId,
              setId: set!.id,
              operationKey: _operationKey,
              expectedUpdatedAt: preview.product.updatedAt,
            );
      if (!mounted) return;
      final sets = '${result.fullSetsAvailable} '
          '${result.fullSetsAvailable == 1 ? 'juego completo' : 'juegos completos'}';
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(build
              ? 'Juego armado · $sets · ${result.pieces.length} piezas'
              : 'Unida al juego ${set!.sku} · $sets'),
        ),
      );
      _close(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _converting = false;
        _error = _readableError(error);
      });
    }
  }

  static String _readableError(Object error) {
    if (error is PostgrestException && error.message.trim().isNotEmpty) {
      return error.message.trim();
    }
    final match = RegExp(r'message: ([^,]+)').firstMatch(error.toString());
    return match?.group(1)?.trim() ?? 'No se pudo convertir. Intente de nuevo.';
  }

  @override
  Widget build(BuildContext context) {
    final body = _buildBody(context);
    return widget.includeWorkspaceShell ? MainLayout(child: body) : body;
  }

  Widget _buildBody(BuildContext context) {
    final type = _Type.of(context);
    final scheme = Theme.of(context).colorScheme;
    final preview = _preview;
    if (_loading) {
      return Material(
        color: scheme.surface,
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (preview == null) {
      return Material(
        color: scheme.surface,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError ?? 'Sin ficha', style: type.strong),
              const SizedBox(height: 12),
              AppButton(
                text: 'Volver',
                type: ButtonType.outline,
                onPressed: _close,
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: scheme.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 1000;
          final phone = constraints.maxWidth < 600;
          final topBar = _TopBar(
            onBack: _close,
            compact: phone,
            type: type,
          );
          final main = <Widget>[
            _ProductHeader(preview: preview, compact: phone, type: type),
            const SizedBox(height: 22),
            _ModeSelector(
              mode: _mode,
              compact: phone,
              enabled: !_converting,
              onChanged: _setMode,
              type: type,
            ),
            const SizedBox(height: 22),
            if (_mode == ProductSetConversionMode.buildHere)
              ..._buildHereSection(
                preview,
                type,
                compact: compact,
                phone: phone,
              )
            else
              ..._joinSection(preview, type, compact: compact),
          ];
          final result = _ResultPanel(
            preview: preview,
            mode: _mode,
            pieces: [
              for (var i = 0; i < _pieces.length; i++)
                (
                  label: _pieces[i].label.text.trim(),
                  sku: _pieces[i].sku.text.trim(),
                  quantity: _pieces[i].quantityValue,
                ),
            ],
            selectedSet: _selectedSet,
            converting: _converting,
            error: _error,
            showActions: !compact,
            onCancel: _close,
            onConvert: _convert,
            canConvert: _canConvert,
            type: type,
          );

          if (compact) {
            return Column(
              children: [
                topBar,
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                        phone ? 16 : 24, 16, phone ? 16 : 24, 24),
                    children: [
                      ...main,
                      const SizedBox(height: 24),
                      result,
                    ],
                  ),
                ),
                _BottomBar(
                  label: _primaryLabel,
                  enabled: _canConvert,
                  onPressed: _convert,
                  type: type,
                ),
              ],
            );
          }
          return Column(
            children: [
              topBar,
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(28),
                        children: main,
                      ),
                    ),
                    Container(
                      width: 440,
                      decoration: BoxDecoration(
                        color: type.raised,
                        border: Border(left: BorderSide(color: type.hairline)),
                      ),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(26, 28, 26, 28),
                        children: [result],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  bool get _canConvert {
    final preview = _preview;
    if (preview == null || _converting || preview.blocker != null) {
      return false;
    }
    if (_mode == ProductSetConversionMode.joinExisting) {
      return _selectedSet != null &&
          _selectedSet!.blocker == null &&
          !_selecting;
    }
    return _pieces.isNotEmpty;
  }

  String get _primaryLabel {
    if (_converting) {
      return _mode == ProductSetConversionMode.buildHere
          ? 'Convirtiendo…'
          : 'Uniendo…';
    }
    if (_mode == ProductSetConversionMode.joinExisting) {
      final set = _selectedSet;
      return set == null ? 'Unir al juego' : 'Unir al juego ${set.sku}';
    }
    return 'Convertir en juego';
  }

  List<Widget> _buildHereSection(
    ProductSetConversionPreview preview,
    _Type type, {
    required bool compact,
    required bool phone,
  }) {
    final product = preview.product;
    final costs = _unitCosts;
    final percents = [for (final piece in _pieces) piece.percentValue ?? 0];
    final percentSum = percents.fold<double>(0, (a, b) => a + b);
    final normalized = [
      for (final value in percents)
        percentSum > 0 ? value * 100 / percentSum : 100 / _pieces.length,
    ];
    final priceShares = [
      for (final piece in _pieces)
        (piece.priceValue ?? 0) * piece.quantityValue,
    ];
    final priceSum = priceShares.fold<double>(0, (a, b) => a + b);
    var costSum = 0.0;
    for (var i = 0; i < _pieces.length; i++) {
      if (i < costs.length) costSum += costs[i] * _pieces[i].quantityValue;
    }

    return [
      // El título y el tipo de piezas comparten la línea si caben.
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 10,
        children: [
          Text('PIEZAS DEL JUEGO', style: type.eyebrow),
          _LayoutSelector(
            layout: _layout,
            enabled: !_converting,
            onChanged: _changeLayout,
            type: type,
          ),
        ],
      ),
      const SizedBox(height: 12),
      // La tabla necesita su ancho; más angosto (una ventana chica o el
      // teléfono), cada pieza es una tarjeta con sus campos nombrados.
      LayoutBuilder(
        builder: (context, constraints) {
          if (!compact && constraints.maxWidth >= 860) {
            return _PiecesTable(
              pieces: _pieces,
              labelEditable: _layout == ProductSetPieceLayout.numbered,
              unitCosts: costs,
              conflicts: _skuConflicts,
              enabled: !_converting,
              onChanged: () => setState(() => _error = null),
              onSkuChanged: () {
                setState(() => _error = null);
                _checkSkus();
              },
              onPercentChanged: _onPercentChanged,
              onRemove: _removePiece,
              type: type,
            );
          }
          final columns = constraints.maxWidth >= 560 ? 2 : 1;
          final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (var i = 0; i < _pieces.length; i++)
                SizedBox(
                  width: width,
                  child: _PieceCard(
                    index: i,
                    fields: _pieces[i],
                    labelEditable: _layout == ProductSetPieceLayout.numbered,
                    sets: product.stock,
                    unitCost: i < costs.length ? costs[i] : 0,
                    conflict:
                        _skuConflicts.contains(_pieces[i].sku.text.trim()),
                    canRemove: _pieces.length > 1,
                    enabled: !_converting,
                    onChanged: () => setState(() => _error = null),
                    onSkuChanged: () {
                      setState(() => _error = null);
                      _checkSkus();
                    },
                    onPercentChanged: () => _onPercentChanged(i),
                    onRemove: () => _removePiece(i),
                    type: type,
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _Chip(
            label: 'Costo',
            value:
                normalized.map(_formatPercent).map((v) => '$v %').join(' · '),
            type: type,
          ),
          if (priceSum > 0)
            _Chip(
              label: 'Precio',
              value: [
                for (final share in priceShares)
                  '${_formatPercent(share * 100 / priceSum)} %',
              ].join(' · '),
              type: type,
            ),
          _Chip(
            label: 'Suma',
            value: '${_unitMoney(costSum)} · ${_money(priceSum)}',
            type: type,
          ),
          if (_pieces.length < 12)
            _DashedButton(
              key: ProductSetConversionPage.addPieceKey,
              label: '+ Pieza',
              onPressed: _converting ? null : _addPiece,
              type: type,
            ),
        ],
      ),
      // En el teléfono cada pieza ya dice su «0 → n» y su costo, y el
      // resultado dice los juegos y el valor: la grilla sólo repetía.
      if (!phone) ...[
        const SizedBox(height: 22),
        Text('BODEGA', style: type.eyebrow),
        const SizedBox(height: 10),
        _StockGrid(
          cards: [
            (
              title: 'Esta ficha',
              value: '${_units(product.stock)} → 0',
              sub: 'pasa a ser el juego',
            ),
            for (var i = 0; i < _pieces.length; i++)
              (
                title: _pieces[i].sku.text.trim().isEmpty
                    ? _pieces[i].label.text.trim()
                    : _pieces[i].sku.text.trim(),
                value:
                    '0 → ${_units(product.stock * _pieces[i].quantityValue)}',
                sub: 'a ${_unitMoney(i < costs.length ? costs[i] : 0)}',
              ),
          ],
          type: type,
        ),
      ],
    ];
  }

  /// El juego elegido es el mismo producto que la ficha: lo dice la base
  /// (mismo nombre o casi) para el juego o para la misma fila entre los
  /// propuestos.
  static bool _sameProduct(
    SetConversionCandidate set,
    ProductSetConversionPreview preview,
  ) {
    if (set.looksSame) return true;
    for (final candidate in preview.candidates) {
      if (candidate.id == set.id && candidate.looksSame) return true;
    }
    return false;
  }

  List<Widget> _joinSection(
    ProductSetConversionPreview preview,
    _Type type, {
    required bool compact,
  }) {
    final product = preview.product;
    final set = _selectedSet;
    final others = [
      for (final candidate in _searchResults ?? preview.candidates)
        if (candidate.id != _selectedSetId) candidate,
    ];
    return [
      if (set != null)
        _SelectedSetCard(
          set: set,
          product: product,
          sameProduct: _sameProduct(set, preview),
          loading: _selecting,
          compact: compact,
          type: type,
        )
      else if (_selecting)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()),
        )
      else
        Text('Sin juegos parecidos', style: type.muted),
      const SizedBox(height: 16),
      TextField(
        key: ProductSetConversionPage.searchKey,
        controller: _search,
        enabled: !_converting,
        onChanged: _onSearchChanged,
        decoration: InputDecoration(
          labelText: 'Buscar otro juego',
          hintText: 'Nombre o código',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searching
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : null,
        ),
      ),
      if (others.isNotEmpty) ...[
        const SizedBox(height: 10),
        for (final candidate in others)
          _CandidateRow(
            candidate: candidate,
            enabled: !_converting,
            onTap: () => _selectSet(candidate.id),
            type: type,
          ),
      ] else if (_searchResults != null && !_searching) ...[
        const SizedBox(height: 10),
        Text('Ningún juego con ese nombre o código.', style: type.muted),
      ],
      if (set != null && set.split.isNotEmpty) ...[
        const SizedBox(height: 22),
        Text(
          product.stock == 0
              ? 'SIN UNIDADES: SÓLO SE UNE AL JUEGO'
              : 'LAS ${_units(product.stock)} UNIDADES PASAN A SUS PIEZAS',
          style: type.eyebrow,
        ),
        const SizedBox(height: 10),
        _JoinPiecesTable(
          split: set.split,
          sets: product.stock,
          compact: compact,
          type: type,
        ),
      ],
    ];
  }
}

/// Tipografía y colores de la pantalla, desde los roles del tema.
class _Type {
  _Type._({
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.strong,
    required this.muted,
    required this.faint,
    required this.mutedInk,
    required this.faintInk,
    required this.hairline,
    required this.divider,
    required this.raised,
    required this.chip,
    required this.accent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.warning,
    required this.warningContainer,
    required this.positive,
    required this.positiveContainer,
    required this.danger,
  });

  final TextStyle eyebrow;
  final TextStyle title;
  final TextStyle body;
  final TextStyle strong;
  final TextStyle muted;
  final TextStyle faint;
  final Color mutedInk;
  final Color faintInk;
  final Color hairline;
  final Color divider;
  final Color raised;
  final Color chip;
  final Color accent;
  final Color accentContainer;
  final Color onAccentContainer;
  final Color warning;
  final Color warningContainer;
  final Color positive;
  final Color positiveContainer;
  final Color danger;

  static _Type of(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final scheme = theme.colorScheme;
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    const tabular = [FontFeature.tabularFigures()];
    TextStyle style(double size, FontWeight weight, Color color,
            {double? spacing, double? height}) =>
        base.copyWith(
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: spacing,
          height: height,
          fontFeatures: tabular,
        );
    return _Type._(
      eyebrow: style(11, FontWeight.w800, roles.faintForeground, spacing: 0.9),
      title: style(26, FontWeight.w800, scheme.onSurface,
          spacing: -0.4, height: 1.15),
      body: style(13, FontWeight.w600, scheme.onSurface),
      strong: style(13, FontWeight.w800, scheme.onSurface),
      muted: style(13, FontWeight.w600, scheme.onSurfaceVariant),
      faint: style(12, FontWeight.w700, roles.faintForeground),
      mutedInk: scheme.onSurfaceVariant,
      faintInk: roles.faintForeground,
      hairline: scheme.outlineVariant,
      divider: roles.hairline,
      // Paneles y tarjetas sobre la página: un tono de superficie, claro u
      // oscuro según el tema (no el del marco del ERP, que es oscuro).
      raised: scheme.surfaceContainerLow,
      chip: scheme.surfaceContainerHighest,
      accent: scheme.primary,
      accentContainer: roles.selectionContainer,
      onAccentContainer: roles.onSelectionContainer,
      warning: roles.warning.onContainer,
      warningContainer: roles.warning.container,
      positive: roles.success.onContainer,
      positiveContainer: roles.success.container,
      danger: roles.danger.onContainer,
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar(
      {required this.onBack, required this.compact, required this.type});

  final VoidCallback onBack;
  final bool compact;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 16),
      decoration: BoxDecoration(
        color: type.raised,
        border: Border(bottom: BorderSide(color: type.hairline)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 48,
            child: IconButton(
              key: ProductSetConversionPage.backKey,
              tooltip: 'Volver',
              icon: const Icon(Icons.arrow_back),
              onPressed: onBack,
            ),
          ),
          const SizedBox(width: 6),
          if (compact)
            Text('Convertir en juego',
                style: type.strong.copyWith(fontSize: 16))
          else ...[
            Text('Inventario', style: type.strong.copyWith(fontSize: 15)),
            const SizedBox(width: 14),
            Flexible(
              child: Text('Productos · Convertir en juego',
                  style: type.muted, overflow: TextOverflow.ellipsis),
            ),
          ],
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.size, required this.type});

  final String? url;
  final double size;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final value = (url ?? '').trim();
    final fallback = Icon(Icons.image_not_supported_outlined,
        size: size * 0.42, color: type.faintInk);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        // Las fotos del catálogo vienen sobre blanco.
        color: Colors.white,
        borderRadius: BorderRadius.circular(size >= 70 ? 12 : 10),
        border: Border.all(color: type.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: value.isEmpty
          ? fallback
          : Image.network(value,
              fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallback),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.text,
    required this.dot,
    required this.type,
  });

  final String text;
  final Color dot;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: type.chip,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            text.toUpperCase(),
            style: type.eyebrow.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductHeader extends StatelessWidget {
  const _ProductHeader({
    required this.preview,
    required this.compact,
    required this.type,
  });

  final ProductSetConversionPreview preview;
  final bool compact;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final product = preview.product;
    final purchase = preview.lastPurchase;
    final kind = [
      if (product.brand != null) product.brand!,
      if (product.model != null) product.model!,
    ].join(' · ');
    final supplier = purchase?.supplierName ?? product.supplierName;
    final facts = [
      product.sku,
      '${_units(product.stock)} en bodega',
      'costo ${_unitMoney(product.averageCost)}',
      if (product.price != null) 'precio ${_money(product.price!)}',
      if (supplier != null)
        purchase?.invoiceNumber == null
            ? supplier
            : '$supplier, factura ${purchase!.invoiceNumber}',
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _Thumb(url: product.imageUrl, size: compact ? 56 : 76, type: type),
        SizedBox(width: compact ? 12 : 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  product.isActive
                      ? _StatusChip(
                          text: 'No es juego',
                          dot: type.warning,
                          type: type,
                        )
                      : _StatusChip(
                          text: 'Inactiva',
                          dot: type.faintInk,
                          type: type,
                        ),
                  if (kind.isNotEmpty)
                    Text(kind, style: type.faint.copyWith(fontSize: 12.5)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                product.name,
                style: compact ? type.title.copyWith(fontSize: 19) : type.title,
              ),
              const SizedBox(height: 6),
              Text(facts, style: type.muted),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({
    required this.mode,
    required this.compact,
    required this.enabled,
    required this.onChanged,
    required this.type,
  });

  final ProductSetConversionMode mode;
  final bool compact;
  final bool enabled;
  final ValueChanged<ProductSetConversionMode> onChanged;
  final _Type type;

  static const _labels = {
    ProductSetConversionMode.buildHere: 'Armar el juego en esta ficha',
    ProductSetConversionMode.joinExisting: 'Unir a un juego que ya existe',
  };

  static Key _key(ProductSetConversionMode value) =>
      value == ProductSetConversionMode.buildHere
          ? ProductSetConversionPage.buildModeKey
          : ProductSetConversionPage.joinModeKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (compact) {
      return Semantics(
        label: 'Cómo convertir',
        child: Column(
          children: [
            for (final value in ProductSetConversionMode.values) ...[
              Semantics(
                inMutuallyExclusiveGroup: true,
                checked: value == mode,
                button: true,
                label: _labels[value],
                excludeSemantics: true,
                child: InkWell(
                  key: _key(value),
                  onTap: enabled ? () => onChanged(value) : null,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: type.raised,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: value == mode ? type.accent : type.hairline,
                        width: value == mode ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          value == mode
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 20,
                          color: value == mode ? type.accent : type.faintInk,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _labels[value]!,
                            style: value == mode ? type.strong : type.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (value != ProductSetConversionMode.values.last)
                const SizedBox(height: 8),
            ],
          ],
        ),
      );
    }
    // Cada segmento mide el alto menos 8: 48 en una tableta táctil.
    final touch =
        Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded;
    return Semantics(
      label: 'Cómo convertir',
      child: Container(
        height: touch ? kMinInteractiveDimension + 8 : 48,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: type.raised,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: type.hairline),
        ),
        child: Row(
          children: [
            for (final value in ProductSetConversionMode.values) ...[
              Expanded(
                child: Semantics(
                  inMutuallyExclusiveGroup: true,
                  checked: value == mode,
                  button: true,
                  label: _labels[value],
                  excludeSemantics: true,
                  child: InkWell(
                    key: _key(value),
                    onTap: enabled ? () => onChanged(value) : null,
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: value == mode ? scheme.surface : null,
                        borderRadius: BorderRadius.circular(9),
                        border: value == mode
                            ? Border.all(color: type.accent)
                            : null,
                      ),
                      child: Text(
                        _labels[value]!,
                        style: value == mode ? type.strong : type.muted,
                      ),
                    ),
                  ),
                ),
              ),
              if (value != ProductSetConversionMode.values.last)
                const SizedBox(width: 4),
            ],
          ],
        ),
      ),
    );
  }
}

class _LayoutSelector extends StatelessWidget {
  const _LayoutSelector({
    required this.layout,
    required this.enabled,
    required this.onChanged,
    required this.type,
  });

  final ProductSetPieceLayout layout;
  final bool enabled;
  final ValueChanged<ProductSetPieceLayout> onChanged;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // En pantallas táctiles el tema pide 48 de alto, como a sus botones.
    final segmentHeight =
        theme.materialTapTargetSize == MaterialTapTargetSize.padded
            ? kMinInteractiveDimension
            : 36.0;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: type.raised,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: type.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in ProductSetPieceLayout.values)
              Semantics(
                inMutuallyExclusiveGroup: true,
                checked: value == layout,
                button: true,
                label: value.label,
                excludeSemantics: true,
                child: InkWell(
                  key: ProductSetConversionPage.layoutKey(value),
                  onTap: enabled ? () => onChanged(value) : null,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    constraints: BoxConstraints(minHeight: segmentHeight),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == layout ? scheme.surface : null,
                      borderRadius: BorderRadius.circular(8),
                      border: value == layout
                          ? Border.all(color: type.hairline)
                          : null,
                    ),
                    child: Text(
                      value.label,
                      style: (value == layout ? type.strong : type.muted)
                          .copyWith(fontSize: 12.5),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

InputDecoration _cellDecoration(
  _Type type, {
  String? prefix,
  String? suffix,
  bool error = false,
  String? semanticLabel,
  String? label,
}) {
  return InputDecoration(
    isDense: true,
    labelText: label,
    floatingLabelBehavior: label == null ? null : FloatingLabelBehavior.always,
    hintText: label == null ? semanticLabel : null,
    prefixText: prefix,
    suffixText: suffix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: error ? type.danger : type.hairline),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide:
          BorderSide(color: error ? type.danger : type.accent, width: 1.5),
    ),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
  );
}

final List<TextInputFormatter> _digitsOnly = [
  FilteringTextInputFormatter.digitsOnly,
];
final List<TextInputFormatter> _percentFormat = [
  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
];

class _PiecesTable extends StatelessWidget {
  const _PiecesTable({
    required this.pieces,
    required this.labelEditable,
    required this.unitCosts,
    required this.conflicts,
    required this.enabled,
    required this.onChanged,
    required this.onSkuChanged,
    required this.onPercentChanged,
    required this.onRemove,
    required this.type,
  });

  final List<_PieceFields> pieces;
  final bool labelEditable;
  final List<double> unitCosts;
  final Set<String> conflicts;
  final bool enabled;
  final VoidCallback onChanged;
  final VoidCallback onSkuChanged;
  final ValueChanged<int> onPercentChanged;
  final ValueChanged<int> onRemove;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final head = type.eyebrow;
    Widget cell(int flex, Widget child, {bool right = false}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Align(
              alignment: right ? Alignment.centerRight : Alignment.centerLeft,
              child: child,
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 36,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.hairline)),
          ),
          child: Row(
            children: [
              cell(13, Text('PIEZA', style: head)),
              cell(38, Text('FICHA NUEVA', style: head)),
              cell(16, Text('CÓDIGO', style: head)),
              cell(
                  9, Text('POR JUEGO', style: head, textAlign: TextAlign.right),
                  right: true),
              cell(13, Text('COSTO', style: head), right: true),
              cell(13, Text('PRECIO', style: head), right: true),
              const SizedBox(width: 44),
            ],
          ),
        ),
        for (var i = 0; i < pieces.length; i++)
          Container(
            constraints: const BoxConstraints(minHeight: 76),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: type.divider)),
            ),
            child: Row(
              children: [
                cell(
                  13,
                  labelEditable
                      ? TextField(
                          key: ProductSetConversionPage.pieceLabelKey(i),
                          controller: pieces[i].label,
                          enabled: enabled,
                          onChanged: (_) => onChanged(),
                          style: type.strong,
                          decoration: _cellDecoration(type,
                              semanticLabel: 'Pieza ${i + 1}'),
                        )
                      : Text(pieces[i].label.text, style: type.strong),
                ),
                cell(
                  38,
                  TextField(
                    key: ProductSetConversionPage.pieceNameKey(i),
                    controller: pieces[i].name,
                    enabled: enabled,
                    onChanged: (_) => onChanged(),
                    style: type.body,
                    decoration: _cellDecoration(type,
                        semanticLabel: 'Nombre de la pieza ${i + 1}'),
                  ),
                ),
                cell(
                  16,
                  TextField(
                    key: ProductSetConversionPage.pieceSkuKey(i),
                    controller: pieces[i].sku,
                    enabled: enabled,
                    onChanged: (_) => onSkuChanged(),
                    style: type.body,
                    decoration: _cellDecoration(
                      type,
                      error: conflicts.contains(pieces[i].sku.text.trim()),
                      semanticLabel: 'Código',
                    ),
                  ),
                ),
                cell(
                  9,
                  SizedBox(
                    width: 56,
                    child: TextField(
                      key: ProductSetConversionPage.pieceQuantityKey(i),
                      controller: pieces[i].quantity,
                      enabled: enabled,
                      onChanged: (_) => onChanged(),
                      keyboardType: TextInputType.number,
                      inputFormatters: _digitsOnly,
                      textAlign: TextAlign.right,
                      style: type.body,
                      decoration: _cellDecoration(type),
                    ),
                  ),
                  right: true,
                ),
                cell(
                  13,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 82,
                        child: TextField(
                          key: ProductSetConversionPage.piecePercentKey(i),
                          controller: pieces[i].percent,
                          enabled: enabled,
                          onChanged: (_) => onPercentChanged(i),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: _percentFormat,
                          textAlign: TextAlign.right,
                          style: type.body,
                          decoration: _cellDecoration(type, suffix: '%'),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _unitMoney(i < unitCosts.length ? unitCosts[i] : 0),
                        style: type.strong,
                      ),
                    ],
                  ),
                  right: true,
                ),
                cell(
                  13,
                  SizedBox(
                    width: 104,
                    child: TextField(
                      key: ProductSetConversionPage.piecePriceKey(i),
                      controller: pieces[i].price,
                      enabled: enabled,
                      onChanged: (_) => onChanged(),
                      keyboardType: TextInputType.number,
                      inputFormatters: _digitsOnly,
                      textAlign: TextAlign.right,
                      style: type.body,
                      decoration: _cellDecoration(type, prefix: '\$'),
                    ),
                  ),
                  right: true,
                ),
                SizedBox(
                  width: 44,
                  child: pieces.length > 1
                      ? IconButton(
                          key: ProductSetConversionPage.pieceRemoveKey(i),
                          tooltip: 'Quitar pieza',
                          onPressed: enabled ? () => onRemove(i) : null,
                          icon:
                              Icon(Icons.close, size: 18, color: type.faintInk),
                        )
                      : null,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PieceCard extends StatelessWidget {
  const _PieceCard({
    required this.index,
    required this.fields,
    required this.labelEditable,
    required this.sets,
    required this.unitCost,
    required this.conflict,
    required this.canRemove,
    required this.enabled,
    required this.onChanged,
    required this.onSkuChanged,
    required this.onPercentChanged,
    required this.onRemove,
    required this.type,
  });

  final int index;
  final _PieceFields fields;
  final bool labelEditable;
  final int sets;
  final double unitCost;
  final bool conflict;
  final bool canRemove;
  final bool enabled;
  final VoidCallback onChanged;
  final VoidCallback onSkuChanged;
  final VoidCallback onPercentChanged;
  final VoidCallback onRemove;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final units = sets * fields.quantityValue;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
      decoration: BoxDecoration(
        color: type.raised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: type.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: labelEditable
                    ? TextField(
                        key: ProductSetConversionPage.pieceLabelKey(index),
                        controller: fields.label,
                        enabled: enabled,
                        onChanged: (_) => onChanged(),
                        style: type.strong,
                        decoration: _cellDecoration(type,
                            semanticLabel: 'Pieza ${index + 1}'),
                      )
                    : Text(fields.label.text, style: type.strong),
              ),
              const SizedBox(width: 10),
              Text('0 → ${_units(units)}',
                  style: type.strong.copyWith(color: type.positive)),
              SizedBox(
                width: 44,
                child: canRemove
                    ? IconButton(
                        key: ProductSetConversionPage.pieceRemoveKey(index),
                        tooltip: 'Quitar pieza',
                        onPressed: enabled ? onRemove : null,
                        icon: Icon(Icons.close, size: 18, color: type.faintInk),
                      )
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextField(
              key: ProductSetConversionPage.pieceNameKey(index),
              controller: fields.name,
              enabled: enabled,
              onChanged: (_) => onChanged(),
              style: type.body,
              decoration: _cellDecoration(type, label: 'Ficha nueva'),
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: TextField(
                    key: ProductSetConversionPage.pieceSkuKey(index),
                    controller: fields.sku,
                    enabled: enabled,
                    onChanged: (_) => onSkuChanged(),
                    style: type.body,
                    decoration:
                        _cellDecoration(type, error: conflict, label: 'Código'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: ProductSetConversionPage.pieceQuantityKey(index),
                    controller: fields.quantity,
                    enabled: enabled,
                    onChanged: (_) => onChanged(),
                    keyboardType: TextInputType.number,
                    inputFormatters: _digitsOnly,
                    textAlign: TextAlign.right,
                    style: type.body,
                    decoration: _cellDecoration(type, label: 'Por juego'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: ProductSetConversionPage.piecePercentKey(index),
                    controller: fields.percent,
                    enabled: enabled,
                    onChanged: (_) => onPercentChanged(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: _percentFormat,
                    textAlign: TextAlign.right,
                    style: type.body,
                    decoration:
                        _cellDecoration(type, label: 'Costo', suffix: '%'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: ProductSetConversionPage.piecePriceKey(index),
                    controller: fields.price,
                    enabled: enabled,
                    onChanged: (_) => onChanged(),
                    keyboardType: TextInputType.number,
                    inputFormatters: _digitsOnly,
                    textAlign: TextAlign.right,
                    style: type.body,
                    decoration:
                        _cellDecoration(type, label: 'Precio', prefix: '\$'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${fields.quantityValue} por juego · costo ${_unitMoney(unitCost)}',
            style: type.faint,
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.value, required this.type});

  final String label;
  final String value;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 32),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: type.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: type.hairline),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label  ', style: type.faint),
            TextSpan(text: value, style: type.strong.copyWith(fontSize: 12.5)),
          ],
        ),
      ),
    );
  }
}

class _DashedButton extends StatelessWidget {
  const _DashedButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.type,
  });

  final String label;
  final VoidCallback? onPressed;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        side: BorderSide(color: type.hairline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        foregroundColor: type.mutedInk,
        textStyle: type.strong.copyWith(fontSize: 12.5),
      ),
      child: Text(label),
    );
  }
}

class _StockGrid extends StatelessWidget {
  const _StockGrid({required this.cards, required this.type});

  final List<({String title, String value, String sub})> cards;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 190).floor().clamp(1, 4);
        final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final card in cards)
              Container(
                width: width,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: type.raised,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: type.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(card.title,
                        style: type.faint, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Text(card.value, style: type.strong.copyWith(fontSize: 18)),
                    const SizedBox(height: 2),
                    Text(card.sub, style: type.muted.copyWith(fontSize: 12)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SelectedSetCard extends StatelessWidget {
  const _SelectedSetCard({
    required this.set,
    required this.product,
    required this.sameProduct,
    required this.loading,
    required this.compact,
    required this.type,
  });

  final SetConversionCandidate set;
  final SetConversionProduct product;

  /// El juego es el mismo producto que la ficha (mismo nombre o casi).
  final bool sameProduct;
  final bool loading;
  final bool compact;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final created = set.createdAt;
    final pieceLabels = set.pieces.map((p) => p.sku).join(' y ');
    final sub = [
      set.sku,
      if (pieceLabels.isNotEmpty) 'piezas $pieceLabels',
      if (created != null)
        'creado ${MaterialLocalizations.of(context).formatShortDate(created)}',
      '${set.fullSets} ${set.fullSets == 1 ? 'juego completo' : 'juegos completos'}',
    ].join(' · ');
    final splitText = set.split.isEmpty
        ? null
        : '${_unitMoney(product.averageCost)} = '
            '${set.split.map((line) => line.quantityInSet > 1 ? '${line.quantityInSet} × ${_unitMoney(line.unitCost)}' : _unitMoney(line.unitCost)).join(' + ')}';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: type.raised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: sameProduct ? type.accent : type.hairline,
          width: sameProduct ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Thumb(url: set.imageUrl, size: 52, type: type),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(set.name, style: type.strong.copyWith(fontSize: 15)),
                    const SizedBox(height: 3),
                    Text(sub, style: type.faint.copyWith(fontSize: 12.5)),
                  ],
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 10),
                _Badge(
                  text: sameProduct ? 'Mismo producto' : 'Parecido',
                  positive: sameProduct,
                  type: type,
                ),
              ],
            ],
          ),
          if (compact) ...[
            const SizedBox(height: 10),
            _Badge(
              text: sameProduct ? 'Mismo producto' : 'Parecido',
              positive: sameProduct,
              type: type,
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (set.brand != null)
                _Chip(label: 'Marca', value: set.brand!, type: type),
              if (set.model != null)
                _Chip(label: 'Modelo', value: set.model!, type: type),
              if (set.supplierName != null)
                _Chip(label: 'Proveedor', value: set.supplierName!, type: type),
              if (splitText != null)
                _Chip(label: 'Costo', value: splitText, type: type),
              if (set.price != null)
                _Chip(label: 'Precio', value: _money(set.price!), type: type),
            ],
          ),
          if (set.blocker != null) ...[
            const SizedBox(height: 12),
            Text(set.blocker!, style: type.strong.copyWith(color: type.danger)),
          ],
          if (loading) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 2),
          ],
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(
      {required this.text, required this.positive, required this.type});

  final String text;
  final bool positive;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: positive ? type.positiveContainer : type.chip,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        text.toUpperCase(),
        style: type.eyebrow.copyWith(
          color: positive ? type.positive : type.mutedInk,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow({
    required this.candidate,
    required this.enabled,
    required this.onTap,
    required this.type,
  });

  final SetConversionCandidate candidate;
  final bool enabled;
  final VoidCallback onTap;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Elegir el juego ${candidate.sku}',
      child: InkWell(
        key: ProductSetConversionPage.setKey(candidate.id),
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.divider)),
          ),
          child: Row(
            children: [
              _Thumb(url: candidate.imageUrl, size: 40, type: type),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(candidate.name,
                        style: type.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      '${candidate.sku} · ${candidate.fullSets} '
                      '${candidate.fullSets == 1 ? 'juego completo' : 'juegos completos'}',
                      style: type.faint,
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: type.faintInk),
            ],
          ),
        ),
      ),
    );
  }
}

class _JoinPiecesTable extends StatelessWidget {
  const _JoinPiecesTable({
    required this.split,
    required this.sets,
    required this.compact,
    required this.type,
  });

  final List<SetConversionSplitLine> split;
  final int sets;
  final bool compact;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Column(
        children: [
          for (final line in split)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: type.raised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: type.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(line.sku, style: type.strong),
                      ),
                      Text(
                        '${_units(line.stock)} → ${_units(line.stock + sets * line.quantityInSet)}',
                        style: type.strong.copyWith(color: type.positive),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(line.name, style: type.muted.copyWith(fontSize: 12.5)),
                  const SizedBox(height: 4),
                  Text(
                    '${line.quantityInSet} por juego · costo ${_unitMoney(line.unitCost)}',
                    style: type.faint,
                  ),
                ],
              ),
            ),
        ],
      );
    }
    final head = type.eyebrow;
    Widget cell(int flex, Widget child, {bool right = false}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Align(
              alignment: right ? Alignment.centerRight : Alignment.centerLeft,
              child: child,
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 36,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.hairline)),
          ),
          child: Row(
            children: [
              cell(52, Text('FICHA', style: head)),
              cell(11, Text('ANTES', style: head), right: true),
              cell(11, Text('RECIBE', style: head), right: true),
              cell(11, Text('DESPUÉS', style: head), right: true),
              cell(15, Text('COSTO', style: head), right: true),
            ],
          ),
        ),
        for (final line in split)
          Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: type.divider)),
            ),
            child: Row(
              children: [
                cell(
                  52,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(line.name, style: type.body),
                      const SizedBox(height: 2),
                      Text(
                        line.quantityInSet > 1
                            ? '${line.sku} · ${line.quantityInSet} por juego'
                            : line.sku,
                        style: type.faint,
                      ),
                    ],
                  ),
                ),
                cell(11, Text(_units(line.stock), style: type.muted),
                    right: true),
                cell(
                  11,
                  Text('+${_units(sets * line.quantityInSet)}',
                      style: type.strong.copyWith(color: type.positive)),
                  right: true,
                ),
                cell(
                  11,
                  Text(_units(line.stock + sets * line.quantityInSet),
                      style: type.strong),
                  right: true,
                ),
                cell(15, Text(_unitMoney(line.unitCost), style: type.body),
                    right: true),
              ],
            ),
          ),
      ],
    );
  }
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({
    required this.preview,
    required this.mode,
    required this.pieces,
    required this.selectedSet,
    required this.converting,
    required this.error,
    required this.showActions,
    required this.onCancel,
    required this.onConvert,
    required this.canConvert,
    required this.type,
  });

  final ProductSetConversionPreview preview;
  final ProductSetConversionMode mode;
  final List<({String label, String sku, int quantity})> pieces;
  final SetConversionCandidate? selectedSet;
  final bool converting;
  final String? error;
  final bool showActions;
  final VoidCallback onCancel;
  final VoidCallback onConvert;
  final bool canConvert;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final product = preview.product;
    final purchase = preview.lastPurchase;
    final build = mode == ProductSetConversionMode.buildHere;
    final set = selectedSet;

    Widget fact(String label, String value) => Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: type.divider)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: Text(label, style: type.muted.copyWith(fontSize: 12.5)),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 5,
                child: Text(value,
                    textAlign: TextAlign.right,
                    style: type.strong.copyWith(fontSize: 12.5)),
              ),
            ],
          ),
        );

    final piecesText = pieces.map((p) => p.sku).where((s) => s.isNotEmpty);
    final breakdown = [
      for (final piece in pieces)
        if (piece.label.isNotEmpty)
          '${_units(product.stock * piece.quantity)} ${_plural(piece.label)}',
    ].join(' · ');
    final setsBefore = set?.fullSets ?? 0;
    final setsAfter = set == null || set.split.isEmpty
        ? setsBefore
        : set.split
            .map((line) => ((line.stock + product.stock * line.quantityInSet) /
                    line.quantityInSet)
                .floor())
            .reduce((a, b) => a < b ? a : b);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('RESULTADO', style: type.eyebrow),
        const SizedBox(height: 14),
        Row(
          children: [
            _Thumb(
              url: build
                  ? product.imageUrl
                  : (set?.imageUrl ?? product.imageUrl),
              size: 58,
              type: type,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    build ? product.name : (set?.name ?? 'Elija el juego'),
                    style: type.strong.copyWith(fontSize: 15, height: 1.25),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    build
                        ? '${product.sku} · juego de ${pieces.length} '
                            '${pieces.length == 1 ? 'pieza' : 'piezas'}'
                        : set == null
                            ? ''
                            : set.isActive
                                ? '${set.sku} · en la tienda'
                                : set.sku,
                    style: type.faint,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _BigFact(
                label: 'Juegos completos',
                value: build
                    ? _units(product.stock < 0 ? 0 : product.stock)
                    : '${_units(setsBefore)} → ${_units(setsAfter)}',
                sub: build
                    ? (breakdown.isEmpty ? null : breakdown)
                    : (setsBefore == 0 && setsAfter > 0
                        ? 'se puede vender de nuevo'
                        : null),
                type: type,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _BigFact(
                label: 'Valor en bodega',
                value: _money(preview.value),
                sub: build ? 'igual antes y después' : 'no cambia',
                type: type,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: type.hairline)),
          ),
          child: Column(
            children: build
                ? [
                    fact('Esta ficha', 'queda como el juego'),
                    fact('Código, fotos, página web', 'siguen iguales'),
                    fact(
                      'Compras y ventas',
                      purchase?.invoiceNumber == null
                          ? 'quedan en su historial'
                          : 'factura ${purchase!.invoiceNumber} en su historial',
                    ),
                    fact(
                      'Piezas nuevas',
                      '${pieces.length} ${pieces.length == 1 ? 'ficha' : 'fichas'}'
                          '${piecesText.isEmpty ? '' : ' · ${piecesText.join(' y ')}'}',
                    ),
                    fact('Contabilidad', 'traspaso a costo · sin asiento'),
                  ]
                : [
                    fact('Esta ficha', 'archivada, unida al juego'),
                    fact(
                      'Su compra',
                      purchase?.invoiceNumber == null
                          ? 'su historial queda en el juego'
                          : 'factura ${purchase!.invoiceNumber} en el historial del juego',
                    ),
                    fact('Su página web', 'redirige al juego'),
                    fact('Contabilidad', 'traspaso a costo · sin asiento'),
                  ],
          ),
        ),
        if (preview.blocker != null) ...[
          const SizedBox(height: 14),
          Text(preview.blocker!,
              style: type.strong.copyWith(color: type.danger)),
        ],
        if (error != null) ...[
          const SizedBox(height: 14),
          Text(error!, style: type.strong.copyWith(color: type.danger)),
        ],
        if (showActions) ...[
          const SizedBox(height: 24),
          Row(
            children: [
              AppButton(
                key: ProductSetConversionPage.cancelKey,
                text: 'Cancelar',
                type: ButtonType.outline,
                onPressed: converting ? null : onCancel,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  key: ProductSetConversionPage.confirmKey,
                  text: converting
                      ? (build ? 'Convirtiendo…' : 'Uniendo…')
                      : build
                          ? 'Convertir en juego'
                          : set == null
                              ? 'Unir al juego'
                              : 'Unir al juego ${set.sku}',
                  onPressed: canConvert ? onConvert : null,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _BigFact extends StatelessWidget {
  const _BigFact({
    required this.label,
    required this.value,
    required this.type,
    this.sub,
  });

  final String label;
  final String value;
  final String? sub;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: type.eyebrow),
        const SizedBox(height: 3),
        Text(value, style: type.title.copyWith(fontSize: 22)),
        if (sub != null) ...[
          const SizedBox(height: 2),
          Text(sub!, style: type.faint),
        ],
      ],
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.label,
    required this.enabled,
    required this.onPressed,
    required this.type,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;
  final _Type type;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
      decoration: BoxDecoration(
        color: type.raised,
        border: Border(top: BorderSide(color: type.hairline)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: AppButton(
          key: ProductSetConversionPage.confirmKey,
          text: label,
          onPressed: enabled ? onPressed : null,
        ),
      ),
    );
  }
}
