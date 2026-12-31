part of '../website_editor_panel.dart';

/// Products block controls - Enhanced with product selection, layout, and display options
class _ProductsBlockControls extends StatefulWidget {
  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;
  final _SchemaPart part;

  const _ProductsBlockControls({
    super.key,
    required this.data,
    required this.blockId,
    required this.provider,
    this.part = _SchemaPart.content,
  });

  @override
  State<_ProductsBlockControls> createState() => _ProductsBlockControlsState();
}

class _ProductsBlockControlsState extends State<_ProductsBlockControls>
    with _ChoosesProducts<_ProductsBlockControls> {
  List<Map<String, dynamic>> _categories = const <Map<String, dynamic>>[];
  bool _readingCategories = true;

  /// The list in hand, of a block with several in tabs.
  int _tab = 0;

  @override
  WebsiteAsyncFieldBinding get productsBinding =>
      _asyncFieldBinding('root.productsCatalogRead');

  @override
  Iterable<String> get chosenProductIds => _selectedProductIds;

  @override
  void initState() {
    super.initState();
    if (widget.part == _SchemaPart.content) _readCatalog();
  }

  @override
  void didUpdateWidget(covariant _ProductsBlockControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.part == _SchemaPart.content) _readCatalog();
  }

  /// What the fields name: the chosen products as they come, and the
  /// catalog's categories once for each document.
  void _readCatalog() {
    final another = productsOwnerChanged();
    unawaited(readChosenProducts());
    if (another) unawaited(_readCategories());
  }

  Future<void> _readCategories() async {
    final owner = _productsOwner;
    _readingCategories = true;
    try {
      final found = await openCatalog().categories();
      if (mounted && _productsOwner == owner) _categories = found;
    } on WebsiteEditorWriteSupersededException {
      // Another document took its place: it reads its own.
    } catch (error) {
      debugPrint('No se pudieron leer las categorías: $error');
    } finally {
      if (mounted && _productsOwner == owner) {
        setState(() => _readingCategories = false);
      }
    }
  }

  WebsiteProductsBlockContract get _contract =>
      WebsiteProductsBlockContract.fromData(widget.data);

  WebsiteInlineManipulationProperty _sharedProperty(
    String key, {
    Iterable<String> companionKeys = const <String>[],
  }) {
    return WebsiteInlineManipulationProperty(
      canonicalKey: key,
      policy: WebsiteResponsivePropertyPolicy.sharedOnly,
      sharedCompanionKeys: companionKeys,
    );
  }

  WebsiteInlineManipulationTarget _sharedTarget(
    Iterable<WebsiteInlineManipulationProperty> properties,
  ) {
    return WebsiteInlineManipulationTarget(
      blockId: widget.blockId,
      owner: const WebsiteInlineBlockOwner(),
      viewport: WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: widget.provider.previewViewport,
      ),
      properties: properties,
      requiresSelection: true,
    );
  }

  WebsiteInlineManipulationLease? _captureSharedLease(
    Iterable<WebsiteInlineManipulationProperty> properties,
  ) {
    return widget.provider.captureInlineMutationLease(
      _sharedTarget(properties),
    );
  }

  WebsiteInlineMutationResult Function(Map<String, Object?>)
      _sharedMutationBinding(
    Iterable<WebsiteInlineManipulationProperty> properties, {
    bool recaptureAccepted = false,
  }) {
    final frozenProperties = List<WebsiteInlineManipulationProperty>.of(
      properties,
      growable: false,
    );
    var lease = _captureSharedLease(frozenProperties);
    return (values) {
      final currentLease = lease;
      if (currentLease == null) return WebsiteInlineMutationResult.rejected;
      lease = null;
      final result = widget.provider.commitInlineMutation(
        currentLease,
        values,
      );
      // Text/IME controls can emit repeatedly before their rebuild. Discrete
      // controls deliberately remain one-shot so a double callback from one
      // rendered source cannot become two commands.
      if (recaptureAccepted && result.accepted) {
        lease = _captureSharedLease(frozenProperties);
      }
      return result;
    };
  }

  WebsiteAsyncFieldBinding _asyncFieldBinding(String scopeKey) {
    return WebsiteAsyncFieldBinding.pageBlock(
      provider: widget.provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: widget.blockId,
        scopeKey: scopeKey,
      ),
    );
  }

  /// Binds one presentation property of this block through the canonical
  /// owner, using the registry schema instead of a hand-written key.
  ///
  /// The catalogue source, category, selected ids, `maxProducts` and the "view
  /// all" copy/destination are business identity and therefore use exact
  /// shared-only leases rather than responsive overrides.
  WebsiteResponsiveScalarBinding<T>? _presentationBinding<T>(
    String key,
    WebsiteResponsiveDecoder<T> decode, {
    String? unavailableReason,
  }) {
    final field = WebsiteBlockRegistry.fieldForPath(
      WebsiteBlockType.products,
      key,
    );
    if (field == null) return null;
    final effectiveViewport = WebsiteEditorAuthoringViewportScope.effectiveOf(
      context,
      fallback: widget.provider.previewViewport,
    );
    return WebsiteResponsiveScalarBinding<T>.forField(
      provider: widget.provider,
      blockId: widget.blockId,
      field: field,
      owner: const WebsiteResponsiveRootField(),
      decode: decode,
      hostClass: WebsiteEditorChromeScope.maybeOf(context)?.hostClass ??
          WebsiteAuthoringHostClass.desktop,
      viewport: effectiveViewport,
      unavailableReason: unavailableReason,
    );
  }

  /// Why `Productos por fila` cannot be edited for the previewed viewport.
  ///
  /// Null on Desktop, where the value IS the base and is editable. On the other
  /// two the storefront computes the columns itself, so the control stays
  /// visible and inert with the real reason instead of offering a change that
  /// would not reach the page.
  String? get _itemsPerRowUnavailableReason {
    final effectiveViewport = WebsiteEditorAuthoringViewportScope.effectiveOf(
      context,
      fallback: widget.provider.previewViewport,
    );
    return switch (effectiveViewport) {
      WebsiteViewport.desktop => null,
      WebsiteViewport.mobile =>
        'En móvil la cuadrícula usa una columna segura y el carrusel una '
            'tarjeta visible. Este número sólo aplica en escritorio.',
      WebsiteViewport.tablet =>
        'En tablet las columnas se calculan solas para que las tarjetas '
            'queden legibles. Este número sólo aplica en escritorio.',
    };
  }

  /// Mounts a presentation control under the canonical inheritance shell.
  ///
  /// The shell owns label, status, scope sentence and the customize/reset
  /// action, so the control inside carries no second label.
  Widget _mountPresentationField<T>(
    WebsiteResponsiveScalarBinding<T>? binding,
    Widget Function(WebsiteResponsiveScalarBinding<T> binding) build,
  ) {
    if (binding == null) return const SizedBox.shrink();
    return ResponsiveFieldShell<T>(
      state: binding.state,
      onCustomize: binding.customize,
      onReset: binding.reset,
      inline: T == bool,
      child: build(binding),
    );
  }

  List<String> get _selectedProductIds => _contract.productIds;
  String get _productSource => _contract.productSource;
  String? get _selectedCategoryId => _contract.categoryId;
  int get _itemsPerRow => _contract.itemsPerRow;
  int get _maxProducts => _contract.maxProducts;

  @override
  Widget build(BuildContext context) {
    final writeTitle = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('title')],
      recaptureAccepted: true,
    );
    final writeSubtitle = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('subtitle')],
      recaptureAccepted: true,
    );
    // Their formatting, as the page's toolbar writes it (2026-12-10).
    final writeTitleFormatting = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('titleFormatting')],
      recaptureAccepted: true,
    );
    final writeSubtitleFormatting = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[
        _sharedProperty('subtitleFormatting'),
      ],
      recaptureAccepted: true,
    );
    TextFormatting formattingOf(String key) => TextFormatting.fromJson(
          widget.data[key] is Map
              ? Map<String, dynamic>.from(widget.data[key] as Map)
              : null,
        );
    final writeProductSource = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('productSource')],
    );
    final writeCategory = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('categoryId')],
    );
    // The lists in tabs (2026-11-30): one write of the whole list, so a label
    // typed letter by letter rearms from the provider's new source.
    final writeTabs = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('tabs')],
      recaptureAccepted: true,
    );
    final writeRotate = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('rotate')],
    );
    final writeAutoplay = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('autoplay')],
    );
    // The visitor picks the size on their tyre (2026-12-31).
    final writeBySize = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('bySize')],
    );
    final writeSizeShown = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('sizeShown')],
    );
    // The page's own margins (`fullBleed`, as the canvas block's «De borde a
    // borde»): without them the row of cards runs to the window's edge.
    final writeFullBleed = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[_sharedProperty('fullBleed')],
    );
    final selectionProperties = <WebsiteInlineManipulationProperty>[
      _sharedProperty(
        WebsiteProductsBlockContract.productIdsKey,
        companionKeys: const <String>[
          WebsiteProductsBlockContract.legacySelectedProductsKey,
        ],
      ),
    ];
    final writeSelection = _sharedMutationBinding(selectionProperties);
    final pickerLease = _captureSharedLease(selectionProperties);
    final writeViewAllAction = _sharedMutationBinding(
      <WebsiteInlineManipulationProperty>[
        _sharedProperty('viewAllText'),
        _sharedProperty('viewAllLink'),
        _sharedProperty('actionVariant'),
        _sharedProperty(WebsiteButtonFields.viewAll.lookKey),
        _sharedProperty('actions'),
      ],
      // The universal action editor contains text/URL inputs. Like every IME
      // binding it may emit again before its parent rebuilds, so an admitted
      // write rearms from the provider's new exact source. Rejected callbacks
      // never rearm and therefore cannot redirect to a newer page or block.
      recaptureAccepted: true,
    );
    final layoutBinding = _presentationBinding<String>(
      'layout',
      WebsiteResponsiveScalarBinding.decodeOption,
    );
    final showPriceBinding = _presentationBinding<bool>(
      'showPrice',
      WebsiteResponsiveScalarBinding.decodeBoolean,
    );
    final showSkuBinding = _presentationBinding<bool>(
      'showSku',
      WebsiteResponsiveScalarBinding.decodeBoolean,
    );
    final showBrandBinding = _presentationBinding<bool>(
      'showBrand',
      WebsiteResponsiveScalarBinding.decodeBoolean,
    );
    final showViewAllBinding = _presentationBinding<bool>(
      'showViewAll',
      WebsiteResponsiveScalarBinding.decodeBoolean,
    );
    final showStockBinding = _presentationBinding<bool>(
      'showStock',
      WebsiteResponsiveScalarBinding.decodeBoolean,
    );

    Widget shown(
      WebsiteResponsiveScalarBinding<bool>? binding, {
      required bool rest,
    }) =>
        _mountPresentationField<bool>(
          binding,
          (binding) => _EditorToggle(
            label: '',
            value: binding.value ?? rest,
            onChanged: binding.write,
          ),
        );

    if (widget.part == _SchemaPart.design) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PanelGroup(
            title: 'Presentación',
            children: [
              // Chosen by size the products are always a row each, and the
              // whole category is read: none of this applies.
              if (!_contract.choosesSize) ...[
                _mountPresentationField<String>(
                  layoutBinding,
                  (binding) => VbSegmented<String>(
                    groupLabel: 'Diseño de productos',
                    value: binding.value ?? _contract.layout,
                    options: const [
                      VbSegmentedOption(value: 'grid', label: 'Cuadrícula'),
                      VbSegmentedOption(value: 'carousel', label: 'Carrusel'),
                      VbSegmentedOption(value: 'list', label: 'Lista'),
                    ],
                    onChanged: binding.write,
                  ),
                ),
                // Items per row — same chips as before, now resolved through the
                // canonical binding. It is a SHARED base value: on mobile and
                // tablet the shell renders it inert with its reason, because the
                // storefront decides the columns there by itself.
                if ((layoutBinding?.value ?? _contract.layout) != 'list')
                  _mountPresentationField<num>(
                    _presentationBinding<num>(
                      'itemsPerRow',
                      WebsiteResponsiveScalarBinding.decodeNumber,
                      unavailableReason: _itemsPerRowUnavailableReason,
                    ),
                    (binding) {
                      final selectedCount =
                          binding.value?.toInt() ?? _itemsPerRow;
                      return VbSegmented<int>(
                        groupLabel: 'Productos por fila',
                        value: selectedCount,
                        options: const [
                          VbSegmentedOption(value: 2, label: '2'),
                          VbSegmentedOption(value: 3, label: '3'),
                          VbSegmentedOption(value: 4, label: '4'),
                        ],
                        onChanged: binding.write,
                      );
                    },
                  ),
                _NumberSlider(
                  key: const Key('products-max-products-slider'),
                  binding: _asyncFieldBinding('root.maxProducts'),
                  label: 'Máximo de productos',
                  value: _maxProducts.toDouble(),
                  min: 4,
                  max: 16,
                  step: 2,
                  figure: (value) => '${value.round()}',
                  onChanged: (value) => _sharedMutationBinding(
                    <WebsiteInlineManipulationProperty>[
                      _sharedProperty('maxProducts'),
                    ],
                  )(<String, Object?>{'maxProducts': value.toInt()}),
                ),
                // Each visit sees other products first (2026-11-30).
                _EditorToggle(
                  key: const Key('products-rotate-toggle'),
                  label: 'Mezclar en cada visita',
                  value: _contract.rotate,
                  onChanged: (value) => writeRotate(
                    <String, Object?>{'rotate': value},
                  ),
                ),
                if (_contract.layout == 'carousel')
                  _EditorToggle(
                    key: const Key('products-autoplay-toggle'),
                    label: 'Avanzar solo',
                    value: _contract.autoplay,
                    onChanged: (value) => writeAutoplay(
                      <String, Object?>{'autoplay': value},
                    ),
                  ),
              ],
              _EditorToggle(
                key: const Key('products-full-bleed-toggle'),
                label: 'De borde a borde',
                value: widget.data['fullBleed'] == true,
                onChanged: (value) => writeFullBleed(
                  <String, Object?>{'fullBleed': value},
                ),
              ),
            ],
          ),
          _PanelGroup(
            title: 'En cada tarjeta',
            children: [
              shown(showPriceBinding, rest: _contract.showPrice),
              shown(showSkuBinding, rest: _contract.showSku),
              shown(showBrandBinding, rest: _contract.showBrand),
              shown(showStockBinding, rest: _contract.showStock),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PanelGroup(
          title: '',
          children: [
            _LetteredField(
              name: 'products-title',
              own: formattingOf('titleFormatting').toJson().isNotEmpty,
              field: _EditorTextField(
                label: 'Título',
                value: widget.data['title']?.toString() ?? '',
                asyncBinding: _asyncFieldBinding('root.title'),
                onChanged: (value) => writeTitle(
                  <String, Object?>{'title': value},
                ),
              ),
              letters: _Letters(
                provider: widget.provider,
                blockId: widget.blockId,
                text: 'title',
                formatting: formattingOf('titleFormatting'),
                binding: _asyncFieldBinding('root.titleFormatting'),
                onChanged: (value) => writeTitleFormatting(
                  <String, Object?>{'titleFormatting': value.toJson()},
                ),
              ),
            ),
            _LetteredField(
              name: 'products-subtitle',
              own: formattingOf('subtitleFormatting').toJson().isNotEmpty,
              field: _EditorTextField(
                label: 'Subtítulo',
                value: widget.data['subtitle']?.toString() ?? '',
                asyncBinding: _asyncFieldBinding('root.subtitle'),
                onChanged: (value) => writeSubtitle(
                  <String, Object?>{'subtitle': value},
                ),
              ),
              letters: _Letters(
                provider: widget.provider,
                blockId: widget.blockId,
                text: 'subtitle',
                formatting: formattingOf('subtitleFormatting'),
                binding: _asyncFieldBinding('root.subtitleFormatting'),
                onChanged: (value) => writeSubtitleFormatting(
                  <String, Object?>{'subtitleFormatting': value.toJson()},
                ),
              ),
            ),
          ],
        ),
        _PanelGroup(
          title: 'Productos',
          children: [
            // Several lists in one row, a tab each (2026-11-30).
            _EditorToggle(
              key: const Key('products-tabs-toggle'),
              label: 'Varias listas en pestañas',
              value: _contract.hasTabs,
              onChanged: (on) => writeTabs(
                _tabsWrite(on ? _startingTabs() : const []),
              ),
            ),
            if (_contract.hasTabs)
              _buildTabsEditor(writeTabs)
            else ...[
              _buildSourceSelector(
                (value) => writeProductSource(
                  <String, Object?>{'productSource': value},
                ),
              ),
              if (_productSource == 'category')
                _buildCategorySelector(
                  (value) => writeCategory(
                    <String, Object?>{'categoryId': value},
                  ),
                ),
              if (_productSource == 'category') ...[
                _EditorToggle(
                  key: const Key('products-by-size-toggle'),
                  label: 'Elegir por medida',
                  value: _contract.bySize,
                  onChanged: (value) => writeBySize(
                    <String, Object?>{'bySize': value},
                  ),
                ),
                if (_contract.bySize)
                  _EditorDropdown(
                    key: const Key('products-size-shown'),
                    label: 'Abre en',
                    value: _contract.openingSize.label,
                    options: [
                      for (final size in WebsiteTyreSizes.all)
                        (size.label, size.label),
                    ],
                    onChanged: (value) => writeSizeShown(
                      <String, Object?>{'sizeShown': value},
                    ),
                  ),
              ],
              // «Lo más visto» may keep to one category and its children.
              if (_productSource == 'trending')
                _buildCategorySelector(
                  (value) => writeCategory(
                    <String, Object?>{
                      'categoryId': value.isEmpty ? null : value
                    },
                  ),
                  allowAll: true,
                ),
            ],
            if (!_contract.hasTabs && _productSource == 'manual')
              _buildProductSelector(
                onRemove: (productId) {
                  final next = List<String>.from(_selectedProductIds)
                    ..remove(productId);
                  final normalized =
                      WebsiteProductsBlockContract.selectionWrite(
                              next)[WebsiteProductsBlockContract.productIdsKey]
                          as List<String>;
                  writeSelection(<String, Object?>{
                    WebsiteProductsBlockContract.productIdsKey: normalized,
                  });
                },
                onOpenPicker: () => _showProductPicker(pickerLease),
              ),
          ],
        ),
        _PanelGroup(
          title: 'Botón',
          last: true,
          children: [
            shown(showViewAllBinding, rest: _contract.showViewAll),
            if (showViewAllBinding?.value ?? _contract.showViewAll)
              // (The store draws it in one way: a link beside the title.)
              WebsiteActionEditor(
                title: '',
                asyncBinding: _asyncFieldBinding('root.viewAllAction'),
                value: (WebsiteActionValue.resolvePrimary(
                          widget.data,
                          labelKeys: const ['viewAllText'],
                          hrefKeys: const ['viewAllLink'],
                          defaultLabel: 'Ver todos los productos',
                          defaultHref: '/productos',
                          defaultVariant: WebsiteActionVariant.outline,
                        ) ??
                        const WebsiteActionValue(
                          label: 'Ver todos los productos',
                          href: '/productos',
                          variant: WebsiteActionVariant.outline,
                        ))
                    .withLook(WebsiteButtonFields.viewAll.lookIn(widget.data)),
                onChanged: (action) {
                  return writeViewAllAction(<String, Object?>{
                    'viewAllText': action.label,
                    'viewAllLink': action.href,
                    'actionVariant': action.variant.storageValue,
                    WebsiteButtonFields.viewAll.lookKey:
                        action.look?.toStorage(),
                    'actions': WebsiteActionValue.mergePrimary(
                      widget.data['actions'],
                      action,
                    ),
                  });
                },
              ),
          ],
        ),
      ],
    );
  }

  /// Where the block's products come from, every option in sight with its
  /// word (2026-11-30: five, more than a segmented control holds).
  Widget _buildSourceSelector(ValueChanged<String> onChanged) {
    return _EditorChoiceList<String>(
      key: const Key('products-source-selector'),
      groupLabel: 'Fuente de productos',
      keyPrefix: 'products-source',
      value: _productSource,
      options: const [
        _EditorChoice(
          value: 'trending',
          label: 'Lo más visto',
          description: 'Lo que más miran en Chile, lo nuevo y lo que más se '
              'vende, mezclado. Se pone al día solo.',
        ),
        _EditorChoice(
          value: 'newest',
          label: 'Recientes',
          description: 'Lo último que se publicó.',
        ),
        _EditorChoice(
          value: 'featured',
          label: 'Destacados',
          description: 'La lista de productos destacados de la tienda.',
        ),
        _EditorChoice(
          value: 'category',
          label: 'Categoría',
          description: 'Los de una categoría.',
        ),
        _EditorChoice(
          value: 'manual',
          label: 'Manual',
          description: 'Los que elijas, en tu orden.',
        ),
      ],
      onChanged: onChanged,
    );
  }

  /// A category of the catalog. [selectedId] is the block's own unless a
  /// tab gives its own; with [allowAll], «Todas las categorías» comes first
  /// and answers an empty id.
  Widget _buildCategorySelector(
    ValueChanged<String> onChanged, {
    String? selectedId,
    bool useBlockCategory = true,
    bool allowAll = false,
    Key targetKey = const Key('products-category-selector'),
  }) {
    final current = useBlockCategory ? _selectedCategoryId : selectedId;
    return _EditorDropdown(
      key: targetKey,
      label: 'Categoría',
      value: current ?? '',
      options: [
        if (allowAll)
          ('', 'Todas')
        else if (current == null || _readingCategories)
          ('', _readingCategories ? 'Cargando…' : 'Sin elegir'),
        for (final category in _categories)
          (
            category['id'].toString(),
            category['name']?.toString() ?? 'Sin nombre',
          ),
        // One no longer in the catalog still says it is chosen.
        if (current != null &&
            !_categories
                .any((category) => category['id'].toString() == current))
          (current, _readingCategories ? 'Cargando…' : 'Ya no existe'),
      ],
      onChanged: onChanged,
    );
  }

  /// What a write of [tabs] stores: each tab as its JSON, in order.
  Map<String, Object?> _tabsWrite(List<WebsiteProductsTab> tabs) =>
      <String, Object?>{
        'tabs': [for (final tab in tabs) tab.toJson()],
      };

  /// The two tabs a block starts with when its lists go into tabs: its own
  /// source (or «Lo más visto») and the newest.
  List<WebsiteProductsTab> _startingTabs() {
    final own = WebsiteProductsTab.sources.contains(_productSource)
        ? _productSource
        : 'trending';
    return [
      WebsiteProductsTab(
        id: 'lista-1',
        label: '',
        productSource: own,
        categoryId:
            own == 'category' || own == 'trending' ? _selectedCategoryId : null,
      ),
      WebsiteProductsTab(
        id: 'lista-2',
        label: '',
        productSource: own == 'newest' ? 'trending' : 'newest',
      ),
    ];
  }

  /// A tab id no other tab of the block has.
  String _freshTabId(List<WebsiteProductsTab> tabs) {
    var next = tabs.length + 1;
    final taken = {for (final tab in tabs) tab.id};
    while (taken.contains('lista-$next')) {
      next++;
    }
    return 'lista-$next';
  }

  /// The block's lists as tabs: each with its name, where its products come
  /// from and, for a category or «Lo más visto», its category; they can be
  /// moved, removed (two stay) and added (four at most).
  Widget _buildTabsEditor(
    WebsiteInlineMutationResult Function(Map<String, Object?>) writeTabs,
  ) {
    final tabs = _contract.tabs;
    void write(List<WebsiteProductsTab> next) => writeTabs(_tabsWrite(next));
    void replace(int index, WebsiteProductsTab tab) =>
        write([...tabs]..[index] = tab);
    void move(int index, int by) {
      final next = [...tabs];
      final tab = next.removeAt(index);
      next.insert(index + by, tab);
      write(next);
    }

    final at = _tab.clamp(0, tabs.length - 1);
    final tab = tabs[at];
    String nameOf(WebsiteProductsTab tab) => tab.label.trim().isEmpty
        ? WebsiteProductsTab.defaultLabel(tab.productSource)
        : tab.label;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PanelListHead(
          title: 'Pestañas',
          count: tabs.length,
          actions: [
            if (tabs.length < WebsiteProductsBlockContract.tabsLimit)
              _PanelRowAction(
                key: const Key('products-tab-add'),
                icon: Icons.add_rounded,
                tooltip: 'Agregar pestaña',
                onPressed: () {
                  write([
                    ...tabs,
                    WebsiteProductsTab(
                      id: _freshTabId(tabs),
                      label: '',
                      productSource: 'trending',
                    ),
                  ]);
                  setState(() => _tab = tabs.length);
                },
              ),
          ],
        ),
        for (final (index, tab) in tabs.indexed)
          _PanelRow(
            key: ValueKey<String>('products-tab-editor-${tab.id}'),
            title: nameOf(tab),
            leading: SizedBox(
              width: 30,
              child: Text(
                '${index + 1}',
                textAlign: TextAlign.center,
                style: _PanelLook.label(context),
              ),
            ),
            selected: index == at,
            onTap: () => setState(() => _tab = index),
            actions: [
              _PanelRowAction(
                icon: Icons.keyboard_arrow_up_rounded,
                tooltip: 'Subir',
                onPressed: index == 0
                    ? null
                    : () {
                        move(index, -1);
                        setState(() => _tab = index - 1);
                      },
              ),
              _PanelRowAction(
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: 'Bajar',
                onPressed: index == tabs.length - 1
                    ? null
                    : () {
                        move(index, 1);
                        setState(() => _tab = index + 1);
                      },
              ),
              _PanelRowAction(
                key: ValueKey<String>('products-tab-remove-${tab.id}'),
                icon: Icons.delete_outline_rounded,
                tooltip: 'Eliminar',
                danger: true,
                onPressed: tabs.length <= 2
                    ? null
                    : () {
                        write([...tabs]..removeAt(index));
                        setState(() => _tab = index == 0 ? 0 : index - 1);
                      },
              ),
            ],
          ),
        const SizedBox(height: 12),
        _EditorTextField(
          key: ValueKey<String>('products-tab-label-${tab.id}'),
          label: 'Nombre',
          hint: WebsiteProductsTab.defaultLabel(tab.productSource),
          value: tab.label,
          asyncBinding: _asyncFieldBinding('root.tabs.${tab.id}.label'),
          onChanged: (value) => replace(at, tab.copyWith(label: value)),
        ),
        const SizedBox(height: 10),
        _EditorDropdown(
          key: ValueKey<String>('products-tab-source-${tab.id}'),
          label: 'Muestra',
          value: tab.productSource,
          options: const [
            ('trending', 'Lo más visto'),
            ('newest', 'Recientes'),
            ('featured', 'Destacados'),
            ('category', 'Una categoría'),
          ],
          onChanged: (value) => replace(
            at,
            tab.copyWith(
              productSource: value,
              clearCategory: value != 'category' && value != 'trending',
            ),
          ),
        ),
        if (tab.productSource == 'category' ||
            tab.productSource == 'trending') ...[
          const SizedBox(height: 10),
          _buildCategorySelector(
            (value) => replace(
              at,
              value.isEmpty
                  ? tab.copyWith(clearCategory: true)
                  : tab.copyWith(categoryId: value),
            ),
            selectedId: tab.categoryId,
            useBlockCategory: false,
            allowAll: tab.productSource == 'trending',
            targetKey: ValueKey<String>('products-tab-category-${tab.id}'),
          ),
        ],
      ],
    );
  }

  Widget _buildProductSelector({
    required ValueChanged<String> onRemove,
    required VoidCallback onOpenPicker,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PanelListHead(
          title: 'Elegidos',
          count: _selectedProductIds.length,
          actions: [
            _PanelRowAction(
              key: const Key('products-add-selection'),
              icon: Icons.add_rounded,
              tooltip: 'Agregar productos',
              onPressed: onOpenPicker,
            ),
          ],
        ),
        if (_selectedProductIds.isEmpty)
          _AddItemButton(label: 'Elegir productos', onPressed: onOpenPicker)
        else
          for (final productId in _selectedProductIds)
            _SelectedProductRow(
              key: ValueKey<String>('products-selection-$productId'),
              productId: productId,
              product: productRow(productId),
              reading: readingProducts,
              onRemove: () => onRemove(productId),
            ),
      ],
    );
  }

  Future<void> _showProductPicker(
    WebsiteInlineManipulationLease? lease,
  ) async {
    if (lease == null) return;
    final selectedIds = await pickProducts(selectedIds: _selectedProductIds);
    if (selectedIds == null) {
      // Closing a dialog is a rebuild boundary, not a document mutation. It
      // rearms the button from the now-current page without refreshing this
      // old callback in place.
      if (mounted) setState(() {});
      return;
    }
    final normalized = WebsiteProductsBlockContract.selectionWrite(
      selectedIds,
    )[WebsiteProductsBlockContract.productIdsKey] as List<String>;
    if (!mounted) return;
    widget.provider.commitInlineMutation(
      lease,
      <String, Object?>{
        WebsiteProductsBlockContract.productIdsKey: normalized,
      },
    );
    if (mounted) setState(() {});
  }
}

