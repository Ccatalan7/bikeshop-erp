part of '../website_editor_panel.dart';

/// How the panel looks, and the rows of its lists: the editor's own, shared
/// with its dialogs.
typedef _PanelLook = WebsiteEditorLook;
typedef _PanelRow = WebsiteEditorRow;

/// What a field holds, at the end of its label's line: a figure that is
/// written over with a touch ([onNumber]), and the design's again beside it
/// where it has one to go back to ([reset]).
class _PanelFigure extends StatefulWidget {
  const _PanelFigure(
    this.text, {
    this.set = true,
    this.number,
    this.onNumber,
    this.reset,
    this.resetKey,
  });

  final String text;

  /// Whether it is the operator's value, not the design's.
  final bool set;

  /// The figure as it is written, and what writes another.
  final double? number;
  final ValueChanged<double>? onNumber;
  final VoidCallback? reset;
  final Key? resetKey;

  @override
  State<_PanelFigure> createState() => _PanelFigureState();
}

class _PanelFigureState extends State<_PanelFigure> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _writing) _finish();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    final number = widget.number ?? 0;
    final text = number == number.roundToDouble()
        ? '${number.round()}'
        : number.toStringAsFixed(2);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    setState(() => _writing = true);
    _focus.requestFocus();
  }

  void _finish({bool keep = true}) {
    if (!_writing) return;
    setState(() => _writing = false);
    final typed = double.tryParse(_controller.text.trim().replaceAll(',', '.'));
    if (keep && typed != null && typed.isFinite && typed != widget.number) {
      widget.onNumber?.call(typed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = TextStyle(
      color: widget.set ? colors.onSurface : colors.onSurfaceVariant,
      fontSize: 12,
      height: 1.2,
      fontWeight: widget.set ? FontWeight.w600 : FontWeight.w500,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.reset != null && !_writing)
          IconButton(
            key: widget.resetKey,
            tooltip: 'Volver al diseño',
            onPressed: widget.reset,
            iconSize: 15,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 24, height: 24),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: colors.onSurfaceVariant,
            ),
            icon: const Icon(Icons.restart_alt_rounded),
          ),
        if (_writing)
          SizedBox(
            width: 72,
            height: 24,
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    event.logicalKey == LogicalKeyboardKey.escape) {
                  _finish(keep: false);
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                textAlign: TextAlign.end,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: style.copyWith(color: colors.onSurface),
                decoration: _PanelLook.input(context).copyWith(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                ),
                onSubmitted: (_) => _finish(),
              ),
            ),
          )
        else
          InkWell(
            onTap: widget.onNumber == null ? null : _start,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 0, 4),
              child: Text(widget.text, style: style),
            ),
          ),
      ],
    );
  }
}

/// A number of a block's field: its label, its figure and its slider, the
/// same for every size the panel changes.
class _PanelSlider extends StatelessWidget {
  const _PanelSlider({
    super.key,
    required this.state,
    required this.asyncBinding,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onCommit,
    this.onCustomize,
    this.onRestore,
    this.set = true,
    this.unset,
    this.reset,
    this.resetKey,
  }) : unit = 'px';

  /// The slider of a field bound to its block.
  _PanelSlider.bound(
    WebsiteResponsiveScalarBinding<num> binding, {
    super.key,
    required this.asyncBinding,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onCommit,
    this.unit = 'px',
    this.set = true,
    this.unset,
    this.reset,
    this.resetKey,
  })  : state = binding.state,
        onCustomize = binding.customize,
        onRestore = binding.reset;

  final WebsiteResponsiveFieldState<Object?> state;

  /// What a drag is tied to (another block under it lets the drag go), and
  /// what writes it as it goes.
  final WebsiteAsyncFieldBinding asyncBinding;

  /// Gives the previewed device a value of its own, and takes it back.
  final VoidCallback? onCustomize;
  final VoidCallback? onRestore;

  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onCommit;
  final String unit;

  /// Whether the block has a value of its own; what its figure says when it
  /// has none (the design's, when it has a number).
  final bool set;
  final String? unset;

  /// The design's again, for every device (a device's own goes back with
  /// the device's button).
  final VoidCallback? reset;
  final Key? resetKey;

  double _snapped(double at) =>
      ((at / step).round() * step).clamp(min, max).toDouble();

  @override
  Widget build(BuildContext context) {
    final shown = value.clamp(min, max).toDouble();
    // A finger needs room to take the thumb.
    final extent = VbDensity.resolve(context).isTouch ? 48.0 : 28.0;
    return WebsiteTransactionalSlider(
      value: shown,
      min: min,
      max: max,
      divisions: ((max - min) / step).round(),
      transactionIdentity: (
        asyncBinding.identity,
        state.context.hostClass,
        state.context.previewViewport,
        state.effectiveWriteScope,
      ),
      asyncBinding: asyncBinding,
      onCommit: (at) => onCommit(_snapped(at)),
      builder: (context, draft, slider) {
        final own = set || draft != shown;
        return ResponsiveFieldShell<Object?>(
          state: state,
          onCustomize: onCustomize,
          onReset: onRestore,
          trailing: _PanelFigure(
            own || unset == null ? '${draft.round()} $unit' : unset!,
            set: own,
            number: draft,
            onNumber: (typed) => onCommit(typed.clamp(min, max).toDouble()),
            reset: set && !state.canReset ? reset : null,
            resetKey: resetKey,
          ),
          child: SizedBox(
            height: extent,
            child: SliderTheme(
              data: _PanelLook.slider(context, set: own),
              child: slider,
            ),
          ),
        );
      },
    );
  }
}

