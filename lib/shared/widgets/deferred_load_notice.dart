import 'dart:async';

import 'package:flutter/material.dart';

import '../services/deferred_load_failure.dart';
import '../themes/vinabike_theme_roles.dart';
import '../utils/browser_url.dart';
import 'confirm_reload.dart';
import 'vb_button.dart';

/// What the ERP on the web shows where a part of it did not load
/// ([DeferredLoadFailure]): what happened, in the operator's words, and the
/// one thing that fixes it. In place of «Algo salió mal», which is what a
/// page left behind by a deploy showed until 2026-10-07.
///
/// A new build needs the page again: «Recargar», which asks first when
/// something typed would go with it. A part that did not arrive only needs
/// the connection back: [onRetry] asks for it again in place, because with no
/// signal a reload trades the whole ERP for the browser's error page
/// (2026-12-30).
///
/// It lands wherever the failure lands (a whole screen, the editor's panel,
/// one block), so it fits a narrow column, and it renders even under a
/// theme without the ERP's roles: an error surface cannot fail in turn.
class DeferredLoadNotice extends StatelessWidget {
  const DeferredLoadNotice({super.key, required this.failure, this.onRetry})
      : compact = false;

  /// One line, for a part that repeats (each block of the editor's canvas):
  /// a page of blocks says it once per block without filling the screen.
  const DeferredLoadNotice.compact({super.key, required this.failure})
      : compact = true,
        onRetry = null;

  final DeferredLoadFailure failure;
  final bool compact;

  /// Fetches the part again without leaving the page.
  final VoidCallback? onRetry;

  static Future<void> _reload(BuildContext context) async {
    if (await confirmReload(context, again: 'Recargar')) reloadBrowserPage();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    final tone = roles?.info;
    final icon = failure == DeferredLoadFailure.newBuild
        ? Icons.system_update_alt_rounded
        : Icons.cloud_off_rounded;
    final title = failure == DeferredLoadFailure.newBuild
        ? 'Hay una versión nueva del ERP'
        : 'Esta parte del ERP no se cargó';
    final retry = failure == DeferredLoadFailure.newBuild ? null : onRetry;
    final label = retry == null ? 'Recargar' : 'Reintentar';
    final act = retry ?? () => unawaited(_reload(context));
    if (compact) {
      return Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: tone?.accent ?? scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (roles != null)
                VbButton(
                  label: label,
                  variant: VbButtonVariant.text,
                  onPressed: act,
                )
              else
                TextButton(onPressed: act, child: Text(label)),
            ],
          ),
        ),
      );
    }
    return Material(
      type: MaterialType.transparency,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: tone?.container ?? scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: tone?.accent ?? scheme.primary,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                if (retry != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Revisa la conexión',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 18),
                if (roles != null)
                  VbButton(
                    label: label,
                    icon: Icons.refresh_rounded,
                    onPressed: act,
                  )
                else
                  FilledButton.icon(
                    onPressed: act,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(label),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
