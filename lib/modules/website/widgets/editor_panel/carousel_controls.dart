part of '../website_editor_panel.dart';

/// Carousel block controls with slides management
class _CarouselBlockControls extends StatefulWidget {
  final Map<String, dynamic> data;
  final String blockId;
  final WebsiteEditModeProvider provider;

  const _CarouselBlockControls({
    required this.data,
    required this.blockId,
    required this.provider,
  });

  @override
  State<_CarouselBlockControls> createState() => _CarouselBlockControlsState();
}

class _CarouselBlockControlsState extends State<_CarouselBlockControls> {
  int _selectedSlideIndex = 0;
  WebsiteEditModeProvider get editProvider => widget.provider;

  void _selectSlide(int index, {bool rebuild = true}) {
    // Against the LIVE document, not this widget's snapshot: a selection that
    // follows an add/duplicate/reorder runs in the same frame as the write, so
    // `widget.data` still holds the previous list and clamping against it
    // would land the selection on the wrong slide.
    final count = _liveSlideCount();
    if (count <= 0) return;
    final normalized = index.clamp(0, count - 1).toInt();
    if (rebuild && mounted) {
      setState(() => _selectedSlideIndex = normalized);
    } else {
      _selectedSlideIndex = normalized;
    }
    widget.provider.selectCarouselSlide(widget.blockId, normalized, count);
  }

  /// How many slides the document has RIGHT NOW.
  int _liveSlideCount() {
    final raw = widget.provider.getBlockData(widget.blockId)['slides'];
    if (raw is List) return raw.length;
    return _slides.length;
  }

  List<Map<String, dynamic>> get _slides {
    final rawSlides = widget.data['slides'];
    if (rawSlides is List) {
      return rawSlides.map((s) => Map<String, dynamic>.from(s as Map)).toList();
    }
    return [];
  }

  WebsiteRepeaterCollectionTarget get _slidesTarget =>
      WebsiteRepeaterCollectionTarget(
        blockId: widget.blockId,
        collectionKeys: const <String>['slides'],
        minItems: _slidesSchema.minItems,
        maxItems: _slidesSchema.maxItems,
      );

  WebsiteRepeaterItemRef _slideRef(
    Map<String, dynamic> slide,
    int index,
  ) =>
      _slidesTarget.itemRef(slide, index);

  _RepeaterCommandCallback _slidesCommandBinding({
    bool recaptureAccepted = false,
  }) {
    final target = _slidesTarget;
    var lease = widget.provider.captureRepeaterMutationLease(target);
    return (command) {
      final currentLease = lease;
      if (currentLease == null) {
        return const WebsiteRepeaterMutationOutcome.rejected();
      }
      lease = null;
      final outcome =
          widget.provider.commitRepeaterMutation(currentLease, command);
      if (recaptureAccepted && outcome.result.accepted) {
        lease = widget.provider.captureRepeaterMutationLease(target);
      }
      return outcome;
    };
  }

  WebsiteRepeaterMutationResult Function(Map<String, dynamic>)
      _slidePatchBinding(
    Map<String, dynamic> slide,
    int index,
  ) {
    final itemRef = _slideRef(slide, index);
    final commit = _slidesCommandBinding(recaptureAccepted: true);
    return (updates) => commit(
          WebsiteRepeaterPatchItem(target: itemRef, updates: updates),
        ).result;
  }

  WebsiteInlineManipulationProperty _sharedRootProperty(
    String key, {
    Iterable<String> companionKeys = const <String>[],
  }) {
    return WebsiteInlineManipulationProperty(
      canonicalKey: key,
      policy: WebsiteResponsivePropertyPolicy.sharedOnly,
      sharedCompanionKeys: companionKeys,
    );
  }

