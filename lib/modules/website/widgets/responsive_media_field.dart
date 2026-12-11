import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/website_responsive_field_state.dart';
import '../providers/website_edit_mode_provider.dart';
import 'focal_point_picker.dart';
import 'responsive_field_shell.dart';
import 'website_media_picker.dart';

/// One reusable media control for every consumer: schema, Hero, Carousel and,
/// later, Canvas.
///
/// Design source: `Website Builder Responsive Authoring` t10 frames 10a
/// (compact media row), 10b (override) and 10f (phone sheet).
///
/// The screenshot that started the plan showed a large picker plus a desktop
/// focal editor plus a mobile focal editor, all expanded at once. This widget
/// makes that impossible by construction:
///
/// * the collapsed state is **one** row — 48 thumbnail, name, state, actions;
/// * `Reencuadrar` is on-demand precision, not a permanently mounted editor;
/// * there is exactly **one** focal editor, for the viewport being previewed,
///   because the resolved value already belongs to that viewport.
///
/// It never touches persistence. Every write leaves through the callbacks, and
/// the inheritance state comes from an already-resolved
/// [WebsiteResponsiveFieldState] owned by the provider.
class ResponsiveMediaField extends StatefulWidget {
  const ResponsiveMediaField({
    super.key,
    required this.state,
    required this.onChanged,
    required this.focalState,
    required this.onFocalChanged,
    this.onCustomize,
    this.onReset,
    this.onFocalCustomize,
    this.onFocalReset,
    this.allowProductLink = false,
    this.density,
    this.asyncBinding,
    this.focalAsyncBinding,
  });

  /// Inheritance state of the image URL itself.
  final WebsiteResponsiveFieldState<String> state;

  /// Emits the newly chosen asset URL. Persistence belongs to the caller.
  final ValueChanged<String> onChanged;

  /// Inheritance state of the focal point, or null when the schema declares no
  /// focal capability.
  ///
  /// A logo, an avatar or inline media has nothing to reframe. In that case the
  /// control offers no `Reencuadrar` action, mounts no focal shell or picker,
  /// and can therefore never write a focal key.
  final WebsiteResponsiveFieldState<Offset>? focalState;

  /// Emits the new normalized focal point. Null when focal is unsupported.
  final void Function(double x, double y)? onFocalChanged;

  final VoidCallback? onCustomize;
  final VoidCallback? onReset;
  final VoidCallback? onFocalCustomize;
  final VoidCallback? onFocalReset;

  final bool allowProductLink;
  final VbDensity? density;

  /// Exact async authority for the field rendered by the caller.
  ///
  /// Page-block consumers use [WebsiteAsyncFieldBinding.pageBlock]. A picker
  /// result is then delivered only through the binding that is live after the
  /// await and only if it accepts the arm captured before opening.
  final WebsiteAsyncFieldBinding? asyncBinding;

  /// Exact owner of the focal pair. URL and framing are separate responsive
  /// fields, so they deliberately do not share one authority token.
  final WebsiteAsyncFieldBinding? focalAsyncBinding;

  @visibleForTesting
  static const Key replaceActionKey = Key('responsive-media-replace');

  @visibleForTesting
  static const Key reframeActionKey = Key('responsive-media-reframe');

  @visibleForTesting
  static const Key focalEditorKey = Key('responsive-media-focal-editor');

  @visibleForTesting
  static const Key thumbnailKey = Key('responsive-media-thumbnail');

  /// The photo in the field's row.
  static const double thumbnailSize = 56;

  @override
  State<ResponsiveMediaField> createState() => _ResponsiveMediaFieldState();
}

class _ResponsiveMediaFieldState extends State<ResponsiveMediaField> {
  /// Transient. Reframing is a mode, never published data.
  bool _reframing = false;

  String get _url => widget.state.resolved.value?.trim() ?? '';

  bool get _hasImage => _url.isNotEmpty;

  /// Declared by the schema, never assumed from the fact that it is an image.
  bool get _supportsFocalPoint =>
      widget.focalState != null && widget.onFocalChanged != null;