/// A number with one value for every device (the site's, a block's, a
/// text's): its label, its figure and its slider, which the page follows as
/// it is dragged.
class _NumberSlider extends StatelessWidget {
  const _NumberSlider({
    super.key,
    required this.binding,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.figure,
    this.factor = 1,
    this.set = true,
    this.reset,
    this.resetKey,
  });

  /// What a drag is tied to (another block or site under it lets the drag
  /// go), and what writes it as it goes.
  final WebsiteAsyncFieldBinding binding;
  final String label;
  final double value;
  final double min;
  final double max;
  final double step;

  /// Writes one value.
  final ValueChanged<double> onChanged;

  /// What it says it holds; its pixels where it doesn't say.
  final String Function(double value)? figure;

  /// What it is multiplied by where a person reads and types it (a hundred,
  /// for a part of one said in %).
  final double factor;

  /// Whether it is the operator's value, not the design's.
  final bool set;
  final VoidCallback? reset;
  final Key? resetKey;

  @override
  Widget build(BuildContext context) {
    final shown = value.clamp(min, max).toDouble();
    // (Steps of a tenth add up to a little more or less than the number.)
    double snapped(double at) => double.parse(
          (min + ((at - min) / step).round() * step)
              .clamp(min, max)
              .toStringAsFixed(3),
        );
    return WebsiteTransactionalSlider(
      value: shown,
      min: min,
      max: max,
      divisions: ((max - min) / step).round(),
      transactionIdentity: (binding.identity, label),
      asyncBinding: binding,
      onCommit: (at) => onChanged(snapped(at)),
      builder: (context, draft, slider) {
        final own = set || draft != shown;
        final says = figure?.call(draft) ?? '${draft.round()} px';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _EditorFieldLabel(label: label)),
                _PanelFigure(
                  says,
                  set: own,
                  number: draft * factor,
                  onNumber: (typed) =>
                      onChanged((typed / factor).clamp(min, max).toDouble()),
                  reset: reset,
                  resetKey: resetKey,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Semantics(
              label: label,
              value: says,
              child: SizedBox(
                // A finger needs room to take the thumb.
                height: VbDensity.resolve(context).isTouch ? 48 : 28,
                child: SliderTheme(
                  data: _PanelLook.slider(context, set: own),
                  child: slider,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What goes with the label of the field under it: what the field is for, a
/// touch away, and what opens beside it (a text's letters).
class _FieldNote extends InheritedWidget {
  const _FieldNote({this.help, this.action, required super.child});

  final String? help;
  final Widget? action;

  static _FieldNote? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FieldNote>();

  @override
  bool updateShouldNotify(_FieldNote old) =>
      help != old.help || action != old.action;
}

class _EditorFieldLabel extends StatelessWidget {
  const _EditorFieldLabel({required this.label, this.style, this.attribution});

  final String label;
  final TextStyle? style;
  final Widget? attribution;

  @override
  Widget build(BuildContext context) {
    final hasLabel = label.trim().isNotEmpty;
    if (!hasLabel && attribution == null) return const SizedBox.shrink();
    final note = _FieldNote.maybeOf(context);
    final help = note?.help?.trim() ?? '';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (hasLabel)
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(label, style: style ?? _PanelLook.label(context)),
                ),
                if (help.isNotEmpty) ResponsiveFieldHelp(help),
              ],
            ),
          ),
        // (Its own size: what says nothing takes none of the line.)
        if (attribution != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: attribution,
          ),
        if (note?.action case final action?) action,
      ],
    );
  }
}

/// A text's field and its letters: «Aa» at the end of its label opens them
/// under it. On the page they are changed over the text itself.
class _LetteredField extends StatefulWidget {
  const _LetteredField({
    required this.name,
    required this.field,
    required this.letters,
    this.own = false,
  });

  /// The field's key, for its button's.
  final String name;
  final Widget field;
  final Widget letters;

  /// Whether the text has letters of its own.
  final bool own;

  @override
  State<_LetteredField> createState() => _LetteredFieldState();
}

class _LetteredFieldState extends State<_LetteredField> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final extent = VbDensity.resolve(context).isTouch ? 48.0 : 24.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldNote(
          help: _FieldNote.maybeOf(context)?.help,
          action: IconButton(
            key: ValueKey<String>('website-letters-${widget.name}'),
            tooltip: 'Letra',
            isSelected: _open,
            onPressed: () => setState(() => _open = !_open),
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(width: extent, height: extent),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: _open || widget.own
                  ? websiteEditorAccent(context)
                  : colors.onSurfaceVariant,
              backgroundColor:
                  _open ? colors.onSurface.withValues(alpha: .08) : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            icon: const Icon(Icons.text_format_rounded),
          ),
          child: widget.field,
        ),
        if (_open) ...[const SizedBox(height: 8), widget.letters],
      ],
    );
  }
}

