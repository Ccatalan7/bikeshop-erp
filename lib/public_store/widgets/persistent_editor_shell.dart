import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../modules/website/providers/website_edit_mode_provider.dart';
import '../../modules/website/widgets/deferred_editable_block_renderer.dart';
import '../../modules/website/widgets/website_editor_chrome_geometry.dart';
import '../../modules/website/widgets/website_editor_host_theme.dart';
import '../../modules/website/widgets/deferred_website_editor_panel.dart';
import '../../modules/website/models/website_editor_capability.dart';
import '../../modules/website/services/website_save_coordinator.dart';
import '../../modules/website/services/website_editor_draft_store.dart';
import '../../modules/website/services/website_service.dart';
import '../../shared/services/tenant_service.dart';
import '../../shared/widgets/workspace_shell_scope.dart';
import '../../modules/website/widgets/website_editor_contextual_dock.dart';
import '../../modules/website/widgets/website_editor_contextual_operation_scope.dart';
import '../../modules/website/widgets/website_editor_draft_recovery_host.dart';
import '../../modules/website/widgets/website_editor_command_scope.dart';
import '../../modules/website/widgets/website_editor_dialog.dart';
import '../../modules/website/widgets/website_html_draft_view.dart';
import 'website_insertion_host.dart';
import '../../shared/utils/error_words.dart';

/// A persistent shell that keeps the editor panel mounted across route changes.
///
/// This widget wraps the router content and overlays the editor panel when in
/// edit mode. The key insight is that the editor panel is rendered OUTSIDE
/// the router, so it won't be rebuilt when pages change.
class PersistentEditorShell extends StatefulWidget {
  /// Reopens the restored document through the authority-bound editor RPC,
  /// bound to the FULL owner captured BEFORE the first await: exact lease
  /// (fingerprint + authorityEpoch + tenant), provider generation and
  /// identity revision, document session revision + pageId/pageSlug, and
  /// the service identityEpoch + request identity. The context is
  /// re-validated after resolving the tenant, after the public refresh,
  /// after the RPC and immediately before openEditorDocument; ANY mismatch
  /// throws [WebsiteEditorReadSupersededException] without reopening and
  /// without touching the new session. The editor is never reopened from an
  /// empty public fallback or a stale grant.
  @visibleForTesting
  static Future<void> restoreEditorDocumentAfterBackup({
    required WebsiteEditModeProvider editProvider,
    required WebsiteService websiteService,
    required Future<String?> Function() resolveTenantId,
  }) async {
    final lease = editProvider.editorEntryLease;
    if (lease == null || !lease.granted) {
      throw const WebsiteEditorAuthorityException(
        'La restauración requiere una sesión de editor autorizada.',
      );
    }
    final leaseFingerprint = lease.fingerprint;
    final leaseEpoch = lease.authorityEpoch;
    final leaseTenant = lease.storefrontTenantId;
    final generation = editProvider.editorEntryLeaseGeneration;
    final identityRevision = editProvider.editorEntryLeaseIdentityRevision;
    final capturedDocument = editProvider.document;
    final documentRevision = capturedDocument.sessionRevision;
    final pageId = capturedDocument.pageId;
    final pageSlug = capturedDocument.pageSlug;
    final serviceEpoch = websiteService.identityEpoch;
    final requestIdentity = websiteService.editorCapabilityRequestIdentity;

    void requireStable() {
      final currentLease = editProvider.editorEntryLease;
      final currentDocument = editProvider.document;
      if (currentLease == null ||
          !currentLease.granted ||
          currentLease.fingerprint != leaseFingerprint ||
          currentLease.authorityEpoch != leaseEpoch ||
          generation != editProvider.editorEntryLeaseGeneration ||
          identityRevision != editProvider.editorEntryLeaseIdentityRevision ||
          currentDocument.sessionRevision != documentRevision ||
          currentDocument.pageId != pageId ||
          currentDocument.pageSlug != pageSlug ||
          serviceEpoch != websiteService.identityEpoch ||
          requestIdentity != websiteService.editorCapabilityRequestIdentity) {
        throw const WebsiteEditorReadSupersededException(
          'La restauración pertenece a una sesión anterior.',
        );
      }
    }

    final tenantId = await resolveTenantId();
    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('No se pudo identificar el tenant');
    }
    if (tenantId != leaseTenant) {
      throw const WebsiteEditorReadSupersededException(
        'La restauración pertenece a una sesión anterior.',
      );
    }
    requireStable();

    await websiteService.loadPublicStoreDataUnified(
      tenantId,
      forceRefresh: true,
    );
    requireStable();

