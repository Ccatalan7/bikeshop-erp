part of '../website_editor_panel.dart';

/// «Medidas»: the sizes of a block's design that a person changes
/// (`WebsiteBlockMeasure`): its column, its cards and photos, the space
/// between them. The handles on the page drag these same values.
class _BlockMeasuresControl extends StatelessWidget {
  const _BlockMeasuresControl({
    required this.fields,
    required this.blockId,
    required this.provider,
  });

  final List<WebsiteBlockFieldSchema> fields;
  final String blockId;
  final WebsiteEditModeProvider provider;

  /// The sizes of a block of [type] as it is drawn now: a gallery's
  /// «Ancho del texto» is the ribbon's alone.
  static List<WebsiteBlockFieldSchema> of(
    WebsiteBlockType? type,
    Map<String, dynamic> data,
  ) =>
      [
        if (type != null)
          for (final field in WebsiteBlockRegistry.definitionFor(type).fields)
            if (field.measure != null && field.appliesTo(data)) field,
      ];

  @override
  Widget build(BuildContext context) => _PanelGroup(
        title: 'Medidas',
        children: [
          for (final field in fields)
            _BlockMeasure(field: field, blockId: blockId, provider: provider),
        ],
      );
}

class _BlockMeasure extends StatelessWidget {
  const _BlockMeasure({
    required this.field,
    required this.blockId,
    required this.provider,
  });

  final WebsiteBlockFieldSchema field;
  final String blockId;
  final WebsiteEditModeProvider provider;

  @override
  Widget build(BuildContext context) {
    final binding = WebsiteResponsiveScalarBinding<num>.forField(
      provider: provider,
      blockId: blockId,
      field: field,
      owner: const WebsiteResponsiveRootField(),
      decode: WebsiteResponsiveScalarBinding.decodeNumber,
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
        scopeKey: 'root.${field.key}',
      ),
    );
    final own = binding.value?.toDouble();
    return _PanelSlider.bound(
      binding,
      key: ValueKey<String>('website-measure-${field.key}'),
      asyncBinding: asyncBinding,
      value: own ?? (field.defaultValue! as num).toDouble(),
      min: field.min!.toDouble(),
      max: field.max!.toDouble(),
      step: field.step!.toDouble(),
      unit: field.measure!.shownUnit,
      set: own != null,
      reset: () => binding.write(null),
      resetKey: ValueKey<String>('website-measure-${field.key}-reset'),
      onCommit: (at) =>
          binding.write(at == at.roundToDouble() ? at.round() : at),
    );
  }
}

/// «Medidas» of a section of a page that is not made of blocks: the sizes
/// its handles drag on the page.
class _PartMeasures extends StatelessWidget {
  const _PartMeasures({required this.part});

  final WebsitePartEditing part;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final field in part.measures)
            _PartMeasure(part: part, field: field),
        ],
      );
}

class _PartMeasure extends StatelessWidget {
  const _PartMeasure({required this.part, required this.field});

  final WebsitePartEditing part;
  final WebsiteBlockFieldSchema field;

  @override
  Widget build(BuildContext context) {
    final own = part.sizeOf(field);
    void write(double? value) => part.resize(field, value);
    return _NumberSlider(
      key: ValueKey<String>('website-part-measure-${field.key}'),
      binding: WebsiteAsyncFieldBinding(
        identity: (part.provider, part.selectionId, field.key),
        capture: () => null,
        commit: (_, __) => WebsiteInlineMutationResult.rejected,
        beginContinuous: (_) => _PartSizeArm(own),
        updateContinuous: (_, __, write) => write(),
        finishContinuous: (_) => WebsiteInlineMutationResult.unchanged,
        cancelContinuous: (arm) {
          write((arm as _PartSizeArm).before);
          return WebsiteInlineMutationResult.committed;
        },
      ),
      label: field.label,
      value: own ?? part.designOf(field),
      min: field.min!.toDouble(),
      max: field.max!.toDouble(),
      step: field.step!.toDouble(),
      figure: (value) => '${value.round()} ${field.measure!.shownUnit}',
      set: own != null,
      onChanged: write,
      reset: own == null ? null : () => write(null),
      resetKey: ValueKey<String>('website-part-measure-${field.key}-reset'),
    );
  }
}

/// What a size was when its slider was taken in hand.
final class _PartSizeArm implements WebsiteContinuousFieldArm {
  const _PartSizeArm(this.before);

  final double? before;
}