/// One of the things a [_PanelRow] can do.
class _PanelRowAction extends StatelessWidget {
  const _PanelRowAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.danger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final extent = VbDensity.resolve(context).isTouch ? 48.0 : 28.0;
    // What it does is its name to whoever doesn't see it, and not a second
    // time as the sign that shows under the pointer.
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: IconButton(
        onPressed: onPressed,
        iconSize: 16,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: extent, height: extent),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: danger ? colors.error : colors.onSurfaceVariant,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
        icon: Icon(icon, semanticLabel: tooltip),
      ),
    );
  }
}

/// The name of a list of the panel, how many it has and what adds one more.
class _PanelListHead extends StatelessWidget {
  const _PanelListHead({
    required this.title,
    required this.count,
    this.help,
    this.attribution,
    this.actions = const <Widget>[],
  });

  final String title;
  final int count;
  final String? help;
  final Widget? attribution;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final help = this.help?.trim() ?? '';
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$count',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                if (help.isNotEmpty) ResponsiveFieldHelp(help),
              ],
            ),
          ),
          if (attribution case final attribution?) ...[
            attribution,
            const SizedBox(width: 6),
          ],
          ...actions,
        ],
      ),
    );
  }
}

/// The head of a part of a page: where it is and what goes back there.
class _PanelCrumbs extends StatelessWidget {
  const _PanelCrumbs({
    required this.parent,
    required this.title,
    required this.backKey,
    required this.onBack,
  });

  final String parent;
  final String title;
  final Key backKey;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final extent = VbDensity.resolve(context).isTouch ? 48.0 : 36.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 16, 8),
          child: Row(
            children: [
              Tooltip(
                message: 'Volver a las secciones',
                child: InkWell(
                  key: backKey,
                  onTap: onBack,
                  borderRadius: BorderRadius.circular(_PanelLook.radius),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: extent,
                      minWidth: extent,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.arrow_back_rounded,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            parent,
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: colors.onSurfaceVariant.withValues(alpha: .7),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.outlineVariant),
      ],
    );
  }
}

/// What the controls under it change, when it is more than what is in hand
/// (the template of many pages, what comes from the catalog): a well with
/// its name, the rest in its sign, and what can be done about it.
class _PanelScope extends StatelessWidget {
  const _PanelScope({
    super.key,
    required this.icon,
    required this.title,
    this.help,
    this.marked = false,
    this.child,
  });

  final IconData icon;
  final String title;
  final String? help;

  /// It reaches further than it looks: in the editor's accent.
  final bool marked;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent = websiteEditorAccent(context);
    return Container(
      padding: EdgeInsets.fromLTRB(12, 4, 8, child == null ? 4 : 8),
      decoration: BoxDecoration(
        color:
            marked ? accent.withValues(alpha: .14) : _PanelLook.field(context),
        borderRadius: BorderRadius.circular(_PanelLook.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: marked ? accent : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 12.5,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (help case final help?) ResponsiveFieldHelp(help),
              ],
            ),
          ),
          if (child case final child?) child,
        ],
      ),
    );
  }
}

/// What goes together in the panel: its name, what it holds and a hairline
/// before the next one. No card around it: the panel is already one.
class _PanelGroup extends StatelessWidget {
  const _PanelGroup({
    super.key,
    required this.title,
    required this.children,
    this.help,
    this.last = false,
  });

  /// Empty: what it holds, without a name.
  final String title;
  final List<Widget> children;

  /// What it is for, a touch away.
  final String? help;
  final bool last;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty) ...[
            Row(
              children: [
                Flexible(child: _SectionHeader(title)),
                if (help?.trim() case final help? when help.isNotEmpty)
                  ResponsiveFieldHelp(help),
              ],
            ),
            const SizedBox(height: 10),
          ],
          for (final (index, child) in children.indexed) ...[
            if (index > 0) const SizedBox(height: 8),
            child,
          ],
          if (!last) ...[
            const SizedBox(height: 18),
            Divider(
              height: 1,
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: .08),
            ),
            const SizedBox(height: 18),
          ],
        ],
      );
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
      ),
    );
  }
}

/// Collapsible section for progressive disclosure in the inspector.
class _CollapsibleSection extends StatefulWidget {
  final String title;
  final List<Widget> children;
  final bool initiallyExpanded;
  final IconData? icon;

  const _CollapsibleSection({
    super.key,
    required this.title,
    required this.children,
    this.initiallyExpanded = true,
    this.icon,
  });

  @override
  State<_CollapsibleSection> createState() => _CollapsibleSectionState();
}

