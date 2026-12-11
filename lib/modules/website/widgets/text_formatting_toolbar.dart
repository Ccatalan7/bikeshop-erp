import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_style.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';

import '../providers/website_edit_mode_provider.dart';
import '../services/website_service.dart';
import '../theme/website_resolved_theme.dart';
import 'website_color_picker.dart';
import 'website_link_value_editor.dart';
import 'website_media_picker.dart';

/// What a text's theme style and color are read from
/// ([TextFormatting.applyTo]): the site's fonts, sizes and colors and the
/// band of the page's width, as the store's stylesheet reads them.
@immutable
class WebsiteTextTheme {
  const WebsiteTextTheme({
    required this.headingFont,
    required this.bodyFont,
    required this.headingSize,
    required this.bodySize,
    required this.band,
    required this.text,
    required this.brand,
    required this.accent,
    required this.muted,
  });

  /// The site's theme where [context] draws a page.
  factory WebsiteTextTheme.of(BuildContext context) {
    final theme = WebsiteResolvedTheme.of(context);
    return WebsiteTextTheme(
      headingFont: theme.headingFont,
      bodyFont: theme.bodyFont,
      headingSize: theme.headingSize,
      bodySize: theme.bodySize,
      band: WebsiteTextBand.forWidth(MediaQuery.sizeOf(context).width),
      text: theme.textColor,
      brand: theme.primaryColor,
      accent: theme.accentColor,
      muted: Theme.of(context).colorScheme.onSurfaceVariant,
    );
  }

  /// The site's theme as the editor's panel holds it (the draft's
  /// settings over the saved ones), for a control outside the page; the
  /// page's own where there is no site service.
  factory WebsiteTextTheme.ofSite(BuildContext context) {
    WebsiteService? service;
    WebsiteEditModeProvider? provider;
    try {
      service = context.read<WebsiteService>();
    } on Object {
      service = null;
    }
    try {
      provider = context.read<WebsiteEditModeProvider>();
    } on Object {
      provider = null;
    }
    final site = service;
    if (site == null) return WebsiteTextTheme.of(context);
    String read(String key) {
      final saved = site.getSetting(key, '');
      return provider != null && provider.isInEditorContext
          ? provider.getEffectiveThemeSetting(key, saved)
          : saved;
    }

    final roles = WebsiteThemeRoles.resolve(read);
    Color color(WebsiteRgba value) =>
        Color.from(alpha: value.a, red: value.r, green: value.g, blue: value.b);
    return WebsiteTextTheme(
      headingFont: roles.headingFont,
      bodyFont: roles.bodyFont,
      headingSize: roles.headingSize,
      bodySize: roles.bodySize,
      band: WebsiteTextBand.desktop,
      text: color(roles.onSurface),
      brand: color(roles.primary),
      accent: color(roles.accent),
      muted: color(roles.onSurfaceVariant),
    );
  }

  final String headingFont;
  final String bodyFont;
  final double headingSize;
  final double bodySize;
  final WebsiteTextBand band;
  final Color text;
  final Color brand;
  final Color accent;
  final Color muted;

  Color colorOf(WebsiteTextColorRole role) => switch (role) {
        WebsiteTextColorRole.text => text,
        WebsiteTextColorRole.brand => brand,
        WebsiteTextColorRole.accent => accent,
        WebsiteTextColorRole.muted => muted,
        WebsiteTextColorRole.white => Colors.white,
      };
}

/// Text formatting options that can be applied
class TextFormatting {
  final bool isBold;
  final bool isItalic;
  final bool isUnderline;
  final double? fontSize;
  final TextAlign textAlign;
  final Color? textColor;
  final String? linkUrl;
  final double? letterSpacing;
  final double? lineHeight;
  final FontWeight? fontWeight;
  final String? fontFamily;

  /// One of the theme's text styles (`textStyle`): the text's whole
  /// typography, from the theme ([WebsiteTextStyle]).
  final WebsiteTextStyle? textStyle;

  /// One of the theme's colors (`colorRole`), drawn over [textColor].
  final WebsiteTextColorRole? colorRole;

  /// How wide the text's box is, in pixels, where its block has room
  /// (`boxWidth`): its words fall into place inside. `null`: the block's.
  final double? boxWidth;

  const TextFormatting({
    this.isBold = false,
    this.isItalic = false,
    this.isUnderline = false,
    this.fontSize,
    this.textAlign = TextAlign.start,
    this.textColor,
    this.linkUrl,
    this.letterSpacing,
    this.lineHeight,
    this.fontWeight,
    this.fontFamily,
    this.textStyle,
    this.colorRole,
    this.boxWidth,
  });

