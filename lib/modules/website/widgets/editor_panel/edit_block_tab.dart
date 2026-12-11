part of '../website_editor_panel.dart';

enum _InspectorSection { content, layout, style }

class _CanvasSelectionContext {
  const _CanvasSelectionContext({
    required this.element,
    this.slideIndex,
  });

  /// The selected layer as the previewed viewport resolves it, so the header
  /// names what is on screen rather than the shared base.
  final Map<String, dynamic> element;
  final int? slideIndex;

  String get id => element['id']?.toString() ?? '';
  String get type => (element['type'] ?? 'text').toString();
  String get label => switch (type) {
        'button' => (element['label'] ?? 'Botón').toString(),
        'image' => (element['altText'] ?? 'Imagen').toString().trim().isEmpty
            ? 'Imagen'
            : element['altText'].toString(),
        'shape' => 'Forma',
        'product' => 'Producto',
        'productsGallery' => 'Galería de productos',
        _ => (element['text'] ?? 'Texto').toString(),
      };
  IconData get icon => switch (type) {
        'button' => Icons.smart_button_rounded,
        'image' => Icons.image_outlined,
        'shape' => Icons.rectangle_outlined,
        'product' => Icons.inventory_2_outlined,
        'productsGallery' => Icons.grid_view_rounded,
        _ => Icons.text_fields_rounded,
      };
}

/// Inspector for the selected block.
///
/// Professional editors keep block identity and primary actions stable while
/// separating content, layout and appearance. This also gives every selection
/// a predictable starting point instead of preserving an unrelated scroll
/// position from the previously selected block.
class _EditBlockTab extends StatefulWidget {
  final WebsiteEditModeProvider editProvider;

  /// The pane keeps its own identity row. The contextual sheet already names
  /// the block in its header and in the dock, so it opts out instead of
  /// stacking a third identity.
  final bool showBlockHeader;

  /// The pane owns the capsule it has always shown. A host that supplies its
  /// own `T-04` navigation passes false and drives [section] from outside.
  final bool showSectionNavigation;

  /// External section, for a host that renders the sub-tabs itself. Null keeps
  /// the internal state the pane has always used.
  final _InspectorSection? section;

  const _EditBlockTab({
    required this.editProvider,
    this.showBlockHeader = true,
    this.showSectionNavigation = true,
    this.section,
  });

  @override
  State<_EditBlockTab> createState() => _EditBlockTabState();
}

class _EditBlockTabState extends State<_EditBlockTab> {
  final ScrollController _scrollController = ScrollController();
  _InspectorSection _internalSection = _InspectorSection.content;
  String? _lastSelectedId;

  WebsiteEditModeProvider get editProvider => widget.editProvider;

  /// Whether what is chosen has an «Estilo» to change: a block without a
  /// surface of its own (a canvas) has none, a layer of one does.
  bool _hasStyle = true;

  /// One reader for both hosts: the pane's own state, or the section the
  /// contextual host is showing.
  _InspectorSection get _section {
    final section = widget.section ?? _internalSection;
    return section == _InspectorSection.style && !_hasStyle
        ? _InspectorSection.content
        : section;
  }

  set _section(_InspectorSection value) => _internalSection = value;