class _CollapsibleSectionState extends State<_CollapsibleSection> {
  late bool _isExpanded;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
  }

  @override
  void didUpdateWidget(covariant _CollapsibleSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    // React to changes in initiallyExpanded (e.g., when active element changes)
    if (widget.initiallyExpanded != oldWidget.initiallyExpanded) {
      setState(() {
        _isExpanded = widget.initiallyExpanded;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // What the section is for goes to a sign by its name, a touch away; a
    // warning stays in sight.
    bool isNote(Widget child) => child is _CatalogHelp && !child.warning;
    final help = widget.children
        .where(isNote)
        .map((note) => (note as _CatalogHelp).text)
        .join('\n\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _isExpanded,
          child: InkWell(
            onTap: () => setState(() => _isExpanded = !_isExpanded),
            borderRadius: BorderRadius.circular(_PanelLook.radius),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon, color: colors.onSurfaceVariant, size: 17),
                    const SizedBox(width: 9),
                  ],
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            widget.title,
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (help.isNotEmpty) ResponsiveFieldHelp(help),
                      ],
                    ),
                  ),
                  Icon(
                    _isExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: colors.onSurfaceVariant,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_isExpanded)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final child in widget.children)
                  if (!isNote(child)) child,
              ],
            ),
          ),
        Divider(height: 1, color: colors.onSurface.withValues(alpha: .08)),
      ],
    );
  }
}

class _EditorTextField extends StatefulWidget {
  final String label;
  final String value;
  final Function(String) onChanged;
  final TextEditingController? controller;
  final int maxLines;
  final String? hint;
  final Widget? attribution;
  final WebsiteAsyncFieldBinding? asyncBinding;

  const _EditorTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.controller,
    this.maxLines = 1,
    this.hint,
    this.attribution,
    this.asyncBinding,
  });

  @override
  State<_EditorTextField> createState() => _EditorTextFieldState();
}

class _EditorTextFieldState extends State<_EditorTextField> {
  TextEditingController? _internalController;
  final FocusNode _focusNode = FocusNode();
  WebsiteContinuousFieldArm? _continuousArm;
  WebsiteAsyncFieldBinding? _openingBinding;

  TextEditingController get _effectiveController {
    return widget.controller ??
        (_internalController ??= TextEditingController(text: widget.value));
  }

  @override
  void initState() {
    super.initState();
    // Only create internal controller if external not provided
    if (widget.controller == null) {
      _internalController = TextEditingController(text: widget.value);
    }
    _focusNode.addListener(_handleFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _EditorTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ownerChanged =
        oldWidget.asyncBinding?.identity != widget.asyncBinding?.identity;
    if (ownerChanged && _continuousArm != null) {
      _cancelTransaction(
        liveBinding: widget.asyncBinding ?? oldWidget.asyncBinding,
      );
    }
    // Only update internal controller if we own it and value changed externally
    if (widget.controller == null && _internalController != null) {
      if ((ownerChanged || !_focusNode.hasFocus) &&
          oldWidget.value != widget.value &&
          _internalController!.text != widget.value) {
        _internalController!.text = widget.value;
      }
    }
  }

  void _handleFocusChanged() {
    if (_focusNode.hasFocus) {
      _beginTransaction();
    } else {
      _finishTransaction();
    }
  }

  void _beginTransaction() {
    if (_continuousArm != null) return;
    final binding = widget.asyncBinding;
    final begin = binding?.beginContinuous;
    if (binding == null || begin == null) return;
    final arm = begin(widget.value);
    if (arm == null) return;
    _continuousArm = arm;
    _openingBinding = binding;
  }

  void _publish(String value) {
    if (_continuousArm == null) _beginTransaction();
    final arm = _continuousArm;
    final binding = widget.asyncBinding;
    final update = binding?.updateContinuous;
    if (arm != null && update != null) {
      final result = update(arm, value, () {
        final callbackResult = widget.onChanged(value);
        return callbackResult is WebsiteInlineMutationResult
            ? callbackResult
            : WebsiteInlineMutationResult.committed;
      });
      if (!result.accepted) {
        _continuousArm = null;
        _openingBinding = null;
        _restoreVisibleValue();
      }
      return;
    }
    if (widget.asyncBinding != null) return;
    widget.onChanged(value);
  }

  void _finishTransaction() {
    final arm = _continuousArm;
    final binding = widget.asyncBinding ?? _openingBinding;
    _continuousArm = null;
    _openingBinding = null;
    if (arm != null) {
      final result = binding?.finishContinuous?.call(arm);
      if (result == WebsiteInlineMutationResult.rejected) {
        _restoreVisibleValue();
      }
    }
  }

  void _cancelTransaction({WebsiteAsyncFieldBinding? liveBinding}) {
    final arm = _continuousArm;
    final binding = liveBinding ?? widget.asyncBinding ?? _openingBinding;
    _continuousArm = null;
    _openingBinding = null;
    if (arm != null) binding?.cancelContinuous?.call(arm);
    _restoreVisibleValue();
  }

  void _restoreVisibleValue() {
    final controller = _effectiveController;
    if (controller.text == widget.value) return;
    controller.value = TextEditingValue(
      text: widget.value,
      selection: TextSelection.collapsed(offset: widget.value.length),
    );
  }

  @override
  void dispose() {
    _finishTransaction();
    _focusNode
      ..removeListener(_handleFocusChanged)
      ..dispose();
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasLabel =
        widget.label.trim().isNotEmpty || widget.attribution != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasLabel) ...[
          _EditorFieldLabel(
            label: widget.label,
            attribution: widget.attribution,
          ),
          const SizedBox(height: 6),
        ],
        Focus(
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              _cancelTransaction();
              node.unfocus();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextFormField(
            focusNode: _focusNode,
            controller: _effectiveController,
            maxLines: widget.maxLines,
            style: _PanelLook.value(context),
            decoration: _PanelLook.input(context, hint: widget.hint),
            onChanged: _publish,
            onEditingComplete: () {
              _finishTransaction();
              _focusNode.unfocus();
            },
          ),
        ),
      ],
    );
  }
}

