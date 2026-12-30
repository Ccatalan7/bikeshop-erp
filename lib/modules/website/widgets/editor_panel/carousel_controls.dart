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
        label: 'Diapositivas',
        type: WebsiteBlockFieldType.repeater,
        itemLabel: 'Diapositiva',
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
        'title': 'Nueva diapositiva',
        'subtitle': 'Descripción',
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
        // A slide of layers is written on the page; a plain one, here.
        if (usesComposition)
          // The Canvas inspector owns its own document: it addresses this
          // exact slide and writes through the Canvas commands, so nothing
          // here rebuilds `elements` or `slides` on its behalf.
          _CanvasBlockControls(
            blockId: widget.blockId,
            provider: widget.provider,
            slideIndex: slideIndex,
            elementsOnly: true,
          )
        else ...[
          _LetteredField(
            name: 'slide-title',
            own: titleFormatting.toJson().isNotEmpty,
            field: _EditorTextField(
              label: 'Título',
              value: slide['title']?.toString() ?? '',
              asyncBinding: _slideAsyncBinding(slide, slideIndex, 'title'),
              onChanged: (value) =>
                  writeSlide(<String, dynamic>{'title': value}),
            ),
            letters: _Letters(
              provider: widget.provider,
              blockId: widget.blockId,
              text: 'title@slides#$slideIndex',
              formatting: titleFormatting,
              binding: titleFormattingBinding,
              onChanged: (value) => writeSlide(
                <String, dynamic>{'titleFormatting': value.toJson()},
              ),
            ),
          ),
          const SizedBox(height: 12),
          _LetteredField(
            name: 'slide-subtitle',
            own: subtitleFormatting.toJson().isNotEmpty,
            field: _EditorTextField(
              label: 'Subtítulo',
              value: slide['subtitle']?.toString() ?? '',
              asyncBinding: _slideAsyncBinding(slide, slideIndex, 'subtitle'),
              onChanged: (value) =>
                  writeSlide(<String, dynamic>{'subtitle': value}),
              maxLines: 2,
            ),
            letters: _Letters(
              provider: widget.provider,
              blockId: widget.blockId,
              text: 'subtitle@slides#$slideIndex',
              formatting: subtitleFormatting,
              binding: subtitleFormattingBinding,
              onChanged: (value) => writeSlide(
                <String, dynamic>{'subtitleFormatting': value.toJson()},
              ),
            ),
          ),
          const SizedBox(height: 12),
          WebsiteActionEditor(
            showVariant: true,
            asyncBinding: _slideAsyncBinding(slide, slideIndex, 'action'),
            value: (WebsiteActionValue.resolvePrimary(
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
                    ))
                .withLook(WebsiteButtonFields.slide.lookIn(slide)),
            onChanged: (action) {
              final updates = <String, dynamic>{
                'ctaText': action.label,
                'buttonText': action.label,
                'ctaLink': action.href,
                'buttonLink': action.href,
                'actionVariant': action.variant.storageValue,
                'actionSize': action.size?.storageValue,
                WebsiteButtonFields.slide.lookKey: action.look?.toStorage(),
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
          const SizedBox(height: 16),
        ],
        // R-42: until when this slide is on the site. Open when it has
        // dates, so what decides whether it shows today is in sight.
        _CollapsibleSection(
          key: ValueKey('website-slide-schedule-section-$slideIdentity'),
          title: 'Cuándo se muestra',
          initiallyExpanded: !schedule.isEmpty,
          children: [
            _ScheduleControl(
              key: ValueKey('website-slide-schedule-$slideIdentity'),
              keyPrefix: 'website-slide-schedule',
              schedule: schedule,
              onChanged: (next) => writeSlide(
                <String, dynamic>{websiteScheduleKey: next.toJson()},
              ),
            ),
          ],
        ),
        _CollapsibleSection(
          key: ValueKey('website-slide-background-$slideIdentity'),
          title: 'Fondo',
          initiallyExpanded: !usesComposition,
          children: [
            // Same owner as the generic schema path: one media row, one focal
            // editor on demand, for the viewport being previewed. The separate
            // "Foco móvil" editor is gone, and with it the divergent rule that
            // made the inspector disagree with the renderer.
            _buildSlideMedia(slide, slideIndex),
            const SizedBox(height: 12),
            _FieldNote(
              help: 'Lo que dice la foto para Google y los lectores de '
                  'pantalla.',
              child: _EditorTextField(
                label: 'Texto alternativo',
                value: slide['altText']?.toString() ?? '',
                asyncBinding: _slideAsyncBinding(slide, slideIndex, 'altText'),
                onChanged: (value) =>
                    writeSlide(<String, dynamic>{'altText': value}),
              ),
            ),
            const SizedBox(height: 12),
            // A video goes in the photo's place: a file, or YouTube.
            const _FieldNote(
              help: 'Con video, la foto queda mientras carga.',
              child: _EditorFieldLabel(label: 'Video'),
            ),
            const SizedBox(height: 6),
            if (hasVideoFile)
              _PanelRow(
                title: 'Archivo de video',
                leading: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    Icons.movie_outlined,
                    size: 17,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                selected: true,
                actions: [
                  _PanelRowAction(
                    icon: Icons.upload_rounded,
                    tooltip: 'Cambiar',
                    onPressed: () => _uploadSlideVideoFile(slide, slideIndex),
                  ),
                  _PanelRowAction(
                    icon: Icons.close_rounded,
                    tooltip: 'Quitar',
                    onPressed: () =>
                        writeSlide(<String, dynamic>{'videoFileUrl': ''}),
                  ),
                ],
              )
            else ...[
              _AddItemButton(
                label: 'Subir video',
                onPressed: () => _uploadSlideVideoFile(slide, slideIndex),
              ),
              const SizedBox(height: 8),
              _EditorTextField(
                label: '',
                value: slide['videoUrl']?.toString() ?? '',
                asyncBinding: _slideAsyncBinding(slide, slideIndex, 'videoUrl'),
                onChanged: (value) => writeSlide(<String, dynamic>{
                  'videoUrl': value,
                  if (value.isNotEmpty) 'videoFileUrl': '',
                }),
                hint: 'Enlace de YouTube',
              ),
            ],
            const SizedBox(height: 12),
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
            if (showOverlay)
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
                    valueLabel: '${(value * 100).round()} %',
                    transactionIdentity: asyncBinding.identity,
                    asyncBinding: asyncBinding,
                    onCommit: binding.write,
                  );
                },
              ),
          ],
        ),
        // Turning a plain slide into layers is one way; a composed one goes
        // back to its plain text with the same switch.
        const SizedBox(height: 8),
        _FieldNote(
          help: usesComposition
              ? 'Cada texto, foto, forma y botón va donde se deje.'
              : 'Pasa el título, el texto y el botón a capas que se mueven '
                  'libres en la página.',
          child: _EditorToggle(
            label: 'Diseño por capas',
            value: usesComposition,
            onChanged: (value) =>
                _setCompositionEnabled(slide, slideIndex, value),
          ),
        ),
      ],
    );
  }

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
                'La diapositiva cambió mientras se subía el video. Se sube '
                'de nuevo.',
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
              content: Text('Error al subir video: ${errorWords(e)}'),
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
      inline: T == bool,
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
        const SizedBox(height: 22),
        _PanelGroup(
          title: 'Movimiento',
          children: [
            _EditorToggle(
              label: 'Pasa solo',
              value: autoPlay,
              onChanged: (value) => writeAutoPlay(
                <String, Object?>{'autoPlay': value},
              ),
            ),
            if (autoPlay)
              _NumberSlider(
                binding: _rootAsyncBinding('intervalSeconds'),
                label: 'Cada',
                value: intervalSeconds.toDouble(),
                min: 2,
                max: 15,
                figure: (value) => '${value.round()} s',
                onChanged: (value) => _sharedRootBinding(
                  context,
                  intervalProperties,
                )(<String, Object?>{'intervalSeconds': value.toInt()}),
              ),
            _EditorDropdown(
              label: 'Transición',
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
            _NumberSlider(
              binding: _rootAsyncBinding('animationDurationMs'),
              label: 'Duración',
              value: ((widget.data['animationDurationMs'] ??
                          widget.data['transitionDuration']) as num?)
                      ?.toDouble() ??
                  600,
              min: 200,
              max: 2000,
              step: 100,
              factor: .001,
              figure: (value) =>
                  '${(value / 1000).toStringAsFixed(1).replaceFirst('.', ',')} s',
              onChanged: (value) => _sharedRootBinding(
                context,
                durationProperties,
              )(<String, Object?>{'animationDurationMs': value.toInt()}),
            ),
          ],
        ),
        _PanelGroup(
          title: 'Flechas e indicadores',
          children: [
            _EditorToggle(
              label: 'Flechas',
              value: showArrows,
              onChanged: (value) => writeArrows(
                <String, Object?>{'showArrows': value},
              ),
            ),
            _EditorToggle(
              label: 'Indicadores',
              value: showIndicators,
              onChanged: (value) => writeIndicators(
                <String, Object?>{'showIndicators': value},
              ),
            ),
            if (showIndicators)
              _FieldNote(
                help: 'El contador muestra «4 / 7» y una barra por '
                    'diapositiva; su color se elige en cada una, en «Lienzo».',
                child: _SiteOptions(
                  label: 'Estilo',
                  value: indicatorStyle,
                  options: const [
                    ('dots', 'Puntos'),
                    ('bars', 'Contador y barras'),
                  ],
                  onChanged: (value) => writeIndicatorStyle(
                    <String, Object?>{'indicatorStyle': value},
                  ),
                ),
              ),
            if (showIndicators && indicatorStyle == 'bars')
              _NumberSlider(
                binding: _rootAsyncBinding('indicatorBottomCompact'),
                label: 'Altura del contador en teléfono',
                value: indicatorLift,
                min: 0,
                max: 200,
                step: 4,
                onChanged: (value) => _sharedRootBinding(
                  context,
                  indicatorLiftProperties,
                )(<String, Object?>{'indicatorBottomCompact': value.round()}),
              ),
          ],
        ),
        _PanelGroup(
          title: 'Pantallas',
          last: true,
          children: [
            _FieldNote(
              help: 'En una pantalla más angosta que el diseño, el carrusel '
                  'se achica entero, sin una franja vacía debajo.',
              child: _EditorToggle(
                label: 'El alto acompaña al ancho',
                value: scaleHeight,
                onChanged: (value) => writeScaleHeight(
                  <String, Object?>{'scaleHeight': value},
                ),
              ),
            ),
            _FieldNote(
              help: 'No se ve: lo leen Google y los lectores de pantalla.',
              child: _EditorTextField(
                label: 'Título de la página',
                value: widget.data['accessibleTitle']?.toString() ?? '',
                hint: 'Tienda y taller de bicicletas en…',
                asyncBinding: _rootAsyncBinding('accessibleTitle'),
                onChanged: (value) {
                  final lease = _captureSharedRootLease(
                    context,
                    accessibleTitleProperties,
                  );
                  if (lease == null) {
                    return WebsiteInlineMutationResult.rejected;
                  }
                  return widget.provider.commitInlineMutation(
                    lease,
                    <String, Object?>{'accessibleTitle': value},
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