    final snapshot = await websiteService.loadEditorPageWithBlocks(
      pageSlug ?? '',
      tenantId: tenantId,
    );
    requireStable();
    if (snapshot == null) {
      throw StateError('La página restaurada no existe en el editor.');
    }
    if (pageId == null) {
      // HOME semantics: only the canonical home row may reopen the home
      // document.
      if (!snapshot.page.isHome) {
        throw StateError(
          'La página restaurada no corresponde al documento Home.',
        );
      }
    } else if (snapshot.page.id != pageId) {
      throw StateError(
        'La página restaurada no coincide con el documento abierto.',
      );
    }

    requireStable();
    editProvider.openEditorDocument(
      snapshot.blocks.toList(growable: false),
      websiteService.settings,
      mode: WebsiteEditorMode.edit,
      pageId: pageId,
      // Canonical slug from the authoritative snapshot (null keeps the
      // HOME identity).
      pageSlug: pageId == null ? null : snapshot.page.slug,
    );
  }

  final Widget child;
  final WebsiteSaveCoordinator? saveCoordinator;
  final Future<String?> Function()? tenantIdResolver;

  @visibleForTesting
  final WebsiteEditorDraftStore? draftStore;

  /// Geometry has one owner. The literal `380` that used to live here — and in
  /// three other files, each deciding independently — had no Design source;
  /// `O-04 VbSideSheet` puts the pane at 420–540 and caps it at 40% of the
  /// width. See [WebsiteEditorChromeGeometry].
  ///
  /// The bar's own height is no longer referenced from here: siblings position
  /// against the runtime band this shell publishes
  /// (`WebsiteEditorChromeScope.topBandHeight`), which is the bar plus the
  /// system inset it actually reserved.
  const PersistentEditorShell({
    super.key,
    required this.child,
    @visibleForTesting this.saveCoordinator,
    @visibleForTesting this.tenantIdResolver,
    @visibleForTesting this.draftStore,
  });

  @override
  State<PersistentEditorShell> createState() => _PersistentEditorShellState();
}

class _PersistentEditorShellState extends State<PersistentEditorShell> {
  bool _isSaving = false;
  WebsiteService? _saveCoordinatorOwner;
  WebsiteSaveCoordinator? _saveCoordinator;
  final WebsiteEditorContextualOperationController _contextualOperations =
      WebsiteEditorContextualOperationController();

  /// Real height of the mounted contextual dock, published through
  /// [WebsiteEditorChromeScope] so the canvas can reserve exactly that band.
  ///
  /// Measured rather than declared: the dock composes an identity row, an
  /// action row and its own `SafeArea`, so no constant can stand for it on
  /// every device. Zero means no dock is mounted.
  double _contextualDockHeight = 0;
  final GlobalKey _contextualDockKey = GlobalKey();

