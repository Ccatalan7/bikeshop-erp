part of '../website_editor_panel.dart';

/// The width a Canvas lays its layers out in when it declares none
/// (`CanvasBlock`, and `canvasReferenceWidth` in the HTML store).
const double _kCanvasReferenceDesignWidth = 1200;

/// The narrowest and widest design width the inspector accepts: a phone
/// design narrower than 320 or a desktop wider than 2400 has no screen.
const double _kCanvasMinDesignWidth = 320;
const double _kCanvasMaxDesignWidth = 2400;

/// One Canvas document, resolved once for the surface that is editing it.
///
/// Everything the inspector shows comes from here: the effective root values
/// and the layers already placed in the previewed viewport's own z-order,
/// never the raw persisted map. The legacy inventory is resolved once too —
/// a full migration analysis per field would otherwise run dozens of times per
/// rebuild for one answer that belongs to the document, not to the field.
class _CanvasSurface {
  _CanvasSurface({
    required this.provider,
    required this.blockId,
    required this.slideIndex,
    required this.document,
  })  : viewport = provider.previewViewport,
        legacy = WebsiteCanvasLegacyInventory.of(document),
        root = WebsiteCanvasResponsiveDocument.project(
          data: document,
          viewport: provider.previewViewport,
        ),
        layers = WebsiteCanvasResponsiveDocument.projectLayers(
          data: document,
          viewport: provider.previewViewport,
        );

  final WebsiteEditModeProvider provider;
  final String blockId;

  /// Null addresses a standalone Canvas block; any other value addresses the
  /// Canvas of that exact carousel slide.
  final int? slideIndex;

  final Map<String, dynamic> document;
  final WebsiteViewport viewport;
  final WebsiteCanvasLegacyInventory legacy;

  /// Root values already resolved for [viewport].
  final Map<String, dynamic> root;

  /// Layers in the EFFECTIVE order of [viewport], values already resolved.
  final List<WebsiteCanvasLayerProjection> layers;

  WebsiteCanvasLayerProjection? layer(String? layerId) {
    final id = layerId?.trim() ?? '';
    if (id.isEmpty) return null;
    for (final layer in layers) {
      if (layer.id == id) return layer;
    }
    return null;
  }

  /// The layer's slot in the effective order, or -1.
  int slotOf(String layerId) =>
      layers.indexWhere((layer) => layer.id == layerId.trim());

  /// The layer exactly as persisted — no override applied.
  ///
  /// Reserved for the companions that must stay COMMON while a viewport is
  /// previewed: rebuilding the `actions` mirror from the projected variant
  /// would record the phone's presentation as the shared one.
  Map<String, dynamic>? sharedLayer(String layerId) {
    final raw = document[WebsiteCanvasResponsivePolicy.elementsKey];
    if (raw is! List) return null;
    final id = layerId.trim();
    for (final item in raw) {
      if (item is Map && item['id']?.toString().trim() == id) {
        return Map<String, dynamic>.from(
          item.map((key, value) => MapEntry(key.toString(), value)),
        );
      }
    }
    return null;
  }

  double rootNumber(String key, double fallback) =>
      (root[key] as num?)?.toDouble() ?? fallback;

  /// The one authority for a Canvas property, root or layer.
  WebsiteCanvasFieldBinding<T>? field<T>(
    String propertyKey, {
    required String label,
    required WebsiteResponsiveDecoder<T> decode,
    String? layerId,
    WebsiteBlockFieldType type = WebsiteBlockFieldType.text,
  }) {
    return WebsiteCanvasFieldBinding.resolve<T>(
      provider: provider,
      blockId: blockId,
      slideIndex: slideIndex,
      layerId: layerId,
      propertyKey: propertyKey,
      label: label,
      decode: decode,
      type: type,
      legacyInventory: legacy,
    );
  }

  WebsiteCanvasFieldBinding<num>? number(
    String propertyKey, {
    required String label,
    String? layerId,
  }) =>
      field<num>(
        propertyKey,
        label: label,
        layerId: layerId,
        decode: WebsiteResponsiveScalarBinding.decodeNumber,
        type: WebsiteBlockFieldType.number,
      );

  WebsiteCanvasFieldBinding<bool>? boolean(
    String propertyKey, {
    required String label,
    String? layerId,
  }) =>
      field<bool>(
        propertyKey,
        label: label,
        layerId: layerId,
        decode: WebsiteResponsiveScalarBinding.decodeBoolean,
        type: WebsiteBlockFieldType.toggle,
      );

  WebsiteCanvasFieldBinding<String>? text(
    String propertyKey, {
    required String label,
    String? layerId,
    WebsiteBlockFieldType type = WebsiteBlockFieldType.text,
  }) =>
      field<String>(
        propertyKey,
        label: label,
        layerId: layerId,
        decode: WebsiteResponsiveScalarBinding.decodeText,
        type: type,
      );

  WebsiteCanvasFieldBinding<String>? color(
    String propertyKey, {
    required String label,
    String? layerId,
  }) =>
      field<String>(
        propertyKey,
        label: label,
        layerId: layerId,
        decode: WebsiteResponsiveScalarBinding.decodeColor,
        type: WebsiteBlockFieldType.color,
      );
}

/// Controls for the free-position Canvas block (Wix-like).
///
/// The inspector owns no document of its own: it addresses one Canvas by
/// `blockId` + `slideIndex`, reads every visible value from the 7A projection
/// for the previewed viewport, and writes exclusively through
/// [WebsiteCanvasFieldBinding] and the provider's atomic Canvas commands.
/// There is deliberately no callback that hands a rebuilt `elements` or
/// `slides` list back to a host: replacing a list overwrites the responsive
/// overrides that live inside the layers it replaces.
class _CanvasBlockControls extends StatelessWidget {
  final String blockId;
  final WebsiteEditModeProvider provider;
  final int? slideIndex;
  final bool elementsOnly;
  final bool selectedElementOnly;
  final _InspectorSection? inspectorSection;

  const _CanvasBlockControls({
    required this.blockId,
    required this.provider,
    this.slideIndex,
    this.elementsOnly = false,
    this.selectedElementOnly = false,
    this.inspectorSection,
  });

  String? _activeElementId() {
    final id = provider
        .canvasElementSelection(blockId, slideIndex: slideIndex)
        ?.toString();
    if (id == null || id.trim().isEmpty) return null;
    return id.trim();
  }

  int? _slideCount() {
    if (slideIndex == null) return null;
    final block = provider.getBlock(blockId);
    final slides = (block?['block_data'] as Map?)?['slides'];
    return slides is List ? slides.length : null;
  }

  void _setActive(String? id) {
    provider.selectCanvasElement(
      blockId,
      id,
      slideIndex: slideIndex,
      slideCount: _slideCount(),
    );
  }

  /// Mounts one control under the canonical inheritance shell.
  ///
  /// The control carries an EMPTY label: `ResponsiveFieldShell` owns label,
  /// status, scope sentence and the customize/reset action, and a second label
  /// for the same field is exactly the duplication the protocol removes.
  Widget _mount<T>(
    WebsiteCanvasFieldBinding<T>? binding,
    Widget Function(WebsiteCanvasFieldBinding<T> binding) build, {
    String? help,
  }) {
    if (binding == null) return const SizedBox.shrink();
    return ResponsiveFieldShell<T>(
      state: binding.state,
      onCustomize: binding.customize,
      onReset: binding.reset,
      helpText: help,
      // A switch, at the end of its label's line.
      inline: T == bool,
      child: build(binding),
    );
  }

  /// A measure of the layer: its figure, in a box of its own.
  Widget _measure(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
    String key,
    String label, {
    required double rest,
    double? min,
    double? max,
  }) =>
      _mount<num>(
        surface.number(key, label: label, layerId: active.id),
        (binding) => _EditorTextField(
          label: '',
          value: (binding.value?.toDouble() ?? rest).toStringAsFixed(0),
          asyncBinding: _asyncFieldBinding(binding),
          onChanged: (typed) {
            final parsed = double.tryParse(typed);
            if (parsed == null) return;
            binding.write(
              min == null || max == null ? parsed : parsed.clamp(min, max),
            );
          },
        ),
      );

  WebsiteAsyncFieldBinding _asyncFieldBinding<T>(
    WebsiteCanvasFieldBinding<T> binding,
  ) {
    return WebsiteAsyncFieldBinding.pageBlock(
      provider: provider,
      target: WebsiteAsyncFieldTarget.block(
        blockId: blockId,
        // `scopeKey` is the Canvas owner's canonical semantic address:
        // block + slide + root/layer + property + viewport. Keeping it intact
        // means a retained picker or slider can never adopt a sibling layer.
        scopeKey: jsonEncode(<String, Object?>{
          'surface': 'canvas',
          'field': binding.scopeKey,
        }),
      ),
    );
  }

  /// The two framing axes presented as ONE value.
  ///
  /// The status is the strongest of the two, so a single overridden axis still
  /// reads as customised instead of looking inherited.
  WebsiteResponsiveFieldState<Offset> _framingState({
    required WebsiteCanvasFieldBinding<num> x,
    required WebsiteCanvasFieldBinding<num> y,
    required String label,
  }) {
    Offset? pair(num? a, num? b) {
      if (a == null && b == null) return null;
      return Offset(a?.toDouble() ?? 0.5, b?.toDouble() ?? 0.5);
    }

    return WebsiteResponsiveFieldState<Offset>.resolve(
      schema: WebsiteBlockFieldSchema(
        key: 'focalPoint',
        label: label,
        type: WebsiteBlockFieldType.number,
        responsivePolicy: WebsiteResponsivePropertyPolicy.perViewportGeometry,
      ),
      context: x.state.context,
      resolved: WebsiteResolvedResponsiveValue<Offset>(
        shared: pair(x.state.resolved.shared, y.state.resolved.shared),
        value: pair(x.state.resolved.value, y.state.resolved.value),
        viewport: x.state.resolved.viewport,
        isOverride: x.state.resolved.isOverride || y.state.resolved.isOverride,
        isLegacyOverride: x.state.resolved.isLegacyOverride ||
            y.state.resolved.isLegacyOverride,
      ),
      unavailableReason: x.state.unavailableReason ?? y.state.unavailableReason,
    );
  }