  /// The same formatting with [changes] of what is stored of it ([toJson]),
  /// each a value or `null` for none.
  TextFormatting withChanges(Map<String, Object?> changes) =>
      TextFormatting.fromJson({
        for (final MapEntry(:key, :value) in {...toJson(), ...changes}.entries)
          if (value != null) key: value,
      });

  /// The same formatting in one of the theme's styles (`null`: the
  /// block's own): a style is the whole typography, so the size, line,
  /// spacing, weight and family set for this text alone go.
  TextFormatting withTextStyle(WebsiteTextStyle? style) => withChanges({
        WebsiteTextFormattingKeys.textStyle: style?.storageValue,
        'fontSize': null,
        'lineHeight': null,
        'letterSpacing': null,
        'fontWeight': null,
        'fontFamily': null,
      });

  /// The same formatting in one of the theme's colors (`null`: the
  /// block's own), which replaces a color of its own.
  TextFormatting withColorRole(WebsiteTextColorRole? role) => withChanges({
        WebsiteTextFormattingKeys.colorRole: role?.storageValue,
        'textColor': null,
      });

  /// The same formatting in a color of its own (`null`: the block's),
  /// which replaces a theme color.
  TextFormatting withTextColor(Color? color) => withChanges({
        'textColor': color?.toARGB32(),
        WebsiteTextFormattingKeys.colorRole: null,
      });

  /// The same formatting linking to [href] (`null`: no link).
  TextFormatting withLink(String? href) => withChanges({'linkUrl': href});

  TextFormatting copyWith({
    bool? isBold,
    bool? isItalic,
    bool? isUnderline,
    double? fontSize,
    TextAlign? textAlign,
    Color? textColor,
    String? linkUrl,
    double? letterSpacing,
    double? lineHeight,
    FontWeight? fontWeight,
    String? fontFamily,
  }) {
    return TextFormatting(
      isBold: isBold ?? this.isBold,
      isItalic: isItalic ?? this.isItalic,
      isUnderline: isUnderline ?? this.isUnderline,
      fontSize: fontSize ?? this.fontSize,
      textAlign: textAlign ?? this.textAlign,
      textColor: textColor ?? this.textColor,
      linkUrl: linkUrl ?? this.linkUrl,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      lineHeight: lineHeight ?? this.lineHeight,
      fontWeight: fontWeight ?? this.fontWeight,
      fontFamily: fontFamily ?? this.fontFamily,
      textStyle: textStyle,
      colorRole: colorRole,
      boxWidth: boxWidth,
    );
  }

  /// Convert to a map for storage
  Map<String, dynamic> toJson() {
    return {
      if (isBold) 'bold': true,
      if (isItalic) 'italic': true,
      if (isUnderline) 'underline': true,
      if (fontSize != null) 'fontSize': fontSize,
      if (textAlign != TextAlign.start) 'textAlign': textAlign.name,
      if (textColor != null) 'textColor': textColor!.toARGB32(),
      if (linkUrl != null) 'linkUrl': linkUrl,
      if (letterSpacing != null) 'letterSpacing': letterSpacing,
      if (lineHeight != null) 'lineHeight': lineHeight,
      if (fontWeight != null) 'fontWeight': fontWeight!.index,
      if (fontFamily != null) 'fontFamily': fontFamily,
      if (textStyle != null)
        WebsiteTextFormattingKeys.textStyle: textStyle!.storageValue,
      if (colorRole != null)
        WebsiteTextFormattingKeys.colorRole: colorRole!.storageValue,
      if (boxWidth != null) WebsiteTextFormattingKeys.boxWidth: boxWidth,
    };
  }

