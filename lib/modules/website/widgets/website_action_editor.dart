import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vinabike_public_core/modules/website/models/website_button_look.dart';

import '../../../shared/widgets/vb_segmented.dart';
import '../models/website_action.dart';
import '../providers/website_edit_mode_provider.dart';
import 'website_color_picker.dart';
import 'website_link_value_editor.dart';
import 'website_media_picker.dart';

/// Universal editor for a visible website button/action.
///
/// All banner, carousel, block, repeater, and canvas action controls should use
/// this widget so improvements to action labels and destinations land once.
class WebsiteActionEditor extends StatefulWidget {
  const WebsiteActionEditor({
    super.key,
    required this.value,
    required this.onChanged,
    this.title = 'Botón',
    this.dense = true,
    this.showVariant = false,
    this.asyncBinding,
    this.keyPrefix,
    this.destinationHelp,
  });

  final WebsiteActionValue value;
  final Function(WebsiteActionValue) onChanged;
  final String title;
  final bool dense;
  final bool showVariant;

  /// Exact authority shared by every asynchronous child of this action.
  final WebsiteAsyncFieldBinding? asyncBinding;

  /// Names the label field (`<prefix>-label`) where one surface holds more
  /// than one action, so a test or an agent finds each by identity.
  final String? keyPrefix;

  /// Under the destination: what an empty one does (a call to action's
  /// empty link opens the store's WhatsApp).
  final String? destinationHelp;

  @override
  State<WebsiteActionEditor> createState() => _WebsiteActionEditorState();
}