  WebsiteInlineManipulationLease? _captureSharedRootLease(
    BuildContext context,
    Iterable<WebsiteInlineManipulationProperty> properties,
  ) {
    final target = WebsiteInlineManipulationTarget(
      blockId: widget.blockId,
      owner: const WebsiteInlineBlockOwner(),
      viewport: WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: widget.provider.previewViewport,
      ),
      properties: properties,
      requiresSelection: true,
    );
    return widget.provider.captureInlineMutationLease(target);
  }

  WebsiteInlineMutationResult Function(Map<String, Object?>) _sharedRootBinding(
    BuildContext context,
    Iterable<WebsiteInlineManipulationProperty> properties,
  ) {
    final frozenProperties = List<WebsiteInlineManipulationProperty>.of(
      properties,
      growable: false,
    );
    var lease = _captureSharedRootLease(context, frozenProperties);
    return (values) {
      final currentLease = lease;
      if (currentLease == null) return WebsiteInlineMutationResult.rejected;
      // Root toggles/dropdowns are discrete commands. A second callback from
      // the same rendered control must fail until the provider rebuilds it.
      lease = null;
      return widget.provider.commitInlineMutation(currentLease, values);
    };
  }

  /// "Diseño avanzado por capas".
  ///
  /// Turning it on for the first time is a document INITIALISATION, and it
  /// belongs to the provider: one atomic command, one history entry, one
  /// identity per semantic element with its phone geometry recorded as a typed
  /// `responsive.mobile` override. This surface no longer injects an `elements`
  /// list of its own, and it can no longer generate the `_desktop`/`_mobile`
  /// twins — with their contradictory `hideOnMobile`/`showOnMobile` flags —
  /// that the canonical model replaced.
  ///
  /// On an already composed slide the toggle is just a property of the Canvas
  /// document, so it goes through the same Canvas command as every other one.
  void _setCompositionEnabled(
    Map<String, dynamic> slide,
    int slideIndex,
    bool enabled,
  ) {
    final existing = slide['elements'];
    final composed = slide['useComposition'] == true ||
        (existing is List && existing.isNotEmpty);

    if (composed) {
      widget.provider.setCanvasRootProperties(
        widget.blockId,
        <String, Object?>{'useComposition': enabled},
        slideIndex: slideIndex,
        scope: WebsiteWriteScope.shared,
        viewport: widget.provider.previewViewport,
      );
      return;
    }
    if (!enabled) return;

    widget.provider.initializeCanvasComposition(
      widget.blockId,
      slideIndex: slideIndex,
    );
  }

  /// The registry's own declaration of this collection — label, item label and
  /// `minItems: 1`, which is what keeps the last slide undeletable without a
  /// rule written twice.
  WebsiteBlockFieldSchema get _slidesSchema =>
      WebsiteBlockRegistry.fieldForPath(
        WebsiteBlockType.carousel,
        'slides',
      ) ??
      const WebsiteBlockFieldSchema(
        key: 'slides',
        label: 'Slides',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Slide',
        minItems: 1,
      );

  /// What a slide's dates say on its chip and under its name (R-42):
  /// «Terminó · mar 8 dic, 23:59», «Desde lun 14 dic, 00:00» or «Hasta jue
  /// 24 dic, 23:59»; nothing when it has none.
  _RepeaterItemMark? _slideScheduleMark(
    BuildContext context,
    Map<String, dynamic> slide,
  ) {
    final schedule = WebsiteSchedule.of(slide);
    final now = DateTime.now();
    final label = websiteScheduleLabel(schedule, now);
    if (label == null) return null;
    return _RepeaterItemMark(
      label: label,
      icon: Icons.schedule_rounded,
      color: _scheduleTone(context, schedule),
      offSite: !schedule.showsAt(now),
    );
  }

  /// The content a new slide starts with.
  ///
  /// Adding a slide is now the shared collection operation, but the authored
  /// defaults are this family's business content and do not change by adopting
  /// that owner.
  Map<String, dynamic> _newSlideSeed() => <String, dynamic>{
        'title': 'Nuevo Slide',
        'subtitle': 'Descripción del slide',
        'imageUrl': '',
        'ctaText': 'Ver más',
        'ctaLink': '/productos',
        'showOverlay': true,
        'overlayOpacity': 0.55,
      };

  /// Build slide fields inline (same pattern as VideoBanner)
  Widget _buildSlideFields(Map<String, dynamic> slide, int slideIndex) {
    final writeSlide = _slidePatchBinding(slide, slideIndex);
    // Both overlay properties resolve through the canonical binding, so the
    // inspector shows — and gates on — the value the renderer will use for the
    // previewed viewport, not the shared one.
    final overlayToggle = _slideScalarBinding<bool>(
      slide: slide,
      slideIndex: slideIndex,
      fieldPath: 'slides.showOverlay',
      decode: WebsiteResponsiveScalarBinding.decodeBoolean,
    );
    final overlayOpacityBinding = _slideScalarBinding<num>(
      slide: slide,
      slideIndex: slideIndex,
      fieldPath: 'slides.overlayOpacity',
      decode: WebsiteResponsiveScalarBinding.decodeNumber,
    );
    final showOverlay = overlayToggle?.value ?? true;
    final hasVideoFile = (slide['videoFileUrl']?.toString() ?? '').isNotEmpty;
    final titleFormatting = TextFormatting.fromJson(
      slide['titleFormatting'] is Map
          ? Map<String, dynamic>.from(slide['titleFormatting'] as Map)
          : null,
    );
    final subtitleFormatting = TextFormatting.fromJson(
      slide['subtitleFormatting'] is Map
          ? Map<String, dynamic>.from(slide['subtitleFormatting'] as Map)
          : null,
    );
    final titleFormattingBinding = _slideAsyncBinding(
      slide,
      slideIndex,
      'titleFormatting',
    );
    final subtitleFormattingBinding = _slideAsyncBinding(
      slide,
      slideIndex,
      'subtitleFormatting',
    );
    // Whether this slide is a Canvas at all — the same condition the Canvas
    // commands validate. The layers themselves are read by the inspector from
    // the document, never copied out into this widget.
    final slideLayers = slide['elements'];
    final usesComposition = slide['useComposition'] == true ||
        (slideLayers is List && slideLayers.isNotEmpty);
    Object? workingActions = slide['actions'];

    final schedule = WebsiteSchedule.of(slide);
    final slideIdentity = slide['id'] ?? slideIndex;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // R-42: until when this slide is on the site. Open when it has
        // dates, so what decides whether it shows today is in sight.
        _CollapsibleSection(
          key: ValueKey('website-slide-schedule-section-$slideIdentity'),
          title: 'Cuándo se muestra',
          icon: Icons.schedule_rounded,
          initiallyExpanded: !schedule.isEmpty,
          children: [
            _ScheduleControl(
              key: ValueKey('website-slide-schedule-$slideIdentity'),
              keyPrefix: 'website-slide-schedule',
              schedule: schedule,
              onChanged: (next) =>
                  writeSlide(<String, dynamic>{websiteScheduleKey: next.toJson()}),
            ),
          ],
        ),
        _CollapsibleSection(
          title: 'Contenido del slide',
          icon: Icons.edit_note_rounded,
          initiallyExpanded: true,
          children: [
            _EditorToggle(
              label: 'Diseño avanzado por capas',
              value: usesComposition,
              onChanged: (value) =>
                  _setCompositionEnabled(slide, slideIndex, value),
            ),
            const SizedBox(height: 8),
            Text(
              usesComposition
                  ? 'Cada texto, imagen, forma y botón es una capa editable. Arrástrala directamente sobre el slide.'
                  : 'Actívalo para crear campañas con composición libre sin perder los controles del editor.',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
            const SizedBox(height: 16),
            if (usesComposition) ...[
              // The Canvas inspector owns its own document: it addresses this
              // exact slide and writes through the Canvas commands, so nothing
              // here rebuilds `elements` or `slides` on its behalf.
              _CanvasBlockControls(
                blockId: widget.blockId,
                provider: widget.provider,
                slideIndex: slideIndex,
                elementsOnly: true,
              ),
              _buildNestedLayers(widget.provider.blocks),
              const SizedBox(height: 20),
            ] else ...[
              _EditorTextField(
                label: 'Título',
                value: slide['title']?.toString() ?? '',
                asyncBinding: _slideAsyncBinding(
                  slide,
                  slideIndex,
                  'title',
                ),
                onChanged: (value) =>
                    writeSlide(<String, dynamic>{'title': value}),
              ),
              const SizedBox(height: 8),
              TextFormattingToolbar(
                currentFormatting: titleFormatting,
                preset: TextToolbarPreset.basic,
                showAdvancedOptions: false,
                transactionIdentity: titleFormattingBinding.identity,
                asyncBinding: titleFormattingBinding,
                onFormattingChanged: (value) => writeSlide(
                  <String, dynamic>{'titleFormatting': value.toJson()},
                ),
              ),
              const SizedBox(height: 12),
              _EditorTextField(
                label: 'Subtítulo',
                value: slide['subtitle']?.toString() ?? '',
                asyncBinding: _slideAsyncBinding(
                  slide,
                  slideIndex,
                  'subtitle',
                ),
                onChanged: (value) =>
                    writeSlide(<String, dynamic>{'subtitle': value}),
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              TextFormattingToolbar(
                currentFormatting: subtitleFormatting,
                preset: TextToolbarPreset.basic,
                showAdvancedOptions: false,
                transactionIdentity: subtitleFormattingBinding.identity,
                asyncBinding: subtitleFormattingBinding,
                onFormattingChanged: (value) => writeSlide(
                  <String, dynamic>{'subtitleFormatting': value.toJson()},
                ),
              ),
              const SizedBox(height: 12),
              WebsiteActionEditor(
                showVariant: true,
                showSize: true,
                asyncBinding: _slideAsyncBinding(
                  slide,
                  slideIndex,
                  'action',
                ),
                value: WebsiteActionValue.resolvePrimary(
                      slide,
                      labelKeys: const ['ctaText', 'buttonText'],
                      hrefKeys: const ['ctaLink', 'buttonLink'],
                      defaultLabel: 'Ver más',
                      defaultHref: '/productos',
                      defaultVariant: WebsiteActionVariant.outline,
                    ) ??
                    const WebsiteActionValue(
                      label: 'Ver más',
                      href: '/productos',
                      variant: WebsiteActionVariant.outline,
                    ),
                onChanged: (action) {
                  final updates = <String, dynamic>{
                    'ctaText': action.label,
                    'buttonText': action.label,
                    'ctaLink': action.href,
                    'buttonLink': action.href,
                    'actionVariant': action.variant.storageValue,
                    'actionSize': action.size?.storageValue,
                    'actions': WebsiteActionValue.mergePrimary(
                      workingActions,
                      action,
                    ),
                  };
                  final result = writeSlide(updates);
                  if (result.accepted) {
                    workingActions = updates['actions'];
                  }
                  return result;
                },
              ),
              const SizedBox(height: 4),
            ],
          ],
        ),
        _CollapsibleSection(
          title: 'Imagen y encuadre',
          icon: Icons.image_outlined,
          initiallyExpanded: !usesComposition,
          children: [
            // Same owner as the generic schema path: one media row, one focal
            // editor on demand, for the viewport being previewed. The separate
            // "Foco móvil" editor is gone, and with it the divergent rule that
            // made the inspector disagree with the renderer.
            _buildSlideMedia(slide, slideIndex),
            const SizedBox(height: 12),
            _EditorTextField(
              label: 'Texto alternativo',
              value: slide['altText']?.toString() ?? '',
              asyncBinding: _slideAsyncBinding(
                slide,
                slideIndex,
                'altText',
              ),
              onChanged: (value) =>
                  writeSlide(<String, dynamic>{'altText': value}),
            ),
          ],
        ),
        _CollapsibleSection(
          title: 'Video de fondo',
          icon: Icons.play_circle_outline_rounded,
          initiallyExpanded:
              hasVideoFile || (slide['videoUrl']?.toString() ?? '').isNotEmpty,
          children: [
            const Text(
              'Si se configura un video, se usará en vez de la imagen',
              style: TextStyle(color: Colors.white38, fontSize: 11),
            ),
            const SizedBox(height: 12),

            // Upload/file selection is the primary workflow.
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _uploadSlideVideoFile(slide, slideIndex),
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Subir archivo de video'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: websiteEditorAccent(context),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),

            // Show current video file if exists
            if (hasVideoFile) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                  border:
                      Border.all(color: Colors.green.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle,
                        color: Colors.green, size: 16),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Archivo de video cargado',
                        style: TextStyle(color: Colors.green, fontSize: 12),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close,
                          size: 16, color: Colors.green),
                      onPressed: () => writeSlide(
                        <String, dynamic>{'videoFileUrl': ''},
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            _CollapsibleSection(
              title: 'YouTube / enlace avanzado',
              icon: Icons.link_rounded,
              initiallyExpanded:
                  (slide['videoUrl']?.toString() ?? '').isNotEmpty,
              children: [
                _EditorTextField(
                  label: 'URL de YouTube',
                  value: slide['videoUrl']?.toString() ?? '',
                  asyncBinding: _slideAsyncBinding(
                    slide,
                    slideIndex,
                    'videoUrl',
                  ),
                  onChanged: (value) => writeSlide(<String, dynamic>{
                    'videoUrl': value,
                    if (value.isNotEmpty) 'videoFileUrl': '',
                  }),
                  hint: 'https://youtube.com/watch?v=...',
                ),
              ],
            ),
          ],
        ),
        _CollapsibleSection(
          title: 'Capa oscura',
          icon: Icons.gradient_outlined,
          initiallyExpanded: false,
          children: [
            // Same protocol as the generic inspector: the slide's overlay is a
            // presentation property of THIS item, so it resolves and writes
            // through the canonical repeater binding instead of `_updateSlide`,
            // which always wrote the shared value.
            _mountSlideField<bool>(
              overlayToggle,
              (binding) => _EditorToggle(
                label: '',
                value: binding.value ?? true,
                onChanged: binding.write,
              ),
            ),
            if (showOverlay) ...[
              const SizedBox(height: 12),
              _mountSlideField<num>(
                overlayOpacityBinding,
                (binding) {
                  final value =
                      (binding.value?.toDouble() ?? 0.55).clamp(0.0, 1.0);
                  final asyncBinding = _slideAsyncBinding(
                    slide,
                    slideIndex,
                    'overlayOpacity',
                  );
                  return _EditorSlider(
                    label: '',
                    value: value,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    valueLabel: value.toStringAsFixed(2),
                    transactionIdentity: asyncBinding.identity,
                    asyncBinding: asyncBinding,
                    onCommit: binding.write,
                  );
                },
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildNestedLayers(List<Map<String, dynamic>> blocks) {
    final selectedId = editProvider.selectedBlockId;
    if (selectedId == null) return const SizedBox.shrink();
    final block = blocks.cast<Map<String, dynamic>?>().firstWhere(
          (candidate) => candidate?['id']?.toString() == selectedId,
          orElse: () => null,
        );
    if (block == null) return const SizedBox.shrink();
    final type = (block['block_type'] ?? block['type'] ?? '').toString();
    final data = Map<String, dynamic>.from(
      block['block_data'] as Map? ?? const <String, dynamic>{},
    );
    int? slideIndex;
    if (type == WebsiteBlockType.carousel.name) {
      final slides = List<dynamic>.from(data['slides'] as List? ?? const []);
      if (slides.isEmpty) return const SizedBox.shrink();
      slideIndex = editProvider.carouselSlideSelection(
        selectedId,
        slides.length,
      );
      final slide = Map<String, dynamic>.from(slides[slideIndex] as Map? ?? {});
      if (slide['useComposition'] != true) return const SizedBox.shrink();
    } else if (type != WebsiteBlockType.canvas.name) {
      return const SizedBox.shrink();
    }

    // The list is the PROJECTED one: the rows show what the previewed viewport
    // resolves, in the z-order that viewport really draws.
    final document = editProvider.canvasDocument(
      selectedId,
      slideIndex: slideIndex,
    );
    if (document == null) return const SizedBox.shrink();
    final legacy = WebsiteCanvasLegacyInventory.of(document);
    final layers = WebsiteCanvasResponsiveDocument.projectLayers(
      data: document,
      viewport: editProvider.previewViewport,
    );
    if (layers.isEmpty) return const SizedBox.shrink();
    final selectedElementId = editProvider.canvasElementSelection(
      selectedId,
      slideIndex: slideIndex,
    );

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF242424),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: .08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
            child: Text(
              slideIndex == null
                  ? 'CAPAS DEL CANVAS'
                  : 'CAPAS · SLIDE ${slideIndex + 1}',
              style: const TextStyle(
                color: Colors.white38,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: .8,
              ),
            ),
          ),
          for (var index = layers.length - 1; index >= 0; index--)
            _buildNestedLayerRow(
              blockId: selectedId,
              slideIndex: slideIndex,
              legacy: legacy,
              layer: layers[index],
              selected: layers[index].id == selectedElementId,
            ),
        ],
      ),
    );
  }

  Widget _buildNestedLayerRow({
    required String blockId,
    required int? slideIndex,
    required WebsiteCanvasLegacyInventory legacy,
    required WebsiteCanvasLayerProjection layer,
    required bool selected,
  }) {
    final id = layer.id;
    final element = layer.data;
    final elementType = element['type']?.toString() ?? 'element';
    final locked = element['locked'] == true;
    // Visibility is the typed property, resolved for the previewed viewport.
    // The old `hidden` flag was written by this row and read by nothing.
    final hidden = !layer.visible;
    final label = (element['name'] ??
            element['text'] ??
            element['label'] ??
            element['title'] ??
            _canvasElementLabel(elementType))
        .toString();

    WebsiteCanvasFieldBinding<bool>? toggle(String propertyKey, String label) {
      return WebsiteCanvasFieldBinding.resolve<bool>(
        provider: editProvider,
        blockId: blockId,
        slideIndex: slideIndex,
        layerId: id,
        propertyKey: propertyKey,
        label: label,
        decode: WebsiteResponsiveScalarBinding.decodeBoolean,
        type: WebsiteBlockFieldType.toggle,
        legacyInventory: legacy,
      );
    }

    final visibility = toggle(
      WebsiteCanvasResponsivePolicy.visibleKey,
      'Mostrar esta capa',
    );
    final lock = toggle('locked', 'Bloquear ajustes directos');
    // A value that still reaches this layer through a legacy twin or alias is
    // readable, not writable: which branch the write belongs in is exactly the
    // ambiguity the deliberate migration resolves.
    final visibilityBlocked = visibility == null ||
        visibility.state.status == WebsiteResponsiveFieldStatus.unavailable;
    final lockBlocked = lock == null ||
        lock.state.status == WebsiteResponsiveFieldStatus.unavailable;

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: selected
            ? websiteEditorAccent(context).withValues(alpha: .14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
      ),
      child: InkWell(
        onTap: () => editProvider.selectCanvasElement(
          blockId,
          id,
          slideIndex: slideIndex,
        ),
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Row(
            children: [
              Icon(_canvasElementIcon(elementType),
                  size: 15,
                  color:
                      selected ? websiteEditorAccent(context) : Colors.white54),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: hidden ? Colors.white30 : Colors.white70,
                    fontSize: 11,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: visibilityBlocked
                    ? 'Esta capa viene de una configuración anterior. '
                        'Revísala en la migración antes de cambiarla.'
                    : hidden
                        ? 'Mostrar capa'
                        : 'Ocultar capa',
                onPressed:
                    visibilityBlocked ? null : () => visibility.write(hidden),
                icon: Icon(hidden ? Icons.visibility_off : Icons.visibility,
                    size: 15,
                    color: visibilityBlocked ? Colors.white24 : Colors.white38),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: lockBlocked
                    ? 'Esta capa viene de una configuración anterior. '
                        'Revísala en la migración antes de cambiarla.'
                    : locked
                        ? 'Desbloquear capa'
                        : 'Bloquear capa',
                onPressed: lockBlocked ? null : () => lock.write(!locked),
                icon: Icon(locked ? Icons.lock : Icons.lock_open,
                    size: 15,
                    color: lockBlocked ? Colors.white24 : Colors.white38),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _canvasElementIcon(String type) => switch (type) {
        'text' => Icons.text_fields_rounded,
        'button' => Icons.smart_button_rounded,
        'image' => Icons.image_outlined,
        'shape' => Icons.rectangle_outlined,
        'product' => Icons.inventory_2_outlined,
        'productsGallery' => Icons.grid_view_rounded,
        _ => Icons.layers_outlined,
      };

  static String _canvasElementLabel(String type) => switch (type) {
        'text' => 'Texto',
        'button' => 'Botón',
        'image' => 'Imagen',
        'shape' => 'Forma',
        'product' => 'Producto',
        'productsGallery' => 'Galería de productos',
        _ => 'Elemento',
      };

  Future<void> _uploadSlideVideoFile(
    Map<String, dynamic> slide,
    int slideIndex,
  ) async {
    // Capture before the file picker or network yields. Completion belongs to
    // this exact slide/page/selection epoch and can never consult the later
    // ambient `_selectedSlideIndex`.
    final target = _slidesTarget;
    final lease = widget.provider.captureRepeaterMutationLease(target);
    final slideRef = _slideRef(slide, slideIndex);
    if (lease == null) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: false,
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      if (file.bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Error: No se pudo leer el archivo')),
          );
        }
        return;
      }

      // Get tenant ID
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) throw Exception('Usuario no autenticado');

      final profileResponse = await Supabase.instance.client
          .from('user_profiles')
          .select('tenant_id')
          .eq('user_id', user.id)
          .single();

      final tenantId = profileResponse['tenant_id'] as String;

      // Upload to Supabase Storage
      final fileName =
          'video_${DateTime.now().millisecondsSinceEpoch}_${file.name}';
      final storagePath = '$tenantId/videos/$fileName';

      await Supabase.instance.client.storage
          .from('website-assets')
          .uploadBinary(storagePath, file.bytes!,
              fileOptions: FileOptions(
                contentType: file.extension == 'mp4'
                    ? 'video/mp4'
                    : 'video/${file.extension ?? 'mp4'}',
              ));

      // Get public URL
      final publicUrl = Supabase.instance.client.storage
          .from('website-assets')
          .getPublicUrl(storagePath);

      if (!mounted) return;
      final outcome = widget.provider.commitRepeaterMutation(
        lease,
        WebsiteRepeaterPatchItem(
          target: slideRef,
          updates: <String, dynamic>{
            'videoFileUrl': publicUrl,
            // The two mutually exclusive sources are one history operation.
            'videoUrl': '',
          },
        ),
      );
      if (!outcome.result.accepted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'El slide cambió mientras se subía el video. Vuelve a intentarlo.',
              ),
            ),
          );
        }
        return;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Video subido correctamente'),
              backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      debugPrint('[CarouselSlide] Error uploading video: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error al subir video: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  /// The active slide's image and framing, through the shared binding.
  ///
  /// The slide is addressed by its stable `id` when it has one, with the index
  /// as the positional fallback, so a reorder cannot land a write on the wrong
  /// slide. Everything else about the slide — Canvas, video, CTA, add/remove
  /// and reorder — is untouched.
  /// The selected slide as a responsive owner.
  ///
  /// Identity is used when the slide already has one; otherwise the explicit
  /// index addresses it. Nothing is invented and no document is migrated.
  WebsiteResponsiveRepeaterField _slideOwner(
    Map<String, dynamic> slide,
    int slideIndex,
  ) {
    return WebsiteResponsiveRepeaterField.forItem(
      collectionKeys: const <String>['slides'],
      itemIndex: slideIndex,
      item: slide,
    );
  }

  String _slideScopeKey(
    Map<String, dynamic> slide,
    int slideIndex,
    String propertyKey,
  ) {
    final owner = _slideOwner(slide, slideIndex);
    return jsonEncode(<String, Object?>{
      'surface': 'carousel',
      'viewport': _effectiveViewport.name,
      'owner': 'repeater',
      'collections': owner.collectionKeys,
      'index': owner.itemIndex,
      'identityKey': owner.identityKey,
      'identityValue': owner.identityValue,
      'property': propertyKey,
    });
  }

  WebsiteAsyncFieldBinding _slideAsyncBinding(
    Map<String, dynamic> slide,
    int slideIndex,
    String propertyKey,
  ) {
    return WebsiteAsyncFieldBinding.pageBlock(
      provider: widget.provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: widget.blockId,
        scopeKey: _slideScopeKey(slide, slideIndex, propertyKey),
      ),
    );
  }

  /// The owner of a text field that writes one property of the carousel
  /// itself: its typing is one edit of this block and one step to undo.
  WebsiteAsyncFieldBinding _rootAsyncBinding(String propertyKey) {
    return WebsiteAsyncFieldBinding.pageBlock(
      provider: widget.provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: widget.blockId,
        scopeKey: jsonEncode(<String, Object?>{
          'surface': 'carousel',
          'viewport': _effectiveViewport.name,
          'owner': 'block',
          'property': propertyKey,
        }),
      ),
    );
  }

  WebsiteAuthoringHostClass get _hostClass =>
      WebsiteEditorChromeScope.maybeOf(context)?.hostClass ??
      WebsiteAuthoringHostClass.desktop;

  WebsiteViewport get _effectiveViewport =>
      WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: widget.provider.previewViewport,
      );

  /// Binds one non-media slide property through the canonical scalar owner.
  ///
  /// Null only when the registry has no such field, which would be a schema
  /// bug rather than a state to render.
  WebsiteResponsiveScalarBinding<T>? _slideScalarBinding<T>({
    required Map<String, dynamic> slide,
    required int slideIndex,
    required String fieldPath,
    required WebsiteResponsiveDecoder<T> decode,
  }) {
    final field = WebsiteBlockRegistry.fieldForPath(
      WebsiteBlockType.carousel,
      fieldPath,
    );
    if (field == null) return null;

    return WebsiteResponsiveScalarBinding<T>.forField(
      provider: widget.provider,
      blockId: widget.blockId,
      field: field,
      owner: _slideOwner(slide, slideIndex),
      decode: decode,
      hostClass: _hostClass,
      viewport: _effectiveViewport,
    );
  }

  /// Mounts a slide control under the canonical inheritance shell.
  ///
  /// The control carries an EMPTY label: `ResponsiveFieldShell` owns label,
  /// help, status, scope sentence and the customize/reset action, and a second
  /// label for the same field is exactly the duplication the protocol removes.
  Widget _mountSlideField<T>(
    WebsiteResponsiveScalarBinding<T>? binding,
    Widget Function(WebsiteResponsiveScalarBinding<T> binding) build,
  ) {
    if (binding == null) return const SizedBox.shrink();
    return ResponsiveFieldShell<T>(
      state: binding.state,
      onCustomize: binding.customize,
      onReset: binding.reset,
      child: build(binding),
    );
  }

  Widget _buildSlideMedia(Map<String, dynamic> slide, int slideIndex) {
    final field = WebsiteBlockRegistry.fieldForPath(
      WebsiteBlockType.carousel,
      'slides.imageUrl',
    );
    if (field == null) return const SizedBox.shrink();

    final owner = _slideOwner(slide, slideIndex);

    final binding = WebsiteResponsiveMediaBinding.repeaterItem(
      provider: widget.provider,
      blockId: widget.blockId,
      field: field,
      collectionKeys: owner.collectionKeys,
      itemIndex: owner.itemIndex,
      identityKey: owner.identityKey,
      identityValue: owner.identityValue,
      hostClass: _hostClass,
      viewport: _effectiveViewport,
    );

    return ResponsiveMediaField(
      state: binding.urlState,
      focalState: binding.focalState,
      onChanged: binding.writeUrl,
      onFocalChanged: binding.writeFocal,
      onCustomize: binding.customizeUrl,
      onReset: binding.resetUrl,
      onFocalCustomize: binding.customizeFocal,
      onFocalReset: binding.resetFocal,
      asyncBinding: _slideAsyncBinding(slide, slideIndex, field.key),
      focalAsyncBinding: _slideAsyncBinding(
        slide,
        slideIndex,
        '${field.key}.focal',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final autoPlayProperties = <WebsiteInlineManipulationProperty>[
      _sharedRootProperty('autoPlay'),
    ];
    final intervalProperties = <WebsiteInlineManipulationProperty>[
      _sharedRootProperty('intervalSeconds'),
    ];
    final durationProperties = <WebsiteInlineManipulationProperty>[
      _sharedRootProperty(
        'animationDurationMs',
        companionKeys: const <String>['transitionDuration'],
      ),
    ];
    final writeAutoPlay = _sharedRootBinding(context, autoPlayProperties);
    final writeAnimation = _sharedRootBinding(
      context,
      <WebsiteInlineManipulationProperty>[
        _sharedRootProperty('animation'),
      ],
    );
    final writeIndicators = _sharedRootBinding(
      context,
      <WebsiteInlineManipulationProperty>[
        _sharedRootProperty('showIndicators'),
      ],
    );
    final writeArrows = _sharedRootBinding(
      context,
      <WebsiteInlineManipulationProperty>[
        _sharedRootProperty('showArrows'),
      ],
    );
    final writeIndicatorStyle = _sharedRootBinding(
      context,
      <WebsiteInlineManipulationProperty>[
        _sharedRootProperty('indicatorStyle'),
      ],
    );
    final writeScaleHeight = _sharedRootBinding(
      context,
      <WebsiteInlineManipulationProperty>[
        _sharedRootProperty('scaleHeight'),
      ],
    );
    final indicatorLiftProperties = <WebsiteInlineManipulationProperty>[
      _sharedRootProperty('indicatorBottomCompact'),
    ];
    final accessibleTitleProperties = <WebsiteInlineManipulationProperty>[
      _sharedRootProperty('accessibleTitle'),
    ];
    final slides = _slides;
    final sharedSelection =
        widget.provider.carouselSlideSelection(widget.blockId, slides.length);
    if (sharedSelection != _selectedSlideIndex) {
      _selectedSlideIndex = sharedSelection;
    }
    final autoPlay = widget.data['autoPlay'] ?? true;
    final intervalSeconds =
        (widget.data['intervalSeconds'] as num?)?.toInt() ?? 5;
    final showIndicators = widget.data['showIndicators'] ?? true;
    final showArrows = widget.data['showArrows'] ?? true;
    final animation = widget.data['animation']?.toString() ?? 'slide';
    final indicatorStyle =
        widget.data['indicatorStyle']?.toString() == 'bars' ? 'bars' : 'dots';
    final indicatorLift =
        ((widget.data['indicatorBottomCompact'] as num?)?.toDouble() ?? 16)
            .clamp(0.0, 200.0);
    final scaleHeight = widget.data['scaleHeight'] == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CollapsibleSection(
          title: 'Comportamiento del carrusel',
          icon: Icons.motion_photos_auto_outlined,
          initiallyExpanded: false,
          children: [
            _EditorToggle(
              label: 'Reproducción automática',
              value: autoPlay,
              onChanged: (value) => writeAutoPlay(
                <String, Object?>{'autoPlay': value},
              ),
            ),
            const SizedBox(height: 12),
            if (autoPlay) ...[
              _InlineLeaseCommitSlider(
                label: 'Intervalo (segundos)',
                value: intervalSeconds.toDouble(),
                min: 2,
                max: 15,
                divisions: 13,
                onLeaseStart: () =>
                    _captureSharedRootLease(context, intervalProperties),
                onCommitted: (lease, value) =>
                    widget.provider.commitInlineMutation(
                  lease,
                  <String, Object?>{'intervalSeconds': value.toInt()},
                ),
              ),
              const SizedBox(height: 12),
            ],
            _InlineLeaseCommitSlider(
              label: 'Duración animación (ms)',
              value: ((widget.data['animationDurationMs'] ??
                          widget.data['transitionDuration']) as num?)
                      ?.toDouble() ??
                  600,
              min: 200,
              max: 2000,
              divisions: 18, // (2000-200)/100 = 18 steps of 100ms
              onLeaseStart: () =>
                  _captureSharedRootLease(context, durationProperties),
              onCommitted: (lease, value) =>
                  widget.provider.commitInlineMutation(
                lease,
                <String, Object?>{'animationDurationMs': value.toInt()},
              ),
            ),
            const SizedBox(height: 12),
            _EditorDropdown(
              label: 'Animación',
              value: animation,
              options: const [
                ('slide', 'Deslizar'),
                ('fade', 'Desvanecer'),
                ('zoom', 'Zoom'),
              ],
              onChanged: (value) => writeAnimation(
                <String, Object?>{'animation': value},
              ),
            ),
            const SizedBox(height: 12),
            _EditorToggle(
              label: 'Mostrar indicadores',
              value: showIndicators,
              onChanged: (value) => writeIndicators(
                <String, Object?>{'showIndicators': value},
              ),
            ),
            const SizedBox(height: 12),
            _EditorToggle(
              label: 'Mostrar flechas',
              value: showArrows,
              onChanged: (value) => writeArrows(
                <String, Object?>{'showArrows': value},
              ),
            ),
            const SizedBox(height: 12),
            _EditorDropdown(
              label: 'Estilo de los indicadores',
              value: indicatorStyle,
              options: const [
                ('dots', 'Puntos'),
                ('bars', 'Contador y barras'),
              ],
              onChanged: (value) => writeIndicatorStyle(
                <String, Object?>{'indicatorStyle': value},
              ),
            ),
            if (indicatorStyle == 'bars') ...[
              const SizedBox(height: 6),
              const _CarouselHint(
                'Muestra «4 / 7» y una barra por diapositiva. En una '
                'composición ancha va al pie del texto; en una angosta '
                '(teléfono), centrado. El color sobre cada diapositiva se '
                'elige en sus «Reglas del lienzo».',
              ),
              const SizedBox(height: 12),
              _InlineLeaseCommitSlider(
                label: 'Altura del contador en teléfono',
                value: indicatorLift,
                min: 0,
                max: 200,
                divisions: 50,
                onLeaseStart: () =>
                    _captureSharedRootLease(context, indicatorLiftProperties),
                onCommitted: (lease, value) =>
                    widget.provider.commitInlineMutation(
                  lease,
                  <String, Object?>{'indicatorBottomCompact': value.round()},
                ),
              ),
              const SizedBox(height: 6),
              const _CarouselHint(
                'Distancia desde el borde inferior, en unidades del diseño. '
                'Súbelo para dejarlo sobre un botón puesto al pie.',
              ),
            ],
            const SizedBox(height: 12),
            _EditorToggle(
              label: 'El alto acompaña al ancho',
              value: scaleHeight,
              onChanged: (value) => writeScaleHeight(
                <String, Object?>{'scaleHeight': value},
              ),
            ),
            const SizedBox(height: 6),
            const _CarouselHint(
              'Con diapositivas por capas: en una pantalla más angosta que '
              'el diseño, el carrusel se achica entero con su composición, '
              'sin dejar una franja vacía debajo.',
            ),
            const SizedBox(height: 12),
            _EditorTextField(
              label: 'Título de la página',
              value: widget.data['accessibleTitle']?.toString() ?? '',
              hint: 'Tienda y taller de bicicletas en…',
              asyncBinding: _rootAsyncBinding('accessibleTitle'),
              onChanged: (value) {
                final lease = _captureSharedRootLease(
                  context,
                  accessibleTitleProperties,
                );
                if (lease == null) return WebsiteInlineMutationResult.rejected;
                return widget.provider.commitInlineMutation(
                  lease,
                  <String, Object?>{'accessibleTitle': value},
                );
              },
            ),
            const SizedBox(height: 6),
            const _CarouselHint(
              'No se ve: es el título que leen Google y los lectores de '
              'pantalla cuando la primera diapositiva es por capas. Los '
              'títulos de las diapositivas quedan debajo de él.',
            ),
          ],
        ),
        _CollapsibleSection(
          title: 'Slides (${slides.length})',
          icon: Icons.view_carousel_outlined,
          initiallyExpanded: true,
          children: [
            // ONE collection owner for the whole product. The Carousel used to
            // keep a private strip that could only add and remove — no
            // duplicate, no reorder, a 14 px close target — while every
            // schema-defined family already had all five operations here.
            // Selection stays the provider's, because the active slide also
            // drives the canvas and the inline presenters.
            _SchemaRepeaterEditor(
              field: _slidesSchema,
              target: _slidesTarget,
              items: slides,
              onCommand: _slidesCommandBinding(),
              selectedIndex: slides.isEmpty
                  ? 0
                  : _selectedSlideIndex.clamp(0, slides.length - 1).toInt(),
              onSelectedIndexChanged: _selectSlide,
              itemSeed: _newSlideSeed,
              itemMark: _slideScheduleMark,
              itemBuilder: (context, index, item, itemContext) =>
                  _buildSlideFields(item, index),
            ),
          ],
        ),
      ],
    );
  }
}

