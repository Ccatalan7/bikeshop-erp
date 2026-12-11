import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/website_edit_mode_provider.dart';
import 'website_editor_command_scope.dart';
import 'website_editor_dialog.dart';

enum WebsiteEditorNavigationIntent {
  samePage,
  switchPage,
  leaveEditor,
  newTab,
}

class WebsiteEditorNavigationDecision {
  WebsiteEditorNavigationDecision._({
    required this.isAllowed,
    this.provider,
    this.resolveLiveProvider,
    this.intent,
    this.expectedProviderRevision,
    this.discardOnCommit = false,
  });

  final bool isAllowed;
  final WebsiteEditModeProvider? provider;
  final WebsiteEditModeProvider? Function()? resolveLiveProvider;
  final WebsiteEditorNavigationIntent? intent;
  final int? expectedProviderRevision;
  final bool discardOnCommit;
  _WebsiteEditorNavigationDecisionState _state =
      _WebsiteEditorNavigationDecisionState.pending;

  /// Discards the authorized scope only when the caller is ready to navigate.
  ///
  /// This is intentionally separate from the confirmation dialog: another
  /// boundary (for example checkout) may still cancel the operation.
  bool get isCurrent {
    final captured = provider;
    if (captured == null) return true;
    final live = resolveLiveProvider?.call();
    return identical(live, captured) &&
        captured.navigationStateRevision == expectedProviderRevision;
  }

  /// Claims the authorization before starting a remote side effect.
  ///
  /// The claim is one-shot and validates the provider currently mounted above
  /// the caller. It does not discard a draft yet: [commit] owns that final
  /// transition after the remote operation succeeds.
  bool claim() {
    if (_state != _WebsiteEditorNavigationDecisionState.pending) return false;
    if (!isAllowed || !isCurrent) {
      _state = _WebsiteEditorNavigationDecisionState.rejected;
      return false;
    }
    _state = _WebsiteEditorNavigationDecisionState.claimed;
    return true;
  }

  /// Releases a failed remote attempt only while the same live provider and
  /// revision still own the authorization.
  bool releaseClaim() {
    if (_state != _WebsiteEditorNavigationDecisionState.claimed) return false;
    if (!isCurrent) {
      _state = _WebsiteEditorNavigationDecisionState.rejected;
      return false;
    }
    _state = _WebsiteEditorNavigationDecisionState.pending;
    return true;
  }

  bool commit() {
    if (_state == _WebsiteEditorNavigationDecisionState.pending && !claim()) {
      return false;
    }
    if (_state != _WebsiteEditorNavigationDecisionState.claimed || !isCurrent) {
      _state = _WebsiteEditorNavigationDecisionState.rejected;
      return false;
    }
    _state = _WebsiteEditorNavigationDecisionState.committed;
    if (!discardOnCommit) {
      // The leaveEditor intent owns closing the session even when there was
      // no draft to confirm: the FSM must never stay in Edit/Preview after
      // an authorized exit, or a later flag-less re-entry would re-project
      // editor context.
      if (intent == WebsiteEditorNavigationIntent.leaveEditor) {
        provider?.closeEditor();
      }
      return true;
    }
    switch (intent) {
      case WebsiteEditorNavigationIntent.switchPage:
        // A page switch discards ONLY the captured page draft; the session
        // and its sitewide/SEO drafts continue.
        provider?.discardActivePageDraft();
      case WebsiteEditorNavigationIntent.leaveEditor:
        provider?.discardPendingChanges();
        provider?.closeEditor();
      case WebsiteEditorNavigationIntent.samePage:
      case WebsiteEditorNavigationIntent.newTab:
      case null:
        break;
    }
    return true;
  }
}

enum _WebsiteEditorNavigationDecisionState {
  pending,
  claimed,
  committed,
  rejected,
}

/// Single confirmation boundary for navigation that can replace editor content.
class WebsiteEditorNavigationGuard {
  const WebsiteEditorNavigationGuard._();

  /// Builds an allowed decision without the interactive dialog so behavior
  /// tests can exercise the commit contract (leaveEditor closes the FSM,
  /// switchPage discards only the page draft).
  @visibleForTesting
  static WebsiteEditorNavigationDecision decisionForTesting({
    required WebsiteEditModeProvider provider,
    required WebsiteEditorNavigationIntent intent,
    required bool discardOnCommit,
    WebsiteEditModeProvider? Function()? resolveLiveProvider,
  }) =>
      WebsiteEditorNavigationDecision._(
        isAllowed: true,
        provider: provider,
        resolveLiveProvider: resolveLiveProvider ?? () => provider,
        intent: intent,
        expectedProviderRevision: provider.navigationStateRevision,
        discardOnCommit: discardOnCommit,
      );

