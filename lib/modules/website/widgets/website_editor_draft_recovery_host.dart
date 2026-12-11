import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_breakpoints.dart';
import '../models/website_editor_capability.dart';
import '../providers/website_edit_mode_provider.dart';
import '../services/website_editor_draft_controller.dart';
import '../services/website_editor_draft_store.dart';
import 'website_editor_host_theme.dart';

/// Binds the durable page-draft controller to the active Website editor
/// document and exposes the only explicit restore/discard decision surface.
///
/// This host owns process lifecycle flushing and session replacement. It does
/// not own authored state: all restored content still enters through
/// [WebsiteEditModeProvider.restoreDurablePageDraft], including its authority,
/// baseline, history and page guards.
class WebsiteEditorDraftRecoveryHost extends StatefulWidget {
  const WebsiteEditorDraftRecoveryHost({
    super.key,
    required this.provider,
    this.store,
  });

  final WebsiteEditModeProvider provider;

  @visibleForTesting
  final WebsiteEditorDraftStore? store;

  @override
  State<WebsiteEditorDraftRecoveryHost> createState() =>
      _WebsiteEditorDraftRecoveryHostState();
}

class _WebsiteEditorDraftRecoveryHostState
    extends State<WebsiteEditorDraftRecoveryHost> with WidgetsBindingObserver {
  WebsiteEditorDraftController? _controller;
  WebsiteEditorDraftReadResult? _recovery;
  String? _sessionKey;
  Object? _error;
  int _bindingGeneration = 0;
  bool _bindingScheduled = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.provider.addListener(_handleProviderChanged);
    _scheduleBinding();
  }

  @override
  void didUpdateWidget(WebsiteEditorDraftRecoveryHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.provider, widget.provider)) {
      oldWidget.provider.removeListener(_handleProviderChanged);
      widget.provider.addListener(_handleProviderChanged);
      _sessionKey = null;
      _scheduleBinding();
    }
  }

  void _handleProviderChanged() {
    if (_sessionKeyFor(widget.provider) != _sessionKey) _scheduleBinding();
  }

  void _scheduleBinding() {
    if (_bindingScheduled) return;
    _bindingScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bindingScheduled = false;
      if (!mounted) return;
      unawaited(_bindCurrentSession());
    });
  }

  Future<void> _bindCurrentSession() async {
    final nextKey = _sessionKeyFor(widget.provider);
    if (nextKey == _sessionKey && _controller != null) return;

    final generation = ++_bindingGeneration;
    final previous = _controller;
    _controller = null;
    _sessionKey = nextKey;
    if (mounted) {
      setState(() {
        _recovery = null;
        _error = null;
        _busy = false;
      });
    }

    if (previous != null) {
      try {
        await previous.flushNow();
      } on Object {
        // The controller retains the typed error. A replacement must continue
        // so a stale page owner cannot stay attached to the new document.
      }
      await previous.dispose();
    }
    if (!mounted || generation != _bindingGeneration || nextKey == null) {
      return;
    }

    late final WebsiteEditorDraftController controller;
    controller = WebsiteEditorDraftController(
      provider: widget.provider,
      store: widget.store,
      onError: (error) {
        if (!mounted ||
            generation != _bindingGeneration ||
            !identical(_controller, controller)) {
          return;
        }
        setState(() => _error = error);
      },
    )..start();
    _controller = controller;
    try {
      final result = await controller.resolveRecovery();
      if (!mounted ||
          generation != _bindingGeneration ||
          !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      setState(() {
        _recovery = result;
        _error = null;
      });
    } on WebsiteEditorReadSupersededException {
      if (mounted && generation == _bindingGeneration) _scheduleBinding();
    } on Object catch (error) {
      if (!mounted || generation != _bindingGeneration) return;
      setState(() => _error = error);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      final controller = _controller;
      if (controller != null) {
        unawaited(controller.flushNow().onError((_, __) {
          // The controller reports the typed error through [onError]. A
          // lifecycle callback cannot await or rethrow the background flush.
        }));
      }
    }
  }

  Future<void> _restore() async {
    final controller = _controller;
    if (controller == null || _busy) return;
    setState(() => _busy = true);
    try {
      await controller.restorePending();
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {
        _recovery = null;
        _error = null;
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {
        _error = error;
        _busy = false;
      });
    }
  }

  Future<void> _discard() async {
    final controller = _controller;
    if (controller == null || _busy) return;
    setState(() => _busy = true);
    try {
      await controller.discardPending();
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {
        _recovery = null;
        _error = null;
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {
        _error = error;
        _busy = false;
      });
    }
  }

  void _retryRecoveryRead() {
    if (_busy) return;
    // Force a replacement even though the typed editor session itself did not
    // change: the previous controller owns the failed read and must not make a
    // retry look like an already-bound no-op.
    _sessionKey = null;
    _scheduleBinding();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return _DraftRecoveryNotice(
        key: const ValueKey('website-draft-recovery-error'),
        label: 'Borrador local sin revisar',
        detail: 'Lo que está en pantalla sigue intacto.',
        severe: true,
        busy: _busy,
        actions: [
          _DraftRecoveryAction(
            label: 'Reintentar',
            onPressed: _retryRecoveryRead,
          ),
        ],
      );
    }

    final recovery = _recovery;
    if (recovery == null || !(_controller?.isAwaitingRecoveryChoice ?? false)) {
      return const SizedBox.shrink();
    }
    final stale =
        recovery.disposition == WebsiteEditorDraftReadDisposition.staleBase;
    final since = recovery.snapshot?.updatedAt.toLocal();
    return _DraftRecoveryNotice(
      key: ValueKey(
        stale ? 'website-draft-stale-notice' : 'website-draft-restore-notice',
      ),
      label: stale
          ? 'Borrador anterior al sitio actual'
          : since == null
              ? 'Borrador sin guardar'
              : 'Borrador sin guardar · ${_when(since, DateTime.now())}',
      detail: stale
          ? 'El sitio cambió desde este borrador.'
          : 'Cambios que no se alcanzaron a guardar.',
      busy: _busy,
      actions: [
        if (!stale)
          _DraftRecoveryAction(
            label: 'Restaurar',
            primary: true,
            onPressed: _restore,
          ),
        _DraftRecoveryAction(label: 'Descartar', onPressed: _discard),
      ],
    );
  }

  /// When it was left: the hour on the same day, the day before that.
  static String _when(DateTime since, DateTime now) {
    final sameDay = since.year == now.year &&
        since.month == now.month &&
        since.day == now.day;
    if (sameDay) {
      return '${since.hour}:${since.minute.toString().padLeft(2, '0')}';
    }
    const months = [
      'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
      'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
    ];
    return '${since.day} ${months[since.month - 1]}';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.provider.removeListener(_handleProviderChanged);
    _bindingGeneration++;
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(() async {
        try {
          await controller.flushNow();
        } on Object {
          // [onError] already retained and reported the failure while this
          // host was mounted. Disposal must still release the listener.
        } finally {
          await controller.dispose();
        }
      }());
    }
    super.dispose();
  }
}