/// Individual slide editor - now supports video backgrounds
class _SlideEditor extends StatefulWidget {
  final Map<String, dynamic> slide;
  final void Function(String key, dynamic value) onUpdate;
  final Object transactionIdentity;
  final WebsiteAsyncFieldBinding asyncBinding;

  const _SlideEditor({
    required this.slide,
    required this.onUpdate,
    required this.transactionIdentity,
    required this.asyncBinding,
  });

  @override
  State<_SlideEditor> createState() => _SlideEditorState();
}

class _SlideEditorState extends State<_SlideEditor> {
  bool _isUploading = false;

  Future<void> _uploadVideoFile() async {
    final arm = widget.asyncBinding.capture();
    if (arm == null) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: false,
        withData: true,
      );

      if (!mounted) return;
      if (result == null || result.files.isEmpty) {
        widget.asyncBinding.commit(
          arm,
          () => WebsiteInlineMutationResult.unchanged,
        );
        return;
      }

      final file = result.files.first;
      if (file.bytes == null) {
        if (widget.asyncBinding
            .commit(arm, () => WebsiteInlineMutationResult.unchanged)
            .accepted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Error: No se pudo leer el archivo')),
          );
        }
        return;
      }

      setState(() => _isUploading = true);

      // Get tenant ID
      final user = Supabase.instance.client.auth.currentUser;
      if (user == null) throw Exception('Usuario no autenticado');

      final profileResponse = await Supabase.instance.client
          .from('user_profiles')
          .select('tenant_id')
          .eq('user_id', user.id)
          .single();

      final tenantId = profileResponse['tenant_id'] as String;

      // Upload to Supabase Storage
      final fileName =
          'carousel_video_${DateTime.now().millisecondsSinceEpoch}_${file.name}';
      final storagePath = '$tenantId/videos/$fileName';

      await Supabase.instance.client.storage
          .from('website-assets')
          .uploadBinary(storagePath, file.bytes!,
              fileOptions: FileOptions(
                contentType: file.extension == 'mp4'
                    ? 'video/mp4'
                    : 'video/${file.extension ?? 'mp4'}',
              ));

      // Get public URL
      final publicUrl = Supabase.instance.client.storage
          .from('website-assets')
          .getPublicUrl(storagePath);

      if (!mounted) return;
      final accepted = widget.asyncBinding.commit(arm, () {
        widget.onUpdate('videoFileUrl', publicUrl);
        // Clear the YouTube URL in the same admitted intent.
        widget.onUpdate('videoUrl', '');
        return WebsiteInlineMutationResult.committed;
      }).accepted;

      if (accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Video subido correctamente'),
              backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      debugPrint('[SlideEditor] Error uploading video: $e');
      if (mounted &&
          widget.asyncBinding
              .commit(arm, () => WebsiteInlineMutationResult.unchanged)
              .accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error al subir video: $e'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showOverlay = widget.slide['showOverlay'] ?? true;
    final overlayOpacity =
        (widget.slide['overlayOpacity'] as num?)?.toDouble() ?? 0.55;
    final hasVideoFile =
        (widget.slide['videoFileUrl']?.toString() ?? '').isNotEmpty;
    final hasYoutubeUrl =
        (widget.slide['videoUrl']?.toString() ?? '').isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _EditorTextField(
          label: 'Título',
          value: widget.slide['title']?.toString() ?? '',
          asyncBinding: widget.asyncBinding,
          onChanged: (v) => widget.onUpdate('title', v),
        ),
        const SizedBox(height: 12),
        _EditorTextField(
          label: 'Subtítulo',
          value: widget.slide['subtitle']?.toString() ?? '',
          asyncBinding: widget.asyncBinding,
          onChanged: (v) => widget.onUpdate('subtitle', v),
          maxLines: 2,
        ),
        const SizedBox(height: 16),
        const _SectionHeader('Imagen de fondo'),
        const SizedBox(height: 8),
        _ImagePicker(
          currentUrl: widget.slide['imageUrl']?.toString(),
          asyncBinding: widget.asyncBinding,
          onChanged: (url) => widget.onUpdate('imageUrl', url),
        ),

        const SizedBox(height: 20),
        // Video section
        const Text('VIDEO DE FONDO (OPCIONAL)',
            style: TextStyle(
                color: Colors.white54,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1)),
        const SizedBox(height: 8),
        const Text(
          'Si se configura un video, se usará en vez de la imagen',
          style: TextStyle(color: Colors.white38, fontSize: 11),
        ),
        const SizedBox(height: 12),

        // Upload/file selection is the primary workflow.
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _isUploading ? null : _uploadVideoFile,
            icon: _isUploading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.upload_file, size: 18),
            label:
                Text(_isUploading ? 'Subiendo...' : 'Subir archivo de video'),
            style: ElevatedButton.styleFrom(
              backgroundColor: websiteEditorAccent(context),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),

        // Show current video file if exists
        if (hasVideoFile) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.green.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 16),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Archivo de video cargado',
                    style: TextStyle(color: Colors.green, fontSize: 12),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.delete_outline,
                      color: Colors.red.shade300, size: 18),
                  onPressed: () => widget.onUpdate('videoFileUrl', ''),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Eliminar video',
                ),
              ],
            ),
          ),
        ],

        // Show YouTube status if exists
        if (hasYoutubeUrl && !hasVideoFile) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.play_circle_filled,
                    color: Colors.red, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Video de YouTube configurado',
                    style: TextStyle(color: Colors.red.shade200, fontSize: 12),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.delete_outline,
                      color: Colors.red.shade300, size: 18),
                  onPressed: () => widget.onUpdate('videoUrl', ''),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  tooltip: 'Eliminar video',
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        _CollapsibleSection(
          title: 'YouTube / enlace avanzado',
          icon: Icons.link_rounded,
          initiallyExpanded: hasYoutubeUrl,
          children: [
            _EditorTextField(
              label: 'URL de YouTube',
              value: widget.slide['videoUrl']?.toString() ?? '',
              asyncBinding: widget.asyncBinding,
              onChanged: (v) {
                widget.onUpdate('videoUrl', v);
                if (v.isNotEmpty) {
                  widget.onUpdate('videoFileUrl', '');
                }
              },
              hint: 'https://youtube.com/watch?v=...',
            ),
          ],
        ),

        const SizedBox(height: 20),
        _EditorToggle(
          label: 'Oscurecer la foto',
          value: showOverlay,
          onChanged: (v) => widget.onUpdate('showOverlay', v),
        ),
        if (showOverlay) ...[
          const SizedBox(height: 12),
          _EditorSlider(
            label: 'Intensidad',
            value: overlayOpacity,
            min: 0.1,
            max: 0.9,
            divisions: 8,
            transactionIdentity: (widget.transactionIdentity, 'overlayOpacity'),
            asyncBinding: widget.asyncBinding,
            onCommit: (v) => widget.onUpdate('overlayOpacity', v),
          ),
        ],
        const SizedBox(height: 16),
        const _SectionHeader('Botón'),
        const SizedBox(height: 8),
        WebsiteActionEditor(
          showVariant: true,
          showSize: true,
          asyncBinding: widget.asyncBinding,
          value: WebsiteActionValue.resolvePrimary(
                widget.slide,
                labelKeys: const ['ctaText', 'buttonText'],
                hrefKeys: const ['ctaLink', 'buttonLink'],
                defaultLabel: 'Ver más',
                defaultHref: '/productos',
                defaultVariant: WebsiteActionVariant.outline,
              ) ??
              const WebsiteActionValue(
                label: 'Ver más',
                href: '/productos',
                variant: WebsiteActionVariant.outline,
              ),
          onChanged: (action) {
            widget.onUpdate('ctaText', action.label);
            widget.onUpdate('buttonText', action.label);
            widget.onUpdate('ctaLink', action.href);
            widget.onUpdate('buttonLink', action.href);
            widget.onUpdate('actionVariant', action.variant.storageValue);
            widget.onUpdate('actionSize', action.size?.storageValue);
            widget.onUpdate(
              'actions',
              WebsiteActionValue.mergePrimary(
                widget.slide['actions'],
                action,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// A line of help under a carousel control.
class _CarouselHint extends StatelessWidget {
  const _CarouselHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          color: Colors.white38,
          fontSize: 11,
          height: 1.35,
        ),
      );
}
