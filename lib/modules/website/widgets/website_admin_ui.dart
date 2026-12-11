import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/safe_layout_builder.dart';
import 'website_editor_control_density.dart';
import 'website_editor_look.dart';

/// Shared visual structure for the website administration area.
///
/// It keeps hierarchy in typography, spacing, and dividers instead of giving
/// every control its own card or accent colour.
class WebsiteAdminShell extends StatelessWidget {
  const WebsiteAdminShell({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.embedded = false,
    this.column,
    this.showBack = true,
    this.onBack,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final bool embedded;

  /// How wide it is read, centred: what is a form or a list. Its heading
  /// stands over it. Null for what is as wide as the window (a table).
  final double? column;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    // The cool light ground is for the light theme only: forcing white in
    // dark mode left the dark theme's light text on white (2026-10-10).
    final light = baseTheme.brightness == Brightness.light;
    final scheme = light
        ? baseTheme.colorScheme.copyWith(
            surface: Colors.white,
            surfaceContainerLowest: const Color(0xFFF4F7FB),
            surfaceContainerLow: const Color(0xFFF8FAFC),
            surfaceContainerHighest: const Color(0xFFEDF2F7),
            outline: const Color(0xFFABB7C6),
            outlineVariant: const Color(0xFFDDE5EE),
          )
        : baseTheme.colorScheme;
    final radius = BorderRadius.circular(8);
    final websiteTheme = baseTheme.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surfaceContainerLowest,
      dividerColor: scheme.outlineVariant,
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shadowColor: const Color(0x1A17324D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
          // Only one thing of a page is its colour's: what it is for.
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: scheme.onSurface),
      ),
      inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: scheme.surface,
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
    );

    final column = this.column;
    final content = Theme(
      data: websiteTheme,
      // Its lists are made of the editor's own controls, also where there is
      // no editor around (an ERP page of its own).
      child: WebsiteEditorControlDensityScope.resolved(
        context: context,
        child: ColoredBox(
          color:
              column == null ? scheme.surfaceContainerLowest : scheme.surface,
          child: Column(
            children: [
              _WebsiteAdminHeader(
                title: title,
                actions: actions,
                column: column,
                showBack: showBack && !embedded,
                onBack: onBack ?? () => context.go('/website'),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );

    if (embedded) return content;
    return MainLayout(child: content);
  }
}

class _WebsiteAdminHeader extends StatelessWidget {
  const _WebsiteAdminHeader({
    required this.title,
    required this.actions,
    required this.column,
    required this.showBack,
    required this.onBack,
  });

  final String title;
  final List<Widget> actions;
  final double? column;
  final bool showBack;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phone = MediaQuery.sizeOf(context).width < 600;
    final column = this.column;
    // One line at every width: back, title and the actions. What the page is
    // for is the list under it (dueño, 2026-10-13: «sigues haciendo los
    // headers muy grandes… lo más importante siempre es la lista misma»).
    final line = LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          if (showBack)
            IconButton(
              onPressed: onBack,
              tooltip: 'Volver al sitio web',
              icon: const Icon(Icons.arrow_back_rounded),
            )
          else if (column == null)
            const SizedBox(width: 8),
          if (showBack || column == null) const SizedBox(width: 4),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: column == null ? null : 22,
                  fontWeight:
                      column == null ? FontWeight.w700 : FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth * (phone ? 0.64 : 0.6),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: phone ? 6 : 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ),
          ],
        ],
      ),
    );
    if (column != null) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          WebsiteAdminBody.gutterOf(context),
          phone ? 10 : 22,
          WebsiteAdminBody.gutterOf(context),
          phone ? 6 : 10,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: column),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: line,
            ),
          ),
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: phone
          ? const EdgeInsets.fromLTRB(8, 8, 12, 8)
          : const EdgeInsets.fromLTRB(16, 8, 20, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: line,
    );
  }
}

/// What a page holds, scrolling on its own, as wide as it is read.
class WebsiteAdminBody extends StatelessWidget {
  const WebsiteAdminBody({
    super.key,
    required this.child,
    this.padding,
    this.maxWidth = 1480,
    this.controller,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double maxWidth;
  final ScrollController? controller;

  /// How wide a form or a list is read: one for every page of the site's,
  /// so nothing moves sideways from one to the next.
  static const double column = 960;

  /// The space between a page and the window's edges.
  static double gutterOf(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600 ? 16 : 32;

  @override
  Widget build(BuildContext context) {
    final gutter = gutterOf(context);
    return SingleChildScrollView(
      controller: controller,
      padding: padding ?? EdgeInsets.fromLTRB(gutter, 8, gutter, 40),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    );
  }
}

/// A part of a page of settings: its name at the side of what it holds, or
/// over it where the page is narrow.
class WebsiteAdminSection extends StatelessWidget {
  const WebsiteAdminSection({
    super.key,
    required this.title,
    required this.child,
    this.first = false,
  });

  final String title;
  final Widget child;

  /// The first one has no line over it.
  final bool first;

  static const double _name = 200;
  static const double _wide = 680;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final name = Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          color: colors.onSurface,
          fontSize: 14,
          height: 1.35,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    return Container(
      padding: EdgeInsets.only(top: first ? 14 : 26, bottom: 28),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: colors.outlineVariant)),
            ),
      child: ConstraintLayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth >= _wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: _name, child: name),
                  const SizedBox(width: 40),
                  Expanded(child: child),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, const SizedBox(height: 16), child],
              ),
      ),
    );
  }
}

