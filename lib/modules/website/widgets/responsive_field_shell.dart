import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../../../shared/widgets/vb_status_badge.dart';
import '../models/website_responsive_authoring.dart';
import '../models/website_responsive_field_state.dart';

/// What a field whose control draws its own label says of the device it
/// writes: nothing while its value is everyone's, a badge when it is one
/// device's, an older one or not to be changed here. A label on every field
/// («Siempre común», «Común») said nothing and filled the panel (owner,
/// 2026-12-06: «los programas no funcionan así»); what it said is still read
/// out.
class ResponsiveFieldAttribution<T> extends StatelessWidget {
  const ResponsiveFieldAttribution({
    super.key,
    required this.state,
    this.dense = true,
  });

  final WebsiteResponsiveFieldState<T> state;
  final bool dense;

  @visibleForTesting
  static const Key statusKey = Key('responsive-field-attribution-status');

  static VbStatusTone toneFor(WebsiteResponsiveFieldStatus status) =>
      switch (status) {
        WebsiteResponsiveFieldStatus.common => VbStatusTone.neutral,
        WebsiteResponsiveFieldStatus.inherited => VbStatusTone.neutral,
        WebsiteResponsiveFieldStatus.sharedOnly => VbStatusTone.neutral,
        WebsiteResponsiveFieldStatus.unavailable => VbStatusTone.neutral,
        WebsiteResponsiveFieldStatus.overridden => VbStatusTone.info,
        WebsiteResponsiveFieldStatus.legacyConflict => VbStatusTone.warning,
      };