/// The draft left behind, in one line: what it is and what to do with it
/// (owner, 2026-12-10: the old notice was «más invasiva que la chucha»).
class _DraftRecoveryNotice extends StatelessWidget {
  const _DraftRecoveryNotice({
    super.key,
    required this.label,
    required this.detail,
    required this.actions,
    required this.busy,
    this.severe = false,
  });

  final String label;

  /// The rest of it, for the pointer and a screen reader.
  final String detail;
  final List<Widget> actions;
  final bool busy;
  final bool severe;

  @override
  Widget build(BuildContext context) {
    final theme = WebsiteEditorInspectorTheme.resolveFrom(context);
    final scheme = theme.colorScheme;
    final roles = theme.extension<VinabikeThemeRoles>()!;
    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: Theme(
        data: theme,
        child: Semantics(
          container: true,
          liveRegion: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: scheme.outline),
              boxShadow: [
                BoxShadow(
                  color: roles.shadow,
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color:
                            severe ? roles.danger.accent : roles.warning.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Tooltip(
                        message: detail,
                        child: Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontSize: 13,
                            letterSpacing: 0,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (busy)
                      const SizedBox.square(
                        dimension: 32,
                        child: Center(
                          child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else
                      ...actions,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DraftRecoveryAction extends StatelessWidget {
  const _DraftRecoveryAction({
    required this.label,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A pointer needs 32; a finger, 48.
    final height =
        MediaQuery.sizeOf(context).width < ResponsiveBreakpoints.desktopMin
            ? 48.0
            : 32.0;
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: Size(0, height),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: primary ? scheme.primary : scheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontSize: 13,
          letterSpacing: 0,
          fontWeight: FontWeight.w700,
        ),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

String? _sessionKeyFor(WebsiteEditModeProvider provider) {
  if (!provider.isInEditorContext) return null;
  final authority = provider.editorEntryLease;
  if (authority == null || !authority.granted) return null;
  final document = provider.document;
  if (document.ownerTenantId != authority.storefrontTenantId ||
      document.ownerLeaseFingerprint != authority.fingerprint) {
    return null;
  }
  return '${authority.fingerprint}|${authority.authorityEpoch}|'
      '${document.sessionRevision}|${document.pageId ?? ''}|'
      '${document.pageSlug ?? ''}';
}