// Shared by the Products inspector and Canvas product selectors because all
// editor-panel sources are parts of the same library.
class _SelectedProductRow extends StatelessWidget {
  const _SelectedProductRow({
    super.key,
    required this.productId,
    required this.product,
    required this.onRemove,
    this.reading = false,
    this.onTap,
    this.trailing,
  });

  final String productId;

  /// What the catalog says of it; null when it says nothing.
  final Map<String, dynamic>? product;

  /// Whether the catalog is still being asked.
  final bool reading;
  final VoidCallback onRemove;

  /// What a touch on it does (choosing another), where it does something.
  final VoidCallback? onTap;

  /// A control of the row's own, before the ✕ (the quantity of a price).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final product = this.product ?? const <String, dynamic>{};
    final id = productId;
    final statusText = WebsiteEditorCatalog.notSelling(product);

    final name = product['name']?.toString().trim() ?? '';
    // One the catalog no longer has: named so it can be taken out.
    final missing = name.isEmpty && !reading;
    final photo = product['image_url']?.toString() ?? '';
    return _PanelRow(
      key: missing ? ValueKey<String>('products-missing-selection-$id') : null,
      title: missing
          ? 'Producto no disponible'
          : name.isEmpty
              ? 'Cargando…'
              : name,
      detail: name.isEmpty ? null : statusText ?? product['sku']?.toString(),
      detailStyle: statusText == null
          ? null
          : TextStyle(
              color: VinabikeThemeRoles.maybeOf(context)?.warning.accent),
      leading: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox.square(
            dimension: 32,
            child: photo.isEmpty
                ? ColoredBox(
                    color: _PanelLook.field(context),
                    child: Icon(
                      missing ? Icons.link_off_rounded : Icons.image_outlined,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  )
                : Image.network(
                    photo,
                    cacheWidth: 96,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        ColoredBox(color: _PanelLook.field(context)),
                  ),
          ),
        ),
      ),
      faded: name.isEmpty || statusText != null,
      onTap: onTap,
      mark: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing case final trailing?) trailing,
          _PanelRowAction(
            key: ValueKey<String>('products-remove-selection-$id'),
            icon: Icons.close_rounded,
            tooltip: 'Quitar ${missing ? 'producto no disponible' : name}',
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