  /// Whether the state is one a person has to see.
  static bool shows(WebsiteResponsiveFieldStatus status) => switch (status) {
        WebsiteResponsiveFieldStatus.common ||
        WebsiteResponsiveFieldStatus.inherited ||
        WebsiteResponsiveFieldStatus.sharedOnly =>
          false,
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final duration = reduceMotion
        ? VbSegmentedMetrics.motionReduced
        : VbSegmentedMetrics.motionFast;

    return Semantics(
      container: true,
      label: state.semanticSummary,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: VbSegmentedMetrics.motionCurve,
        switchOutCurve: VbSegmentedMetrics.motionCurve,
        child: shows(state.status)
            ? VbStatusBadge(
                key: ValueKey<WebsiteResponsiveFieldStatus>(state.status),
                label: state.statusLabel,
                tone: toneFor(state.status),
                dense: dense,
                semanticLabel: state.semanticSummary,
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// What a field is for, a touch away: a mark beside its label with the words
/// in a tooltip, instead of a sentence under every control.
class ResponsiveFieldHelp extends StatelessWidget {
  const ResponsiveFieldHelp(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: text,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 6),
        constraints: const BoxConstraints(maxWidth: 280),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Icon(
            Icons.help_outline_rounded,
            size: 14,
            color: VinabikeThemeRoles.maybeOf(context)?.neutral.accent ??
                Theme.of(context).colorScheme.onSurfaceVariant,
            semanticLabel: 'Ayuda',
          ),
        ),
      );
}

/// A field and the device its value is for.
///
/// Its label, what it holds ([trailing]) and, while a phone or a tablet is
/// previewed, one button with that device: outlined when the value is
/// everyone's, filled when it is the device's own. Touching it gives the
/// device a value of its own, or takes it back. What the button means is its
/// tooltip and is read out; the panel says labels, figures and states, never
/// a sentence under each control (owner, 2026-12-06).
///
/// It is a pure presentation widget. It consumes an already-resolved
/// [WebsiteResponsiveFieldState] and never reinterprets persistence, never
/// reads a serialized key and never writes: the two callbacks are the only
/// outputs, and each state exposes at most one of them. The desktop
/// inspector and the phone's sheets mount the same widget.
class ResponsiveFieldShell<T> extends StatelessWidget {
  const ResponsiveFieldShell({
    super.key,
    required this.state,
    required this.child,
    this.onCustomize,
    this.onReset,
    this.helpText,
    this.trailing,
    this.density,
    this.inline = false,
  });

  /// Its control at the end of its label's line: a switch, a short figure.
  final bool inline;

  /// Resolved inheritance for this field. Owned by the model layer.
  final WebsiteResponsiveFieldState<T> state;

  /// The real control — media row, colour field, slider, text input.
  final Widget child;

  /// Called only from the device's button, to give it a value of its own.
  final VoidCallback? onCustomize;

  /// Called only from the device's button, to take its own value back.
  final VoidCallback? onReset;

  /// Overrides [WebsiteBlockFieldSchema.helpText].
  final String? helpText;

  /// What the field holds, at the end of its label's line.
  final Widget? trailing;

  /// Overrides the resolved density. Product code lets it resolve.
  final VbDensity? density;

  @visibleForTesting
  static const Key customizeActionKey = Key('responsive-field-customize');

  @visibleForTesting
  static const Key resetActionKey = Key('responsive-field-reset');

  /// The two states that promise no silent write, and therefore must not leave
  /// the control operable.
  ///
  /// `unavailable` has nothing to write to; `legacyConflict` renders a value
  /// that belongs to an older mobile setting, so editing it in place would
  /// silently promote legacy data into a canonical override. In both, the only
  /// legitimate output is the device's button, outside the blocked subtree.
  bool get _childIsInert =>
      state.status == WebsiteResponsiveFieldStatus.unavailable ||
      state.status == WebsiteResponsiveFieldStatus.legacyConflict;

  /// Why the control cannot be used, where it cannot.
  String? get _reason => switch (state.status) {
        WebsiteResponsiveFieldStatus.legacyConflict => state.statusLabel,
        WebsiteResponsiveFieldStatus.unavailable =>
          state.unavailableReason ?? state.statusLabel,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final help = (helpText ?? state.schema.helpText)?.trim() ?? '';
    final reason = _reason;
    final button = _deviceButton(context);
    // The value stays visible — it is the evidence the user needs to
    // decide — but pointer, focus and the semantics actions that come
    // with them are gone. `ExcludeFocus` removes keyboard traversal and
    // `IgnorePointer` removes hit testing; with `ignoringSemantics` left
    // at its default the semantics follow `ignoring`, so no action is
    // advertised that would do nothing when invoked.
    final control = _childIsInert
        ? ExcludeFocus(
            child: IgnorePointer(child: Opacity(opacity: .5, child: child)),
          )
        : child;

    return Semantics(
      container: true,
      // Label, status and where a change goes, in one sentence.
      label: state.semanticSummary,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 24),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: ExcludeSemantics(
                          child: Text(
                            state.schema.label,
                            style: (theme.textTheme.labelMedium ??
                                    const TextStyle())
                                .copyWith(
                              // A switch's label reads as the choice it is.
                              fontSize: inline ? 12.5 : 12,
                              fontWeight:
                                  inline ? FontWeight.w400 : FontWeight.w500,
                              color: inline
                                  ? theme.colorScheme.onSurface
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      if (help.isNotEmpty) ResponsiveFieldHelp(help),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
                if (inline) ...[const SizedBox(width: 8), control],
                if (button != null) button,
              ],
            ),
          ),
          if (!inline) ...[const SizedBox(height: 4), control],
          if (reason != null && reason.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: Text(
                reason,
                style:
                    (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                  fontSize: 11.5,
                  height: 1.35,
                  color: state.status ==
                          WebsiteResponsiveFieldStatus.legacyConflict
                      ? roles.warning.accent
                      : roles.neutral.accent,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The previewed device, where the field can have a value of its own there.
  ///
  /// `sharedOnly` and `unavailable` have none by construction: the model
  /// already reports `canCustomize == false` and `canReset == false` for them,
  /// so no surface can produce an override they do not allow.
  Widget? _deviceButton(BuildContext context) {
    final viewport = state.context.previewViewport;
    final reset = state.canReset;
    final callback = reset
        ? onReset
        : state.canCustomize
            ? onCustomize
            : null;
    if (callback == null) return null;

    final colors = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    // Filled: the device has its own. The accent alone: the next change is
    // the device's. Plain: the change is everyone's.
    final armed = state.effectiveWriteScope == WebsiteWriteScope.viewport;
    final resolved = density ?? VbDensity.resolve(context);
    final extent = resolved.isTouch ? resolved.controlHeight : 24.0;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: IconButton(
        key: reset ? resetActionKey : customizeActionKey,
        tooltip: reset ? 'Igual que en los demás' : 'Sólo en ${viewport.label}',
        onPressed: callback,
        iconSize: 15,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: extent, height: extent),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: reset
              ? colors.onPrimary
              : armed
                  ? colors.primary
                  : roles.neutral.accent,
          backgroundColor: reset
              ? state.status == WebsiteResponsiveFieldStatus.legacyConflict
                  ? roles.warning.accent
                  : colors.primary
              : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
        icon: Icon(
          viewport == WebsiteViewport.tablet
              ? Icons.tablet_mac_rounded
              : Icons.smartphone_rounded,
        ),
      ),
    );
  }
}
