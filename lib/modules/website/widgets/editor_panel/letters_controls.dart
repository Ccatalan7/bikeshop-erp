part of '../website_editor_panel.dart';

/// The letters of a text, under its field: what its toolbar on the page
/// changes, in the panel. Each number is the design's, as the page draws it,
/// until a person changes it.
class _Letters extends StatefulWidget {
  const _Letters({
    required this.provider,
    required this.blockId,
    required this.text,
    required this.formatting,
    required this.binding,
    required this.onChanged,
  });

  final WebsiteEditModeProvider provider;
  final String blockId;

  /// What its block calls the text: `title`, or `title@slides#0` for an
  /// item's.
  final String text;

  final TextFormatting formatting;

  /// What writes it as it goes, all of a drag one step of the history.
  final WebsiteAsyncFieldBinding binding;
  final ValueChanged<TextFormatting> onChanged;

  @override
  State<_Letters> createState() => _LettersState();
}

class _LettersState extends State<_Letters> {
  WebsiteDrawnLetters? _drawn;
  Timer? _reading;

  /// The page draws a change a moment after it is made.
  static const _settle = Duration(milliseconds: 400);

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void didUpdateWidget(covariant _Letters old) {
    super.didUpdateWidget(old);
    if (old.blockId != widget.blockId || old.text != widget.text) {
      _drawn = null;
    }
    _reading?.cancel();
    if (widget.provider.drawnLetters == null) return;
    _reading = Timer(_settle, () => unawaited(_read()));
  }

  @override
  void dispose() {
    _reading?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    final read = widget.provider.drawnLetters;
    if (read == null) return;
    final (block, text) = (widget.blockId, widget.text);
    final drawn = await read(block, text, _now.toJson());
    if (!mounted || block != widget.blockId || text != widget.text) return;
    if (drawn != null && drawn != _drawn) setState(() => _drawn = drawn);
  }

  TextFormatting get _now => widget.formatting;

  void _change(Map<String, Object?> changes) =>
      widget.onChanged(_now.withChanges(changes));

  /// Writes a color: the theme's own where it is one of them, so it goes
  /// with the theme; the design's again for one that does not cover.
  void _paint(String code, WebsiteTextTheme theme) {
    final color = parseWebsiteEditorColor(code);
    if (websiteEditorColorOpacity(color) == 0) {
      widget.onChanged(_now.withTextColor(null));
      return;
    }
    for (final role in WebsiteTextColorRole.values) {
      if (theme.colorOf(role).toARGB32() == color.toARGB32()) {
        widget.onChanged(_now.withColorRole(role));
        return;
      }
    }
    widget.onChanged(_now.withTextColor(color));
  }

  static const _sides = [
    ('left', Icons.format_align_left_rounded, 'A la izquierda'),
    ('center', Icons.format_align_center_rounded, 'Al centro'),
    ('right', Icons.format_align_right_rounded, 'A la derecha'),
    ('justify', Icons.format_align_justify_rounded, 'Justificado'),
  ];

  /// Whether the design draws it bold, and whether it is drawn so now: a
  /// title that is bold already is let go of it by the same key.
  bool get _designBold =>
      (_now.textStyle?.weight ?? _drawn?.weight ?? 400) >= 600;
  bool get _bold =>
      _now.isBold ||
      switch (_now.fontWeight) {
        final weight? => weight.value >= 600,
        null => _designBold,
      };

  void _toggleBold() => _change({
        'bold': _bold || _designBold ? null : true,
        'fontWeight': _bold && _designBold
            ? FontWeight.values.indexOf(FontWeight.w400)
            : null,
      });

  static String _tenths(double value) => value
      .toStringAsFixed(value == value.roundToDouble() ? 0 : 1)
      .replaceFirst('.', ',');