  /// Classifies the effect on the editor document, not only the target URL.
  ///
  /// A hard browser replacement leaves the editor even when its URL names the
  /// same page. Treating it as [WebsiteEditorNavigationIntent.samePage] would
  /// bypass the guard and destroy page, sitewide and SEO drafts on reload.
  static WebsiteEditorNavigationIntent classifyIntent({
    required bool openInNewTab,
    required bool launchesExternalWindow,
    required bool keepsCurrentPage,
    bool replacesBrowserDocument = false,
  }) {
    if (replacesBrowserDocument) {
      return WebsiteEditorNavigationIntent.leaveEditor;
    }
    if (openInNewTab) return WebsiteEditorNavigationIntent.newTab;
    if (launchesExternalWindow) {
      return WebsiteEditorNavigationIntent.leaveEditor;
    }
    if (keepsCurrentPage) return WebsiteEditorNavigationIntent.samePage;
    return WebsiteEditorNavigationIntent.switchPage;
  }

  static Future<WebsiteEditorNavigationDecision> authorize(
    BuildContext context, {
    required WebsiteEditorNavigationIntent intent,
  }) async {
    if (intent == WebsiteEditorNavigationIntent.samePage ||
        intent == WebsiteEditorNavigationIntent.newTab) {
      return WebsiteEditorNavigationDecision._(isAllowed: true);
    }

    WebsiteEditModeProvider provider;
    try {
      provider = context.read<WebsiteEditModeProvider>();
    } catch (_) {
      return WebsiteEditorNavigationDecision._(isAllowed: true);
    }

    WebsiteEditModeProvider? resolveLiveProvider() {
      if (!context.mounted) return null;
      try {
        return context.read<WebsiteEditModeProvider>();
      } catch (_) {
        return null;
      }
    }

    bool isDrafted() => switch (intent) {
          WebsiteEditorNavigationIntent.switchPage =>
            provider.hasPageDraftChanges,
          WebsiteEditorNavigationIntent.leaveEditor =>
            provider.hasUnsavedChanges,
          WebsiteEditorNavigationIntent.samePage ||
          WebsiteEditorNavigationIntent.newTab =>
            false,
        };
    final expectedProviderRevision = provider.navigationStateRevision;
    if (!provider.isInEditorContext || !isDrafted()) {
      return WebsiteEditorNavigationDecision._(
        isAllowed: true,
        provider: provider,
        resolveLiveProvider: resolveLiveProvider,
        intent: intent,
        expectedProviderRevision: expectedProviderRevision,
      );
    }
    if (!context.mounted) {
      return WebsiteEditorNavigationDecision._(isAllowed: false);
    }

    // «Guardar» is the shell's, where there is one above: the same as its
    // bar's.
    final commands =
        context.getInheritedWidgetOfExactType<WebsiteEditorCommandScope>();
    final leaving = await showWebsiteEditorDialog<_WebsiteEditorLeave>(
      context,
      builder: (context) => _WebsiteEditorLeaveDialog(
        switchesPage: intent == WebsiteEditorNavigationIntent.switchPage,
        saves: commands != null,
      ),
    );
    if (leaving == null || !context.mounted) {
      return WebsiteEditorNavigationDecision._(isAllowed: false);
    }
    if (leaving == _WebsiteEditorLeave.save) {
      await commands!.onSave();
      // What could not be saved, or was written meanwhile, stays here.
      if (!identical(resolveLiveProvider(), provider) || isDrafted()) {
        return WebsiteEditorNavigationDecision._(isAllowed: false);
      }
      return WebsiteEditorNavigationDecision._(
        isAllowed: true,
        provider: provider,
        resolveLiveProvider: resolveLiveProvider,
        intent: intent,
        expectedProviderRevision: provider.navigationStateRevision,
      );
    }
    return WebsiteEditorNavigationDecision._(
      isAllowed: true,
      provider: provider,
      resolveLiveProvider: resolveLiveProvider,
      intent: intent,
      expectedProviderRevision: expectedProviderRevision,
      discardOnCommit: true,
    );
  }
}

/// What to do with the changes that are not saved, before going.
enum _WebsiteEditorLeave { save, discard }

/// «Cambios sin guardar»: they are saved, they are let go, or one stays.
class _WebsiteEditorLeaveDialog extends StatelessWidget {
  const _WebsiteEditorLeaveDialog({
    required this.switchesPage,
    required this.saves,
  });

  /// To another page of the editor; otherwise, out of it.
  final bool switchesPage;

  /// Whether they can be saved from here.
  final bool saves;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final discard = Text(switchesPage ? 'No guardar' : 'Salir sin guardar');
    return WebsiteEditorDialog(
      title: 'Cambios sin guardar',
      width: 420,
      closeKey: const ValueKey('website-draft-navigation-cancel'),
      actions: [
        if (saves) ...[
          TextButton(
            key: const ValueKey('website-draft-navigation-confirm'),
            style: TextButton.styleFrom(foregroundColor: colors.error),
            onPressed: () =>
                Navigator.of(context).pop(_WebsiteEditorLeave.discard),
            child: discard,
          ),
          FilledButton(
            key: const ValueKey('website-draft-navigation-save'),
            autofocus: true,
            onPressed: () =>
                Navigator.of(context).pop(_WebsiteEditorLeave.save),
            child: Text(switchesPage ? 'Guardar y seguir' : 'Guardar y salir'),
          ),
        ] else
          FilledButton(
            key: const ValueKey('website-draft-navigation-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () =>
                Navigator.of(context).pop(_WebsiteEditorLeave.discard),
            child: discard,
          ),
      ],
      child: const SizedBox.shrink(),
    );
  }
}
