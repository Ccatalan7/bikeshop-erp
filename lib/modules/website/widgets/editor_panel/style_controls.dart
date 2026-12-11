part of '../website_editor_panel.dart';

/// Canonical surface inspector for Website Builder blocks.
///
/// Storage projection belongs to [WebsiteBlockSurfaceStyle]. This control only
/// turns an explicit operator action into one provider lease/transaction; a
/// slider or a color writes one for each place it goes through, all of them
/// one step of the history ([WebsiteAsyncFieldBinding.beginContinuous]).
class _BlockStyleControls extends StatefulWidget {
  const _BlockStyleControls({
    required this.blockId,
    required this.provider,
    required this.blockData,
    this.collapsible = true,
  });

  final String blockId;
  final WebsiteEditModeProvider provider;
  final Map<String, dynamic> blockData;
  final bool collapsible;

  @override
  State<_BlockStyleControls> createState() => _BlockStyleControlsState();
}

class _BlockStyleControlsState extends State<_BlockStyleControls> {
  Map<String, dynamic> get _data => _blockDataOf(widget.blockData);

  WebsiteBlockType get _blockType => parseWebsiteBlockType(
        (widget.blockData['block_type'] ?? widget.blockData['type'] ?? '')
            .toString(),
      );

  WebsiteViewport _effectiveViewport(BuildContext context) =>
      WebsiteEditorAuthoringViewportScope.effectiveOf(
        context,
        fallback: widget.provider.previewViewport,
      );

  WebsiteAuthoringHostClass _hostClass(BuildContext context) =>
      WebsiteEditorChromeScope.maybeOf(context)?.hostClass ??
      WebsiteAuthoringHostClass.desktop;

  WebsiteInlineManipulationTarget? _targetFor({
    required Iterable<WebsiteInlineManipulationProperty> properties,
  }) {
    final viewport = widget.provider.renderedBlockViewportFor(widget.blockId);
    if (viewport == null) return null;
    return WebsiteInlineManipulationTarget(
      blockId: widget.blockId,
      owner: const WebsiteInlineBlockOwner(),
      viewport: viewport,
      properties: properties,
      requiresSelection: true,
    );
  }

  WebsiteInlineManipulationProperty _baseMapProperty(
    Map<String, dynamic> data,
  ) =>
      WebsiteInlineManipulationProperty(
        canonicalKey: WebsiteBlockSurfaceFields.baseMapKey(data),
        policy: WebsiteResponsivePropertyPolicy.sharedOnly,
      );

  WebsiteInlineMutationResult _commitShared(
    Map<WebsiteBlockFieldSchema, Object?> values,
  ) {
    final data = _data;
    final target = _targetFor(properties: <WebsiteInlineManipulationProperty>[
      _baseMapProperty(data),
    ]);
    if (target == null) return WebsiteInlineMutationResult.rejected;
    final lease = widget.provider.captureInlineMutationLease(target);
    if (lease == null) return WebsiteInlineMutationResult.rejected;
    final sourceData = _blockDataOf(lease.sourceBlock);
    final baseKey = WebsiteBlockSurfaceFields.baseMapKey(sourceData);
    return widget.provider.commitInlineMutation(
      lease,
      <String, Object?>{
        baseKey: WebsiteBlockSurfaceFields.sharedMapWithValues(
          data: sourceData,
          values: values,
        ),
      },
    );
  }

  /// The block's fields as every surface that edits it where it is drawn
  /// writes them: the page's handles of the «Vista HTML» lease and write
  /// the padding through the same owner as this panel.
  WebsiteInlineFieldBinding get _fields => WebsiteInlineFieldBinding(
        provider: widget.provider,
        blockId: widget.blockId,
        blockType:
            (widget.blockData['block_type'] ?? widget.blockData['type'] ?? '')
                .toString(),
      );

  void _writePadding(WebsiteBlockFieldSchema field, double value) {
    final lease = _fields.beginPadding([field]);
    if (lease != null) _fields.commitPadding(lease, {field: value});
  }

  WebsiteAsyncFieldBinding _binding(WebsiteBlockFieldSchema field) =>
      WebsiteAsyncFieldBinding.pageBlock(
        provider: widget.provider,
        target: WebsiteAsyncFieldTarget.block(
          blockId: widget.blockId,
          scopeKey: 'surface.${field.key}',
        ),
      );