/// Fields two to a row where they fit; one that needs the whole row says so.
class WebsiteAdminFields extends StatelessWidget {
  const WebsiteAdminFields({super.key, required this.fields});

  final List<({Widget field, bool wide})> fields;

  static const double _gap = 14;
  static const double _narrow = 460;

  @override
  Widget build(BuildContext context) => ConstraintLayoutBuilder(
        builder: (context, constraints) {
          final all = constraints.maxWidth;
          final half = all < _narrow ? all : ((all - _gap) / 2).floorToDouble();
          return Wrap(
            spacing: _gap,
            runSpacing: 16,
            children: [
              for (final (:field, :wide) in fields)
                SizedBox(width: wide ? all : half, child: field),
            ],
          );
        },
      );
}

/// A field with its name over it.
class WebsiteAdminField extends StatelessWidget {
  const WebsiteAdminField({
    super.key,
    required this.label,
    required this.controller,
    this.fieldKey,
    this.hint,
    this.lines = 1,
    this.limit,
    this.keyboard,
    this.check,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final Key? fieldKey;
  final String? hint;
  final int lines;

  /// How long it can be: the count shows beside its name as it nears it.
  final int? limit;
  final TextInputType? keyboard;

  /// What is wrong with what it holds; null when nothing is.
  final String? Function(String value)? check;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: ExcludeSemantics(
                child: Text(label, style: WebsiteEditorLook.label(context)),
              ),
            ),
            if (limit case final limit?)
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  final length = value.text.characters.length;
                  return Text(
                    '$length / $limit',
                    style: WebsiteEditorLook.label(context).copyWith(
                      color: length > limit ? colors.error : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          label: label,
          child: TextFormField(
            key: fieldKey,
            controller: controller,
            style: WebsiteEditorLook.value(context),
            minLines: lines,
            maxLines: lines == 1 ? 1 : lines + 2,
            keyboardType:
                keyboard ?? (lines > 1 ? TextInputType.multiline : null),
            decoration: WebsiteEditorLook.input(context, hint: hint),
            onChanged: onChanged,
            validator: (value) => check?.call(value?.trim() ?? ''),
          ),
        ),
      ],
    );
  }
}

/// «Sin guardar»: what was changed on a page of settings, and what to do
/// with it. It is there only while there is something to save.
class WebsiteAdminSaveBar extends StatelessWidget {
  const WebsiteAdminSaveBar({
    super.key,
    required this.visible,
    required this.saving,
    required this.onSave,
    required this.onDiscard,
    this.error,
  });

  final bool visible;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onDiscard;

  /// Why it could not be saved, the last time it was tried.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final error = this.error;
    final still = MediaQuery.disableAnimationsOf(context);
    final dot = error == null
        ? VinabikeThemeRoles.maybeOf(context)?.warning.accent ?? colors.tertiary
        : colors.error;
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: ExcludeFocus(
          excluding: !visible,
          child: AnimatedSlide(
            offset: Offset(0, visible ? 0 : 1.6),
            duration: still ? Duration.zero : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              child: Center(
                heightFactor: 1,
                child: Container(
                  key: const ValueKey<String>('website-admin-save-bar'),
                  constraints: const BoxConstraints(minHeight: 46),
                  padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: colors.outlineVariant),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x47000000),
                        blurRadius: 28,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          error ?? 'Sin guardar',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WebsiteEditorLook.value(context)
                              .copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 16),
                      TextButton(
                        onPressed: saving ? null : onDiscard,
                        style: TextButton.styleFrom(
                          foregroundColor: colors.onSurfaceVariant,
                        ),
                        child: const Text('Descartar'),
                      ),
                      const SizedBox(width: 4),
                      FilledButton(
                        key: const ValueKey<String>('website-admin-save'),
                        onPressed: saving ? null : onSave,
                        child: Text(saving ? 'Guardando' : 'Guardar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WebsiteAdminSurface extends StatelessWidget {
  const WebsiteAdminSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
    this.accent,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final borderRadius = BorderRadius.circular(10);
    final content = Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: borderRadius,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0C17324D),
            blurRadius: 18,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Stack(
        children: [
          Padding(
            padding: padding,
            child: SizedBox(width: double.infinity, child: child),
          ),
          if (accent != null)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(
                width: 3,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(9),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        child: content,
      ),
    );
  }
}

class WebsiteAdminEmptyState extends StatelessWidget {
  const WebsiteAdminEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 38,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              if (action != null) ...[
                const SizedBox(height: 20),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