  /// Create from a map
  factory TextFormatting.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TextFormatting();
    return TextFormatting(
      isBold: json['bold'] ?? false,
      isItalic: json['italic'] ?? false,
      isUnderline: json['underline'] ?? false,
      fontSize: (json['fontSize'] as num?)?.toDouble(),
      textAlign: _parseTextAlign(json['textAlign']),
      textColor:
          json['textColor'] != null ? Color(json['textColor'] as int) : null,
      linkUrl: json['linkUrl'] as String?,
      letterSpacing: (json['letterSpacing'] as num?)?.toDouble(),
      lineHeight: (json['lineHeight'] as num?)?.toDouble(),
      fontWeight: json['fontWeight'] != null
          ? FontWeight.values[json['fontWeight'] as int]
          : null,
      fontFamily: json['fontFamily'] as String?,
      textStyle: WebsiteTextStyle.fromStorage(
        json[WebsiteTextFormattingKeys.textStyle],
      ),
      colorRole: WebsiteTextColorRole.fromStorage(
        json[WebsiteTextFormattingKeys.colorRole],
      ),
      boxWidth: switch (json[WebsiteTextFormattingKeys.boxWidth]) {
        final num width when width.isFinite && width > 0 => width.toDouble(),
        _ => null,
      },
    );
  }

  static TextAlign _parseTextAlign(String? value) {
    switch (value) {
      case 'left':
        return TextAlign.left;
      case 'start':
        return TextAlign.start;
      case 'center':
        return TextAlign.center;
      case 'end':
        return TextAlign.end;
      case 'right':
        return TextAlign.right;
      case 'justify':
        return TextAlign.justify;
      default:
        return TextAlign.start;
    }
  }

  /// Apply formatting to a TextStyle: the theme's style and color it names
  /// first, read from [theme] (none without one), then what this text sets
  /// on its own — as the store draws it (`textFormattingCss`).
  TextStyle applyTo(TextStyle baseStyle, {WebsiteTextTheme? theme}) {
    var base = baseStyle;
    final style = textStyle;
    if (style != null && theme != null) {
      final size = style.size(
        theme.band,
        headingSize: theme.headingSize,
        bodySize: theme.bodySize,
      );
      final line = style.lineHeightPx(
        theme.band,
        headingSize: theme.headingSize,
        bodySize: theme.bodySize,
      );
      base = base.copyWith(
        fontFamily: style.usesHeadingFont ? theme.headingFont : theme.bodyFont,
        fontWeight: FontWeight.values[(style.weight ~/ 100 - 1).clamp(0, 8)],
        fontSize: size,
        height: size > 0 ? line / size : null,
        letterSpacing: style.letterSpacingEm * size,
      );
    }
    final role = colorRole;
    return base.copyWith(
      fontWeight: isBold ? FontWeight.bold : (fontWeight ?? base.fontWeight),
      fontStyle: isItalic ? FontStyle.italic : base.fontStyle,
      decoration: isUnderline ? TextDecoration.underline : base.decoration,
      fontSize: fontSize ?? base.fontSize,
      color: (role != null && theme != null ? theme.colorOf(role) : null) ??
          textColor ??
          base.color,
      letterSpacing: letterSpacing ?? base.letterSpacing,
      height: lineHeight ?? base.height,
      fontFamily: fontFamily ?? base.fontFamily,
    );
  }

  /// The words as drawn: in capitals when the theme's style says so, in
  /// their own case when it says not; the block's own way ([own], its
  /// capitals) without one.
  String casedText(String text, [String Function(String text)? own]) {
    final style = textStyle;
    if (style == null) return own == null ? text : own(text);
    return style.uppercase ? text.toUpperCase() : text;
  }
}

/// Floating toolbar for text formatting
/// Appears when text is being edited, positioned near the text field
enum TextToolbarPreset {
  /// Only shows a close button.
  textOnly,

  /// Bold/Italic/Underline + alignment.
  minimal,

  /// Common formatting controls (no advanced panel, no link).
  basic,

  /// Full formatting controls.
  full,
}

class TextFormattingToolbar extends StatefulWidget {
  final TextFormatting currentFormatting;
  final ValueChanged<TextFormatting> onFormattingChanged;
  final VoidCallback? onClose;
  final TextStyle? baseStyle;
  final bool showAdvancedOptions;
  final TextToolbarPreset preset;
  final Offset? position; // If null, toolbar decides position
  final Object transactionIdentity;
  final WebsiteAsyncFieldBinding? asyncBinding;

  const TextFormattingToolbar({
    super.key,
    required this.currentFormatting,
    required this.onFormattingChanged,
    required this.transactionIdentity,
    this.asyncBinding,
    this.onClose,
    this.baseStyle,
    this.showAdvancedOptions = true,
    this.preset = TextToolbarPreset.full,
    this.position,
  });

  @override
  State<TextFormattingToolbar> createState() => _TextFormattingToolbarState();
}

class _TextFormattingToolbarState extends State<TextFormattingToolbar> {
  bool _showColorPicker = false;
  bool _showFontSizePicker = false;
  bool _showMoreOptions = false;

  bool get _allowMinimalControls => widget.preset != TextToolbarPreset.textOnly;

  bool get _allowBasicControls =>
      widget.preset == TextToolbarPreset.basic ||
      widget.preset == TextToolbarPreset.full;

  bool get _allowLink => widget.preset == TextToolbarPreset.full;