  void _customizePadding(WebsiteBlockFieldSchema field) {
    widget.provider.setFieldWriteScope(
      blockId: widget.blockId,
      propertyKey: field.key,
      policy: field.responsivePolicy,
      scope: WebsiteWriteScope.viewport,
      viewport: _effectiveViewport(context),
    );
  }

  WebsiteResponsiveFieldState<double> _paddingState({
    required BuildContext context,
    required WebsiteBlockFieldSchema field,
    required WebsiteResolvedResponsiveValue<double> resolved,
    required double fallback,
  }) {
    final viewport = _effectiveViewport(context);
    final effectiveResolved = WebsiteResolvedResponsiveValue<double>(
      shared: resolved.shared ?? fallback,
      value: resolved.value ?? fallback,
      viewport: viewport,
      isOverride: resolved.isOverride,
      isLegacyOverride: resolved.isLegacyOverride,
    );
    return WebsiteResponsiveFieldState<double>.resolve(
      schema: field,
      context: WebsiteAuthoringContext(
        hostClass: _hostClass(context),
        previewViewport: viewport,
        writeScope: widget.provider.fieldWriteScope(
          blockId: widget.blockId,
          propertyKey: field.key,
          policy: field.responsivePolicy,
          viewport: viewport,
        ),
      ),
      resolved: effectiveResolved,
    );
  }

  WebsiteResponsiveFieldState<Object?> _sharedState(
    BuildContext context,
    WebsiteBlockFieldSchema field,
  ) {
    final viewport = _effectiveViewport(context);
    final value = WebsiteBlockSurfaceFields.baseMap(
        _data)[WebsiteBlockSurfaceFields.legacyKey(field)];
    return WebsiteResponsiveFieldState<Object?>.resolve(
      schema: field,
      context: WebsiteAuthoringContext(
        hostClass: _hostClass(context),
        previewViewport: viewport,
        writeScope: WebsiteWriteScope.shared,
      ),
      resolved: WebsiteResolvedResponsiveValue<Object?>(
        shared: value,
        value: value,
        viewport: viewport,
        isOverride: false,
        isLegacyOverride: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_blockType == WebsiteBlockType.footer) {
      return const VbNotice(
        title: 'Este bloque no tiene apariencia propia',
        body: 'Sólo reserva el espacio del pie de página. El pie visible se '
            'configura en los ajustes del sitio.',
        tone: VbNoticeTone.neutral,
      );
    }
    final data = _data;
    final viewport = _effectiveViewport(context);
    final surface = WebsiteBlockSurfaceStyle.resolve(
      data: data,
      viewport: viewport,
    );
    final fallback = WebsiteBlockSurfaceDefaults.paddingFor(
      blockType: _blockType,
      viewport: viewport,
      data: data,
    );
    final controls = <Widget>[
      // Where a photo, a video or the slides cover it, a background would
      // not be seen.
      if (!websiteBlockCoversGround(_blockType, data))
        _PanelGroup(
          title: 'Fondo',
          children: [
            _BackgroundSurfaceControls(
              surface: surface,
              stateFor: (field) => _sharedState(context, field),
              bindingOf: _binding,
              commit: _commitShared,
            ),
          ],
        ),
      // Where a padding moves nothing (a ribbon, a collage, the route) the
      // panel does not offer one (`WebsiteInlineFieldBinding.hasPadding`).
      if (_fields.hasPadding)
        _PanelGroup(
          title: 'Márgenes',
          children: _paddingControls(
            context: context,
            surface: surface,
            fallback: fallback,
          ),
        ),
      _PanelGroup(
        title: 'Borde',
        children: [
          _BorderSurfaceControls(
            surface: surface,
            stateFor: (field) => _sharedState(context, field),
            bindingOf: _binding,
            commit: _commitShared,
          ),
        ],
      ),
      _PanelGroup(
        title: 'Sombra',
        last: true,
        children: [
          _ShadowSurfaceControls(surface: surface, commit: _commitShared),
        ],
      ),
    ];

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: controls,
    );
    if (!widget.collapsible) return content;
    return _CollapsibleSection(
      title: 'Diseño y estilo',
      icon: Icons.brush_outlined,
      initiallyExpanded: false,
      children: controls,
    );
  }