  /// Re-measures after layout and republishes only on a real change.
  ///
  /// The dock lives inside the scope it feeds, so the value lands one frame
  /// later — the same shape the sticky header scaffold already uses for its
  /// own reserved height. The 0.5 threshold stops sub-pixel jitter looping.
  void _scheduleContextualDockMeasurement({required bool isMounted}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      var measured = 0.0;
      if (isMounted) {
        final box =
            _contextualDockKey.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        measured = box.size.height;
      }
      if ((measured - _contextualDockHeight).abs() < 0.5) return;
      setState(() => _contextualDockHeight = measured);
    });
  }

  @override
  void dispose() {
    _contextualOperations.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watch edit mode to show/hide the editor panel
    final editProvider = context.watch<WebsiteEditModeProvider>();
    final isEditMode = editProvider.isEditMode;
    final showEditorPanel = isEditMode && editProvider.isPageEditorWorkspace;
    final workspaceTopInset = WorkspaceShellScope.topInsetOf(context);

    // Preload editor-only deferred code so returning to Home in edit mode
    // doesn't pay the deferred-load cost (which feels like a slowdown).
    if (isEditMode) {
      DeferredEditableBlockRenderer.preload();
    }

    // IMPORTANT: Always use Stack layout to keep widget tree structure stable.
    // Previously, switching from `child` to `Stack(children: [child, panel])`
    // would reparent the child, causing GlobalKey conflicts and framework
    // assertions like "_elements.contains(element) is not true".
    // Use Transform.translate to force a new stacking context on the entire
    // editor shell. This helps isolate the editor UI from the page content's
    // z-index fighting, ensuring the editor (bottom of Stack) always wins.
    return WebsiteEditorContextualOperationScope(
      controller: _contextualOperations,
      child: WebsiteEditorCommandScope(
        isSaving: _isSaving,
        onSave: _handleSave,
        onDiscard: () => unawaited(_handleDiscard()),
        onRestoreComplete: _handleRestoreComplete,
        onAddSection: _handleAddSection,
        // The ERP appearance is captured HERE, above the storefront's own theme,
        // and restored by every operator surface that renders underneath it.
        child: WebsiteEditorHostTheme.capture(
          context: context,
          child: Padding(
            padding: EdgeInsets.only(top: workspaceTopInset),
            // The editor has ONE inset owner, and it is this shell.
            //
            // When the ERP workspace bar sits above the editor it has already
            // covered the status area, and the `Padding` above pushed the whole
            // editor below it. Leaving `MediaQuery.padding.top` intact for the
            // subtree would let the bar's own `SafeArea`, the canvas and the
            // stacked siblings each reserve that inset a second time, stacking a
            // 44 px gap under a bar that is already clear of the status bar.
            //
            // Removing it here means every descendant — including the two bars —
            // reads 0 and the band collapses to the published 48, while a
            // standalone storefront with no workspace chrome keeps the real inset
            // and reserves it exactly once.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: workspaceTopInset > 0,
              child: Transform.translate(
                key: const ValueKey('persistent-editor-workspace-content'),
                offset: Offset.zero,
                // Measured and published UNCONDITIONALLY, in every mode and viewport.
                // A conditional wrapper here is exactly what the editor contract warns
                // about: it can change the internal composition and remount a plain
                // GoRoute even when the content anchor keeps its key. Only the values
                // this scope carries change.
                child: LayoutBuilder(
                  key: const ValueKey('persistent-editor-chrome-measure'),
                  builder: (context, constraints) {
                    final editorWidth = constraints.maxWidth.isFinite
                        ? constraints.maxWidth
                        : MediaQuery.sizeOf(context).width;
                    final paneWidth =
                        WebsiteEditorChromeGeometry.paneWidthFor(editorWidth);
                    // A pane only exists when the editor can afford one. Below the
                    // derived threshold the composition is contextual and the canvas
                    // keeps the whole width: never a compressed side panel.
                    final mountsPane = showEditorPanel && paneWidth != null;
                    final mountsDock = showEditorPanel && paneWidth == null;
                    // The «Secciones» rail comes with the pane, and only where
                    // the canvas still renders the page as desktop beside both.
                    final railWidth = mountsPane
                        ? WebsiteEditorChromeGeometry.sectionsRailWidthFor(
                            editorWidth,
                          )
                        : null;
                    final mountsRail = railWidth != null;
                    _scheduleContextualDockMeasurement(isMounted: mountsDock);
                    // Read once, here, AFTER the removal above. Every sibling in the
                    // Stack below and the storefront's own bar slot position against
                    // this single value.
                    final editorTopBand =
                        WebsiteEditorChromeGeometry.topBandHeightFor(
                      MediaQuery.paddingOf(context).top,
                    );

                    return WebsiteEditorChromeScope(
                      editorWidth: editorWidth,
                      canvasWidth: mountsPane
                          ? editorWidth - paneWidth - (railWidth ?? 0)
                          : editorWidth,
                      contextualDockHeight:
                          mountsDock ? _contextualDockHeight : 0,
                      topBandHeight: editorTopBand,
                      sectionsRailWidth: railWidth ?? 0,
                      child: Stack(
                        children: [
                          // Keep router child full-width so the top command bar uses
                          // all space. The whole editor starts below global workspace
                          // chrome; otherwise the two command systems overlap by
                          // exactly the workspace-bar height.
                          Positioned.fill(
                            child: widget.child,
                          ),
                          // Persistent editor pane. The Stack structure is always
                          // present; only this optional sibling comes and goes.
                          if (mountsPane)
                            Positioned(
                              // The pane starts below the WHOLE band, inset
                              // included. At 48 it began under the status bar on any
                              // device with one.
                              top: editorTopBand,
                              right: 0,
                              bottom: 0,
                              width: paneWidth,
                              // Persistent across page navigations.
                              child: const DeferredWebsiteEditorPanel(),
                            ),
                          if (mountsRail)
                            Positioned(
                              top: editorTopBand,
                              left: 0,
                              bottom: 0,
                              width: railWidth,
                              child: const DeferredWebsiteEditorSectionsRail(),
                            ),
                          // Contextual host. Below the derived pane threshold the
                          // editor has no inspector column, so editing starts at the
                          // selected block: a dock accompanies the selection and
                          // `Editar` opens the `O-05` sheet over a canvas that stays
                          // mounted. Same slot as the anchor it replaces, so the
                          // canvas geometry does not move.
                          if (mountsDock)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              // The measurement key wraps the anchor instead of
                              // replacing it: the dock keeps the identity the
                              // contextual host contract gives it, and the shell
                              // reads the band it actually paints.
                              child: KeyedSubtree(
                                key: _contextualDockKey,
                                child: const WebsiteEditorContextualDock(
                                  key: ValueKey(
                                    'persistent-editor-contextual-anchor',
                                  ),
                                ),
                              ),
                            ),
                          // The «Vista HTML»: over the canvas, which stays
                          // mounted underneath with its state; the pane, the
                          // rail and the dock keep their places. It and the
                          // recovery host below come and go with conditions
                          // of their own, so each keeps its place by key: an
                          // unkeyed slot shifted when the view was switched,
                          // and the recovery host, rebuilt, flushed the
                          // operator's draft and offered it back as one to
                          // «Restaurar» (2026-10-07).
                          if (editProvider.mountsHtmlCanvas &&
                              WebsiteHtmlDraftView.available)
                            Positioned(
                              key: const ValueKey('website-html-draft-slot'),
                              top: editorTopBand,
                              left: mountsRail ? railWidth : 0,
                              right: mountsPane ? paneWidth : 0,
                              bottom: mountsDock ? _contextualDockHeight : 0,
                              child: const WebsiteHtmlDraftView(),
                            ),
                          if (editProvider.isInEditorContext)
                            Positioned(
                              key:
                                  const ValueKey('website-draft-recovery-slot'),
                              // Over the end of the page, where nothing of
                              // it is pressed: its top is the site's header.
                              bottom:
                                  16 + (mountsDock ? _contextualDockHeight : 0),
                              left: mountsRail ? railWidth + 12 : 12,
                              right: mountsPane ? paneWidth + 12 : 12,
                              // Mounted all along, out of sight in «Ver como
                              // cliente», where nothing of the editor is.
                              child: Offstage(
                                offstage: !isEditMode,
                                child: WebsiteEditorDraftRecoveryHost(
                                  provider: editProvider,
                                  store: widget.draftStore,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// «Guardar»: the page stays open to go on with it. The bar says when it
  /// is saving and when all of it is saved; only what it cannot say is told.
  Future<void> _handleSave() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      final editProvider = context.read<WebsiteEditModeProvider>();
      var coordinator = widget.saveCoordinator;
      if (coordinator == null) {
        final websiteService = context.read<WebsiteService>();
        if (!identical(_saveCoordinatorOwner, websiteService)) {
          _saveCoordinatorOwner = websiteService;
          _saveCoordinator = WebsiteSaveCoordinator.forService(websiteService);
        }
        coordinator = _saveCoordinator!;
      }

      final tenantId = await _resolveTenantId();
      if (tenantId == null) {
        _tell('No se pudo identificar la tienda', failed: true);
        return;
      }

      final result = await coordinator.save(
        tenantId: tenantId,
        document: editProvider,
      );
      if (result.appliedToActiveDocument) {
        // What was wrong the last time no longer is.
        if (mounted) ScaffoldMessenger.of(context).removeCurrentSnackBar();
      } else {
        _tell('La sesión del editor cambió mientras se guardaba');
      }
    } on WebsiteEditorWriteSupersededException {
      _tell('La sesión del editor cambió: no se guardó');
    } catch (error) {
      _tell('No se pudo guardar: ${errorWords(error)}', failed: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// «Agregar sección» from the list: the same insertion operation as the
  /// canvas markers, at the end of the page, re-checked against the page when
  /// the catalog closes.
  Future<void> _handleAddSection(BuildContext context) async {
    final provider = context.read<WebsiteEditModeProvider>();
    if (!provider.hasBlockCanvas) return;
    await commitWebsiteInsertion(
      context: context,
      intent: websitePageEndInsertionIntent(provider),
      onAddBlock: provider.addBlock,
    );
  }

  /// «Descartar cambios»: all that is not saved goes, and it does not come
  /// back with «Deshacer», so it is asked. The page stays open.
  Future<void> _handleDiscard() async {
    final editProvider = context.read<WebsiteEditModeProvider>();
    final sure = await confirmInWebsiteEditor(
      context,
      title: '¿Descartar los cambios?',
      detail: 'Vuelve a lo último que se guardó.',
      action: 'Descartar',
      actionKey: const ValueKey('editor-discard-confirm'),
    );
    if (!sure || !mounted) return;
    editProvider.discardPendingChanges();
  }

  Future<void> _handleRestoreComplete() {
    return PersistentEditorShell.restoreEditorDocumentAfterBackup(
      editProvider: context.read<WebsiteEditModeProvider>(),
      websiteService: context.read<WebsiteService>(),
      resolveTenantId: _resolveTenantId,
    );
  }

  Future<String?> _resolveTenantId() async {
    final tenantIdResolver = widget.tenantIdResolver;
    if (tenantIdResolver != null) return tenantIdResolver();
    return TenantService().getTenantId();
  }

  void _tell(String message, {bool failed = false}) {
    if (!mounted) return;
    final colors = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: failed ? TextStyle(color: colors.onError) : null,
        ),
        backgroundColor: failed ? colors.error : null,
      ),
    );
  }
}