  /// The ONE focal control, always contextual to the previewed viewport.
  ///
  /// There is no second "Foco móvil" editor and no separate desktop/mobile
  /// pair: the phone's framing IS this control while the phone is previewed,
  /// and the shell's badge says whether the value is inherited or its own.
  /// `x` and `y` travel in a single [WebsiteCanvasFieldBinding.writeMany], so
  /// one reframe is one history entry and one undo.
  Widget _focalControl({
    required _CanvasSurface surface,
    required String imageUrl,
    required String label,
    String? layerId,
  }) {
    final x = surface.number('focalPointX', label: label, layerId: layerId);
    final y = surface.number('focalPointY', label: label, layerId: layerId);
    if (x == null || y == null) return const SizedBox.shrink();

    return _CanvasFocalField(
      state: _framingState(x: x, y: y, label: label),
      imageUrl: imageUrl,
      asyncBinding: _asyncFieldBinding(x),
      onChanged: (nextX, nextY) => x.writeMany(<String, Object?>{
        'focalPointX': nextX,
        'focalPointY': nextY,
      }),
      onCustomize: () {
        x.customize();
        y.customize();
      },
      onReset: () {
        x.reset();
        y.reset();
      },
    );
  }

  /// What moves the layer: a sign, with its name on hover.
  Widget _inspectorLayoutAction({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    Key? key,
  }) =>
      Expanded(
        child: Builder(
          builder: (context) {
            final colors = Theme.of(context).colorScheme;
            return IconButton(
              key: key,
              tooltip: label,
              onPressed: onPressed,
              iconSize: 18,
              constraints: BoxConstraints(
                minHeight: VbDensity.resolve(context).isTouch ? 48 : 34,
              ),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: colors.onSurface,
                backgroundColor: _PanelLook.field(context),
                disabledBackgroundColor: _PanelLook.field(context),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(_PanelLook.radius),
                ),
              ),
              icon: Icon(icon),
            );
          },
        ),
      );

  /// Moves the active layer to [slot] of the EFFECTIVE order.
  ///
  /// Shared scope moves it in the persisted list; a promoted phone or tablet
  /// field records the typed `order` exception instead and leaves the base
  /// order — and every other viewport — exactly where it was.
  void _reorder(
    _CanvasSurface surface,
    WebsiteCanvasFieldBinding<num> order,
    String layerId,
    int slot,
  ) {
    provider.reorderCanvasLayer(
      blockId,
      layerId,
      slot,
      slideIndex: slideIndex,
      scope: order.state.effectiveWriteScope,
      viewport: surface.viewport,
    );
  }

  void _alignToCanvas(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
    String alignment,
  ) {
    final geometry = surface.number('x', label: 'X', layerId: active.id);
    if (geometry == null) return;

    final width = (active.data['w'] as num?)?.toDouble() ?? 200;
    final height = (active.data['h'] as num?)?.toDouble() ?? 56;
    final designWidth = surface.rootNumber('designWidth', 1200);
    final designHeight = surface.rootNumber(
      'designHeight',
      surface.rootNumber('blockHeight', 750),
    );
    var x = (active.data['x'] as num?)?.toDouble() ?? 0;
    var y = (active.data['y'] as num?)?.toDouble() ?? 0;

    // Same canonical math as the canvas toolbar. Only the design surface is
    // this caller's own: the inspector is authoritative about the document's
    // declared roots, the canvas about what it rendered.
    final origin = WebsiteCanvasAlignmentMath.align(
      alignment: switch (alignment) {
        'left' => WebsiteCanvasAlignment.left,
        'hCenter' => WebsiteCanvasAlignment.horizontalCenter,
        'right' => WebsiteCanvasAlignment.right,
        'top' => WebsiteCanvasAlignment.top,
        'vCenter' => WebsiteCanvasAlignment.verticalCenter,
        _ => WebsiteCanvasAlignment.bottom,
      },
      x: x,
      y: y,
      width: width,
      height: height,
      designWidth: designWidth,
      designHeight: designHeight,
    );
    x = origin.x;
    y = origin.y;
    geometry.writeMany(<String, Object?>{'x': x, 'y': y});
  }

  Widget _buildElementArrangeControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
  ) {
    final order = surface.number(
      WebsiteCanvasResponsivePolicy.orderKey,
      label: 'Orden de capas',
      layerId: active.id,
    );
    if (order == null) return const SizedBox.shrink();

    final slot = surface.slotOf(active.id);
    final locked = active.data['locked'] == true;
    final canMoveBackward = slot > 0;
    final canMoveForward = slot >= 0 && slot < surface.layers.length - 1;
    final blocked =
        order.state.status == WebsiteResponsiveFieldStatus.unavailable;

    Widget align(String to, String label, IconData icon) =>
        _inspectorLayoutAction(
          label: label,
          icon: icon,
          onPressed: locked ? null : () => _alignToCanvas(surface, active, to),
        );
    const gap = SizedBox(width: 4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PanelGroup(
          title: 'Alinear',
          help: locked ? 'La capa está bloqueada.' : null,
          children: [
            Row(
              children: [
                align('left', 'A la izquierda',
                    Icons.align_horizontal_left_rounded),
                gap,
                align('hCenter', 'Al centro, de lado a lado',
                    Icons.align_horizontal_center_rounded),
                gap,
                align('right', 'A la derecha',
                    Icons.align_horizontal_right_rounded),
                const SizedBox(width: 12),
                align('top', 'Arriba', Icons.align_vertical_top_rounded),
                gap,
                align('vCenter', 'Al medio, de arriba abajo',
                    Icons.align_vertical_center_rounded),
                gap,
                align('bottom', 'Abajo', Icons.align_vertical_bottom_rounded),
              ],
            ),
          ],
        ),
        ResponsiveFieldShell<num>(
          state: order.state,
          onCustomize: order.customize,
          onReset: order.reset,
          child: Row(
            children: [
              _inspectorLayoutAction(
                label: 'Al fondo',
                icon: Icons.vertical_align_bottom_rounded,
                onPressed: canMoveBackward && !blocked
                    ? () => _reorder(surface, order, active.id, 0)
                    : null,
              ),
              gap,
              _inspectorLayoutAction(
                key: const ValueKey('inspector_layer_backward'),
                label: 'Una atrás',
                icon: Icons.flip_to_back_rounded,
                onPressed: canMoveBackward && !blocked
                    ? () => _reorder(surface, order, active.id, slot - 1)
                    : null,
              ),
              gap,
              _inspectorLayoutAction(
                key: const ValueKey('inspector_layer_forward'),
                label: 'Una adelante',
                icon: Icons.flip_to_front_rounded,
                onPressed: canMoveForward && !blocked
                    ? () => _reorder(surface, order, active.id, slot + 1)
                    : null,
              ),
              gap,
              _inspectorLayoutAction(
                label: 'Al frente',
                icon: Icons.vertical_align_top_rounded,
                onPressed: canMoveForward && !blocked
                    ? () => _reorder(
                          surface,
                          order,
                          active.id,
                          surface.layers.length - 1,
                        )
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// "Agregar capa". The command is the only writer, and a target that cannot
  /// take a layer says so instead of looking like it worked.
  void _addElement(BuildContext context, String type) {
    final added = provider.addCanvasElementToCanvasBlock(
      blockId,
      type,
      slideIndex: slideIndex,
    );
    if (added) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Primero se activa «Diseño por capas».',
        ),
        duration: Duration(seconds: 3),
        backgroundColor: Colors.orange,
      ),
    );
  }

  void _duplicateElement(_CanvasSurface surface, String layerId) {
    provider.duplicateCanvasLayer(
      blockId,
      layerId,
      WebsiteCanvasResponsiveDocument.nextLayerId(
        surface.document,
        seed: '${layerId}_copia',
      ),
      slideIndex: slideIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final document = provider.canvasDocument(blockId, slideIndex: slideIndex);
    if (document == null) {
      return const _CanvasNotComposedNotice();
    }

    final surface = _CanvasSurface(
      provider: provider,
      blockId: blockId,
      slideIndex: slideIndex,
      document: document,
    );
    final active = surface.layer(_activeElementId());
    final activeId = active?.id;
    final activeType = (active?.data['type'] ?? '').toString();
    final heightMode = (surface.root['heightMode'] ?? 'fixed').toString();
    final backgroundImageUrl =
        (surface.root['backgroundImageUrl'] ?? '').toString();
    final overlayEnabled = (surface.root['overlayEnabled'] as bool?) ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ========== LEGACY / MIGRATION STATE ==========
        // Anchored to the content and shown before anything else: an operator
        // editing a document that still speaks the old model has to know it
        // before spending a decision on a field.
        if (!selectedElementOnly)
          _CanvasMigrationNotice(
            status: WebsiteCanvasMigration.inspect(document),
            onMigrate: () => provider.migrateCanvasDocument(
              blockId,
              slideIndex: slideIndex,
            ),
            onMigrateKeepingLayers: () =>
                provider.migrateCanvasDocumentKeepingLayers(
              blockId,
              slideIndex: slideIndex,
            ),
            onRestore: () => provider.restoreCanvasLegacyDocument(
              blockId,
              slideIndex: slideIndex,
            ),
          ),
        // ========== LAYERS ==========
        if (!selectedElementOnly) ...[
          _CanvasLayers(
            blockId: blockId,
            slideIndex: slideIndex,
            provider: provider,
            onAdd: (type) => _addElement(context, type),
            onDuplicate: (id) => _duplicateElement(surface, id),
            onPick: _setActive,
            activeId: activeId,
          ),
          const SizedBox(height: 14),
        ],

        // ========== THE BLOCK AROUND THEM ==========
        if (!elementsOnly) ...[
          _CollapsibleSection(
            title: 'Tamaño del bloque',
            initiallyExpanded: active == null,
            children: [
              _mount<bool>(
                surface.boolean('fullBleed', label: 'De borde a borde'),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? false,
                  onChanged: binding.write,
                ),
              ),
              const SizedBox(height: 12),
              _mount<String>(
                surface.text(
                  'heightMode',
                  label: 'Alto',
                  type: WebsiteBlockFieldType.select,
                ),
                (binding) => _EditorDropdown(
                  label: '',
                  value: binding.value ?? 'fixed',
                  options: const [
                    ('fixed', 'Siempre el mismo'),
                    ('viewport', 'Según la ventana'),
                  ],
                  onChanged: binding.write,
                ),
              ),
              const SizedBox(height: 12),
              if (heightMode == 'viewport')
                _mount<num>(
                  surface.number('vhPct', label: 'Parte de la ventana'),
                  (binding) {
                    final value =
                        (binding.value?.toDouble() ?? 0.7).clamp(0.2, 1.0);
                    return _EditorSlider(
                      label: '',
                      value: value,
                      min: 0.2,
                      max: 1.0,
                      divisions: 16,
                      valueLabel: '${(value * 100).toStringAsFixed(0)} %',
                      transactionIdentity: (provider, binding.scopeKey),
                      asyncBinding: _asyncFieldBinding(binding),
                      onCommit: binding.write,
                    );
                  },
                )
              else
                _mount<num>(
                  surface.number('blockHeight', label: 'Cuánto'),
                  (binding) {
                    final value =
                        (binding.value?.toDouble() ?? 420.0).clamp(220, 1600);
                    return _EditorSlider(
                      label: '',
                      value: value.toDouble(),
                      min: 220,
                      max: 1600,
                      divisions: 69,
                      valueLabel: '${value.toStringAsFixed(0)} px',
                      transactionIdentity: (provider, binding.scopeKey),
                      asyncBinding: _asyncFieldBinding(binding),
                      onCommit: binding.write,
                    );
                  },
                ),
            ],
          ),
          _CollapsibleSection(
            title: 'Fondo',
            initiallyExpanded: false,
            children: [
              _mount<String>(
                surface.color('backgroundColor', label: 'Color'),
                (binding) => WebsiteColorPickerField(
                  label: '',
                  value: binding.value ?? '#FFFFFF',
                  allowAlpha: true,
                  asyncBinding: _asyncFieldBinding(binding),
                  onChanged: binding.write,
                ),
              ),
              const SizedBox(height: 12),
              _mount<String>(
                surface.text(
                  'backgroundImageUrl',
                  label: 'Foto',
                  type: WebsiteBlockFieldType.image,
                ),
                (binding) => _ImagePicker(
                  currentUrl: binding.value ?? '',
                  asyncBinding: _asyncFieldBinding(binding),
                  onChanged: binding.write,
                ),
              ),
              if (backgroundImageUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                _focalControl(
                  surface: surface,
                  imageUrl: backgroundImageUrl,
                  label: 'Encuadre de la foto',
                ),
                const SizedBox(height: 12),
                _mount<String>(
                  surface.text(
                    'backgroundImageAltText',
                    label: 'Texto alternativo',
                  ),
                  help: 'Lo que dice la foto para Google y los lectores de '
                      'pantalla.',
                  (binding) => _EditorTextField(
                    label: '',
                    value: binding.value ?? '',
                    asyncBinding: _asyncFieldBinding(binding),
                    onChanged: binding.write,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _mount<String>(
                surface.text(
                  'backgroundVideoUrl',
                  label: 'Video',
                  type: WebsiteBlockFieldType.video,
                ),
                help: 'Con video, la foto queda mientras carga.',
                (binding) => _VideoPicker(
                  currentUrl: binding.value ?? '',
                  asyncBinding: _asyncFieldBinding(binding),
                  onChanged: (url) => binding.writeMany(<String, Object?>{
                    'backgroundVideoUrl': url,
                    if (url.isNotEmpty) 'backgroundYoutubeId': '',
                  }),
                ),
              ),
              const SizedBox(height: 8),
              _mount<String>(
                surface.text(
                  'backgroundYoutubeId',
                  label: 'Video de YouTube',
                ),
                (binding) => _EditorTextField(
                  label: '',
                  value: binding.value ?? '',
                  asyncBinding: _asyncFieldBinding(binding),
                  onChanged: (v) => binding.write(_youtubeIdOf(v)),
                  hint: 'Enlace de YouTube',
                ),
              ),
              const SizedBox(height: 12),
              _mount<String>(
                surface.text(
                  'backgroundFit',
                  label: 'Cómo calza',
                  type: WebsiteBlockFieldType.select,
                ),
                (binding) => _EditorDropdown(
                  label: '',
                  value: binding.value ?? 'cover',
                  options: const [
                    ('cover', 'Llena el bloque'),
                    ('contain', 'Entera'),
                  ],
                  onChanged: binding.write,
                ),
              ),
              const SizedBox(height: 12),
              _mount<bool>(
                surface.boolean('overlayEnabled', label: 'Oscurecer'),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? false,
                  onChanged: binding.write,
                ),
              ),
              if (overlayEnabled) ...[
                const SizedBox(height: 12),
                _mount<String>(
                  surface.color('overlayColor', label: 'Con qué color'),
                  (binding) => WebsiteColorPickerField(
                    label: '',
                    value: binding.value ?? '#000000',
                    allowAlpha: false,
                    asyncBinding: _asyncFieldBinding(binding),
                    onChanged: binding.write,
                  ),
                ),
                const SizedBox(height: 12),
                _mount<num>(
                  surface.number('overlayOpacity', label: 'Cuánto'),
                  (binding) {
                    final value =
                        (binding.value?.toDouble() ?? 0.35).clamp(0.0, 0.9);
                    return _EditorSlider(
                      label: '',
                      value: value,
                      min: 0.0,
                      max: 0.9,
                      divisions: 18,
                      valueLabel: '${(value * 100).round()} %',
                      transactionIdentity: (provider, binding.scopeKey),
                      asyncBinding: _asyncFieldBinding(binding),
                      onCommit: binding.write,
                    );
                  },
                ),
              ],
            ],
          ),
          _CollapsibleSection(
            title: 'Cuadrícula',
            initiallyExpanded: false,
            children: [
              _mount<bool>(
                surface.boolean('showGrid', label: 'A la vista'),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? true,
                  onChanged: binding.write,
                ),
              ),
              const SizedBox(height: 12),
              _mount<bool>(
                surface.boolean('snap', label: 'Las capas se pegan a ella'),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? true,
                  onChanged: binding.write,
                ),
              ),
              const SizedBox(height: 12),
              _mount<num>(
                surface.number('gridSize', label: 'Tamaño'),
                (binding) {
                  final value = (binding.value?.toDouble() ?? 8.0).clamp(4, 24);
                  return _EditorSlider(
                    label: '',
                    value: value.toDouble(),
                    min: 4,
                    max: 24,
                    divisions: 20,
                    valueLabel: '${value.toStringAsFixed(0)} px',
                    transactionIdentity: (provider, binding.scopeKey),
                    asyncBinding: _asyncFieldBinding(binding),
                    onCommit: binding.write,
                  );
                },
              ),
              const SizedBox(height: 12),
              _mount<num>(
                surface.number('snapDistance', label: 'Alcance'),
                help: 'A qué distancia de una línea se pega una capa.',
                (binding) {
                  final value = (binding.value?.toDouble() ?? 6.0).clamp(2, 16);
                  return _EditorSlider(
                    label: '',
                    value: value.toDouble(),
                    min: 2,
                    max: 16,
                    divisions: 14,
                    valueLabel: '${value.toStringAsFixed(0)} px',
                    transactionIdentity: (provider, binding.scopeKey),
                    asyncBinding: _asyncFieldBinding(binding),
                    onCommit: binding.write,
                  );
                },
              ),
            ],
          ),
        ],

        // ========== CANVAS-WIDE LAYOUT POLICY ==========
        if (!selectedElementOnly)
          _CollapsibleSection(
            title: 'Lienzo',
            initiallyExpanded: false,
            children: [
              // The width the layers are placed in, one per view like their
              // geometry: a tablet laid out in 768 instead of shrinking the
              // desktop's 1200, whose text keeps its size while the rest
              // shrinks. Ignores partial input: typing «768» passes 7 and 76.
              _mount<num>(
                surface.number('designWidth', label: 'Ancho de diseño'),
                (binding) => _EditorTextField(
                  label: '',
                  value: (binding.value?.toDouble() ??
                          _kCanvasReferenceDesignWidth)
                      .toStringAsFixed(0),
                  asyncBinding: _asyncFieldBinding(binding),
                  onChanged: (v) {
                    final parsed = double.tryParse(v.trim());
                    if (parsed == null || parsed < _kCanvasMinDesignWidth) {
                      return;
                    }
                    binding.write(
                      parsed
                          .clamp(
                            _kCanvasMinDesignWidth,
                            _kCanvasMaxDesignWidth,
                          )
                          .roundToDouble(),
                    );
                  },
                ),
                help: 'En una pantalla más angosta las capas se achican en '
                    'proporción; en una más ancha se centran.',
              ),
              const SizedBox(height: 10),
              _mount<bool>(
                surface.boolean(
                  'scaleText',
                  label: 'La letra se achica con las capas',
                ),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? false,
                  onChanged: binding.write,
                ),
              ),
              _mount<bool>(
                surface.boolean(
                  'constrainElementsToSafeArea',
                  label: 'Capas dentro de los márgenes',
                ),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? true,
                  onChanged: binding.write,
                ),
              ),
              if (slideIndex != null) ...[
                _mount<String>(
                  surface.text(
                    'navTone',
                    label: 'Contador del carrusel',
                    type: WebsiteBlockFieldType.select,
                  ),
                  (binding) => VbSegmented<String>(
                    value: binding.value == 'dark' ? 'dark' : 'light',
                    options: const [
                      VbSegmentedOption(value: 'light', label: 'Claro'),
                      VbSegmentedOption(value: 'dark', label: 'Oscuro'),
                    ],
                    onChanged: binding.write,
                  ),
                ),
                const SizedBox(height: 4),
                _mount<bool>(
                  surface.boolean('navPlate', label: 'Contador con fondo'),
                  (binding) => _EditorToggle(
                    label: '',
                    value: binding.value ?? false,
                    onChanged: binding.write,
                  ),
                ),
              ],
            ],
          ),

        // ========== ELEMENT EDITOR (when element is selected) ==========
        if (active != null &&
            (inspectorSection == null ||
                inspectorSection == _InspectorSection.layout)) ...[
          _PanelGroup(
            title: 'Posición y tamaño',
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _measure(surface, active, 'x', 'X', rest: 0)),
                  const SizedBox(width: 10),
                  Expanded(child: _measure(surface, active, 'y', 'Y', rest: 0)),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _measure(surface, active, 'w', 'Ancho',
                        rest: 200, min: 40, max: 2000),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _measure(surface, active, 'h', 'Alto',
                        rest: 56, min: 30, max: 2000),
                  ),
                ],
              ),
              _mount<num>(
                surface.number('rotation',
                    label: 'Rotación', layerId: active.id),
                (binding) {
                  final value =
                      (binding.value?.toDouble() ?? 0).clamp(-180, 180);
                  return _EditorSlider(
                    label: '',
                    value: value.toDouble(),
                    min: -180,
                    max: 180,
                    divisions: 360,
                    valueLabel: '${value.toStringAsFixed(0)}°',
                    transactionIdentity: (provider, binding.scopeKey),
                    asyncBinding: _asyncFieldBinding(binding),
                    onCommit: binding.write,
                  );
                },
              ),
              // ONE typed visibility. The contradictory `hideOnMobile` /
              // `showOnMobile` pair is neither written nor offered: what a
              // viewport owns is this property's own override.
              _mount<bool>(
                surface.boolean(
                  WebsiteCanvasResponsivePolicy.visibleKey,
                  label: 'Visible',
                  layerId: active.id,
                ),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? true,
                  onChanged: binding.write,
                ),
              ),
              _mount<bool>(
                surface.boolean('locked',
                    label: 'Bloqueada', layerId: active.id),
                (binding) => _EditorToggle(
                  label: '',
                  value: binding.value ?? false,
                  onChanged: binding.write,
                ),
                help: 'En la página no se mueve ni se estira.',
              ),
            ],
          ),
          _buildElementArrangeControls(surface, active),
        ],
        if (active != null &&
            (inspectorSection == null ||
                inspectorSection == _InspectorSection.content ||
                inspectorSection == _InspectorSection.style)) ...[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (activeType == 'text')
                ..._buildTextLayerControls(surface, active)
              else if (activeType == 'button')
                ..._buildButtonLayerControls(surface, active)
              else if (activeType == 'image')
                ..._buildImageLayerControls(surface, active)
              else if (activeType == 'shape')
                ..._buildShapeLayerControls(surface, active)
              else if (activeType == 'product')
                ..._buildProductLayerControls(surface, active)
              else if (activeType == 'productsGallery')
                ..._buildGalleryLayerControls(surface, active),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _buildTextLayerControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
  ) {
    final id = active.id;
    return <Widget>[
      if (inspectorSection != _InspectorSection.style) ...[
        _mount<String>(
          surface.text('text', label: 'Texto', layerId: id),
          (binding) => _EditorTextField(
            label: '',
            value: binding.value ?? '',
            asyncBinding: _asyncFieldBinding(binding),
            onChanged: binding.write,
            maxLines: 3,
          ),
        ),
        ..._buildCatalogPriceControls(
          surface,
          active,
          words: (active.data['text'] ?? '').toString(),
        ),
      ],
      if (inspectorSection != _InspectorSection.content) ...[
        _mount<num>(
          surface.number('fontSize', label: 'Tamaño fuente', layerId: id),
          (binding) {
            // Up to 240: a title that goes with the canvas is set in design
            // units, and a banner's is far larger than a paragraph's.
            final value = (binding.value?.toDouble() ?? 24).clamp(10, 240);
            return _EditorSlider(
              label: '',
              value: value.toDouble(),
              min: 10,
              max: 240,
              divisions: 230,
              valueLabel: '${value.toStringAsFixed(0)}px',
              transactionIdentity: (provider, binding.scopeKey),
              asyncBinding: _asyncFieldBinding(binding),
              onCommit: binding.write,
            );
          },
        ),
        const SizedBox(height: 12),
        _mount<String>(
          surface.text(
            'fontRole',
            label: 'Tipografía del tema',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: binding.value ?? 'heading',
            options: const [
              ('heading', 'Títulos'),
              ('body', 'Texto general'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<String>(
          surface.text(
            'fontWeight',
            label: 'Peso',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: binding.value ?? 'w600',
            options: const [
              ('w400', 'Normal'),
              ('w500', 'Medio'),
              ('w600', 'Semi-bold'),
              ('w700', 'Bold'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<String>(
          surface.text(
            'align',
            label: 'Alineación',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: binding.value ?? 'left',
            options: const [
              ('left', 'Izquierda'),
              ('center', 'Centro'),
              ('right', 'Derecha'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<String>(
          surface.color('color', label: 'Color del texto', layerId: id),
          (binding) => WebsiteColorPickerField(
            label: '',
            value: binding.value ?? '#111111',
            allowAlpha: true,
            asyncBinding: _asyncFieldBinding(binding),
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<num>(
          surface.number('letterSpacing',
              label: 'Espaciado de letras', layerId: id),
          (binding) {
            final value = (binding.value?.toDouble() ?? 0).clamp(-1, 8);
            return _EditorSlider(
              label: '',
              value: value.toDouble(),
              min: -1,
              max: 8,
              divisions: 18,
              valueLabel: value.toStringAsFixed(1),
              transactionIdentity: (provider, binding.scopeKey),
              asyncBinding: _asyncFieldBinding(binding),
              onCommit: binding.write,
            );
          },
        ),
        const SizedBox(height: 12),
        _mount<num>(
          surface.number('lineHeight', label: 'Interlineado', layerId: id),
          (binding) {
            final value = (binding.value?.toDouble() ?? 1.1).clamp(0.8, 2.0);
            return _EditorSlider(
              label: '',
              value: value,
              min: 0.8,
              max: 2.0,
              divisions: 12,
              valueLabel: value.toStringAsFixed(1),
              transactionIdentity: (provider, binding.scopeKey),
              asyncBinding: _asyncFieldBinding(binding),
              onCommit: binding.write,
            );
          },
        ),
        const SizedBox(height: 12),
        _mount<bool>(
          surface.boolean('uppercase', label: 'MAYÚSCULAS', layerId: id),
          (binding) => _EditorToggle(
            label: '',
            value: binding.value ?? false,
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<num>(
          surface.number('skew', label: 'Inclinación', layerId: id),
          (binding) {
            final value = (binding.value?.toDouble() ?? 0).clamp(-20, 20);
            return _EditorSlider(
              label: '',
              value: value.toDouble(),
              min: -20,
              max: 20,
              divisions: 40,
              valueLabel: '${value.toStringAsFixed(0)}°',
              transactionIdentity: (provider, binding.scopeKey),
              asyncBinding: _asyncFieldBinding(binding),
              onCommit: binding.write,
            );
          },
        ),
        const SizedBox(height: 12),
        _mount<bool>(
          surface.boolean(
            'heading',
            label: 'Es el título de la diapositiva',
            layerId: id,
          ),
          help: 'No cambia cómo se ve: lo marca como título para Google y los '
              'lectores de pantalla. Uno por diapositiva o sección.',
          (binding) => _EditorToggle(
            label: '',
            value: binding.value ?? false,
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _animationControl(surface, id),
      ],
    ];
  }

  List<Widget> _buildButtonLayerControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
  ) {
    final id = active.id;
    final data = active.data;
    final inheritTheme = data['inheritTheme'] != false;
    // The action as PERSISTED, for the companion that must stay common.
    //
    // Resolved as a whole action rather than read off `style`: a layer written
    // before the direct keys existed carries its presentation only inside the
    // structured `actions`, and asking for `style` alone would answer "filled"
    // for it. Editing just the wording would then rewrite an `outline` button
    // as a solid one — a silent change to the SHARED presentation, which is
    // exactly what this split exists to prevent.
    final shared = surface.sharedLayer(id) ?? data;
    final sharedAction = WebsiteActionValue.resolvePrimary(
          shared,
          labelKeys: const ['label'],
          hrefKeys: const ['link'],
          variantKeys: const ['style'],
          defaultLabel: 'Botón',
          defaultHref: '/',
        ) ??
        const WebsiteActionValue(label: 'Botón', href: '/');
    final sharedVariant = sharedAction.variant;
    return <Widget>[
      // Content is the shared half of the action — the words and the
      // destination — and it is edited WITHOUT the variant selector.
      //
      // `label` and `link` are `sharedOnly`; `style` is `responsiveOptional`.
      // One editor writing all three would drag presentation into whatever
      // scope the shared half writes at, so a phone edit of the wording would
      // silently stamp the phone's variant onto the common base. The variant
      // therefore lives under Apariencia with its own binding, and the
      // `actions` mirror is rebuilt from the layer's SHARED variant so the
      // mirror never records a projected phone value as the common one.
      if (inspectorSection != _InspectorSection.style) ...[
        _mount<String>(
          surface.text('label', label: 'Texto y destino', layerId: id),
          (binding) => WebsiteActionEditor(
            title: '',
            showVariant: false,
            asyncBinding: _asyncFieldBinding(binding),
            // Label, destination and variant are all shared for this layer, so
            // the editor shows the shared action itself.
            value: sharedAction,
            onChanged: (action) => binding.writeMany(<String, Object?>{
              'label': action.label,
              'link': action.href,
              'actions': WebsiteActionValue.mergePrimary(
                shared['actions'],
                action.copyWith(variant: sharedVariant),
              ),
            }),
          ),
        ),
        ..._buildCatalogPriceControls(
          surface,
          active,
          words: sharedAction.label,
        ),
      ],
      if (inspectorSection != _InspectorSection.content) ...[
        _mount<String>(
          surface.text(
            'style',
            label: 'Estilo del botón',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: WebsiteActionVariant.fromStorage(binding.value).storageValue,
            options: const [
              ('filled', 'Sólido'),
              ('outline', 'Contorno'),
              ('text', 'Solo texto'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<bool>(
          surface.boolean('inheritTheme',
              label: 'Usar estilo global del tema', layerId: id),
          (binding) => _EditorToggle(
            label: '',
            value: binding.value ?? true,
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<String>(
          surface.text(
            'icon',
            label: 'Ícono',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: switch (binding.value) {
              'whatsapp' => 'whatsapp',
              'arrow' => 'arrow',
              _ => 'none',
            },
            options: const [
              ('none', 'Sin ícono'),
              ('whatsapp', 'WhatsApp (antes del texto)'),
              ('arrow', 'Flecha (después del texto)'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<bool>(
          surface.boolean('underline', label: 'Subrayado', layerId: id),
          (binding) => _EditorToggle(
            label: '',
            value: binding.value ?? false,
            onChanged: binding.write,
          ),
        ),
        if (!inheritTheme) ...[
          const SizedBox(height: 12),
          _mount<num>(
            surface.number('fontSize', label: 'Tamaño del texto', layerId: id),
            (binding) {
              final value = (binding.value?.toDouble() ?? 14).clamp(10, 40);
              return _EditorSlider(
                label: '',
                value: value.toDouble(),
                min: 10,
                max: 40,
                divisions: 30,
                valueLabel: '${value.toStringAsFixed(0)}px',
                transactionIdentity: (provider, binding.scopeKey),
                asyncBinding: _asyncFieldBinding(binding),
                onCommit: binding.write,
              );
            },
          ),
          const SizedBox(height: 12),
          _mount<String>(
            surface.text(
              'fontWeight',
              label: 'Peso',
              layerId: id,
              type: WebsiteBlockFieldType.select,
            ),
            (binding) => _EditorDropdown(
              label: '',
              value: binding.value ?? 'w600',
              options: const [
                ('w400', 'Normal'),
                ('w500', 'Medio'),
                ('w600', 'Semi-bold'),
                ('w700', 'Bold'),
              ],
              onChanged: binding.write,
            ),
          ),
          const SizedBox(height: 12),
          _mount<String>(
            surface.color('bgColor', label: 'Color del botón', layerId: id),
            (binding) => WebsiteColorPickerField(
              label: '',
              value: binding.value ?? '#123F68',
              allowAlpha: true,
              asyncBinding: _asyncFieldBinding(binding),
              onChanged: binding.write,
            ),
          ),
          const SizedBox(height: 12),
          _mount<String>(
            surface.color('fgColor', label: 'Color del texto', layerId: id),
            (binding) => WebsiteColorPickerField(
              label: '',
              value: binding.value ?? '#FFFFFF',
              allowAlpha: true,
              asyncBinding: _asyncFieldBinding(binding),
              onChanged: binding.write,
            ),
          ),
          const SizedBox(height: 12),
          _mount<num>(
            surface.number('radius', label: 'Radio', layerId: id),
            (binding) {
              final value = (binding.value?.toDouble() ?? 12).clamp(0, 32);
              return _EditorSlider(
                label: '',
                value: value.toDouble(),
                min: 0,
                max: 32,
                divisions: 32,
                valueLabel: '${value.toStringAsFixed(0)}px',
                transactionIdentity: (provider, binding.scopeKey),
                asyncBinding: _asyncFieldBinding(binding),
                onCommit: binding.write,
              );
            },
          ),
          const SizedBox(height: 12),
          _mount<bool>(
            surface.boolean('shadow', label: 'Sombra', layerId: id),
            (binding) => _EditorToggle(
              label: '',
              value: binding.value ?? false,
              onChanged: binding.write,
            ),
          ),
          const SizedBox(height: 12),
          _mount<bool>(
            surface.boolean('uppercase', label: 'MAYÚSCULAS', layerId: id),
            (binding) => _EditorToggle(
              label: '',
              value: binding.value ?? false,
              onChanged: binding.write,
            ),
          ),
          const SizedBox(height: 12),
          _mount<num>(
            surface.number('letterSpacing',
                label: 'Espacio entre letras', layerId: id),
            (binding) {
              final value = (binding.value?.toDouble() ?? 0.0).clamp(0, 6);
              return _EditorSlider(
                label: '',
                value: value.toDouble(),
                min: 0,
                max: 6,
                divisions: 12,
                valueLabel: value.toStringAsFixed(1),
                transactionIdentity: (provider, binding.scopeKey),
                asyncBinding: _asyncFieldBinding(binding),
                onCommit: binding.write,
              );
            },
          ),
        ],
        const SizedBox(height: 12),
        _animationControl(surface, id),
      ],
    ];
  }

  List<Widget> _buildImageLayerControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
  ) {
    final id = active.id;
    final data = active.data;
    final productId = (data['productId'] ?? '').toString();
    final imageUrl = (data['imageUrl'] ?? '').toString();
    return <Widget>[
      if (inspectorSection != _InspectorSection.style) ...[
        _mount<String>(
          surface.text(
            'imageUrl',
            label: 'Foto',
            layerId: id,
            type: WebsiteBlockFieldType.image,
          ),
          (binding) => _ImagePicker(
            currentUrl: binding.value ?? '',
            allowProductLink: true,
            asyncBinding: _asyncFieldBinding(binding),
            onAssetChanged: (selection) => binding.writeMany(<String, Object?>{
              'imageUrl': selection.publicUrl,
              if (selection.linksProduct) ...<String, Object?>{
                'productId': selection.productId ?? '',
                'imageSource':
                    selection.productImageIndex == 0 ? 'product' : 'manual',
              } else ...<String, Object?>{
                if (selection.comesFromProduct) 'productId': '',
                'imageSource': 'manual',
              },
            }),
          ),
        ),
        const SizedBox(height: 12),
        _mount<String>(
          surface.text('productId', label: 'Producto', layerId: id),
          help: 'Al tocar la foto se abre su página.',
          (binding) => _CanvasProductSelector(
            currentProductId: binding.value ?? '',
            asyncBinding: _asyncFieldBinding(binding),
            onChanged: (next) => binding.writeMany(<String, Object?>{
              'productId': next,
              'imageSource': next.isEmpty ? 'manual' : 'product',
            }),
          ),
        ),
        if (productId.isNotEmpty) ...[
          const SizedBox(height: 12),
          _mount<String>(
            surface.text(
              'imageSource',
              label: 'Qué foto se ve',
              layerId: id,
              type: WebsiteBlockFieldType.select,
            ),
            help: 'La del producto cambia sola con la de Inventario.',
            (binding) => _EditorDropdown(
              label: '',
              value: binding.value ?? 'product',
              options: const [
                ('product', 'La del producto'),
                ('manual', 'Imagen seleccionada / recorte'),
              ],
              onChanged: binding.write,
            ),
          ),
        ],
        const SizedBox(height: 12),
        _mount<String>(
          surface.text('altText', label: 'Texto alternativo', layerId: id),
          (binding) => _EditorTextField(
            label: '',
            value: binding.value ?? '',
            asyncBinding: _asyncFieldBinding(binding),
            onChanged: binding.write,
          ),
        ),
      ],
      if (inspectorSection != _InspectorSection.content) ...[
        _mount<String>(
          surface.text(
            'fit',
            label: 'Cómo calza',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: binding.value ?? 'cover',
            options: const [
              ('cover', 'Llena el cuadro'),
              ('contain', 'Entera'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _focalControl(
          surface: surface,
          imageUrl: imageUrl,
          label: 'Encuadre de la imagen',
          layerId: id,
        ),
        const SizedBox(height: 12),
        _mount<num>(
          surface.number('radius', label: 'Radio', layerId: id),
          (binding) {
            final value = (binding.value?.toDouble() ?? 12).clamp(0, 32);
            return _EditorSlider(
              label: '',
              value: value.toDouble(),
              min: 0,
              max: 32,
              divisions: 32,
              valueLabel: '${value.toStringAsFixed(0)}px',
              transactionIdentity: (provider, binding.scopeKey),
              asyncBinding: _asyncFieldBinding(binding),
              onCommit: binding.write,
            );
          },
        ),
        const SizedBox(height: 12),
        _animationControl(surface, id),
      ],
    ];
  }

  List<Widget> _buildShapeLayerControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
  ) {
    final id = active.id;
    final shape = (active.data['shape'] ?? 'rectangle').toString();
    return <Widget>[
      if (inspectorSection != _InspectorSection.style)
        _mount<String>(
          surface.text(
            'shape',
            label: 'Forma',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: binding.value ?? 'rectangle',
            options: const [
              ('rectangle', 'Rectángulo'),
              ('ellipse', 'Elipse'),
            ],
            onChanged: binding.write,
          ),
        ),
      if (inspectorSection != _InspectorSection.content) ...[
        _mount<String>(
          surface.color('fillColor', label: 'Color de relleno', layerId: id),
          (binding) => WebsiteColorPickerField(
            label: '',
            value: binding.value ?? '#1F2937',
            allowAlpha: true,
            asyncBinding: _asyncFieldBinding(binding),
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<String>(
          surface.color('borderColor', label: 'Color de borde', layerId: id),
          (binding) => WebsiteColorPickerField(
            label: '',
            value: binding.value ?? '#1F2937',
            allowAlpha: true,
            asyncBinding: _asyncFieldBinding(binding),
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<num>(
          surface.number('borderWidth', label: 'Borde', layerId: id),
          (binding) {
            final value = (binding.value?.toDouble() ?? 0).clamp(0, 16);
            return _EditorSlider(
              label: '',
              value: value.toDouble(),
              min: 0,
              max: 16,
              divisions: 16,
              valueLabel: '${value.toStringAsFixed(0)}px',
              transactionIdentity: (provider, binding.scopeKey),
              asyncBinding: _asyncFieldBinding(binding),
              onCommit: binding.write,
            );
          },
        ),
        const SizedBox(height: 12),
        if (shape == 'rectangle')
          _mount<num>(
            surface.number('radius', label: 'Radio', layerId: id),
            (binding) {
              final value = (binding.value?.toDouble() ?? 0).clamp(0, 80);
              return _EditorSlider(
                label: '',
                value: value.toDouble(),
                min: 0,
                max: 80,
                divisions: 40,
                valueLabel: '${value.toStringAsFixed(0)}px',
                transactionIdentity: (provider, binding.scopeKey),
                asyncBinding: _asyncFieldBinding(binding),
                onCommit: binding.write,
              );
            },
          ),
      ],
    ];
  }

  /// «Precio del catálogo» of a text or a button: the products its
  /// `{precio}` is read from ([WebsiteCatalogPrice]) and, with more than
  /// one, whether they add up (a pack) or the cheapest counts (a «desde»).
  /// [words] are the layer's, to say what the site shows of them today.
  List<Widget> _buildCatalogPriceControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active, {
    required String words,
  }) {
    final id = active.id;
    final ids = WebsiteCatalogPrice.productIds(active.data);
    final quantities = WebsiteCatalogPrice.quantities(active.data);
    return <Widget>[
      const SizedBox(height: 14),
      _CollapsibleSection(
        key: ValueKey<String>('website-layer-price-$id'),
        title: 'Precio del catálogo',
        // Also where the words ask for a price nothing gives: it says so.
        initiallyExpanded: ids.isNotEmpty || WebsiteCatalogPrice.asksFor(words),
        children: [
          _mount<List<String>>(
            surface.field<List<String>>(
              WebsiteCatalogPrice.productIdsKey,
              label: 'De qué productos',
              layerId: id,
              decode: WebsiteResponsiveScalarBinding.decodeStringList,
            ),
            (binding) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CanvasProductsMultiSelector(
                  selectedIds: binding.value ?? const <String>[],
                  asyncBinding: _asyncFieldBinding(binding),
                  onConfirm: binding.write,
                  quantities: quantities,
                  // Both keys belong to the layer, shared by every screen:
                  // one write, as the action editor writes its label and
                  // link.
                  onQuantity: (productId, quantity) {
                    final next = Map<String, int>.of(quantities);
                    if (quantity <= 1) {
                      next.remove(productId);
                    } else {
                      next[productId] =
                          quantity.clamp(2, WebsiteCatalogPrice.maxQuantity);
                    }
                    binding.writeMany(<String, Object?>{
                      WebsiteCatalogPrice.quantitiesKey: next,
                    });
                  },
                ),
                _CanvasCatalogPriceStatus(
                  productIds: ids,
                  quantities: quantities,
                  mode: WebsiteCatalogPrice.mode(active.data),
                  asked: WebsiteCatalogPrice.asksFor(words),
                ),
              ],
            ),
            help: 'Va donde el texto dice ${WebsiteCatalogPrice.placeholder}, '
                'y cambia solo con el catálogo.',
          ),
          if (ids.length > 1) ...[
            const SizedBox(height: 12),
            _mount<String>(
              surface.text(
                WebsiteCatalogPrice.modeKey,
                label: 'Con varios productos',
                layerId: id,
                type: WebsiteBlockFieldType.select,
              ),
              (binding) => _EditorDropdown(
                label: '',
                value: binding.value == WebsiteCatalogPrice.lowest
                    ? WebsiteCatalogPrice.lowest
                    : WebsiteCatalogPrice.sum,
                options: const [
                  (WebsiteCatalogPrice.sum, 'La suma de todos (un pack)'),
                  (WebsiteCatalogPrice.lowest, 'El más barato (un «desde»)'),
                ],
                onChanged: binding.write,
              ),
            ),
          ],
        ],
      ),
    ];
  }

  List<Widget> _buildProductLayerControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
  ) {
    final id = active.id;
    return <Widget>[
      if (inspectorSection != _InspectorSection.style) ...[
        _mount<String>(
          surface.text('productId', label: 'Producto', layerId: id),
          (binding) => _CanvasProductSelector(
            currentProductId: binding.value ?? '',
            asyncBinding: _asyncFieldBinding(binding),
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<bool>(
          surface.boolean('showPrice', label: 'Mostrar precio', layerId: id),
          (binding) => _EditorToggle(
            label: '',
            value: binding.value ?? true,
            onChanged: binding.write,
          ),
        ),
      ],
      if (inspectorSection != _InspectorSection.content)
        _animationControl(surface, id),
    ];
  }

  List<Widget> _buildGalleryLayerControls(
    _CanvasSurface surface,
    WebsiteCanvasLayerProjection active,
  ) {
    final id = active.id;
    final data = active.data;
    final mode = (data['mode'] ?? 'latest').toString();
    final layout = (data['layout'] ?? 'grid').toString();
    return <Widget>[
      if (inspectorSection != _InspectorSection.style) ...[
        _mount<String>(
          surface.text(
            'mode',
            label: 'Modo',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: binding.value ?? 'latest',
            options: const [
              ('latest', 'Últimos publicados'),
              ('manual', 'Los que elijas'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        _mount<num>(
          surface.number('maxProducts', label: 'Máx productos', layerId: id),
          (binding) {
            final value = (binding.value?.toDouble() ?? 6).clamp(1, 24);
            return _EditorSlider(
              label: '',
              value: value.toDouble(),
              min: 1,
              max: 24,
              divisions: 23,
              valueLabel: '${value.round()}',
              transactionIdentity: (provider, binding.scopeKey),
              asyncBinding: _asyncFieldBinding(binding),
              onCommit: (v) => binding.write(v.round()),
            );
          },
        ),
        if (mode == 'manual') ...[
          const SizedBox(height: 12),
          _mount<List<String>>(
            surface.field<List<String>>(
              'productIds',
              label: 'Productos',
              layerId: id,
              decode: WebsiteResponsiveScalarBinding.decodeStringList,
            ),
            (binding) => _CanvasProductsMultiSelector(
              selectedIds: binding.value ?? const <String>[],
              asyncBinding: _asyncFieldBinding(binding),
              onConfirm: binding.write,
            ),
          ),
        ],
      ],
      if (inspectorSection != _InspectorSection.content) ...[
        _mount<String>(
          surface.text(
            'layout',
            label: 'Diseño',
            layerId: id,
            type: WebsiteBlockFieldType.select,
          ),
          (binding) => _EditorDropdown(
            label: '',
            value: binding.value ?? 'grid',
            options: const [
              ('grid', 'Cuadrícula'),
              ('carousel', 'Carrusel'),
            ],
            onChanged: binding.write,
          ),
        ),
        const SizedBox(height: 12),
        if (layout == 'grid')
          _mount<num>(
            surface.number('columns', label: 'Columnas', layerId: id),
            (binding) {
              final value = (binding.value?.toDouble() ?? 3).clamp(1, 4);
              return _EditorSlider(
                label: '',
                value: value.toDouble(),
                min: 1,
                max: 4,
                divisions: 3,
                valueLabel: '${value.round()}',
                transactionIdentity: (provider, binding.scopeKey),
                asyncBinding: _asyncFieldBinding(binding),
                onCommit: (v) => binding.write(v.round()),
              );
            },
          )
        else
          _mount<num>(
            surface.number('cardWidth', label: 'Ancho tarjeta', layerId: id),
            (binding) {
              final value = (binding.value?.toDouble() ?? 300).clamp(220, 380);
              return _EditorSlider(
                label: '',
                value: value.toDouble(),
                min: 220,
                max: 380,
                divisions: 32,
                valueLabel: '${value.toStringAsFixed(0)}px',
                transactionIdentity: (provider, binding.scopeKey),
                asyncBinding: _asyncFieldBinding(binding),
                onCommit: binding.write,
              );
            },
          ),
        const SizedBox(height: 12),
        _animationControl(surface, id),
      ],
    ];
  }

  Widget _animationControl(_CanvasSurface surface, String layerId) {
    return _mount<String>(
      surface.text(
        'anim',
        label: 'Animación',
        layerId: layerId,
        type: WebsiteBlockFieldType.select,
      ),
      (binding) => _EditorDropdown(
        label: '',
        value: binding.value ?? 'none',
        options: const [
          ('none', 'Ninguna'),
          ('fade', 'Fade'),
          ('fadeUp', 'Fade up'),
        ],
        onChanged: binding.write,
      ),
    );
  }

  static String _youtubeIdOf(String raw) {
    if (!raw.contains('youtube.com') && !raw.contains('youtu.be')) return raw;
    final regExp = RegExp(
      r'^.*((youtu.be\/)|(v\/)|(\/u\/\w\/)|(embed\/)|(watch\?))\??v?=?([^#&?]*).*',
    );
    final match = regExp.firstMatch(raw);
    if (match != null && match.groupCount >= 7) {
      final extracted = match.group(7);
      if (extracted != null && extracted.isNotEmpty) return extracted;
    }
    return raw;
  }
}

/// «Capas»: what a canvas is made of, from the front to the back, as the
/// previewed device draws it. A touch takes one in hand; under the pointer
/// it is hidden, locked, copied or thrown away.
class _CanvasLayers extends StatefulWidget {
  const _CanvasLayers({
    required this.blockId,
    required this.slideIndex,
    required this.provider,
    required this.onAdd,
    required this.onDuplicate,
    required this.onPick,
    required this.activeId,
  });

  final String blockId;
  final int? slideIndex;
  final WebsiteEditModeProvider provider;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onDuplicate;
  final ValueChanged<String> onPick;
  final String? activeId;

  @override
  State<_CanvasLayers> createState() => _CanvasLayersState();
}

class _CanvasLayersState extends State<_CanvasLayers> {
  /// How many are in sight until the rest is asked for.
  static const _few = 8;
  bool _all = false;

  static IconData _icon(String type) => switch (type) {
        'text' => Icons.text_fields_rounded,
        'button' => Icons.smart_button_rounded,
        'image' => Icons.image_outlined,
        'shape' => Icons.rectangle_outlined,
        'product' => Icons.inventory_2_outlined,
        'productsGallery' => Icons.grid_view_rounded,
        _ => Icons.layers_outlined,
      };

  static String _name(Map<String, dynamic> layer) {
    final type = layer['type']?.toString() ?? '';
    for (final key in const ['name', 'text', 'label', 'title', 'altText']) {
      final words =
          (layer[key]?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (words.isNotEmpty) return words;
    }
    return switch (type) {
      'text' => 'Texto',
      'button' => 'Botón',
      'image' => 'Imagen',
      'shape' => 'Forma',
      'product' => 'Producto',
      'productsGallery' => 'Galería de productos',
      _ => 'Capa',
    };
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final document = provider.canvasDocument(
      widget.blockId,
      slideIndex: widget.slideIndex,
    );
    if (document == null) return const SizedBox.shrink();
    final legacy = WebsiteCanvasLegacyInventory.of(document);
    // The list is the PROJECTED one: the rows show what the previewed
    // viewport resolves, in the z-order that viewport really draws. Those it
    // does not draw (another device's) are the last ones.
    final projected = WebsiteCanvasResponsiveDocument.projectLayers(
      data: document,
      viewport: provider.previewViewport,
    ).reversed;
    final layers = [
      ...projected.where((layer) => layer.visible),
      ...projected.where((layer) => !layer.visible),
    ];
    final seen = projected.where((layer) => layer.visible).length;
    final few = seen < _few ? seen : _few;
    final shown = _all || layers.length <= few + 2
        ? layers
        : layers.take(few).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PanelListHead(
          title: 'Capas',
          count: layers.length,
          actions: [
            for (final (type, label) in const [
              ('text', 'Texto'),
              ('button', 'Botón'),
              ('image', 'Imagen'),
              ('shape', 'Forma'),
            ])
              _PanelRowAction(
                key: ValueKey<String>('website-canvas-add-$type'),
                icon: _icon(type),
                tooltip: 'Agregar ${label.toLowerCase()}',
                onPressed: () => widget.onAdd(type),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (final (index, layer) in shown.indexed)
          _row(
            context,
            legacy,
            layer,
            // Two with the same identity (a document to migrate) are two.
            key: shown.take(index).any((each) => each.id == layer.id)
                ? ValueKey<String>('website-canvas-layer-${layer.id}-$index')
                : ValueKey<String>('website-canvas-layer-${layer.id}'),
          ),
        if (shown.length < layers.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey<String>('website-canvas-layers-all'),
              onPressed: () => setState(() => _all = true),
              child: Text('Ver las ${layers.length}'),
            ),
          ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    WebsiteCanvasLegacyInventory legacy,
    WebsiteCanvasLayerProjection layer, {
    required Key key,
  }) {
    final provider = widget.provider;
    final colors = Theme.of(context).colorScheme;
    final id = layer.id;
    final locked = layer.data['locked'] == true;
    final hidden = !layer.visible;
    final selected = id == widget.activeId;

    WebsiteCanvasFieldBinding<bool>? toggle(String propertyKey, String label) =>
        WebsiteCanvasFieldBinding.resolve<bool>(
          provider: provider,
          blockId: widget.blockId,
          slideIndex: widget.slideIndex,
          layerId: id,
          propertyKey: propertyKey,
          label: label,
          decode: WebsiteResponsiveScalarBinding.decodeBoolean,
          type: WebsiteBlockFieldType.toggle,
          legacyInventory: legacy,
        );

    // A value that still reaches this layer through a legacy twin or alias is
    // readable, not writable: which branch the write belongs in is exactly
    // the ambiguity the deliberate migration resolves.
    bool blocked(WebsiteCanvasFieldBinding<bool>? binding) =>
        binding == null ||
        binding.state.status == WebsiteResponsiveFieldStatus.unavailable;
    final visibility =
        toggle(WebsiteCanvasResponsivePolicy.visibleKey, 'Visible');
    final lock = toggle('locked', 'Bloqueada');
    const old = 'Viene de una configuración anterior: primero se migra';

    return _PanelRow(
      key: key,
      title: _name(layer.data),
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Icon(
          _icon(layer.data['type']?.toString() ?? ''),
          size: 16,
          color:
              selected ? websiteEditorAccent(context) : colors.onSurfaceVariant,
        ),
      ),
      mark: !hidden && !locked
          ? null
          : Icon(
              hidden
                  ? Icons.visibility_off_outlined
                  : Icons.lock_outline_rounded,
              size: 14,
              color: colors.onSurfaceVariant,
              semanticLabel: hidden ? 'Oculta' : 'Bloqueada',
            ),
      selected: selected,
      faded: hidden,
      onTap: () => widget.onPick(id),
      actions: [
        _PanelRowAction(
          icon: hidden
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          tooltip: blocked(visibility)
              ? old
              : hidden
                  ? 'Mostrar'
                  : 'Ocultar',
          onPressed:
              blocked(visibility) ? null : () => visibility!.write(hidden),
        ),
        _PanelRowAction(
          icon: locked ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
          tooltip: blocked(lock)
              ? old
              : locked
                  ? 'Desbloquear'
                  : 'Bloquear',
          onPressed: blocked(lock) ? null : () => lock!.write(!locked),
        ),
        _PanelRowAction(
          icon: Icons.copy_outlined,
          tooltip: 'Duplicar',
          onPressed: () => widget.onDuplicate(id),
        ),
        _PanelRowAction(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Eliminar',
          danger: true,
          onPressed: () => provider.removeCanvasLayer(
            widget.blockId,
            id,
            slideIndex: widget.slideIndex,
          ),
        ),
      ],
    );
  }
}

/// One framing control: the resolved value, and the picker on demand.
///
/// Reframing is precision, not a permanently mounted editor — the same
/// disclosure the canonical media row uses.
///
/// The shell is the ONLY label and status here: the picker is mounted with
/// `label: null`, so nothing calls a desktop value "móvil", and its own
/// `Centrar` is the only centring action. The picker also runs with
/// `continuousUpdates: false`, so a drag paints locally and persists `x` and
/// `y` once, when the gesture ends — a reframe is one history entry, and a
/// cancelled gesture is none.
class _CanvasFocalField extends StatefulWidget {
  const _CanvasFocalField({
    required this.state,
    required this.imageUrl,
    required this.asyncBinding,
    required this.onChanged,
    this.onCustomize,
    this.onReset,
  });

  final WebsiteResponsiveFieldState<Offset> state;
  final String imageUrl;
  final WebsiteAsyncFieldBinding asyncBinding;
  final void Function(double x, double y) onChanged;
  final VoidCallback? onCustomize;
  final VoidCallback? onReset;

  @override
  State<_CanvasFocalField> createState() => _CanvasFocalFieldState();
}

class _CanvasFocalFieldState extends State<_CanvasFocalField> {
  /// Transient. Reframing is a mode, never published data.
  bool _reframing = false;

  @override
  Widget build(BuildContext context) {
    final focal = widget.state.resolved.value ?? const Offset(0.5, 0.5);
    final blocked =
        widget.state.status == WebsiteResponsiveFieldStatus.unavailable ||
            widget.imageUrl.trim().isEmpty;

    return ResponsiveFieldShell<Offset>(
      state: widget.state,
      onCustomize: widget.onCustomize,
      onReset: widget.onReset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                // The value, in words, while the picker is closed. Open, the
                // picker shows the same pair as its own X/Y chips, so this
                // line steps aside instead of repeating them.
                child: _reframing
                    ? const SizedBox.shrink()
                    : Text(
                        '${(focal.dx * 100).round()}% · '
                        '${(focal.dy * 100).round()}%',
                        style: _PanelLook.label(context),
                      ),
              ),
              TextButton.icon(
                onPressed: blocked
                    ? null
                    : () => setState(() => _reframing = !_reframing),
                icon: const Icon(Icons.crop_free_rounded, size: 16),
                label: Text(_reframing ? 'Listo' : 'Reencuadrar'),
                style: TextButton.styleFrom(
                  foregroundColor: websiteEditorAccent(context),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          if (_reframing && !blocked) ...[
            const SizedBox(height: 8),
            FocalPointPicker(
              imageUrl: widget.imageUrl,
              focalX: focal.dx.clamp(0.0, 1.0),
              focalY: focal.dy.clamp(0.0, 1.0),
              // The shell already said what this field is and where it writes.
              label: null,
              // One drag is one change: local feedback, one atomic write.
              continuousUpdates: false,
              asyncBinding: widget.asyncBinding,
              onChanged: widget.onChanged,
            ),
          ],
        ],
      ),
    );
  }
}

/// The state of a Canvas that still speaks — or used to speak — the old model.
///
/// Design source: project `a0fa3196-6315-4b96-bde7-7cc801e7a74e`, page
/// `Website Builder Responsive Authoring`, turn **t10**, frame **10i · Estados
/// del sistema** (state `documento ambiguo`) and frame **10d · Capas
/// responsive** (badge `Duplicado legacy`). Components: **E-04 VbNotice**
/// (anchored to the content, at most one banner per surface), **E-01
/// VbStatusBadge** (informs, never executes), **A-01** text actions under the
/// rule *DISABLED SIEMPRE EXPLICA*, and **F-06 VbDensity**.
///
/// **Colour and type are not written here.** The notice and the badge already
/// carry the anatomy read from the guide; the actions are plain `TextButton`s,
/// so the theme resolver owns their colour, typography, focus, hover and
/// disabled states in both brightnesses; the explanation lines take
/// `textTheme.bodySmall` and the `neutral` semantic role. A literal here would
/// freeze light mode inside the widget — which is what produced white-on-white
/// text the first time.
///
/// **The only geometry declared** is the vertical rhythm, and it comes from
/// `F-04`'s published scale (2·4·6·8·10·12·14·16·18·24, t10
/// `components_used.F-04`); the action's minimum height is `F-06`'s, resolved
/// by [VbDensity], which forces 48 below 900 px.
///
/// It presents; it never migrates. Every action is a provider command, and
/// expanding the reasons changes nothing at all.
class _CanvasMigrationNotice extends StatefulWidget {
  const _CanvasMigrationNotice({
    required this.status,
    required this.onMigrate,
    required this.onMigrateKeepingLayers,
    required this.onRestore,
  });

  final WebsiteCanvasMigrationStatus status;
  final VoidCallback onMigrate;
  final VoidCallback onMigrateKeepingLayers;
  final VoidCallback onRestore;

  // The surface is private, so these string keys — not the constants — are
  // what a test addresses. They are part of the contract: an action that
  // changes a document has to be findable by identity, not by its wording.
  static const Key migrateKey = Key('canvas-migration-apply');
  static const Key keepDistinctKey = Key('canvas-migration-keep-distinct');
  static const Key restoreKey = Key('canvas-migration-restore');
  static const Key reviewKey = Key('canvas-migration-review');
  static const Key reasonsKey = Key('canvas-migration-reasons');

  /// `F-04` scale — the only dimensions this surface declares.
  static const double _gapSmall = 4;
  static const double _gap = 8;
  static const double _gapSection = 10;

  @override
  State<_CanvasMigrationNotice> createState() => _CanvasMigrationNoticeState();
}

class _CanvasMigrationNoticeState extends State<_CanvasMigrationNotice> {
  /// Transient. Reading the reasons is not a change to the document.
  bool _reasonsExpanded = false;

  /// One sentence per typed finding, naming the layers and the field.
  ///
  /// The code is never shown: an operator cannot act on
  /// `nonComplementaryVisibility`, and the plan forbids leaving this state in
  /// logs or as a raw enum.
  String _reason(WebsiteCanvasMigrationIssue issue) {
    final ids = issue.layerIds.toSet().toList();
    final named = ids.map((id) => '«$id»').join(' y ');
    final field = issue.propertyKey;
    return switch (issue.code) {
      WebsiteCanvasMigrationIssueCode.differingSharedValue =>
        'Las capas $named guardan un valor distinto en «$field». Unirlas '
            'obligaría a elegir cuál gana.',
      WebsiteCanvasMigrationIssueCode.missingPair =>
        'La capa $named no tiene su pareja de la otra versión, así que no hay '
            'nada que unir.',
      WebsiteCanvasMigrationIssueCode.incompatibleType =>
        'Las capas $named son de tipos distintos.',
      WebsiteCanvasMigrationIssueCode.nonComplementaryVisibility =>
        'Las capas $named no se reparten los dispositivos: no queda claro '
            'cuál se ve en cada uno.',
      WebsiteCanvasMigrationIssueCode.uncertainOrder =>
        'Las capas $named declaran su propio orden, y al unirlas habría dos '
            'órdenes en conflicto.',
      WebsiteCanvasMigrationIssueCode.duplicateStem =>
        'Hay más de una capa «${issue.stem}» para el mismo dispositivo.',
      WebsiteCanvasMigrationIssueCode.conflictingIdentity => ids.isEmpty
          ? 'La capa en la posición ${issue.stem.replaceFirst("index:", "")} '
              'no tiene identificador.'
          : 'Dos capas comparten el identificador «${issue.stem}».',
    };
  }

  /// `E-01`: informs, never executes. The word is the channel, not the colour.
  String get _badgeLabel => switch (widget.status.state) {
        WebsiteCanvasMigrationState.safe => 'Configuración anterior',
        WebsiteCanvasMigrationState.ambiguous => 'Revisar',
        WebsiteCanvasMigrationState.blocked => 'Revisar',
        WebsiteCanvasMigrationState.migrated => 'Actualizado',
        WebsiteCanvasMigrationState.canonical => 'Actualizado',
      };

  VbStatusTone get _badgeTone => switch (widget.status.state) {
        WebsiteCanvasMigrationState.safe => VbStatusTone.info,
        WebsiteCanvasMigrationState.ambiguous => VbStatusTone.warning,
        WebsiteCanvasMigrationState.blocked => VbStatusTone.warning,
        WebsiteCanvasMigrationState.migrated => VbStatusTone.success,
        WebsiteCanvasMigrationState.canonical => VbStatusTone.neutral,
      };

  /// `A-01` text action. No local style: the theme resolver owns colour,
  /// typography and every interaction state. `F-06` supplies the one number
  /// that must not be left to Material — the minimum touch target.
  Widget _action({
    required Key key,
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
    required VbDensity density,
  }) {
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: density.controlHeight),
        child: TextButton.icon(
          key: key,
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    if (status.state == WebsiteCanvasMigrationState.canonical) {
      return const SizedBox.shrink();
    }

    final (String title, String body, VbNoticeTone tone) =
        switch (status.state) {
      WebsiteCanvasMigrationState.safe => (
          'Este bloque usa una configuración anterior',
          'Se sigue publicando tal cual. Actualizarla une las capas '
              'duplicadas por dispositivo y se puede deshacer.',
          VbNoticeTone.info,
        ),
      WebsiteCanvasMigrationState.ambiguous => (
          'Este bloque tiene capas duplicadas por dispositivo',
          'Se sigue publicando tal cual. Unirlas es una decisión tuya y se '
              'puede deshacer.',
          VbNoticeTone.warning,
        ),
      WebsiteCanvasMigrationState.blocked => (
          'Este bloque tiene capas sin identidad única',
          'No se puede actualizar desde aquí: sin un identificador propio por '
              'capa no se garantiza a cuál apunta cada cambio ni cómo '
              'deshacerlo. Se sigue publicando tal cual.',
          VbNoticeTone.warning,
        ),
      WebsiteCanvasMigrationState.migrated => (
          'Configuración actualizada',
          'Este bloque ya usa una capa por elemento, con sus diferencias por '
              'dispositivo. Puedes volver a la configuración anterior.',
          VbNoticeTone.success,
        ),
      WebsiteCanvasMigrationState.canonical => ('', '', VbNoticeTone.neutral),
    };

    final reasons = status.issues;
    final showReasons = _reasonsExpanded && reasons.isNotEmpty;
    final density = VbDensity.resolve(context);
    // The explanation lines are body copy of this surface: type from the
    // theme, colour from the neutral semantic role — the same pair the
    // canonical field shell uses for its own help text.
    final bodyStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: VinabikeThemeRoles.of(context).neutral.accent);

    return Container(
      margin: const EdgeInsets.only(
        bottom: _CanvasMigrationNotice._gapSection,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VbStatusBadge(label: _badgeLabel, tone: _badgeTone, dense: true),
          const SizedBox(height: _CanvasMigrationNotice._gap),
          VbNotice(title: title, body: body, tone: tone),
          if (reasons.isNotEmpty) ...[
            const SizedBox(height: _CanvasMigrationNotice._gapSmall),
            _action(
              key: _CanvasMigrationNotice.reviewKey,
              density: density,
              label: showReasons
                  ? 'Ocultar detalle'
                  : status.state == WebsiteCanvasMigrationState.blocked
                      ? 'Revisar identidades'
                      : 'Ver qué impide unirlas',
              icon: showReasons
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              onPressed: () =>
                  setState(() => _reasonsExpanded = !_reasonsExpanded),
            ),
            if (showReasons)
              Padding(
                key: _CanvasMigrationNotice.reasonsKey,
                padding: const EdgeInsets.only(
                  left: _CanvasMigrationNotice._gap,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final issue in reasons) ...[
                      Text('· ${_reason(issue)}', style: bodyStyle),
                      const SizedBox(height: _CanvasMigrationNotice._gapSmall),
                    ],
                  ],
                ),
              ),
          ],
          if (status.canMigrateSafely)
            _action(
              key: _CanvasMigrationNotice.migrateKey,
              density: density,
              label: 'Actualizar configuración',
              icon: Icons.auto_fix_high_rounded,
              onPressed: widget.onMigrate,
            ),
          if (status.canMigrateKeepingLayers) ...[
            _action(
              key: _CanvasMigrationNotice.keepDistinctKey,
              density: density,
              label: 'Conservar capas separadas y actualizar',
              icon: Icons.call_split_rounded,
              onPressed: widget.onMigrateKeepingLayers,
            ),
            Padding(
              padding: const EdgeInsets.only(
                left: _CanvasMigrationNotice._gap,
              ),
              child: Text(
                'Ninguna capa se une ni se descarta: cada una queda por '
                'separado, con lo que ya muestra en cada dispositivo.',
                style: bodyStyle,
              ),
            ),
          ],
          if (status.canRestore)
            _action(
              key: _CanvasMigrationNotice.restoreKey,
              density: density,
              label: 'Restaurar configuración anterior',
              icon: Icons.history_rounded,
              onPressed: widget.onRestore,
            ),
        ],
      ),
    );
  }
}

/// The Canvas inspector on a target that owns no Canvas document yet.
///
/// A slide that is not composed has no layers to show and cannot take one, so
/// the surface says exactly that instead of rendering controls that would
/// silently write nothing.
class _CanvasNotComposedNotice extends StatelessWidget {
  const _CanvasNotComposedNotice();

  @override
  Widget build(BuildContext context) {
    return Text('Sin capas', style: _PanelLook.label(context));
  }
}

/// What the site shows today of a text or a button that takes its price
/// from the catalog: the price it reads, or why it shows nothing.
///
/// It asks the catalog as a visitor's page does (what the cart takes
/// today: in stock, or sold with a dispatch time), so the panel never
/// promises a price the store would not say.
class _CanvasCatalogPriceStatus extends StatefulWidget {
  const _CanvasCatalogPriceStatus({
    required this.productIds,
    required this.mode,
    required this.asked,
    this.quantities = const {},
  });

  /// The products the price is read from.
  final List<String> productIds;

  /// How many of each it counts, by id (1 when absent).
  final Map<String, int> quantities;

  /// [WebsiteCatalogPrice.sum] or [WebsiteCatalogPrice.lowest].
  final String mode;

  /// Whether the layer's words carry `{precio}`.
  final bool asked;

  @override
  State<_CanvasCatalogPriceStatus> createState() =>
      _CanvasCatalogPriceStatusState();
}

class _CanvasCatalogPriceStatusState extends State<_CanvasCatalogPriceStatus> {
  Map<String, double>? _onSale;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(covariant _CanvasCatalogPriceStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameCanvasProductIds(oldWidget.productIds, widget.productIds)) {
      _read();
    }
  }

  Future<void> _read() async {
    final ids = List<String>.of(widget.productIds);
    final generation = ++_generation;
    if (ids.isEmpty) {
      _onSale = const {};
      _failed = false;
      return;
    }
    _onSale = null;
    _failed = false;
    try {
      PublicInventoryService inventory;
      try {
        inventory = context.read<PublicInventoryService>();
      } catch (_) {
        inventory = PublicInventoryService();
      }
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null || tenantId.isEmpty) {
        throw StateError('sin tenant');
      }
      final prices = await inventory.getCatalogPricesForTenant(
        tenantId: tenantId,
        productIds: ids,
      );
      if (!mounted || generation != _generation) return;
      setState(() => _onSale = prices);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (:message, :warns) = websiteCatalogPriceStatus(
      productIds: widget.productIds,
      quantities: widget.quantities,
      mode: widget.mode,
      asked: widget.asked,
      onSale: _onSale,
      failed: _failed,
    );
    if (message.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        message,
        style: TextStyle(
          color: warns
              ? VinabikeThemeRoles.maybeOf(context)?.warning.accent
              : Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 11,
          height: 1.35,
          fontWeight: warns ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }
}

class _CanvasProductSelector extends StatefulWidget {
  final String currentProductId;
  final ValueChanged<String> onChanged;
  final WebsiteAsyncFieldBinding asyncBinding;

  const _CanvasProductSelector({
    required this.currentProductId,
    required this.onChanged,
    required this.asyncBinding,
  });

  @override
  State<_CanvasProductSelector> createState() => _CanvasProductSelectorState();
}

class _CanvasProductsMultiSelector extends StatefulWidget {
  final List<String> selectedIds;
  final ValueChanged<List<String>> onConfirm;
  final WebsiteAsyncFieldBinding asyncBinding;

  /// How many of each selected product count, by id (1 when absent), and
  /// what changes it; without [onQuantity] the rows have no quantity.
  final Map<String, int> quantities;
  final void Function(String productId, int quantity)? onQuantity;

  const _CanvasProductsMultiSelector({
    required this.selectedIds,
    required this.onConfirm,
    required this.asyncBinding,
    this.quantities = const {},
    this.onQuantity,
  });

  @override
  State<_CanvasProductsMultiSelector> createState() =>
      _CanvasProductsMultiSelectorState();
}

bool _sameCanvasProductIds(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

class _CanvasProductsMultiSelectorState
    extends State<_CanvasProductsMultiSelector>
    with _ChoosesProducts<_CanvasProductsMultiSelector> {
  @override
  WebsiteAsyncFieldBinding get productsBinding => widget.asyncBinding;

  @override
  Iterable<String> get chosenProductIds => widget.selectedIds;

  @override
  void initState() {
    super.initState();
    productsOwnerChanged();
    unawaited(readChosenProducts());
  }

  @override
  void didUpdateWidget(covariant _CanvasProductsMultiSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    productsOwnerChanged();
    unawaited(readChosenProducts());
  }

  Future<void> _openPicker() async {
    final selectedIds = List<String>.unmodifiable(widget.selectedIds);
    final arm = widget.asyncBinding.capture();
    if (arm == null) return;
    final next = await pickProducts(selectedIds: selectedIds);
    if (!mounted) return;
    widget.asyncBinding.commit(arm, () {
      if (!_sameCanvasProductIds(widget.selectedIds, selectedIds)) {
        return WebsiteInlineMutationResult.rejected;
      }
      if (next == null || _sameCanvasProductIds(next, selectedIds)) {
        return WebsiteInlineMutationResult.unchanged;
      }
      widget.onConfirm(next);
      return WebsiteInlineMutationResult.committed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final onQuantity = widget.onQuantity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final id in widget.selectedIds)
          _SelectedProductRow(
            key: ValueKey<String>('products-selection-$id'),
            productId: id,
            product: productRow(id),
            reading: readingProducts,
            trailing: onQuantity == null
                ? null
                : WebsiteQuantityStepper(
                    quantity: widget.quantities[id] ?? 1,
                    max: WebsiteCatalogPrice.maxQuantity,
                    onChanged: (next) => onQuantity(id, next),
                  ),
            onRemove: () => widget.onConfirm(
              List<String>.of(widget.selectedIds)..remove(id),
            ),
          ),
        if (widget.selectedIds.isNotEmpty) const SizedBox(height: 6),
        _AddItemButton(label: 'Agregar productos', onPressed: _openPicker),
      ],
    );
  }
}

class _CanvasProductSelectorState extends State<_CanvasProductSelector>
    with _ChoosesProducts<_CanvasProductSelector> {
  @override
  WebsiteAsyncFieldBinding get productsBinding => widget.asyncBinding;

  @override
  Iterable<String> get chosenProductIds => <String>[
        if (widget.currentProductId.trim() case final id when id.isNotEmpty) id,
      ];

  @override
  void initState() {
    super.initState();
    productsOwnerChanged();
    unawaited(readChosenProducts());
  }

  @override
  void didUpdateWidget(covariant _CanvasProductSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    productsOwnerChanged();
    unawaited(readChosenProducts());
  }

  Future<void> _pickProduct() async {
    final current = widget.currentProductId;
    final arm = widget.asyncBinding.capture();
    if (arm == null) return;
    final chosen = await pickProducts(
      selectedIds: chosenProductIds.toList(growable: false),
      single: true,
    );
    if (!mounted) return;
    widget.asyncBinding.commit(arm, () {
      if (widget.currentProductId != current) {
        return WebsiteInlineMutationResult.rejected;
      }
      if (chosen == null || chosen.isEmpty || chosen.first == current) {
        return WebsiteInlineMutationResult.unchanged;
      }
      widget.onChanged(chosen.first);
      return WebsiteInlineMutationResult.committed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.currentProductId.trim();
    if (id.isEmpty) {
      return _AddItemButton(
        label: 'Elegir producto',
        onPressed: _pickProduct,
      );
    }
    return _SelectedProductRow(
      productId: id,
      product: productRow(id),
      reading: readingProducts,
      onTap: _pickProduct,
      onRemove: () => widget.onChanged(''),
    );
  }
}