  bool get _allowAdvancedOptions =>
      widget.preset == TextToolbarPreset.full && widget.showAdvancedOptions;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(8),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Main toolbar row
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_allowBasicControls) ...[
                    // The theme's text styles (2026-12-10), as the page's
                    // toolbar offers them.
                    _TextStyleMenu(
                      current: widget.currentFormatting.textStyle,
                      onSelected: (style) => widget.onFormattingChanged(
                        widget.currentFormatting.withTextStyle(style),
                      ),
                    ),
                    _ToolbarDivider(),
                  ],
                  if (_allowMinimalControls) ...[
                    // Bold
                    _ToolbarButton(
                      icon: Icons.format_bold,
                      tooltip: 'Negrita (Ctrl+B)',
                      isActive: widget.currentFormatting.isBold,
                      onPressed: () => _toggleBold(),
                    ),

                    // Italic
                    _ToolbarButton(
                      icon: Icons.format_italic,
                      tooltip: 'Cursiva (Ctrl+I)',
                      isActive: widget.currentFormatting.isItalic,
                      onPressed: () => _toggleItalic(),
                    ),

                    // Underline
                    _ToolbarButton(
                      icon: Icons.format_underlined,
                      tooltip: 'Subrayado (Ctrl+U)',
                      isActive: widget.currentFormatting.isUnderline,
                      onPressed: () => _toggleUnderline(),
                    ),
                  ],
                  if (_allowBasicControls) ...[
                    _ToolbarDivider(),

                    // Text alignment
                    _ToolbarButton(
                      icon: _getAlignIcon(widget.currentFormatting.textAlign),
                      tooltip: 'Alineación',
                      onPressed: () => _cycleAlignment(),
                    ),

                    _ToolbarDivider(),

                    // Font size
                    _FontSizeButton(
                      currentSize: widget.currentFormatting.fontSize ??
                          widget.baseStyle?.fontSize ??
                          16,
                      onSizeChanged: (size) => _setFontSize(size),
                      isExpanded: _showFontSizePicker,
                      onToggleExpanded: () => setState(() {
                        _showFontSizePicker = !_showFontSizePicker;
                        _showColorPicker = false;
                        _showMoreOptions = false;
                      }),
                    ),

                    _ToolbarDivider(),

                    // Text color
                    _ColorPickerButton(
                      currentColor: widget.currentFormatting.textColor ??
                          widget.baseStyle?.color ??
                          Colors.white,
                      onColorChanged: (color) => _setTextColor(color),
                      isExpanded: _showColorPicker,
                      onToggleExpanded: () => setState(() {
                        _showColorPicker = !_showColorPicker;
                        _showFontSizePicker = false;
                        _showMoreOptions = false;
                      }),
                    ),
                  ],
                  if (_allowLink) ...[
                    _ToolbarDivider(),

                    // Link
                    _ToolbarButton(
                      icon: Icons.link,
                      tooltip: 'Insertar enlace',
                      isActive: widget.currentFormatting.linkUrl != null,
                      onPressed: _chooseLink,
                    ),
                  ],
                  if (_allowAdvancedOptions) ...[
                    _ToolbarDivider(),

                    // More options
                    _ToolbarButton(
                      icon: _showMoreOptions
                          ? Icons.expand_less
                          : Icons.more_horiz,
                      tooltip: 'Más opciones',
                      onPressed: () => setState(() {
                        _showMoreOptions = !_showMoreOptions;
                        _showColorPicker = false;
                        _showFontSizePicker = false;
                      }),
                    ),
                  ],
                  if (widget.onClose != null) ...[
                    _ToolbarDivider(),
                    _ToolbarButton(
                      icon: Icons.close,
                      tooltip: 'Cerrar',
                      onPressed: widget.onClose!,
                    ),
                  ],
                ],
              ),
            ),

            // Font size picker dropdown
            if (_showFontSizePicker)
              _FontSizePickerPanel(
                currentSize: widget.currentFormatting.fontSize ??
                    widget.baseStyle?.fontSize ??
                    16,
                transactionIdentity: widget.transactionIdentity,
                asyncBinding: widget.asyncBinding,
                onSizeChanged: (size) {
                  _setFontSize(size);
                },
                onPresetSelected: (size) {
                  _setFontSize(size);
                  setState(() => _showFontSizePicker = false);
                },
              ),

            // Color picker dropdown
            if (_showColorPicker) ...[
              _ThemeColorRow(
                current: widget.currentFormatting.colorRole,
                onSelected: (role) {
                  widget.onFormattingChanged(
                    widget.currentFormatting.withColorRole(role),
                  );
                  setState(() => _showColorPicker = false);
                },
              ),
              _ColorPickerPanel(
                currentColor: widget.currentFormatting.textColor ??
                    widget.baseStyle?.color ??
                    Colors.white,
                onColorSelected: (color) {
                  _setTextColor(color);
                  setState(() => _showColorPicker = false);
                },
              ),
            ],

            // Advanced options panel
            if (_showMoreOptions)
              _AdvancedOptionsPanel(
                formatting: widget.currentFormatting,
                onFormattingChanged: widget.onFormattingChanged,
                transactionIdentity: widget.transactionIdentity,
                asyncBinding: widget.asyncBinding,
              ),
          ],
        ),
      ),
    );
  }

  IconData _getAlignIcon(TextAlign align) {
    switch (align) {
      case TextAlign.center:
        return Icons.format_align_center;
      case TextAlign.right:
      case TextAlign.end:
        return Icons.format_align_right;
      case TextAlign.justify:
        return Icons.format_align_justify;
      default:
        return Icons.format_align_left;
    }
  }

  void _toggleBold() {
    widget.onFormattingChanged(
      widget.currentFormatting
          .copyWith(isBold: !widget.currentFormatting.isBold),
    );
    HapticFeedback.selectionClick();
  }

  void _toggleItalic() {
    widget.onFormattingChanged(
      widget.currentFormatting
          .copyWith(isItalic: !widget.currentFormatting.isItalic),
    );
    HapticFeedback.selectionClick();
  }

  void _toggleUnderline() {
    widget.onFormattingChanged(
      widget.currentFormatting
          .copyWith(isUnderline: !widget.currentFormatting.isUnderline),
    );
    HapticFeedback.selectionClick();
  }

  void _cycleAlignment() {
    final alignments = [
      TextAlign.start,
      TextAlign.center,
      TextAlign.end,
      TextAlign.justify
    ];
    final currentIndex = alignments.indexOf(widget.currentFormatting.textAlign);
    final nextIndex = (currentIndex + 1) % alignments.length;
    widget.onFormattingChanged(
      widget.currentFormatting.copyWith(textAlign: alignments[nextIndex]),
    );
    HapticFeedback.selectionClick();
  }

  void _setFontSize(double size) {
    widget.onFormattingChanged(
      widget.currentFormatting.copyWith(fontSize: size),
    );
  }

  void _setTextColor(Color color) {
    // A color of its own replaces a theme color.
    widget.onFormattingChanged(
      widget.currentFormatting.withTextColor(color),
    );
  }

  /// The editor's own «Enlace», as every other link of the site.
  Future<void> _chooseLink() async {
    final current = widget.currentFormatting.linkUrl ?? '';
    final href = await WebsiteLinkValueEditor.pickLink(
      context: context,
      initialValue: current,
      removable: current.isNotEmpty,
    );
    if (href == null || !mounted) return;
    widget.onFormattingChanged(
      widget.currentFormatting.withLink(href.isEmpty ? null : href),
    );
  }
}