  @override
  void didUpdateWidget(covariant _EditBlockTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A host-driven section change restarts the reading position for the same
    // reason a selection change does: the previous offset belongs to content
    // that is no longer on screen.
    if (widget.section != null && widget.section != oldWidget.section) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _syncSelection(String? selectedId) {
    if (_lastSelectedId == selectedId) return;
    _lastSelectedId = selectedId;
    _section = _InspectorSection.content;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(0);
    });
  }

  /// The clock by the block's eye: «Diseño», where «Cuándo se muestra» is
  /// the first control, from its top.
  void _openSchedule() {
    if (_section != _InspectorSection.layout) {
      _selectSection(_InspectorSection.layout);
      return;
    }
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _selectSection(_InspectorSection value) {
    if (_section == value) return;
    setState(() => _section = value);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildSelection(context);
    final selectedId = editProvider.selectedBlockId;
    // Without the rail, the «Secciones» list is what this tab shows with
    // nothing selected; once a section is chosen this is the way back to it.
    // A part of the page that is not a block already has its own (its header
    // names the page), and the contextual sheet has its own frame.
    final returnsToSections = widget.showBlockHeader &&
        selectedId != null &&
        switch (WebsitePartEditing.of(editProvider, selectedId)) {
          null || WebsiteSitePartEditing() => true,
          _ => false,
        } &&
        !(WebsiteEditorChromeScope.maybeOf(context)?.hasSectionsRail ?? false);
    if (!returnsToSections) return content;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('website-editor-back-to-sections'),
              onPressed: () => editProvider.selectBlock(null),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.onSurfaceVariant,
                minimumSize: Size(
                  0,
                  WebsiteEditorControlDensityScope.maybeOf(context)
                          ?.targetExtentFor(36) ??
                      36,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 16),
              label: const Text('Secciones'),
            ),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  Widget _buildSelection(BuildContext context) {
    final selectedId = editProvider.selectedBlockId;

    if (selectedId == null) {
      _syncSelection(null);
      return _buildNoSelection();
    }

    if (WebsiteCatalogSectionTarget.parse(selectedId) case final target?) {
      _syncSelection(selectedId);
      // A section of a page no longer on the canvas (or of a layout no
      // longer chosen) is not offered: the page's sections instead.
      if (!editProvider.isCatalogSectionAvailable(target)) {
        return _buildNoSelection();
      }
      return _CatalogSectionControls(
        key: ValueKey('catalog_controls_${target.selectionId}'),
        provider: editProvider,
        target: target,
        // The contextual sheet names the section in its own header.
        showHeader: widget.showBlockHeader,
      );
    }

    if (WebsiteProductSectionTarget.parse(selectedId) case final target?) {
      _syncSelection(selectedId);
      // The product page's sections, only while a product page is drawn.
      if (editProvider.productCanvas == null) return _buildNoSelection();
      return _ProductPageSectionControls(
        key: ValueKey('product_controls_${target.selectionId}'),
        provider: editProvider,
        target: target,
        showHeader: widget.showBlockHeader,
      );
    }

    if (WebsitePageHeading.parse(selectedId) != null) {
      _syncSelection(selectedId);
      return switch (WebsitePartEditing.of(editProvider, selectedId)) {
        final WebsitePageHeadingEditing heading => _PageHeadingControls(
            key: ValueKey('page_heading_controls_$selectedId'),
            heading: heading,
            showHeader: widget.showBlockHeader,
          ),
        // Its page is no longer on the canvas.
        _ => _buildNoSelection(),
      };
    }

    // Handle special elements (header/footer) - these are not blocks
    // Use ValueKey to preserve state across rebuilds
    if (selectedId == 'header') {
      _syncSelection(selectedId);
      return _HeaderBlockControls(
          key: const ValueKey('header_controls'), provider: editProvider);
    }
    if (selectedId == 'footer') {
      _syncSelection(selectedId);
      return _FooterBlockControls(
          key: const ValueKey('footer_controls'), provider: editProvider);
    }

    final block = editProvider.getBlock(selectedId);
    if (block == null) {
      return _buildNoSelection();
    }

    final blockType = block['block_type']?.toString() ?? '';
    final blockData = Map<String, dynamic>.from(block['block_data'] ?? {});
    final isVisible = block['is_visible'] ?? true;
    final canvasSelection = _resolveCanvasSelection(
      blockType: blockType,
      blockData: blockData,
      blockId: selectedId,
    );
    _hasStyle = canvasSelection != null ||
        websiteBlockHasSurface(_tryParseWebsiteBlockType(blockType));
    _syncSelection(
      canvasSelection == null
          ? selectedId
          : '$selectedId/${canvasSelection.slideIndex ?? 'root'}/${canvasSelection.id}',
    );

    return Column(
      children: [
        if (widget.showBlockHeader)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: _buildBlockHeader(
              blockType,
              isVisible,
              selectedId,
              blockData: blockData,
              canvasSelection: canvasSelection,
            ),
          ),
        if (widget.showSectionNavigation) ...[
          _buildSectionNavigation(),
          Divider(
            height: 1,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ],
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollController,
            key: PageStorageKey<String>(
              'website_inspector_${selectedId}_${_section.name}',
            ),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: _buildSectionContent(
              blockType: blockType,
              blockData: blockData,
              block: block,
              blockId: selectedId,
              canvasSelection: canvasSelection,
            ),
          ),
        ),
      ],
    );
  }

  /// What of the block the panel changes: a well with the chosen one
  /// raised, as the bar's device.
  Widget _buildSectionNavigation() {
    final items = <(_InspectorSection, String)>[
      (_InspectorSection.content, 'Contenido'),
      (_InspectorSection.layout, 'Diseño'),
      if (_hasStyle) (_InspectorSection.style, 'Estilo'),
    ];
    final scheme = Theme.of(context).colorScheme;
    final height = VbDensity.resolve(context).isTouch ? 48.0 : 32.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            for (final (section, label) in items)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: section == _section,
                  label: 'Inspector: $label',
                  excludeSemantics: true,
                  onTap: () => _selectSection(section),
                  child: Material(
                    color: section == _section
                        ? scheme.surfaceContainerHighest
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _selectSection(section),
                      child: SizedBox(
                        height: height - 4,
                        child: Center(
                          child: Text(
                            label,
                            style: TextStyle(
                              color: section == _section
                                  ? scheme.onSurface
                                  : scheme.onSurfaceVariant,
                              fontSize: 12.5,
                              height: 1.2,
                              fontWeight: section == _section
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionContent({
    required String blockType,
    required Map<String, dynamic> blockData,
    required Map<String, dynamic> block,
    required String blockId,
    _CanvasSelectionContext? canvasSelection,
  }) {
    final registeredType = _tryParseWebsiteBlockType(blockType);
    final heightBehavior = registeredType == null
        ? WebsitePageBlockHeightBehavior.intrinsic
        : WebsiteBlockCapabilityRegistry.profileFor(registeredType)
            .heightBehavior;

    if (canvasSelection != null) {
      // The Canvas inspector addresses its document by identity — block plus
      // the exact slide — and writes through the Canvas commands. There is no
      // host callback that rebuilds `elements` or `slides` any more: replacing
      // a whole list overwrites the responsive overrides inside the layers it
      // replaces.
      return _CanvasBlockControls(
        blockId: blockId,
        provider: editProvider,
        slideIndex: canvasSelection.slideIndex,
        elementsOnly: true,
        selectedElementOnly: true,
        inspectorSection: _section,
      );
    }

    switch (_section) {
      case _InspectorSection.content:
        return _buildBlockControls(blockType, blockData, blockId);
      case _InspectorSection.layout:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Dates first: the clock by the block's eye opens here (R-42).
            _BlockScheduleControl(
              data: blockData,
              blockId: blockId,
              provider: editProvider,
            ),
            if (blockType == 'products')
              _ProductsBlockControls(
                key: ValueKey<String>('website-products-design-$blockId'),
                data: blockData,
                blockId: blockId,
                provider: editProvider,
                part: _SchemaPart.design,
              ),
            if (blockType == 'gallery')
              _GalleryBlockControls(
                data: blockData,
                blockId: blockId,
                provider: editProvider,
                part: _SchemaPart.design,
              )
            // How the block is laid out, where its schema says so.
            else if (_usesSchema(blockType) &&
                _GenericBlockControls.hasDesign(registeredType, blockData))
              _GenericBlockControls(
                data: blockData,
                blockId: blockId,
                provider: editProvider,
                blockType: registeredType,
                rawBlockType: blockType,
                part: _SchemaPart.design,
              ),
            _PanelGroup(
              title: 'Tamaño',
              children: [
                if (heightBehavior != WebsitePageBlockHeightBehavior.intrinsic)
                  _BlockHeightControl(
                    blockId: blockId,
                    blockType: blockType,
                    provider: editProvider,
                  ),
                // A block whose content has a size of its own: the same value
                // its bottom edge drags in the page.
                if (WebsiteBlockContentScale.appliesTo(
                  registeredType,
                  blockData,
                ))
                  _BlockScaleControl(
                    data: blockData,
                    blockId: blockId,
                    blockType: registeredType!,
                    provider: editProvider,
                  ),
                _BlockSpacingControl(
                  data: blockData,
                  blockId: blockId,
                  provider: editProvider,
                ),
              ],
            ),
            // The sizes of its design, as the page's handles drag them.
            if (_BlockMeasuresControl.of(registeredType, blockData)
                case final sizes when sizes.isNotEmpty)
              _BlockMeasuresControl(
                fields: sizes,
                blockId: blockId,
                provider: editProvider,
              ),
            _BlockResponsiveVisibilityControl(
              data: blockData,
              blockId: blockId,
              provider: editProvider,
            ),
          ],
        );
      case _InspectorSection.style:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _BlockStyleControls(
              blockId: blockId,
              provider: editProvider,
              blockData: block,
              collapsible: false,
            ),
          ],
        );
    }
  }

  _CanvasSelectionContext? _resolveCanvasSelection({
    required String blockType,
    required Map<String, dynamic> blockData,
    required String blockId,
  }) {
    int? slideIndex;
    if (blockType == WebsiteBlockType.carousel.name) {
      final rawSlides = blockData['slides'];
      if (rawSlides is! List || rawSlides.isEmpty) return null;
      slideIndex = editProvider.carouselSlideSelection(
        blockId,
        rawSlides.length,
      );
    } else if (blockType != WebsiteBlockType.canvas.name) {
      return null;
    }

    final elementId = editProvider.canvasElementSelection(
      blockId,
      slideIndex: slideIndex,
    );
    if (elementId == null) return null;

    // The document is resolved by the same owner every Canvas command uses, so
    // a selection can only ever address the exact slide it belongs to.
    final document = editProvider.canvasDocument(
      blockId,
      slideIndex: slideIndex,
    );
    if (document == null) return null;
    for (final layer in WebsiteCanvasResponsiveDocument.projectLayers(
      data: document,
      viewport: editProvider.previewViewport,
    )) {
      if (layer.id == elementId) {
        return _CanvasSelectionContext(
          element: layer.data,
          slideIndex: slideIndex,
        );
      }
    }
    return null;
  }

  /// Nothing selected: the page's sections, so the next choice is a tap
  /// away. Where the «Secciones» rail is already at the left of the canvas the
  /// list is not drawn twice; this says where to choose.
  Widget _buildNoSelection() {
    if (!(WebsiteEditorChromeScope.maybeOf(context)?.hasSectionsRail ??
        false)) {
      return _SectionsOutline(provider: editProvider);
    }
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.ads_click_rounded,
              size: 28,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: .7),
            ),
            const SizedBox(height: 12),
            Text(
              'Elige una sección',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlockHeader(
    String blockType,
    bool isVisible,
    String blockId, {
    Map<String, dynamic> blockData = const <String, dynamic>{},
    _CanvasSelectionContext? canvasSelection,
  }) {
    // What the block's dates say (R-42): «Terminó · mar 8 dic, 23:59»,
    // «Desde lun 14 dic, 00:00», «Hasta jue 24 dic, 23:59», or a carousel
    // whose every slide is out of its dates.
    final schedule = WebsiteSchedule.of(blockData);
    final now = DateTime.now();
    final slidesOut = schedule.showsAt(now) &&
        blockType == 'carousel' &&
        !websiteCarouselShowsAnySlide(blockData, now);
    final dateLabel = slidesOut
        ? 'Ninguna diapositiva en sus fechas'
        : websiteScheduleLabel(schedule, now);
    final dateTone = slidesOut
        ? (VinabikeThemeRoles.maybeOf(context)?.warning.accent ??
            Theme.of(context).colorScheme.tertiary)
        : _scheduleTone(context, schedule);
    final parsedType = _tryParseWebsiteBlockType(blockType);
    final title = parsedType != null
        ? WebsiteBlockRegistry.definitionFor(parsedType).title
        : blockType;
    final icon = parsedType?.icon ?? Icons.widgets_rounded;

    final effectiveTitle = canvasSelection?.label ?? title;
    final effectiveIcon = canvasSelection?.icon ?? icon;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canvasSelection != null) ...[
          Row(
            children: [
              TextButton.icon(
                onPressed: () => editProvider.selectCanvasElement(
                  blockId,
                  null,
                  slideIndex: canvasSelection.slideIndex,
                ),
                style: TextButton.styleFrom(
                  foregroundColor:
                      Theme.of(context).colorScheme.onSurfaceVariant,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 15),
                label: const Text('Volver al bloque'),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  canvasSelection.slideIndex == null
                      ? title
                      : '$title · ${canvasSelection.slideIndex! + 1}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _PanelLook.label(context).copyWith(fontSize: 11.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _PanelLook.field(context),
                borderRadius: BorderRadius.circular(_PanelLook.radius),
              ),
              child: Icon(
                effectiveIcon,
                color: Theme.of(context).colorScheme.onSurface,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    effectiveTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // What keeps a customer from seeing it; nothing when
                  // nothing does.
                  if (!isVisible || dateLabel != null)
                    Text(
                      !isVisible ? 'Oculto' : dateLabel!,
                      key: const ValueKey<String>('website-block-header-state'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: !isVisible
                            ? VinabikeThemeRoles.maybeOf(context)
                                    ?.warning
                                    .accent ??
                                Theme.of(context).colorScheme.tertiary
                            : dateTone,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            if (canvasSelection == null) ...[
              _QuickActionButton(
                targetKey: const ValueKey<String>(
                  'website-block-quick-schedule',
                ),
                icon: Icons.schedule_rounded,
                tooltip: 'Cuándo se muestra',
                // Tinted while the block has dates: it is what decides
                // whether the site shows it today.
                color: schedule.isEmpty && !slidesOut ? null : dateTone,
                onPressed: _openSchedule,
              ),
              _QuickActionButton(
                targetKey: const ValueKey<String>(
                  'website-block-quick-visibility',
                ),
                icon: isVisible ? Icons.visibility : Icons.visibility_off,
                tooltip: isVisible ? 'Ocultar' : 'Mostrar',
                onPressed: () => editProvider.toggleBlockVisibility(blockId),
              ),
              _QuickActionButton(
                targetKey: const ValueKey<String>(
                  'website-block-quick-duplicate',
                ),
                icon: Icons.content_copy,
                tooltip: 'Duplicar',
                onPressed: () => editProvider.duplicateBlock(blockId),
              ),
              _QuickActionButton(
                targetKey: const ValueKey<String>(
                  'website-block-quick-delete',
                ),
                icon: Icons.delete_outline,
                tooltip: 'Eliminar',
                onPressed: () => removeWebsiteBlock(
                  context,
                  provider: editProvider,
                  blockId: blockId,
                ),
                isDestructive: true,
              ),
            ],
          ],
        ),
      ],
    );
  }

  WebsiteBlockType? _tryParseWebsiteBlockType(String raw) {
    final normalised = raw.trim();
    if (normalised.isEmpty) return null;

    // Parse using the shared helper, but only accept it if it actually matched.
    final parsed = parseWebsiteBlockType(
      normalised,
      fallback: WebsiteBlockType.hero,
    );

    if (parsed.name.toLowerCase() == normalised.toLowerCase()) {
      return parsed;
    }

    // If we fell back to hero for a non-hero raw value, treat as unknown.
    if (parsed == WebsiteBlockType.hero && normalised.toLowerCase() != 'hero') {
      return null;
    }
    return parsed;
  }

  /// The blocks whose panel is of their own.
  static const _ownControls = {'carousel', 'canvas', 'products'};

  bool _usesSchema(String blockType) => !_ownControls.contains(blockType);

  Widget _buildBlockControls(
    String blockType,
    Map<String, dynamic> data,
    String blockId,
  ) =>
      switch (blockType) {
        'carousel' => _CarouselBlockControls(
            data: data,
            blockId: blockId,
            provider: editProvider,
          ),
        'canvas' =>
          _CanvasBlockControls(blockId: blockId, provider: editProvider),
        'products' => _ProductsBlockControls(
            data: data,
            blockId: blockId,
            provider: editProvider,
          ),
        'gallery' => _GalleryBlockControls(
            data: data,
            blockId: blockId,
            provider: editProvider,
          ),
        _ => _GenericBlockControls(
            data: data,
            blockId: blockId,
            provider: editProvider,
            blockType: _tryParseWebsiteBlockType(blockType),
            rawBlockType: blockType,
          ),
      };
}

class _BlockResponsiveVisibilityControl extends StatelessWidget {
  const _BlockResponsiveVisibilityControl({
    required this.data,
    required this.blockId,
    required this.provider,
  });

  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;

  @visibleForTesting
  static const Key migrationDialogKey =
      Key('website-visibility-migration-dialog');

  Future<void> _toggle(
    BuildContext context, {
    required String breakpoint,
    required bool nextValue,
  }) async {
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (viewport == null) return;
    final target = WebsiteInlineManipulationTarget(
      blockId: blockId,
      owner: const WebsiteInlineBlockOwner(),
      viewport: viewport,
      properties: <WebsiteInlineManipulationProperty>[
        WebsiteInlineManipulationProperty(
          canonicalKey: 'visibility',
          policy: WebsiteResponsivePropertyPolicy.sharedOnly,
        ),
      ],
      requiresSelection: true,
    );
    final lease = provider.captureInlineMutationLease(target);
    if (lease == null) return;
    final sourceData = _blockDataOf(lease.sourceBlock);
    final rawVisibility = sourceData['visibility'];
    final generation = websiteVisibilityGeneration(rawVisibility);
    final needsConfirmation =
        generation == WebsiteVisibilityBreakpointGeneration.legacy &&
            !canMigrateWebsiteVisibilityWithoutBehaviorChange(rawVisibility);

    WebsiteInlineMutationResult commit(
      WebsiteEditModeProvider owner, {
      required bool confirmLegacyMigration,
    }) {
      return owner.commitInlineMutation(
        lease,
        <String, Object?>{
          'visibility': updatedWebsiteBlockVisibility(
            rawVisibility,
            breakpoint: breakpoint,
            isVisible: nextValue,
            useCanonicalBreakpoints:
                generation == WebsiteVisibilityBreakpointGeneration.canonical ||
                    !needsConfirmation ||
                    confirmLegacyMigration,
          ),
        },
      );
    }

    if (!needsConfirmation) {
      commit(provider, confirmLegacyMigration: false);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: migrationDialogKey,
        title: const Text('Actualizar puntos de quiebre'),
        content: const Text(
          'Este bloque usa los tamaños anteriores (640 y 1024 px). '
          'Al editar su visibilidad se actualizará al sistema actual '
          '(600 y 900 px), por lo que también puede cambiar lo que se ve '
          'entre 600–639 px y 900–1023 px.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Actualizar y continuar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    WebsiteEditModeProvider liveProvider;
    try {
      liveProvider = context.read<WebsiteEditModeProvider>();
    } catch (_) {
      return;
    }
    commit(liveProvider, confirmLegacyMigration: true);
  }

  Map<String, bool> get _visibility {
    final result = <String, bool>{
      'desktop': true,
      'tablet': true,
      'mobile': true,
    };
    final raw = data['visibility'];
    if (raw is Map) {
      for (final key in result.keys) {
        final value = raw[key];
        if (value is bool) result[key] = value;
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final visibility = _visibility;
    const options = <(String, String, IconData)>[
      ('desktop', 'Escritorio', Icons.desktop_windows_outlined),
      ('tablet', 'Tablet', Icons.tablet_mac_outlined),
      ('mobile', 'Móvil', Icons.phone_iphone_outlined),
    ];
    final colors = Theme.of(context).colorScheme;
    return _PanelGroup(
      title: 'Dónde se muestra',
      last: true,
      children: [
        Row(
          children: [
            for (final (key, label, icon) in options) ...[
              if (key != options.first.$1) const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: visibility[key]!,
                  label: '$label: ${visibility[key]! ? 'visible' : 'oculto'}',
                  excludeSemantics: true,
                  child: Material(
                    color: visibility[key]!
                        ? _PanelLook.field(context)
                        : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(_PanelLook.radius),
                      side: BorderSide(
                        color: visibility[key]!
                            ? Colors.transparent
                            : colors.onSurface.withValues(alpha: .14),
                      ),
                    ),
                    child: InkWell(
                      onTap: () => _toggle(
                        context,
                        breakpoint: key,
                        nextValue: !visibility[key]!,
                      ),
                      borderRadius: BorderRadius.circular(_PanelLook.radius),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              visibility[key]!
                                  ? icon
                                  : Icons.visibility_off_outlined,
                              size: 17,
                              color: visibility[key]!
                                  ? websiteEditorAccent(context)
                                  : colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 11,
                                color: visibility[key]!
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// The height of a block that fills one: a slide show's, a banner's. Its
/// bottom edge writes the same value in the page.
class _BlockHeightControl extends StatelessWidget {
  const _BlockHeightControl({
    required this.blockId,
    required this.blockType,
    required this.provider,
  });

  final String blockId;
  final String blockType;
  final WebsiteEditModeProvider provider;

  @override
  Widget build(BuildContext context) {
    final binding = WebsiteResponsiveScalarBinding<num>.forField(
      provider: provider,
      blockId: blockId,
      field: WebsiteBlockMetaFields.blockHeight,
      owner: const WebsiteResponsiveRootField(),
      decode: WebsiteResponsiveScalarBinding.decodeNumber,
      hostClass: WebsiteEditorChromeScope.maybeOf(context)?.hostClass ??
          WebsiteAuthoringHostClass.desktop,
      viewport: WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: provider.previewViewport,
      ),
    );
    final own = binding.value?.toDouble();
    return _PanelSlider.bound(
      binding,
      key: const ValueKey<String>('website-block-height-slider'),
      asyncBinding: WebsiteAsyncFieldBinding.pageBlock(
        provider: provider,
        target: WebsiteAsyncFieldTarget.block(
          blockId: blockId,
          scopeKey: 'root.${WebsiteBlockMetaFields.blockHeight.key}',
        ),
      ),
      value: own ??
          BlockHeightPreset.medium.getHeight(blockType) ??
          _automaticHeight,
      min: 100,
      max: 1600,
      step: 10,
      set: own != null,
      unset: 'Automático',
      reset: () => binding.write(null),
      resetKey: const ValueKey<String>('website-height-reset'),
      onCommit: (value) => binding.write(value.round()),
    );
  }

  /// Where the thumb rests while the block has no height of its own.
  static const double _automaticHeight = 520;
}

/// «Tamaño del contenido»: how many times its design size a block draws its
/// logos, tiles or photos (`WebsiteBlockContentScale`). The block's bottom
/// edge writes the same value in the page.
class _BlockScaleControl extends StatelessWidget {
  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteBlockType blockType;
  final WebsiteEditModeProvider provider;

  const _BlockScaleControl({
    required this.data,
    required this.blockId,
    required this.blockType,
    required this.provider,
  });

  @override
  Widget build(BuildContext context) {
    final binding = WebsiteResponsiveScalarBinding<num>.forField(
      provider: provider,
      blockId: blockId,
      field: WebsiteBlockMetaFields.contentScale,
      owner: const WebsiteResponsiveRootField(),
      decode: WebsiteResponsiveScalarBinding.decodeNumber,
      fallback: WebsiteBlockContentScale.standard,
      hostClass: WebsiteEditorChromeScope.maybeOf(context)?.hostClass ??
          WebsiteAuthoringHostClass.desktop,
      viewport: WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: provider.previewViewport,
      ),
    );
    final asyncBinding = WebsiteAsyncFieldBinding.pageBlock(
      provider: provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: blockId,
        scopeKey: 'root.${WebsiteBlockMetaFields.contentScale.key}',
      ),
    );
    final range = WebsiteBlockContentScale.rangeFor(blockType, data);
    final percent = ((binding.value ?? WebsiteBlockContentScale.standard)
                .toDouble()
                .clamp(range.min, range.max) *
            100)
        .roundToDouble();
    final min = (range.min * 100).roundToDouble();
    final max = (range.max * 100).roundToDouble();
    return _PanelSlider.bound(
      binding,
      key: const ValueKey<String>('website-block-scale-slider'),
      asyncBinding: asyncBinding,
      value: percent,
      min: min,
      max: max,
      step: 5,
      unit: '%',
      set: percent != 100,
      reset: () => binding.write(null),
      resetKey: const ValueKey<String>('website-block-scale-reset'),
      onCommit: (value) => binding.write(value.round() / 100),
    );
  }
}

/// «Espacio después del bloque»: the gap to the next one, the theme's until
/// the block has its own.
class _BlockSpacingControl extends StatefulWidget {
  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;

  const _BlockSpacingControl({
    required this.data,
    required this.blockId,
    required this.provider,
  });

  @override
  State<_BlockSpacingControl> createState() => _BlockSpacingControlState();
}

class _BlockSpacingControlState extends State<_BlockSpacingControl> {
  double get _sectionSpacing {
    final sectionSpacing = WebsitePageComposition.resolveSectionSpacing(
      widget.provider.getEffectiveThemeSetting(
        'theme_section_spacing',
        WebsitePageComposition.defaultSectionSpacing.toString(),
      ),
    );
    return sectionSpacing;
  }

  WebsiteResponsiveScalarBinding<num> _binding(BuildContext context) {
    return WebsiteResponsiveScalarBinding<num>.forField(
      provider: widget.provider,
      blockId: widget.blockId,
      field: WebsiteBlockMetaFields.spacingAfter,
      owner: const WebsiteResponsiveRootField(),
      decode: WebsiteResponsiveScalarBinding.decodeNumber,
      fallback: _sectionSpacing,
      hostClass: WebsiteEditorChromeScope.maybeOf(context)?.hostClass ??
          WebsiteAuthoringHostClass.desktop,
      viewport: WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: widget.provider.previewViewport,
      ),
    );
  }

  void _setSpacing(
    WebsiteResponsiveScalarBinding<num> binding,
    double spacing,
  ) {
    binding.write(spacing);
  }

  @override
  Widget build(BuildContext context) {
    final binding = _binding(context);
    final asyncBinding = WebsiteAsyncFieldBinding.pageBlock(
      provider: widget.provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: widget.blockId,
        scopeKey: 'root.${WebsiteBlockMetaFields.spacingAfter.key}',
      ),
    );
    final currentSpacing = WebsitePageComposition.resolveSpacingAfter(
      binding.value,
      sectionSpacing: _sectionSpacing,
    );
    return _PanelSlider.bound(
      binding,
      key: const ValueKey<String>('website-block-spacing-slider'),
      asyncBinding: asyncBinding,
      value: currentSpacing,
      min: 0,
      max: 200,
      step: 4,
      set: currentSpacing != _sectionSpacing,
      reset: () => binding.write(null),
      resetKey: const ValueKey<String>('website-block-spacing-reset'),
      onCommit: (value) => _setSpacing(binding, value.roundToDouble()),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  final Key targetKey;
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool isDestructive;

  /// The icon's color when it says something about the block (the clock of
  /// a block with dates); the panel's quiet ink otherwise.
  final Color? color;

  const _QuickActionButton({
    required this.targetKey,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isDestructive = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: WebsiteEditorControlTarget(
        targetKey: targetKey,
        semanticLabel: tooltip,
        minimumWidth: true,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            icon,
            color: isDestructive
                ? Theme.of(context).colorScheme.error
                : color ?? Theme.of(context).colorScheme.onSurfaceVariant,
            size: 18,
          ),
        ),
      ),
    );
  }
}