class _EditorToggle extends StatelessWidget {
  final String label;
  final bool value;
  final Function(bool) onChanged;
  final Widget? attribution;

  const _EditorToggle({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.attribution,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final toggle = Switch(
      value: value,
      onChanged: onChanged,
      activeThumbColor: colors.onPrimary,
      activeTrackColor: websiteEditorAccent(context),
      inactiveThumbColor: colors.onSurfaceVariant,
      inactiveTrackColor: _PanelLook.field(context),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    );
    // Its label is the shell's: at the end of its line.
    if (label.trim().isEmpty && attribution == null) return toggle;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: _EditorFieldLabel(
            label: label,
            attribution: attribution,
            style: _PanelLook.value(context).copyWith(fontSize: 12.5),
          ),
        ),
        const SizedBox(width: 8),
        toggle,
      ],
    );
  }
}

/// One option of an [_EditorChoiceList].
class _EditorChoice<T> {
  const _EditorChoice({
    required this.value,
    required this.label,
    this.description,
  });

  final T value;
  final String label;

  /// One line that says what choosing it does.
  final String? description;
}

/// A choice among a handful of options, all in sight (2026-11-30): a line
/// each, the chosen one filled and marked. For more options than
/// `VbSegmented`'s four; never a floating menu. What an option does is in
/// its sign. [keyPrefix] names each row (`<keyPrefix>-<value>`).
class _EditorChoiceList<T> extends StatelessWidget {
  const _EditorChoiceList({
    super.key,
    required this.groupLabel,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.keyPrefix,
  });

  final String groupLabel;
  final T value;
  final List<_EditorChoice<T>> options;
  final ValueChanged<T>? onChanged;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final accent = websiteEditorAccent(context);
    final touch = VbDensity.resolve(context).isTouch;
    return Semantics(
      container: true,
      label: groupLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final option in options)
            Semantics(
              inMutuallyExclusiveGroup: true,
              checked: option.value == value,
              button: true,
              label: option.label,
              hint: option.description,
              excludeSemantics: true,
              child: Material(
                color: option.value == value
                    ? colors.onSurface.withValues(alpha: .08)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(_PanelLook.radius),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: ValueKey<String>('$keyPrefix-${option.value}'),
                  onTap:
                      onChanged == null ? null : () => onChanged!(option.value),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: touch ? 48 : 36),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10, right: 6),
                      child: Row(
                        children: [
                          Icon(
                            option.value == value
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 17,
                            color: option.value == value
                                ? accent
                                : colors.onSurfaceVariant.withValues(alpha: .7),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              option.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _PanelLook.value(context).copyWith(
                                fontWeight: option.value == value
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (option.description case final description?)
                            ResponsiveFieldHelp(description),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditorSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? valueLabel;
  final ValueChanged<double> onCommit;
  final Object transactionIdentity;
  final WebsiteAsyncFieldBinding asyncBinding;
  final Widget? attribution;

  const _EditorSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onCommit,
    required this.transactionIdentity,
    required this.asyncBinding,
    this.divisions,
    this.valueLabel,
    this.attribution,
  });

  @override
  Widget build(BuildContext context) {
    return WebsiteTransactionalSlider(
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      onCommit: onCommit,
      transactionIdentity: transactionIdentity,
      asyncBinding: asyncBinding,
      builder: (context, draft, slider) {
        final figure = _PanelFigure(valueLabel ?? draft.toInt().toString());
        final track = SizedBox(
          height: VbDensity.resolve(context).isTouch ? 48 : 28,
          child: SliderTheme(data: _PanelLook.slider(context), child: slider),
        );
        // Its label is the shell's, over it: its figure, at its end.
        if (label.trim().isEmpty && attribution == null) {
          return Row(
            children: [
              Expanded(child: track),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48),
                child: Align(alignment: Alignment.centerRight, child: figure),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _EditorFieldLabel(
                    label: label,
                    attribution: attribution,
                  ),
                ),
                figure,
              ],
            ),
            const SizedBox(height: 2),
            track,
          ],
        );
      },
    );
  }
}

class _EditorDropdown extends StatelessWidget {
  final String label;
  final String value;
  final List<(String, String)> options; // (value, label)
  final Function(String) onChanged;
  final Widget? attribution;