  /// One slider a side: the same numbers the page's handles drag.
  List<Widget> _paddingControls({
    required BuildContext context,
    required WebsiteBlockSurfaceStyle surface,
    required EdgeInsets fallback,
  }) {
    final viewport = _effectiveViewport(context);
    return <Widget>[
      for (final (field, resolved, design) in [
        (
          WebsiteBlockSurfaceFields.paddingTop,
          surface.paddingTop,
          fallback.top
        ),
        (
          WebsiteBlockSurfaceFields.paddingBottom,
          surface.paddingBottom,
          fallback.bottom
        ),
        (
          WebsiteBlockSurfaceFields.paddingLeft,
          surface.paddingLeft,
          fallback.left
        ),
        (
          WebsiteBlockSurfaceFields.paddingRight,
          surface.paddingRight,
          fallback.right
        ),
      ])
        _PanelSlider(
          key: ValueKey<String>('surface-padding-${field.key}'),
          state: _paddingState(
            context: context,
            field: field,
            resolved: resolved,
            fallback: design,
          ),
          asyncBinding: _binding(field),
          value: resolved.value ?? design,
          min: field.min!.toDouble(),
          max: field.max!.toDouble(),
          step: 4,
          set: resolved.value != null,
          onCommit: (value) => _writePadding(field, value),
          onCustomize: () => _customizePadding(field),
          onRestore: viewport.supportsOverride
              ? () => _fields.resetPadding([field])
              : null,
          reset: () => _fields.resetPadding([field]),
          resetKey: ValueKey<String>('surface-padding-${field.key}-reset'),
        ),
    ];
  }
}

typedef _SurfaceCommit = WebsiteInlineMutationResult Function(
  Map<WebsiteBlockFieldSchema, Object?> values,
);
typedef _SurfaceBindingOf = WebsiteAsyncFieldBinding Function(
  WebsiteBlockFieldSchema field,
);
typedef _SurfaceStateFor = WebsiteResponsiveFieldState<Object?> Function(
  WebsiteBlockFieldSchema field,
);

class _BackgroundSurfaceControls extends StatelessWidget {
  const _BackgroundSurfaceControls({
    required this.surface,
    required this.stateFor,
    required this.bindingOf,
    required this.commit,
  });

  final WebsiteBlockSurfaceStyle surface;
  final _SurfaceStateFor stateFor;
  final _SurfaceBindingOf bindingOf;
  final _SurfaceCommit commit;

  String? _raw(WebsiteBlockFieldSchema field) =>
      surface.base[WebsiteBlockSurfaceFields.legacyKey(field)]?.toString();