class _WebsiteActionEditorState extends State<WebsiteActionEditor> {
  late final TextEditingController _labelController;
  final FocusNode _labelFocusNode = FocusNode();
  WebsiteContinuousFieldArm? _continuousLabelArm;
  WebsiteAsyncFieldBinding? _openingLabelBinding;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.value.label);
    _labelFocusNode.addListener(_handleLabelFocusChanged);
  }

  @override
  void didUpdateWidget(covariant WebsiteActionEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ownerChanged =
        oldWidget.asyncBinding?.identity != widget.asyncBinding?.identity;
    if (ownerChanged && _continuousLabelArm != null) {
      _cancelLabelEdit(
        liveBinding: widget.asyncBinding ?? oldWidget.asyncBinding,
      );
    }
    if (widget.value.label != _labelController.text &&
        widget.value.label != oldWidget.value.label) {
      if (_continuousLabelArm != null) {
        _cancelLabelEdit(liveBinding: widget.asyncBinding);
      }
      _labelController.value = TextEditingValue(
        text: widget.value.label,
        selection: TextSelection.collapsed(offset: widget.value.label.length),
      );
    }
  }

  @override
  void dispose() {
    _finishLabelEdit();
    _labelFocusNode
      ..removeListener(_handleLabelFocusChanged)
      ..dispose();
    _labelController.dispose();
    super.dispose();
  }

  void _handleLabelFocusChanged() {
    if (_labelFocusNode.hasFocus) {
      _beginLabelEdit();
    } else {
      _finishLabelEdit();
    }
  }

  void _beginLabelEdit() {
    if (_continuousLabelArm != null) return;
    final binding = widget.asyncBinding;
    final begin = binding?.beginContinuous;
    if (binding == null || begin == null) return;
    final arm = begin(widget.value.label);
    if (arm == null) return;
    _continuousLabelArm = arm;
    _openingLabelBinding = binding;
  }

  void _publishLabel(String label) {
    if (_continuousLabelArm == null) _beginLabelEdit();
    final arm = _continuousLabelArm;
    final binding = widget.asyncBinding;
    final update = binding?.updateContinuous;
    if (arm != null && update != null) {
      final result = update(arm, label, () {
        final callbackResult =
            widget.onChanged(widget.value.copyWith(label: label));
        return callbackResult is WebsiteInlineMutationResult
            ? callbackResult
            : WebsiteInlineMutationResult.committed;
      });
      if (!result.accepted) {
        _continuousLabelArm = null;
        _openingLabelBinding = null;
        _restoreLabel();
      }
      return;
    }
    if (widget.asyncBinding != null) return;
    widget.onChanged(widget.value.copyWith(label: label));
  }

  void _finishLabelEdit() {
    final arm = _continuousLabelArm;
    final binding = widget.asyncBinding ?? _openingLabelBinding;
    _continuousLabelArm = null;
    _openingLabelBinding = null;
    if (arm == null) return;
    final result = binding?.finishContinuous?.call(arm);
    if (result == WebsiteInlineMutationResult.rejected) _restoreLabel();
  }

  void _cancelLabelEdit({WebsiteAsyncFieldBinding? liveBinding}) {
    final arm = _continuousLabelArm;
    final binding = liveBinding ?? widget.asyncBinding ?? _openingLabelBinding;
    _continuousLabelArm = null;
    _openingLabelBinding = null;
    if (arm != null) binding?.cancelContinuous?.call(arm);
    _restoreLabel();
  }

  void _restoreLabel() {
    if (_labelController.text == widget.value.label) return;
    _labelController.value = TextEditingValue(
      text: widget.value.label,
      selection: TextSelection.collapsed(offset: widget.value.label.length),
    );
  }

  /// The button, drawn as [look] says.
  void _look(WebsiteButtonLook look) {
    widget.onChanged(widget.value.withLook(look));
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final onChanged = widget.onChanged;
    final colors = Theme.of(context).colorScheme;
    final quiet = TextStyle(
      color: colors.onSurfaceVariant,
      fontSize: 12,
      fontWeight: FontWeight.w500,
    );
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: color),
        );
    final look = value.look;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.title.isNotEmpty) ...[
          Text(widget.title, style: quiet),
          const SizedBox(height: 6),
        ],
        Focus(
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.escape) {
              _cancelLabelEdit();
              node.unfocus();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            key: widget.keyPrefix == null
                ? null
                : ValueKey<String>('${widget.keyPrefix}-label'),
            controller: _labelController,
            focusNode: _labelFocusNode,
            style: TextStyle(color: colors.onSurface, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Texto del botón',
              hintStyle: TextStyle(
                color: colors.onSurfaceVariant.withValues(alpha: .6),
                fontSize: 13,
              ),
              filled: true,
              fillColor: colors.onSurface.withValues(alpha: .06),
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              border: border(Colors.transparent),
              enabledBorder: border(Colors.transparent),
              focusedBorder: border(colors.primary),
            ),
            onChanged: _publishLabel,
            onEditingComplete: () => _labelFocusNode.unfocus(),
          ),
        ),
        const SizedBox(height: 12),
        WebsiteLinkValueEditor(
          label: 'Destino',
          value: value.href,
          helpText: widget.destinationHelp,
          asyncBinding: widget.asyncBinding,
          onChanged: (href) => onChanged(
            value.copyWith(href: href),
          ),
        ),
        if (widget.showVariant) ...[
          const SizedBox(height: 12),
          Text('Estilo', style: quiet),
          const SizedBox(height: 6),
          VbSegmented<WebsiteActionVariant>(
            key: ValueKey<String>('${widget.keyPrefix ?? 'action'}-variant'),
            groupLabel: 'Estilo del botón',
            value: value.variant,
            options: const [
              VbSegmentedOption(
                value: WebsiteActionVariant.filled,
                label: 'Relleno',
              ),
              VbSegmentedOption(
                value: WebsiteActionVariant.outline,
                label: 'Contorno',
              ),
              VbSegmentedOption(
                value: WebsiteActionVariant.text,
                label: 'Texto',
              ),
            ],
            onChanged: (variant) => onChanged(value.copyWith(variant: variant)),
          ),
        ],
        // Where the button says what it changes of its design: its size,
        // its width and its colors, the same the page's handles and toolbar
        // change.
        if (look != null) ...[
          const SizedBox(height: 12),
          _size(
            'scale',
            'Tamaño',
            unit: '%',
            value: look.scale == null ? null : look.scale! * 100,
            rest: 100,
            min: WebsiteButtonLook.scaleMin * 100,
            max: WebsiteButtonLook.scaleMax * 100,
            step: 5,
            onCommit: (percent) => _look(
              WebsiteButtonLook(
                scale: percent == null || percent == 100 ? null : percent / 100,
                width: look.width,
                fill: look.fill,
                ink: look.ink,
              ),
            ),
          ),
          _size(
            'width',
            'Ancho',
            unit: 'px',
            value: look.width,
            rest: 200,
            min: WebsiteButtonLook.widthMin,
            max: 600,
            step: 4,
            onCommit: (width) => _look(
              WebsiteButtonLook(
                scale: look.scale,
                width: width,
                fill: look.fill,
                ink: look.ink,
              ),
            ),
          ),
          const SizedBox(height: 6),
          _color(
            'Fondo',
            look.fill,
            (color) => _look(
              WebsiteButtonLook(
                scale: look.scale,
                width: look.width,
                fill: color,
                ink: look.ink,
              ),
            ),
          ),
          const SizedBox(height: 10),
          _color(
            'Color de la letra',
            look.ink,
            (color) => _look(
              WebsiteButtonLook(
                scale: look.scale,
                width: look.width,
                fill: look.fill,
                ink: color,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// One of the button's sizes: its name, its figure and its slider; the
  /// design's ([value] null) until it is moved.
  Widget _size(
    String key,
    String label, {
    required String unit,
    required double? value,
    required double rest,
    required double min,
    required double max,
    required double step,
    required ValueChanged<double?> onCommit,
  }) {
    final colors = Theme.of(context).colorScheme;
    final id = '${widget.keyPrefix ?? 'action'}-$key';
    final shown = (value ?? rest).clamp(min, max).toDouble();
    return WebsiteTransactionalSlider(
      key: ValueKey<String>(id),
      value: shown,
      min: min,
      max: max,
      divisions: ((max - min) / step).round(),
      transactionIdentity: (widget.asyncBinding?.identity, id),
      asyncBinding: widget.asyncBinding,
      onCommit: (next) => onCommit((next / step).round() * step),
      builder: (context, draft, slider) {
        final own = value != null || draft != shown;
        return Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 24),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (value != null)
                    IconButton(
                      key: ValueKey<String>('$id-reset'),
                      tooltip: 'Volver al diseño',
                      onPressed: () => onCommit(null),
                      iconSize: 15,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints.tightFor(width: 24, height: 24),
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: colors.onSurfaceVariant,
                      ),
                      icon: const Icon(Icons.restart_alt_rounded),
                    ),
                  Text(
                    own || unit == '%'
                        ? '${draft.round()} $unit'
                        : 'Automático',
                    style: TextStyle(
                      color: own ? colors.onSurface : colors.onSurfaceVariant,
                      fontSize: 12,
                      fontWeight: own ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: VbDensity.resolve(context).isTouch ? 48 : 28,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  activeTrackColor: own
                      ? colors.primary
                      : colors.onSurfaceVariant.withValues(alpha: .6),
                  inactiveTrackColor: colors.onSurface.withValues(alpha: .12),
                  activeTickMarkColor: Colors.transparent,
                  inactiveTickMarkColor: Colors.transparent,
                  thumbColor: colors.onSurface,
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                    elevation: 0,
                    pressedElevation: 0,
                  ),
                ),
                child: slider,
              ),
            ),
          ],
        );
      },
    );
  }

  /// One of the button's colors; the design's while it has none.
  Widget _color(
    String label,
    String? value,
    ValueChanged<String?> onChanged,
  ) {
    return Row(
      children: [
        Expanded(
          child: WebsiteColorPickerField(
            label: label,
            value: value ?? '',
            unsetLabel: 'Del diseño',
            allowAlpha: false,
            allowTransparent: false,
            showInlineOpacity: false,
            asyncBinding: widget.asyncBinding,
            onChanged: (color) => onChanged(WebsiteButtonLook.colorOf(color)),
          ),
        ),
        if (value != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 20),
            child: IconButton(
              tooltip: 'Volver al diseño',
              onPressed: () => onChanged(null),
              iconSize: 16,
              icon: const Icon(Icons.restart_alt_rounded),
            ),
          ),
      ],
    );
  }
}
