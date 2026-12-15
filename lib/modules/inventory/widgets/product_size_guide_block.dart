part of 'product_model_section.dart';

/// El ancho de la guía: su título, su tabla y sus campos terminan juntos.
const double _guideWidth = 620;

/// «Guía de tallas» de un modelo (20261215201743), bajo sus variantes: para
/// quién es cada talla, como la muestra la tienda. Se lee en una tabla y se
/// escribe aquí mismo, una fila por talla; queda en la ficha de todos sus
/// colores.
class _SizeGuideBlock extends StatefulWidget {
  const _SizeGuideBlock({
    super.key,
    required this.model,
    required this.guide,
    required this.ownSize,
    required this.service,
    required this.onSaved,
    required this.onReload,
  });

  final ProductModel model;
  final ProductSizeGuide guide;

  /// La talla del producto de esta ficha.
  final String? ownSize;
  final ProductModelService service;
  final void Function(ProductModel? model, List<ProductSheetChange> sheets)
      onSaved;

  /// Vuelve a leer el modelo, cuando otra persona lo cambió.
  final Future<void> Function() onReload;

  @override
  State<_SizeGuideBlock> createState() => _SizeGuideBlockState();
}

class _SizeGuideBlockState extends State<_SizeGuideBlock> {
  final Map<(String, ProductSizeGuideField), TextEditingController>
      _controllers = {};

  ProductSizeGuideDraft? _draft;
  bool _reachAsked = false;
  bool _saving = false;
  ProductModelException? _error;

  @override
  void didUpdateWidget(_SizeGuideBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final draft = _draft;
    if (draft == null || identical(draft.guide, widget.guide)) return;
    // Lo escrito sigue; lo que no se tocó muestra lo que hay ahora.
    final next = draft.over(widget.guide);
    _draft = next;
    for (final MapEntry(key: (size, field), value: controller)
        in _controllers.entries) {
      final text = next.textOf(size, field);
      if (controller.text != text) controller.text = text;
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(
    ProductSizeGuideDraft draft,
    String size,
    ProductSizeGuideField field,
  ) =>
      _controllers.putIfAbsent(
        (size, field),
        () => TextEditingController(text: draft.textOf(size, field)),
      );

  void _start() => setState(() {
        _draft = ProductSizeGuideDraft(widget.guide);
        _reachAsked = false;
        _error = null;
      });

  void _stop() {
    final used = [..._controllers.values];
    setState(() {
      _draft = null;
      _error = null;
      _controllers.clear();
    });
    // Sus campos se van en este cuadro: después, sus textos.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in used) {
        controller.dispose();
      }
    });
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || !draft.canSave || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.service.saveSizeGuide(widget.model, draft);
      if (!mounted) return;
      _saving = false;
      _stop();
      widget.onSaved(saved.model, saved.sheets);
    } on ProductModelException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = const ProductModelException(
          'unknown',
          'No se pudo guardar la guía. Revisa la conexión.',
        );
      });
    }
  }

  Future<void> _reload() async {
    await widget.onReload();
    if (mounted) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final guide = widget.guide;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _guideWidth),
          child: Row(
            children: [
              const Expanded(child: _SubHeading('Guía de tallas')),
              if (draft == null)
                VbButton(
                  label: guide.isEmpty ? 'Agregar guía' : 'Editar guía',
                  icon: guide.isEmpty ? Icons.add : Icons.edit_outlined,
                  variant: VbButtonVariant.text,
                  onPressed: _start,
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        if (draft != null)
          _buildEditor(context, draft)
        else if (guide.isEmpty)
          Text(
            'Sin estaturas',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          )
        else
          _SizeGuideTable(guide: guide, ownSize: widget.ownSize),
      ],
    );
  }

  Widget _buildEditor(BuildContext context, ProductSizeGuideDraft draft) {
    final theme = Theme.of(context);
    final problems = draft.problems;
    final guide = draft.guide;
    final fields = [
      ProductSizeGuideField.heightMin,
      ProductSizeGuideField.heightMax,
      if (guide.reachApplies || guide.hasReach || _reachAsked)
        ProductSizeGuideField.reach,
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _guideWidth),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 440;
          return FocusTraversalGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in guide.rows)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _buildRow(
                      context,
                      draft,
                      row,
                      fields: fields,
                      problems: problems,
                      narrow: narrow,
                    ),
                  ),
                if (!fields.contains(ProductSizeGuideField.reach)) ...[
                  const SizedBox(height: 12),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: const Text('Reach'),
                    onPressed: () => setState(() => _reachAsked = true),
                  ),
                ],
                if (_error case final error?) ...[
                  const SizedBox(height: 12),
                  _Notice(
                    text: error.message,
                    tone: _NoticeTone.error,
                    action: error.code == 'product_model_stale' ||
                            error.code == 'product_model_guide_invalid'
                        ? VbButton(
                            label: 'Ver lo último',
                            variant: VbButtonVariant.text,
                            onPressed: _reload,
                          )
                        : null,
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    VbButton(
                      label: 'Guardar guía',
                      icon: Icons.check,
                      busy: _saving,
                      onPressed: draft.canSave && !_saving ? _save : null,
                    ),
                    VbButton(
                      label: 'Cancelar',
                      variant: VbButtonVariant.text,
                      onPressed: _saving ? null : _stop,
                    ),
                    if (widget.model.members.length > guide.rows.length)
                      Text(
                        'Se aplica a todos los colores',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    ProductSizeGuideDraft draft,
    ProductSizeGuideRow row, {
    required List<ProductSizeGuideField> fields,
    required Map<(String, ProductSizeGuideField), String> problems,
    required bool narrow,
  }) {
    final size = Text(
      row.size,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
    );
    final inputs = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, field) in fields.indexed) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: _buildField(
              draft,
              row,
              field,
              problem: problems[(row.size, field)],
              narrow: narrow,
            ),
          ),
        ],
      ],
    );
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [size, const SizedBox(height: 8), inputs],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Padding(padding: const EdgeInsets.only(top: 14), child: size),
        ),
        Expanded(child: inputs),
      ],
    );
  }

  Widget _buildField(
    ProductSizeGuideDraft draft,
    ProductSizeGuideRow row,
    ProductSizeGuideField field, {
    required String? problem,
    required bool narrow,
  }) {
    final (label, short) = switch (field) {
      ProductSizeGuideField.heightMin => ('Estatura desde', 'Estatura'),
      ProductSizeGuideField.heightMax => ('Estatura hasta', 'Hasta'),
      ProductSizeGuideField.reach => ('Reach', 'Reach'),
    };
    final untouched = draft.written[(row.size, field)] == null;
    return Semantics(
      label: '${draft.guide.axis} ${row.size}, $label, en ${field.unit}',
      child: TextField(
        key: ValueKey('size-guide-${row.size}-${field.name}'),
        controller: _controller(draft, row.size, field),
        enabled: !_saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          LengthLimitingTextInputFormatter(6),
        ],
        decoration: InputDecoration(
          labelText: narrow ? short : label,
          suffixText: field.unit,
          // Los colores de la talla dicen cosas distintas: lo que se escriba
          // queda en todos.
          hintText: untouched && row.mixed.contains(field) ? 'Distintos' : null,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          errorText: problem,
          errorMaxLines: 2,
        ),
        onChanged: (text) => setState(() {
          _draft = _draft?.withText(row.size, field, text);
          _error = null;
        }),
      ),
    );
  }
}