  @override
  Widget build(BuildContext context) {
    final isGradient = surface.backgroundType == 'gradient';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SharedSurfaceField(
          label: WebsiteBlockSurfaceFields.backgroundType.label,
          state: stateFor(WebsiteBlockSurfaceFields.backgroundType),
          child: _SurfaceChoiceRow(
            groupLabel: 'Tipo de fondo',
            choices: const <_SurfaceChoice>[
              _SurfaceChoice('solid', 'Sólido'),
              _SurfaceChoice('gradient', 'Degradado'),
              _SurfaceChoice('transparent', 'Transparente'),
            ],
            selected: surface.backgroundType,
            keyPrefix: 'surface-background-type',
            onSelected: (value) => commit(
              <WebsiteBlockFieldSchema, Object?>{
                WebsiteBlockSurfaceFields.backgroundType: value,
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (!isGradient && surface.backgroundType != 'transparent')
          _SharedSurfaceField(
            label: WebsiteBlockSurfaceFields.backgroundColor.label,
            state: stateFor(WebsiteBlockSurfaceFields.backgroundColor),
            child: WebsiteColorPickerField(
              label: 'Color',
              showLabel: false,
              value: _raw(WebsiteBlockSurfaceFields.backgroundColor) ?? '',
              unsetLabel: 'Del diseño',
              allowAlpha: true,
              allowTransparent: true,
              showInlineOpacity: false,
              asyncBinding:
                  bindingOf(WebsiteBlockSurfaceFields.backgroundColor),
              onChanged: (value) {
                final color = parseWebsiteEditorColor(value);
                commit(<WebsiteBlockFieldSchema, Object?>{
                  WebsiteBlockSurfaceFields.backgroundColor:
                      websiteEditorColorOpacity(color) == 0 ? null : value,
                });
              },
            ),
          )
        else if (isGradient) ...[
          _SharedSurfaceField(
            label: WebsiteBlockSurfaceFields.gradientColor1.label,
            state: stateFor(WebsiteBlockSurfaceFields.gradientColor1),
            child: WebsiteColorPickerField(
              label: 'Color inicial',
              showLabel: false,
              value:
                  _raw(WebsiteBlockSurfaceFields.gradientColor1) ?? '#FFFFFF',
              showInlineOpacity: false,
              asyncBinding: bindingOf(WebsiteBlockSurfaceFields.gradientColor1),
              onChanged: (value) => commit(
                <WebsiteBlockFieldSchema, Object?>{
                  WebsiteBlockSurfaceFields.gradientColor1: value,
                },
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SharedSurfaceField(
            label: WebsiteBlockSurfaceFields.gradientColor2.label,
            state: stateFor(WebsiteBlockSurfaceFields.gradientColor2),
            child: WebsiteColorPickerField(
              label: 'Color final',
              showLabel: false,
              value:
                  _raw(WebsiteBlockSurfaceFields.gradientColor2) ?? '#F0F0F0',
              showInlineOpacity: false,
              asyncBinding: bindingOf(WebsiteBlockSurfaceFields.gradientColor2),
              onChanged: (value) => commit(
                <WebsiteBlockFieldSchema, Object?>{
                  WebsiteBlockSurfaceFields.gradientColor2: value,
                },
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SharedSurfaceField(
            label: WebsiteBlockSurfaceFields.gradientDirection.label,
            state: stateFor(WebsiteBlockSurfaceFields.gradientDirection),
            child: _GradientDirectionPicker(
              currentDirection: surface.gradientDirection,
              onChanged: (value) => commit(
                <WebsiteBlockFieldSchema, Object?>{
                  WebsiteBlockSurfaceFields.gradientDirection: value,
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _BorderSurfaceControls extends StatelessWidget {
  const _BorderSurfaceControls({
    required this.surface,
    required this.stateFor,
    required this.bindingOf,
    required this.commit,
  });

  final WebsiteBlockSurfaceStyle surface;
  final _SurfaceStateFor stateFor;
  final _SurfaceBindingOf bindingOf;
  final _SurfaceCommit commit;

  String? _raw(WebsiteBlockFieldSchema field) =>
      surface.base[WebsiteBlockSurfaceFields.legacyKey(field)]?.toString();

  @override
  Widget build(BuildContext context) {
    final width = surface.borderStyle == 'none' ? 0.0 : surface.borderWidth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PanelSlider(
          key: const ValueKey<String>('surface-border-width'),
          state: stateFor(WebsiteBlockSurfaceFields.borderWidth),
          asyncBinding: bindingOf(WebsiteBlockSurfaceFields.borderWidth),
          value: width,
          min: 0,
          max: 20,
          step: 1,
          set: width > 0,
          unset: 'Sin borde',
          onCommit: (value) => commit(<WebsiteBlockFieldSchema, Object?>{
            WebsiteBlockSurfaceFields.borderWidth: value,
            WebsiteBlockSurfaceFields.borderStyle:
                value == 0 ? 'none' : 'solid',
          }),
        ),
        if (width > 0) ...[
          const SizedBox(height: 10),
          _SharedSurfaceField(
            label: WebsiteBlockSurfaceFields.borderColor.label,
            state: stateFor(WebsiteBlockSurfaceFields.borderColor),
            child: WebsiteColorPickerField(
              label: 'Color',
              showLabel: false,
              value: _raw(WebsiteBlockSurfaceFields.borderColor) ?? '#E0E0E0',
              allowAlpha: true,
              showInlineOpacity: false,
              asyncBinding: bindingOf(WebsiteBlockSurfaceFields.borderColor),
              onChanged: (value) => commit(
                <WebsiteBlockFieldSchema, Object?>{
                  WebsiteBlockSurfaceFields.borderColor: value,
                  WebsiteBlockSurfaceFields.borderStyle: 'solid',
                },
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        _PanelSlider(
          key: const ValueKey<String>('surface-border-radius'),
          state: stateFor(WebsiteBlockSurfaceFields.borderRadius),
          asyncBinding: bindingOf(WebsiteBlockSurfaceFields.borderRadius),
          value: surface.borderRadius,
          min: 0,
          max: 50,
          step: 1,
          set: surface.borderRadius > 0,
          unset: 'Rectas',
          onCommit: (value) => commit(<WebsiteBlockFieldSchema, Object?>{
            WebsiteBlockSurfaceFields.borderRadius: value,
          }),
        ),
      ],
    );
  }
}

class _ShadowSurfaceControls extends StatelessWidget {
  const _ShadowSurfaceControls({required this.surface, required this.commit});

  final WebsiteBlockSurfaceStyle surface;
  final _SurfaceCommit commit;

  @override
  Widget build(BuildContext context) {
    return _SurfaceChoiceRow(
      groupLabel: 'Sombra',
      choices: const <_SurfaceChoice>[
        _SurfaceChoice('none', 'Ninguna'),
        _SurfaceChoice('raised', 'Suave'),
        _SurfaceChoice('popover', 'Media'),
        _SurfaceChoice('overlay', 'Fuerte'),
      ],
      // A shadow of an older design is none of these: nothing is chosen
      // until a person does, and it is drawn as it is.
      selected: surface.depthPreset,
      keyPrefix: 'surface-shadow-preset',
      onSelected: (value) => commit(
        WebsiteBlockSurfaceFields.depthValuesFor(value),
      ),
    );
  }
}

class _SharedSurfaceField extends StatelessWidget {
  const _SharedSurfaceField({
    required this.label,
    required this.state,
    required this.child,
  });

  final String label;
  final WebsiteResponsiveFieldState<Object?> state;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _EditorFieldLabel(
            label: label,
            attribution: ResponsiveFieldAttribution<Object?>(state: state),
          ),
          const SizedBox(height: 6),
          child,
        ],
      );
}

class _SurfaceChoice {
  const _SurfaceChoice(this.value, this.label);

  final String value;
  final String label;
}

class _SurfaceChoiceRow extends StatelessWidget {
  const _SurfaceChoiceRow({
    required this.groupLabel,
    required this.choices,
    required this.selected,
    required this.keyPrefix,
    required this.onSelected,
  });

  final String groupLabel;
  final List<_SurfaceChoice> choices;

  /// The one it holds; one that is not a choice marks none.
  final String? selected;
  final String keyPrefix;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => VbSegmented<String?>(
        key: ValueKey<String>(keyPrefix),
        groupLabel: groupLabel,
        value:
            choices.any((choice) => choice.value == selected) ? selected : null,
        options: <VbSegmentedOption<String?>>[
          for (final choice in choices)
            VbSegmentedOption<String?>(
              value: choice.value,
              label: choice.label,
            ),
        ],
        onChanged: (value) {
          if (value != null) onSelected(value);
        },
      );
}

class _GradientDirectionPicker extends StatelessWidget {
  const _GradientDirectionPicker({
    required this.currentDirection,
    required this.onChanged,
  });

  final String currentDirection;
  final ValueChanged<String> onChanged;

  static const _directions = <({String value, IconData icon, String label})>[
    (value: 'to-top', icon: Icons.arrow_upward, label: 'Arriba'),
    (value: 'to-top-right', icon: Icons.north_east, label: 'Arriba derecha'),
    (value: 'to-right', icon: Icons.arrow_forward, label: 'Derecha'),
    (
      value: 'to-bottom-right',
      icon: Icons.south_east,
      label: 'Abajo derecha',
    ),
    (value: 'to-bottom', icon: Icons.arrow_downward, label: 'Abajo'),
    (
      value: 'to-bottom-left',
      icon: Icons.south_west,
      label: 'Abajo izquierda',
    ),
    (value: 'to-left', icon: Icons.arrow_back, label: 'Izquierda'),
    (
      value: 'to-top-left',
      icon: Icons.north_west,
      label: 'Arriba izquierda',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final direction in _directions)
          Tooltip(
            message: direction.label,
            child: WebsiteEditorControlTarget(
              targetKey: ValueKey<String>(
                'surface-gradient-${direction.value}',
              ),
              semanticLabel: direction.label,
              minimumWidth: true,
              selected: currentDirection == direction.value,
              onTap: () => onChanged(direction.value),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: currentDirection == direction.value
                      ? roles.selectionContainer
                      : theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: currentDirection == direction.value
                        ? roles.info.border
                        : theme.dividerColor,
                  ),
                ),
                child: Icon(
                  direction.icon,
                  size: 16,
                  color: currentDirection == direction.value
                      ? roles.onSelectionContainer
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Map<String, dynamic> _blockDataOf(Map<String, dynamic> block) {
  final raw = block['block_data'];
  if (raw is Map) return Map<String, dynamic>.from(raw);
  // A lease source for an item would already be block_data. Style always owns
  // the root block, but accepting this shape keeps the storage bridge pure.
  return Map<String, dynamic>.from(block);
}