  const _EditorDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.attribution,
  });

  @override
  Widget build(BuildContext context) {
    final selectedLabel = options
        .firstWhere(
          (opt) => opt.$1 == value,
          orElse: () => (value, value),
        )
        .$2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.trim().isNotEmpty || attribution != null) ...[
          _EditorFieldLabel(label: label, attribution: attribution),
          const SizedBox(height: 6),
        ],
        MenuAnchor(
          style: MenuStyle(
            backgroundColor:
                WidgetStateProperty.all(WebsiteEditorInspectorTheme.raised),
            surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
            padding: WidgetStateProperty.all(const EdgeInsets.all(4)),
            shape: WidgetStateProperty.all(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
          ),
          menuChildren: options.map((opt) {
            final isSelected = opt.$1 == value;
            return MenuItemButton(
              onPressed: () => onChanged(opt.$1),
              trailingIcon: isSelected
                  ? Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: websiteEditorAccent(context),
                    )
                  : null,
              style: ButtonStyle(
                foregroundColor: WidgetStateProperty.all(
                  Theme.of(context).colorScheme.onSurface,
                ),
                padding: WidgetStateProperty.all(
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                shape: WidgetStateProperty.all(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
              child: Container(
                constraints: const BoxConstraints(minWidth: 120),
                child: Text(
                  opt.$2,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            );
          }).toList(),
          builder:
              (BuildContext context, MenuController controller, Widget? child) {
            return InkWell(
              onTap: () {
                if (controller.isOpen) {
                  controller.close();
                } else {
                  controller.open();
                }
              },
              borderRadius: BorderRadius.circular(_PanelLook.radius),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: _PanelLook.field(context),
                  borderRadius: BorderRadius.circular(_PanelLook.radius),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        selectedLabel,
                        style: _PanelLook.value(context),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(
                      Icons.expand_more_rounded,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      size: 18,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ImagePicker extends StatefulWidget {
  final String? currentUrl;
  final ValueChanged<String>? onChanged;
  final ValueChanged<WebsiteMediaAsset>? onAssetChanged;
  final bool allowProductLink;
  final WebsiteAsyncFieldBinding? asyncBinding;

  const _ImagePicker({
    this.currentUrl,
    this.onChanged,
    this.onAssetChanged,
    this.allowProductLink = false,
    this.asyncBinding,
  }) : assert(onChanged != null || onAssetChanged != null);

  @override
  State<_ImagePicker> createState() => _ImagePickerState();
}

class _VideoPicker extends StatefulWidget {
  final String? currentUrl;
  final Function(String) onChanged;
  final WebsiteAsyncFieldBinding? asyncBinding;

  const _VideoPicker({
    this.currentUrl,
    required this.onChanged,
    this.asyncBinding,
  });

  @override
  State<_VideoPicker> createState() => _VideoPickerState();
}

class _VideoPickerState extends State<_VideoPicker> {
  bool _isUploading = false;

  bool get _hasVideo =>
      widget.currentUrl != null && widget.currentUrl!.isNotEmpty;

  Future<String> _getTenantId() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) throw Exception('Usuario no autenticado');

    final profileResponse = await Supabase.instance.client
        .from('user_profiles')
        .select('tenant_id')
        .eq('user_id', user.id)
        .single();

    return profileResponse['tenant_id'] as String;
  }

  String _videoContentType(PlatformFile file) {
    final ext = (file.extension ?? '').toLowerCase();
    if (ext == 'mp4') return 'video/mp4';
    if (ext.isNotEmpty) return 'video/$ext';
    return 'video/mp4';
  }

  Future<void> _uploadVideoFile() async {
    final openingCallback = widget.onChanged;
    final currentUrl = widget.currentUrl;
    final openingBinding = widget.asyncBinding;
    final arm = openingBinding?.capture();
    final remoteArm = openingBinding?.capture();
    if (openingBinding != null && (arm == null || remoteArm == null)) return;
    final remoteAuthority = websiteRemoteAuthorityResolver(
      openingBinding: openingBinding,
      remoteArm: remoteArm,
      liveBinding: () => widget.asyncBinding,
      isMounted: () => mounted,
      operation: 'subir un video del bloque web',
    );
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.video,
        allowMultiple: false,
        withData: true,
      );

      if (!mounted) return;
      if (result == null || result.files.isEmpty) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.unchanged,
          );
        }
        return;
      }

      final file = result.files.first;
      if (file.bytes == null) {
        var accepted =
            arm == null && identical(widget.onChanged, openingCallback);
        if (arm != null) {
          accepted = widget.asyncBinding
                  ?.commit(
                    arm,
                    () => WebsiteInlineMutationResult.unchanged,
                  )
                  .accepted ??
              false;
        }
        if (accepted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Error: No se pudo leer el archivo')),
          );
        }
        return;
      }

      setState(() => _isUploading = true);

      final authority = remoteAuthority?.call();
      if (remoteAuthority != null && authority == null) {
        throw const WebsiteEditorWriteSupersededException(
          'La sesión del editor cambió antes de subir el video.',
        );
      }
      final writeGuard = authority?.claimForWrite();
      final tenantId = authority?.tenantId ?? await _getTenantId();

      final fileName =
          'video_${DateTime.now().millisecondsSinceEpoch}_${file.name}';
      final storagePath = '$tenantId/videos/$fileName';

      writeGuard?.call();
      await Supabase.instance.client.storage
          .from('website-assets')
          .uploadBinary(
            storagePath,
            file.bytes!,
            fileOptions: FileOptions(contentType: _videoContentType(file)),
          );
      writeGuard?.call();
      authority?.ensureCurrent();

      final publicUrl = Supabase.instance.client.storage
          .from('website-assets')
          .getPublicUrl(storagePath);

      if (!mounted) return;
      if (widget.currentUrl != currentUrl) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.rejected,
          );
        }
        return;
      }

      // (Its row says it is there: nothing else has to.)
      if (arm != null) {
        widget.asyncBinding?.commit(arm, () {
          if (publicUrl == currentUrl) {
            return WebsiteInlineMutationResult.unchanged;
          }
          widget.onChanged(publicUrl);
          return WebsiteInlineMutationResult.committed;
        });
      } else if (identical(widget.onChanged, openingCallback)) {
        widget.onChanged(publicUrl);
      }
    } catch (e) {
      debugPrint('[VideoPicker] Error uploading video: $e');
      var accepted = mounted && identical(widget.onChanged, openingCallback);
      if (mounted && arm != null) {
        final liveBinding = widget.asyncBinding;
        accepted = liveBinding != null &&
            liveBinding
                .commit(
                  arm,
                  () => WebsiteInlineMutationResult.unchanged,
                )
                .accepted;
      }
      if (accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al subir video: $e'),
            backgroundColor: Colors.red,
          ),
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
    if (_isUploading || !_hasVideo) {
      return _AddItemButton(
        label: _isUploading ? 'Subiendo…' : 'Subir video',
        icon: Icons.upload_rounded,
        onPressed: _isUploading ? null : _uploadVideoFile,
      );
    }
    return _PanelRow(
      title: 'Archivo de video',
      selected: true,
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Icon(
          Icons.movie_outlined,
          size: 17,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      actions: [
        _PanelRowAction(
          icon: Icons.upload_rounded,
          tooltip: 'Cambiar',
          onPressed: _uploadVideoFile,
        ),
        _PanelRowAction(
          icon: Icons.close_rounded,
          tooltip: 'Quitar',
          onPressed: () => widget.onChanged(''),
        ),
      ],
    );
  }
}