  @override
  Widget build(BuildContext context) {
    final theme = WebsiteTextTheme.ofSite(context);
    final colors = Theme.of(context).colorScheme;
    final now = _now;
    final drawn = _drawn;
    final scale = drawn?.scale ?? 1;
    final band = switch (WebsiteEditorAuthoringViewportScope.effectiveOf(
      context,
      fallback: widget.provider.previewViewport,
    )) {
      WebsiteViewport.mobile => WebsiteTextBand.phone,
      WebsiteViewport.tablet => WebsiteTextBand.tablet,
      WebsiteViewport.desktop => WebsiteTextBand.desktop,
    };
    double sizeOf(WebsiteTextStyle style) => style.size(
          band,
          headingSize: theme.headingSize,
          bodySize: theme.bodySize,
        );
    final designed = drawn?.size ??
        sizeOf(
          now.textStyle ??
              (widget.text.toLowerCase().startsWith('title')
                  ? WebsiteTextStyle.title2
                  : WebsiteTextStyle.body),
        );
    final role = now.colorRole;
    final color = role == null ? now.textColor : theme.colorOf(role);

    return Padding(
      key: ValueKey<String>('website-letters-of-${widget.text}'),
      padding: const EdgeInsets.only(bottom: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: colors.onSurface.withValues(alpha: .12),
              width: 2,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _EditorDropdown(
                key: const ValueKey<String>('website-letters-style'),
                label: 'Estilo',
                value: now.textStyle?.storageValue ?? '',
                options: [
                  ('', 'Del diseño'),
                  for (final style in WebsiteTextStyle.values)
                    (
                      style.storageValue,
                      '${style.label} · ${sizeOf(style).round()}',
                    ),
                ],
                onChanged: (value) => widget.onChanged(
                  now.withTextStyle(WebsiteTextStyle.fromStorage(value)),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _LetterKeys(
                    label: 'Letra',
                    keys: [
                      _LetterKey(
                        icon: Icons.format_bold_rounded,
                        label: 'Negrita',
                        on: _bold,
                        onTap: _toggleBold,
                      ),
                      if (drawn?.slants ?? true)
                        _LetterKey(
                          icon: Icons.format_italic_rounded,
                          label: 'Cursiva',
                          on: now.isItalic,
                          onTap: () =>
                              _change({'italic': now.isItalic ? null : true}),
                        ),
                      _LetterKey(
                        icon: Icons.format_underlined_rounded,
                        label: 'Subrayado',
                        on: now.isUnderline,
                        onTap: () => _change(
                          {'underline': now.isUnderline ? null : true},
                        ),
                      ),
                    ],
                  ),
                  // (Where its place leaves its words room to go.)
                  if (drawn?.aligns ?? true)
                    _LetterKeys(
                      label: 'Alineación',
                      keys: [
                        for (final (align, icon, label) in _sides)
                          _LetterKey(
                            icon: icon,
                            label: label,
                            on: _aligned(align),
                            onTap: () => _change(
                              {'textAlign': _aligned(align) ? null : align},
                            ),
                          ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _NumberSlider(
                key: const ValueKey<String>('website-letters-size'),
                binding: widget.binding,
                label: 'Tamaño',
                value: now.fontSize == null ? designed : now.fontSize! * scale,
                min: 8,
                max: 200,
                set: now.fontSize != null,
                onChanged: (value) =>
                    _change({'fontSize': (value / scale * 10).round() / 10}),
                reset: now.fontSize == null
                    ? null
                    : () => _change({'fontSize': null}),
                resetKey: const ValueKey<String>('website-letters-size-reset'),
              ),
              const SizedBox(height: 8),
              const _EditorFieldLabel(label: 'Color'),
              const SizedBox(height: 6),
              WebsiteColorPickerField(
                label: 'Color de la letra',
                showLabel: false,
                value: color == null
                    ? ''
                    : serializeWebsiteEditorColor(color, includeAlpha: false),
                name: role?.label,
                unsetLabel: 'Del diseño',
                unsetColor: tryParseWebsiteEditorColor(drawn?.color),
                allowAlpha: false,
                allowTransparent: true,
                showInlineOpacity: false,
                asyncBinding: widget.binding,
                onChanged: (code) => _paint(code, theme),
              ),
              const SizedBox(height: 10),
              _NumberSlider(
                key: const ValueKey<String>('website-letters-line'),
                binding: widget.binding,
                label: 'Entre líneas',
                value: now.lineHeight ??
                    ((drawn?.line ?? 0) > 0
                        ? drawn!.line
                        : now.textStyle?.lineHeight ?? 1.2),
                min: .8,
                max: 2.4,
                step: .05,
                figure: (value) =>
                    value.toStringAsFixed(2).replaceFirst('.', ','),
                set: now.lineHeight != null,
                onChanged: (value) => _change({'lineHeight': value}),
                reset: now.lineHeight == null
                    ? null
                    : () => _change({'lineHeight': null}),
              ),
              const SizedBox(height: 8),
              _NumberSlider(
                key: const ValueKey<String>('website-letters-spacing'),
                binding: widget.binding,
                label: 'Entre letras',
                value: now.letterSpacing ?? drawn?.spacing ?? 0,
                min: -2,
                max: 12,
                step: .5,
                figure: (value) => '${_tenths(value)} px',
                set: now.letterSpacing != null,
                onChanged: (value) => _change({'letterSpacing': value}),
                reset: now.letterSpacing == null
                    ? null
                    : () => _change({'letterSpacing': null}),
              ),
              // Its box is made narrower with the handles on the page.
              if (now.boxWidth case final width?) ...[
                const SizedBox(height: 8),
                _NumberSlider(
                  key: const ValueKey<String>('website-letters-box'),
                  binding: widget.binding,
                  label: 'Ancho del recuadro',
                  value: width,
                  min: WebsiteTextFormattingKeys.boxWidthMin,
                  max: 1600,
                  step: 10,
                  onChanged: (value) =>
                      _change({WebsiteTextFormattingKeys.boxWidth: value}),
                  reset: () =>
                      _change({WebsiteTextFormattingKeys.boxWidth: null}),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  bool _aligned(String align) => switch (_now.textAlign) {
        TextAlign.left => align == 'left',
        TextAlign.center => align == 'center',
        TextAlign.right || TextAlign.end => align == 'right',
        TextAlign.justify => align == 'justify',
        // As its block has it.
        TextAlign.start => false,
      };
}

/// A text of a page that is not made of blocks: its field and its letters,
/// as a block's text has them.
class _PartTextField extends StatelessWidget {
  const _PartTextField({
    required this.texts,
    required this.text,
    required this.field,
  });

  final WebsitePartEditing texts;
  final WebsitePartText text;
  final Widget field;

  @override
  Widget build(BuildContext context) {
    final letters = texts.lettersOf(text);
    void write(Map<String, Object?> next) => texts.write(text, letters: next);
    return _LetteredField(
      name: text.name,
      field: field,
      own: letters.isNotEmpty,
      letters: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (texts.lettersOfAll case final pages?) ...[
            _PanelScope(
              key: const ValueKey('website-letters-shared'),
              icon: Icons.copy_all_rounded,
              title: 'La letra de $pages',
              marked: true,
            ),
            const SizedBox(height: 10),
          ],
          _Letters(
            provider: texts.provider,
            blockId: texts.selectionId,
            text: text.name,
            formatting: TextFormatting.fromJson(
              Map<String, dynamic>.of(letters),
            ),
            binding: WebsiteAsyncFieldBinding(
              identity: (texts.provider, texts.selectionId, text),
              capture: () => null,
              commit: (_, __) => WebsiteInlineMutationResult.rejected,
              beginContinuous: (_) => _PartLettersArm(letters),
              updateContinuous: (_, __, write) => write(),
              finishContinuous: (_) => WebsiteInlineMutationResult.unchanged,
              cancelContinuous: (arm) {
                write((arm as _PartLettersArm).before);
                return WebsiteInlineMutationResult.committed;
              },
            ),
            onChanged: (next) => write(next.toJson()),
          ),
        ],
      ),
    );
  }
}

/// The letters a text had when one of their controls was taken in hand.
final class _PartLettersArm implements WebsiteContinuousFieldArm {
  const _PartLettersArm(this.before);

  final Map<String, dynamic> before;
}

/// A few signs on one ground, each on or off.
class _LetterKeys extends StatelessWidget {
  const _LetterKeys({required this.label, required this.keys});

  final String label;
  final List<_LetterKey> keys;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: label,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _PanelLook.field(context),
            borderRadius: BorderRadius.circular(_PanelLook.radius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Row(mainAxisSize: MainAxisSize.min, children: keys),
          ),
        ),
      );
}

class _LetterKey extends StatelessWidget {
  const _LetterKey({
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final extent = VbDensity.resolve(context).isTouch ? 44.0 : 30.0;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        toggled: on,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color:
              on ? colors.onSurface.withValues(alpha: .14) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: extent,
              height: extent,
              child: Icon(
                icon,
                size: 17,
                color: on ? colors.onSurface : colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