/// «Estilo»: the theme's text styles, as the page's toolbar offers them,
/// and the block's own («Del bloque»).
class _TextStyleMenu extends StatelessWidget {
  const _TextStyleMenu({required this.current, required this.onSelected});

  final WebsiteTextStyle? current;
  final ValueChanged<WebsiteTextStyle?> onSelected;

  static const _none = 'none';

  @override
  Widget build(BuildContext context) {
    final theme = WebsiteTextTheme.ofSite(context);
    return PopupMenuButton<String>(
      key: const ValueKey('text-style-menu'),
      tooltip: 'Estilo',
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      onSelected: (value) => onSelected(
          value == _none ? null : WebsiteTextStyle.fromStorage(value)),
      itemBuilder: (context) => [
        CheckedPopupMenuItem<String>(
          value: _none,
          checked: current == null,
          child: Text(
            'Del bloque',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
        ),
        for (final style in WebsiteTextStyle.values)
          CheckedPopupMenuItem<String>(
            value: style.storageValue,
            checked: current == style,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    style.uppercase ? style.label.toUpperCase() : style.label,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontFamily: style.usesHeadingFont
                          ? theme.headingFont
                          : theme.bodyFont,
                      fontWeight: FontWeight
                          .values[(style.weight ~/ 100 - 1).clamp(0, 8)],
                      letterSpacing: style.letterSpacingEm * 14,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Text(
                  style
                      .size(
                        WebsiteTextBand.desktop,
                        headingSize: theme.headingSize,
                        bodySize: theme.bodySize,
                      )
                      .round()
                      .toString(),
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12),
                ),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The style it has, or «Del bloque» (the block's own): never
            // a bare «Estilo», which is a section of the panel too.
            Text(
              current?.label ?? 'Del bloque',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
            ),
            Icon(Icons.arrow_drop_down,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 18),
          ],
        ),
      ),
    );
  }
}