/// La guía guardada, como la ve un cliente: la talla, la estatura y el
/// reach, con la de esta ficha marcada.
class _SizeGuideTable extends StatelessWidget {
  const _SizeGuideTable({required this.guide, required this.ownSize});

  final ProductSizeGuide guide;
  final String? ownSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final head = theme.textTheme.labelMedium?.copyWith(color: muted);
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget cell(String text, TextStyle? style, {bool end = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            text,
            textAlign: end ? TextAlign.end : TextAlign.start,
            style: style,
          ),
        );
    Widget value(ProductSizeGuideRow row, String text, bool mixed,
            {bool end = false}) =>
        cell(
          mixed
              ? 'Distinto por color'
              : text.isEmpty
                  ? 'Sin dato'
                  : text,
          mixed
              ? body?.copyWith(color: roles.warning.accent)
              : text.isEmpty
                  ? body?.copyWith(color: muted)
                  : body,
          end: end,
        );
    final missing = guide.withoutHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _guideWidth),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Table(
                columnWidths: {
                  0: const FlexColumnWidth(22),
                  1: const FlexColumnWidth(46),
                  if (guide.hasReach) 2: const FlexColumnWidth(32),
                },
                border: TableBorder(
                  horizontalInside: BorderSide(color: roles.hairline),
                ),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  TableRow(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow,
                    ),
                    children: [
                      cell(guide.axis, head),
                      cell('Estatura', head),
                      if (guide.hasReach) cell('Reach', head, end: true),
                    ],
                  ),
                  for (final row in guide.rows)
                    TableRow(
                      decoration: row.size == ownSize
                          ? BoxDecoration(color: roles.selectionContainer)
                          : null,
                      children: [
                        cell(
                          row.size,
                          body?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        value(
                          row,
                          row.fit.heightLabel,
                          row.mixed.contains(ProductSizeGuideField.heightMin) ||
                              row.mixed
                                  .contains(ProductSizeGuideField.heightMax),
                        ),
                        if (guide.hasReach)
                          value(
                            row,
                            row.fit.reachLabel,
                            row.mixed.contains(ProductSizeGuideField.reach),
                            end: true,
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
        // La tienda muestra la guía con las tallas que la tienen: a la que le
        // falta, se le nota aquí.
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.error_outline,
                size: 16,
                color: roles.warning.accent,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Sin estatura: ${missing.join(', ')}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: roles.warning.accent,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