class _ImagePickerState extends State<_ImagePicker> {
  bool _isRemovingBackground = false;

  void _emitAsset(WebsiteMediaAsset asset) {
    final onAssetChanged = widget.onAssetChanged;
    if (onAssetChanged != null) {
      onAssetChanged(asset);
      return;
    }
    widget.onChanged?.call(asset.publicUrl);
  }

  void _emitUrl(String url) {
    _emitAsset(
      WebsiteMediaAsset(
        name: url.isEmpty ? 'Sin imagen' : 'Imagen seleccionada',
        path: url,
        publicUrl: url,
      ),
    );
  }

  Future<String?> _currentTenantId() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return null;
    final profile = await Supabase.instance.client
        .from('user_profiles')
        .select('tenant_id')
        .eq('user_id', user.id)
        .maybeSingle();
    return profile?['tenant_id']?.toString();
  }

  Future<void> _removeBackground() async {
    final currentUrl = widget.currentUrl?.trim() ?? '';
    if (currentUrl.isEmpty || _isRemovingBackground) return;
    final openingOnChanged = widget.onChanged;
    final openingOnAssetChanged = widget.onAssetChanged;
    final allowProductLink = widget.allowProductLink;
    final openingBinding = widget.asyncBinding;
    final arm = openingBinding?.capture();
    final remoteArm = openingBinding?.capture();
    if (openingBinding != null && (arm == null || remoteArm == null)) return;
    final remoteAuthority = websiteRemoteAuthorityResolver(
      openingBinding: openingBinding,
      remoteArm: remoteArm,
      liveBinding: () => widget.asyncBinding,
      isMounted: () => mounted,
      operation: 'quitar el fondo de una imagen del bloque web',
    );
    setState(() => _isRemovingBackground = true);
    try {
      final selection = await showWebsiteBackgroundRemovalDialog(
        context: context,
        imageUrl: currentUrl,
        remoteWriteAuthority: remoteAuthority,
      );
      if (!mounted) return;
      if (selection == null) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.unchanged,
          );
        }
        return;
      }
      final service = WebsiteBackgroundRemovalService();
      String resultUrl;
      if (selection.imageUrl != null) {
        resultUrl = selection.imageUrl!;
      } else {
        final authority = remoteAuthority?.call();
        if (remoteAuthority != null && authority == null) {
          throw const WebsiteEditorWriteSupersededException(
            'La sesión del editor cambió antes de guardar la imagen.',
          );
        }
        final writeGuard = authority?.claimForWrite();
        resultUrl = await service.uploadTransparentPng(
          selection.pngBytes!,
          prefix: 'block-no-bg',
          originalUrl: currentUrl,
          tenantId: authority?.tenantId ?? await _currentTenantId(),
          writeGuard: writeGuard,
        );
        authority?.ensureCurrent();
      }
      if (!mounted) return;
      if (widget.currentUrl?.trim() != currentUrl ||
          widget.allowProductLink != allowProductLink) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.rejected,
          );
        }
        return;
      }
      final asset = WebsiteMediaAsset(
        name: 'Imagen seleccionada',
        path: resultUrl,
        publicUrl: resultUrl,
      );
      var accepted = false;
      if (arm != null) {
        final liveBinding = widget.asyncBinding;
        accepted = liveBinding != null &&
            liveBinding.commit(arm, () {
              _emitAsset(asset);
              return WebsiteInlineMutationResult.committed;
            }).accepted;
      } else if (identical(widget.onChanged, openingOnChanged) &&
          identical(widget.onAssetChanged, openingOnAssetChanged)) {
        _emitAsset(asset);
        accepted = true;
      }
      if (accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Fondo eliminado y versión web optimizada guardada.'),
          ),
        );
      }
    } catch (error) {
      var accepted = mounted &&
          identical(widget.onChanged, openingOnChanged) &&
          identical(widget.onAssetChanged, openingOnAssetChanged);
      if (mounted && arm != null) {
        final liveBinding = widget.asyncBinding;
        accepted = liveBinding != null &&
            liveBinding
                .commit(
                  arm,
                  () => WebsiteInlineMutationResult.unchanged,
                )
                .accepted;
      }
      if (accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRemovingBackground = false);
    }
  }

  Future<void> _pickAndUploadImage() async {
    final currentUrl = widget.currentUrl;
    final openingOnChanged = widget.onChanged;
    final openingOnAssetChanged = widget.onAssetChanged;
    final allowProductLink = widget.allowProductLink;
    final openingBinding = widget.asyncBinding;
    final arm = openingBinding?.capture();
    final remoteArm = openingBinding?.capture();
    if (openingBinding != null && (arm == null || remoteArm == null)) return;
    final remoteAuthority = websiteRemoteAuthorityResolver(
      openingBinding: openingBinding,
      remoteArm: remoteArm,
      liveBinding: () => widget.asyncBinding,
      isMounted: () => mounted,
      operation: 'subir una imagen del bloque web',
    );
    try {
      final selection = await showWebsiteMediaPicker(
        context: context,
        currentUrl: currentUrl,
        allowProductLink: allowProductLink,
        remoteWriteAuthority: remoteAuthority,
      );
      if (!mounted) return;
      if (widget.currentUrl != currentUrl ||
          widget.allowProductLink != allowProductLink) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.rejected,
          );
        }
        return;
      }
      if (selection == null) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.unchanged,
          );
        }
        return;
      }
      if (arm != null) {
        final liveBinding = widget.asyncBinding;
        if (liveBinding == null) return;
        liveBinding.commit(arm, () {
          _emitAsset(selection);
          return WebsiteInlineMutationResult.committed;
        });
        return;
      }
      if (!identical(widget.onChanged, openingOnChanged) ||
          !identical(widget.onAssetChanged, openingOnAssetChanged)) {
        return;
      }
      _emitAsset(selection);
    } catch (e) {
      debugPrint('Error selecting image: $e');
      var accepted = mounted &&
          identical(widget.onChanged, openingOnChanged) &&
          identical(widget.onAssetChanged, openingOnAssetChanged);
      if (mounted && arm != null) {
        final liveBinding = widget.asyncBinding;
        accepted = liveBinding != null &&
            liveBinding
                .commit(
                  arm,
                  () => WebsiteInlineMutationResult.unchanged,
                )
                .accepted;
      }
      if (accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al seleccionar imagen: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final url = widget.currentUrl?.trim() ?? '';
    final hasImage = url.isNotEmpty;
    final empty = ColoredBox(
      color: _PanelLook.field(context),
      child: Icon(
        hasImage ? Icons.broken_image_outlined : Icons.image_outlined,
        size: 18,
        color: colors.onSurfaceVariant,
      ),
    );
    // As `ResponsiveMediaField`: the photo, and what it can do beside it.
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          label: hasImage ? 'Imagen elegida' : 'Sin imagen',
          image: true,
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _pickAndUploadImage,
              child: SizedBox.square(
                dimension: ResponsiveMediaField.thumbnailSize,
                child: hasImage
                    ? Image.network(
                        url,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => empty,
                      )
                    : empty,
              ),
            ),
          ),
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _action(
              hasImage ? 'Cambiar' : 'Elegir',
              _pickAndUploadImage,
            ),
            if (hasImage) ...[
              _action(
                _isRemovingBackground ? 'Quitando fondo…' : 'Quitar fondo',
                _isRemovingBackground ? null : _removeBackground,
              ),
              _action('Quitar', () => _emitUrl('')),
            ],
          ],
        ),
      ],
    );
  }

  Widget _action(String label, VoidCallback? onPressed) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: Size(0, VbDensity.resolve(context).controlHeight),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        ),
      );
}