/// The theme's colors (`colorRole`), each with its name, over the colors
/// of the text's own.
class _ThemeColorRow extends StatelessWidget {
  const _ThemeColorRow({required this.current, required this.onSelected});

  final WebsiteTextColorRole? current;
  final ValueChanged<WebsiteTextColorRole?> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = WebsiteTextTheme.ofSite(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Del tema',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 11),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final role in WebsiteTextColorRole.values)
                Semantics(
                  button: true,
                  selected: current == role,
                  label: role.label,
                  child: InkWell(
                    key: ValueKey('theme-color-${role.storageValue}'),
                    canRequestFocus: false,
                    onTap: () => onSelected(current == role ? null : role),
                    borderRadius: BorderRadius.circular(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: theme.colorOf(role),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: current == role
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                              width: current == role ? 2.5 : 1,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          role.label,
                          style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Individual toolbar button
class _ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool isActive;
  final VoidCallback onPressed;

  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    this.isActive = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    // The tooltip shows the shortcut; a screen reader hears the action, that
    // it is a button and, for a style, whether it is on.
    return Semantics(
      button: true,
      selected: isActive,
      label: tooltip.replaceFirst(RegExp(r'\s*\(.*\)$'), ''),
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: isActive
              ? Theme.of(context).colorScheme.onSurface.withValues(alpha: .14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            canRequestFocus: false,
            onTap: onPressed,
            borderRadius: BorderRadius.circular(4),
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: 18,
                color: isActive
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Vertical divider for toolbar
class _ToolbarDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

/// Font size button with dropdown
class _FontSizeButton extends StatelessWidget {
  final double currentSize;
  final ValueChanged<double> onSizeChanged;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;

  const _FontSizeButton({
    required this.currentSize,
    required this.onSizeChanged,
    required this.isExpanded,
    required this.onToggleExpanded,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      expanded: isExpanded,
      label: 'Tamaño de texto',
      value: '${currentSize.toInt()}',
      onTap: onToggleExpanded,
      excludeSemantics: true,
      child: Tooltip(
        message: 'Tamaño de fuente',
        excludeFromSemantics: true,
        child: Material(
          color: isExpanded
              ? Theme.of(context).colorScheme.onSurface.withValues(alpha: .12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            canRequestFocus: false,
            onTap: onToggleExpanded,
            borderRadius: BorderRadius.circular(4),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${currentSize.toInt()}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    isExpanded ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Font size picker panel
class _FontSizePickerPanel extends StatelessWidget {
  final double currentSize;
  final ValueChanged<double> onSizeChanged;
  final ValueChanged<double> onPresetSelected;
  final Object transactionIdentity;
  final WebsiteAsyncFieldBinding? asyncBinding;

  const _FontSizePickerPanel({
    required this.currentSize,
    required this.onSizeChanged,
    required this.onPresetSelected,
    required this.transactionIdentity,
    this.asyncBinding,
  });

  static const List<double> presetSizes = [
    10,
    12,
    14,
    16,
    18,
    20,
    24,
    28,
    32,
    36,
    42,
    48,
    56,
    64,
    72,
    96
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Preset sizes grid
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: presetSizes.map((size) {
              final isSelected = (currentSize - size).abs() < 0.5;
              return InkWell(
                canRequestFocus: false,
                onTap: () => onPresetSelected(size),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  width: 36,
                  height: 28,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${size.toInt()}',
                    style: TextStyle(
                      color: isSelected
                          ? Theme.of(context).colorScheme.onPrimary
                          : Theme.of(context).colorScheme.onSurface,
                      fontSize: 12,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 8),

          WebsiteTransactionalSlider(
            value: currentSize.clamp(8, 120),
            min: 8,
            max: 120,
            divisions: 112,
            transactionIdentity: (transactionIdentity, 'fontSize'),
            asyncBinding: asyncBinding,
            onCommit: onSizeChanged,
            builder: (context, draft, slider) => Row(
              children: [
                Icon(Icons.text_fields,
                    size: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6),
                    ),
                    child: slider,
                  ),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                    '${draft.toInt()}px',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Color picker button
class _ColorPickerButton extends StatelessWidget {
  final Color currentColor;
  final ValueChanged<Color> onColorChanged;
  final bool isExpanded;
  final VoidCallback onToggleExpanded;

  const _ColorPickerButton({
    required this.currentColor,
    required this.onColorChanged,
    required this.isExpanded,
    required this.onToggleExpanded,
  });

  @override
  Widget build(BuildContext context) {
    // The color it holds, as the editor writes one (`#RRGGBB`).
    final hex = (currentColor.toARGB32() & 0xFFFFFF)
        .toRadixString(16)
        .padLeft(6, '0')
        .toUpperCase();
    return Semantics(
      button: true,
      expanded: isExpanded,
      label: 'Color de texto',
      value: '#$hex',
      onTap: onToggleExpanded,
      excludeSemantics: true,
      child: Tooltip(
        message: 'Color de texto',
        excludeFromSemantics: true,
        child: Material(
          color: isExpanded
              ? Theme.of(context).colorScheme.onSurface.withValues(alpha: .12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            canRequestFocus: false,
            onTap: onToggleExpanded,
            borderRadius: BorderRadius.circular(4),
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.format_color_text,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  Container(
                    width: 14,
                    height: 3,
                    decoration: BoxDecoration(
                      color: currentColor,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Color picker panel
class _ColorPickerPanel extends StatelessWidget {
  final Color currentColor;
  final ValueChanged<Color> onColorSelected;

  const _ColorPickerPanel({
    required this.currentColor,
    required this.onColorSelected,
  });

  static const List<Color> presetColors = [
    Colors.white,
    Color(0xFFF5F5F5),
    Color(0xFFE0E0E0),
    Color(0xFF9E9E9E),
    Color(0xFF616161),
    Color(0xFF212121),
    Colors.black,

    Color(0xFFEF5350), // Red
    Color(0xFFEC407A), // Pink
    Color(0xFFAB47BC), // Purple
    Color(0xFF7E57C2), // Deep Purple
    Color(0xFF5C6BC0), // Indigo
    Color(0xFF42A5F5), // Blue
    Color(0xFF29B6F6), // Light Blue

    Color(0xFF26C6DA), // Cyan
    Color(0xFF26A69A), // Teal
    Color(0xFF66BB6A), // Green
    Color(0xFF9CCC65), // Light Green
    Color(0xFFD4E157), // Lime
    Color(0xFFFFEE58), // Yellow
    Color(0xFFFFCA28), // Amber

    Color(0xFFFFA726), // Orange
    Color(0xFFFF7043), // Deep Orange
    Color(0xFF8D6E63), // Brown
    Color(0xFF78909C), // Blue Grey
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Preset colors grid
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: presetColors.map((color) {
              final isSelected = currentColor.toARGB32() == color.toARGB32();
              return InkWell(
                canRequestFocus: false,
                onTap: () => onColorSelected(color),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: isSelected
                      ? Icon(
                          Icons.check,
                          size: 14,
                          color: color.computeLuminance() > 0.5
                              ? Colors.black
                              : Colors.white,
                        )
                      : null,
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 8),

          // Custom color input
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: currentColor,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HexColorInput(
                  color: currentColor,
                  onColorChanged: onColorSelected,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Hex color input field
class _HexColorInput extends StatefulWidget {
  final Color color;
  final ValueChanged<Color> onColorChanged;

  const _HexColorInput({
    required this.color,
    required this.onColorChanged,
  });

  @override
  State<_HexColorInput> createState() => _HexColorInputState();
}

class _HexColorInputState extends State<_HexColorInput> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _colorToHex(widget.color));
  }

  @override
  void didUpdateWidget(_HexColorInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color != widget.color) {
      _controller.text = _colorToHex(widget.color);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _colorToHex(Color color) {
    return '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';
  }

  Color? _hexToColor(String hex) {
    hex = hex.replaceAll('#', '');
    if (hex.length == 6) {
      return Color(int.parse('FF$hex', radix: 16));
    } else if (hex.length == 8) {
      return Color(int.parse(hex, radix: 16));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface, fontSize: 12),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        hintText: '#FFFFFF',
        hintStyle: TextStyle(
            color: Theme.of(context)
                .colorScheme
                .onSurfaceVariant
                .withValues(alpha: .6),
            fontSize: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide:
              BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide:
              BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: BorderSide(color: Theme.of(context).colorScheme.primary),
        ),
      ),
      onSubmitted: (value) {
        final color = _hexToColor(value);
        if (color != null) {
          widget.onColorChanged(color);
        }
      },
    );
  }
}

/// Advanced options panel (letter spacing, line height, etc.)
class _AdvancedOptionsPanel extends StatelessWidget {
  final TextFormatting formatting;
  final ValueChanged<TextFormatting> onFormattingChanged;
  final Object transactionIdentity;
  final WebsiteAsyncFieldBinding? asyncBinding;

  const _AdvancedOptionsPanel({
    required this.formatting,
    required this.onFormattingChanged,
    required this.transactionIdentity,
    this.asyncBinding,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Letter spacing
          _SliderOption(
            label: 'Espaciado de letras',
            icon: Icons.space_bar,
            value: formatting.letterSpacing ?? 0,
            min: -2,
            max: 10,
            transactionIdentity: (transactionIdentity, 'letterSpacing'),
            asyncBinding: asyncBinding,
            onCommit: (value) => onFormattingChanged(
              formatting.copyWith(letterSpacing: value),
            ),
            valueLabel: (value) => '${value.toStringAsFixed(1)}px',
          ),

          const SizedBox(height: 8),

          // Line height
          _SliderOption(
            label: 'Altura de línea',
            icon: Icons.format_line_spacing,
            value: formatting.lineHeight ?? 1.2,
            min: 0.8,
            max: 3.0,
            transactionIdentity: (transactionIdentity, 'lineHeight'),
            asyncBinding: asyncBinding,
            onCommit: (value) => onFormattingChanged(
              formatting.copyWith(lineHeight: value),
            ),
            valueLabel: (value) => value.toStringAsFixed(1),
          ),

          const SizedBox(height: 8),

          // The box its words fall into place in, as the page's handle
          // drags it.
          _SliderOption(
            label: 'Ancho del recuadro',
            icon: Icons.width_normal_outlined,
            value: formatting.boxWidth ?? 0,
            min: 0,
            max: 1600,
            transactionIdentity: (transactionIdentity, 'boxWidth'),
            asyncBinding: asyncBinding,
            onCommit: (value) => onFormattingChanged(
              formatting.withChanges({
                WebsiteTextFormattingKeys.boxWidth:
                    value < WebsiteTextFormattingKeys.boxWidthMin
                        ? null
                        : value.roundToDouble(),
              }),
            ),
            valueLabel: (value) => value < WebsiteTextFormattingKeys.boxWidthMin
                ? 'Automático'
                : '${value.round()} px',
          ),

          const SizedBox(height: 8),

          // Font weight
          _FontWeightSelector(
            currentWeight: formatting.fontWeight,
            onWeightChanged: (weight) => onFormattingChanged(
              formatting.copyWith(fontWeight: weight),
            ),
          ),
        ],
      ),
    );
  }
}

/// Slider option row
class _SliderOption extends StatelessWidget {
  final String label;
  final IconData icon;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onCommit;
  final Object transactionIdentity;
  final WebsiteAsyncFieldBinding? asyncBinding;
  final String Function(double) valueLabel;

  const _SliderOption({
    required this.label,
    required this.icon,
    required this.value,
    required this.min,
    required this.max,
    required this.onCommit,
    required this.transactionIdentity,
    this.asyncBinding,
    required this.valueLabel,
  });

  @override
  Widget build(BuildContext context) {
    return WebsiteTransactionalSlider(
      value: value.clamp(min, max),
      min: min,
      max: max,
      transactionIdentity: transactionIdentity,
      asyncBinding: asyncBinding,
      onCommit: onCommit,
      builder: (context, draft, slider) => Row(
        children: [
          Icon(icon,
              size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 11),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 5),
                  ),
                  child: slider,
                ),
              ],
            ),
          ),
          SizedBox(
            width: 45,
            child: Text(
              valueLabel(draft),
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 11),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}

/// Font weight selector
class _FontWeightSelector extends StatelessWidget {
  final FontWeight? currentWeight;
  final ValueChanged<FontWeight?> onWeightChanged;

  const _FontWeightSelector({
    required this.currentWeight,
    required this.onWeightChanged,
  });

  static const Map<FontWeight, String> weights = {
    FontWeight.w100: 'Muy fina',
    FontWeight.w200: 'Extra fina',
    FontWeight.w300: 'Fina',
    FontWeight.w400: 'Normal',
    FontWeight.w500: 'Media',
    FontWeight.w600: 'Seminegrita',
    FontWeight.w700: 'Negrita',
    FontWeight.w800: 'Extra negrita',
    FontWeight.w900: 'Muy negrita',
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.format_bold,
            size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Text(
          'Grosor',
          style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(4),
          ),
          child: DropdownButton<FontWeight?>(
            value: currentWeight,
            hint: Text('Del diseño',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12)),
            dropdownColor:
                Theme.of(context).colorScheme.surfaceContainerHighest,
            underline: const SizedBox(),
            isDense: true,
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface, fontSize: 12),
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('Del diseño'),
              ),
              ...weights.entries.map((entry) => DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value),
                  )),
            ],
            onChanged: onWeightChanged,
          ),
        ),
      ],
    );
  }
}