  Future<void> _replace() async {
    final currentUrl = _hasImage ? _url : null;
    final allowProductLink = widget.allowProductLink;
    final openingCallback = widget.onChanged;
    final openingBinding = widget.asyncBinding;
    final arm = openingBinding?.capture();
    final remoteArm = openingBinding?.capture();
    if (openingBinding != null && (arm == null || remoteArm == null)) return;
    final remoteAuthority = websiteRemoteAuthorityResolver(
      openingBinding: openingBinding,
      remoteArm: remoteArm,
      liveBinding: () => widget.asyncBinding,
      isMounted: () => mounted,
      operation: 'subir una imagen responsive del sitio web',
    );
    final asset = await showWebsiteMediaPicker(
      context: context,
      currentUrl: currentUrl,
      allowProductLink: allowProductLink,
      remoteWriteAuthority: remoteAuthority,
    );
    if (!mounted) return;
    if ((_hasImage ? _url : null) != currentUrl ||
        widget.allowProductLink != allowProductLink) {
      if (arm != null) {
        widget.asyncBinding?.commit(
          arm,
          () => WebsiteInlineMutationResult.rejected,
        );
      }
      return;
    }
    if (asset == null) {
      if (arm != null) {
        widget.asyncBinding?.commit(
          arm,
          () => WebsiteInlineMutationResult.unchanged,
        );
      }
      return;
    }

    final liveBinding = widget.asyncBinding;
    if (arm != null) {
      if (liveBinding == null) return;
      liveBinding.commit(arm, () {
        if (asset.publicUrl == currentUrl) {
          return WebsiteInlineMutationResult.unchanged;
        }
        // The callback is deliberately read live, but can run only inside the
        // canonical token commit. A's callback is never retained and B's
        // callback cannot adopt A's arm.
        widget.onChanged(asset.publicUrl);
        return WebsiteInlineMutationResult.committed;
      });
      return;
    }

    // Non-editor consumers have no Website document owner. Preserve their
    // local callback contract, while still refusing a retained State that was
    // rebuilt for another owner during the picker.
    if (!identical(widget.onChanged, openingCallback)) return;
    widget.onChanged(asset.publicUrl);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final density = widget.density ?? VbDensity.resolve(context);

    // The shell owns label, status, scope sentence and the customize/reset
    // actions. This widget only supplies the control itself.
    return ResponsiveFieldShell<String>(
      state: widget.state,
      onCustomize: widget.onCustomize,
      onReset: widget.onReset,
      density: density,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _MediaRow(
            url: _url,
            density: density,
            roles: roles,
            theme: theme,
            reframing: _reframing,
            onReplace: _replace,
            // No focal capability, no reframing affordance at all.
            onToggleReframe: _hasImage && _supportsFocalPoint
                ? () => setState(() => _reframing = !_reframing)
                : null,
            showReframe: _supportsFocalPoint,
          ),
          // Precision on demand, and only ever ONE focal editor: the resolved
          // focal already belongs to the viewport being previewed.
          if (_reframing && _hasImage && _supportsFocalPoint) ...[
            const SizedBox(height: 8),
            _FocalEditor(
              key: ResponsiveMediaField.focalEditorKey,
              url: _url,
              focalState: widget.focalState!,
              onFocalChanged: widget.onFocalChanged!,
              onCustomize: widget.onFocalCustomize,
              onReset: widget.onFocalReset,
              density: density,
              asyncBinding: widget.focalAsyncBinding,
            ),
          ],
        ],
      ),
    );
  }
}

class _MediaRow extends StatelessWidget {
  const _MediaRow({
    required this.url,
    required this.density,
    required this.roles,
    required this.theme,
    required this.reframing,
    required this.onReplace,
    required this.onToggleReframe,
    required this.showReframe,
  });

  final String url;
  final VbDensity density;
  final VinabikeThemeRoles roles;
  final ThemeData theme;
  final bool reframing;
  final VoidCallback onReplace;
  final VoidCallback? onToggleReframe;
  final bool showReframe;

  @override
  Widget build(BuildContext context) {
    final hasImage = url.isNotEmpty;
    final empty = ColoredBox(
      color: theme.colorScheme.onSurface.withValues(alpha: .06),
      child: Icon(
        hasImage ? Icons.broken_image_outlined : Icons.image_outlined,
        size: 18,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    // Nested in a repeater's item of a phone it has some 250 px: where they
    // do not fit beside the photo, what it can do goes under it.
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
              key: ResponsiveMediaField.thumbnailKey,
              onTap: onReplace,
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
            _RowAction(
              key: ResponsiveMediaField.replaceActionKey,
              label: hasImage ? 'Cambiar' : 'Elegir',
              density: density,
              onPressed: onReplace,
            ),
            if (showReframe)
              _RowAction(
                key: ResponsiveMediaField.reframeActionKey,
                label: 'Reencuadrar',
                density: density,
                selected: reframing,
                onPressed: onToggleReframe,
              ),
          ],
        ),
      ],
    );
  }
}

class _RowAction extends StatelessWidget {
  const _RowAction({
    super.key,
    required this.label,
    required this.density,
    required this.onPressed,
    this.selected = false,
  });

  final String label;
  final VbDensity density;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        // `F-06`: touch forces 48.
        minimumSize: Size(0, density.controlHeight),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          // Selection is legible without colour.
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}

/// The single focal editor, wrapped in its own shell so its inheritance is as
/// explicit as the asset's.
class _FocalEditor extends StatelessWidget {
  const _FocalEditor({
    super.key,
    required this.url,
    required this.focalState,
    required this.onFocalChanged,
    required this.onCustomize,
    required this.onReset,
    required this.density,
    required this.asyncBinding,
  });

  final String url;
  final WebsiteResponsiveFieldState<Offset> focalState;
  final void Function(double x, double y) onFocalChanged;
  final VoidCallback? onCustomize;
  final VoidCallback? onReset;
  final VbDensity density;
  final WebsiteAsyncFieldBinding? asyncBinding;

  @override
  Widget build(BuildContext context) {
    final focal = focalState.resolved.value ?? const Offset(0.5, 0.5);
    return ResponsiveFieldShell<Offset>(
      state: focalState,
      onCustomize: onCustomize,
      onReset: onReset,
      density: density,
      child: FocalPointPicker(
        imageUrl: url,
        focalX: focal.dx,
        focalY: focal.dy,
        onChanged: onFocalChanged,
        // The picker owns the live crosshair locally. Persistence receives one
        // X/Y pair at pointer-up; pointer-cancel publishes nothing.
        continuousUpdates: false,
        asyncBinding: asyncBinding,
      ),
    );
  }
}
