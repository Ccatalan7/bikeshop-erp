import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/utils/row_search.dart';
import '../../../shared/services/image_service.dart';
import '../models/website_editor_capability.dart';
import '../providers/website_edit_mode_provider.dart';
import '../services/website_background_removal_service.dart';
import '../services/website_media_service.dart';
import '../services/website_service.dart';
import 'website_background_removal_dialog.dart';
import 'website_catalog_search.dart';
import 'website_editor_host_theme.dart';
import 'website_editor_look.dart';
import '../../../shared/utils/error_words.dart';

/// Opaque, typed authority captured before an asynchronous Website field
/// yields control.
///
/// The concrete authority remains owned by its canonical provider. This
/// interface deliberately carries no generation or mutable state of its own;
/// it only lets a field hand the provider-issued arm to the binding that is
/// live when the asynchronous surface returns.
abstract interface class WebsiteAsyncFieldArm {}

/// Opaque owner of one focused/continuous edit (typing, IME composition).
abstract interface class WebsiteContinuousFieldArm {}

typedef WebsiteAsyncFieldOperation = WebsiteInlineMutationResult Function();
typedef WebsiteAsyncFieldArmCapture = WebsiteAsyncFieldArm? Function();
typedef WebsiteAsyncFieldArmCommit = WebsiteInlineMutationResult Function(
  WebsiteAsyncFieldArm arm,
  WebsiteAsyncFieldOperation operation,
);
typedef WebsiteAsyncRemoteAuthority = WebsiteEditorRemoteWriteAuthority?
    Function(
  WebsiteAsyncFieldArm arm,
  String operation,
  bool Function() isLiveBinding,
);
typedef WebsiteContinuousFieldBegin = WebsiteContinuousFieldArm? Function(
  Object? baselineValue,
);
typedef WebsiteContinuousFieldUpdate = WebsiteInlineMutationResult Function(
  WebsiteContinuousFieldArm arm,
  Object? nextValue,
  WebsiteAsyncFieldOperation operation,
);
typedef WebsiteContinuousFieldClose = WebsiteInlineMutationResult Function(
  WebsiteContinuousFieldArm arm,
);

/// Exact semantic identity of a field inside one page block.
///
/// [scopeKey] names the canonical field/node (for example
/// `root.backgroundImage` or `slides[id=hero].action`). It prevents a State
/// retained with the same Flutter key from handing A's result to a different
/// live field B inside the same unchanged block.
@immutable
class WebsiteAsyncFieldTarget {
  const WebsiteAsyncFieldTarget.block({
    required this.blockId,
    required this.scopeKey,
  });

  final String blockId;
  final String scopeKey;

  @override
  bool operator ==(Object other) =>
      other is WebsiteAsyncFieldTarget &&
      other.blockId == blockId &&
      other.scopeKey == scopeKey;

  @override
  int get hashCode => Object.hash(blockId, scopeKey);
}

/// Stateless arm -> live-commit transport shared by asynchronous Website
/// fields.
///
/// A widget captures from the binding rendered before its `await`, but commits
/// through `widget.asyncBinding` after it. Consequently callback A is never
/// invoked after replacement, and callback B only runs after accepting A's
/// canonical provider token. Other canonical owners (sitewide settings, for
/// example) can supply the same typed interface around their own provider
/// token without adding a second field-local FSM.
@immutable
class WebsiteAsyncFieldBinding {
  const WebsiteAsyncFieldBinding({
    required this.identity,
    required this.capture,
    required this.commit,
    this.ownerRevision,
    this.beginContinuous,
    this.updateContinuous,
    this.finishContinuous,
    this.cancelContinuous,
    this.remoteAuthority,
  });

  /// Canonical page-block binding backed by [WebsiteEditorAsyncIntent].
  factory WebsiteAsyncFieldBinding.pageBlock({
    required WebsiteEditModeProvider provider,
    required WebsiteAsyncFieldTarget target,
  }) {
    WebsiteAsyncFieldArm? capture() {
      final intent = provider.captureAsyncIntent(blockId: target.blockId);
      if (intent == null) return null;
      return _WebsitePageBlockFieldArm(
        provider: provider,
        target: target,
        intent: intent,
      );
    }

    WebsiteInlineMutationResult commit(
      WebsiteAsyncFieldArm arm,
      WebsiteAsyncFieldOperation operation,
    ) {
      if (arm is! _WebsitePageBlockFieldArm) {
        return WebsiteInlineMutationResult.rejected;
      }
      if (!identical(provider, arm.provider) || target != arm.target) {
        // Consume the canonical one-shot token without running either the old
        // or the new field callback. A later A -> B -> A rebuild cannot reuse
        // this already-returned asynchronous result.
        arm.provider.commitAsyncIntent(
          arm.intent,
          () => WebsiteInlineMutationResult.rejected,
        );
        return WebsiteInlineMutationResult.rejected;
      }
      return provider.commitAsyncIntent(arm.intent, operation);
    }

    WebsiteContinuousFieldArm? beginContinuous(Object? baselineValue) {
      final edit = provider.beginContinuousFieldEdit(
        blockId: target.blockId,
        scopeKey: target.scopeKey,
        baselineValue: baselineValue,
      );
      if (edit == null) return null;
      return _WebsitePageBlockContinuousArm(
        provider: provider,
        target: target,
        edit: edit,
      );
    }

    WebsiteInlineMutationResult updateContinuous(
      WebsiteContinuousFieldArm arm,
      Object? nextValue,
      WebsiteAsyncFieldOperation operation,
    ) {
      if (arm is! _WebsitePageBlockContinuousArm) {
        return WebsiteInlineMutationResult.rejected;
      }
      if (!identical(provider, arm.provider) || target != arm.target) {
        arm.provider.cancelContinuousFieldEdit(
          arm.edit,
          arm.target.scopeKey,
        );
        return WebsiteInlineMutationResult.rejected;
      }
      return provider.commitContinuousFieldEdit(
        arm.edit,
        target.scopeKey,
        nextValue,
        operation,
      );
    }

    WebsiteInlineMutationResult finishContinuous(
      WebsiteContinuousFieldArm arm,
    ) {
      if (arm is! _WebsitePageBlockContinuousArm) {
        return WebsiteInlineMutationResult.rejected;
      }
      if (!identical(provider, arm.provider) || target != arm.target) {
        arm.provider.finishContinuousFieldEdit(
          arm.edit,
          arm.target.scopeKey,
        );
        return WebsiteInlineMutationResult.rejected;
      }
      return provider.finishContinuousFieldEdit(arm.edit, target.scopeKey);
    }

    WebsiteInlineMutationResult cancelContinuous(
      WebsiteContinuousFieldArm arm,
    ) {
      if (arm is! _WebsitePageBlockContinuousArm) {
        return WebsiteInlineMutationResult.rejected;
      }
      if (!identical(provider, arm.provider) || target != arm.target) {
        arm.provider.cancelContinuousFieldEdit(
          arm.edit,
          arm.target.scopeKey,
        );
        return WebsiteInlineMutationResult.rejected;
      }
      return provider.cancelContinuousFieldEdit(arm.edit, target.scopeKey);
    }

    WebsiteEditorRemoteWriteAuthority? remoteAuthority(
      WebsiteAsyncFieldArm arm,
      String operation,
      bool Function() isLiveBinding,
    ) {
      if (arm is! _WebsitePageBlockFieldArm) return null;
      if (!identical(provider, arm.provider) || target != arm.target) {
        arm.provider.commitAsyncIntent(
          arm.intent,
          () => WebsiteInlineMutationResult.rejected,
        );
        return null;
      }

      final tenantId = provider.sessionOwnerTenantId?.trim() ?? '';
      final fingerprint = provider.sessionOwnerLeaseFingerprint;
      if (tenantId.isEmpty || fingerprint == null) {
        provider.commitAsyncIntent(
          arm.intent,
          () => WebsiteInlineMutationResult.rejected,
        );
        return null;
      }
      final pageId = provider.currentPageId;
      final pageSlug = provider.currentPageSlug;
      final sessionRevision = provider.documentSessionRevision;
      final documentEpoch = provider.pageDocumentEpoch;
      final entryGeneration = provider.editorEntryLeaseGeneration;
      final entryIdentityRevision = provider.editorEntryLeaseIdentityRevision;

      bool isCurrent() {
        return isLiveBinding() &&
            provider.currentPageId == pageId &&
            provider.currentPageSlug == pageSlug &&
            provider.documentSessionRevision == sessionRevision &&
            provider.pageDocumentEpoch == documentEpoch &&
            provider.editorEntryLeaseGeneration == entryGeneration &&
            provider.editorEntryLeaseIdentityRevision ==
                entryIdentityRevision &&
            provider.sessionOwnerTenantId == tenantId &&
            provider.sessionOwnerLeaseFingerprint == fingerprint;
      }

      return WebsiteEditorRemoteWriteAuthority(
        tenantId: tenantId,
        operation: operation,
        isCurrent: isCurrent,
        claimOwner: () =>
            provider.commitAsyncIntent(
              arm.intent,
              () => WebsiteInlineMutationResult.unchanged,
            ) !=
            WebsiteInlineMutationResult.rejected,
      );
    }

    return WebsiteAsyncFieldBinding(
      identity: _WebsitePageBlockFieldIdentity(provider, target),
      ownerRevision: (
        provider,
        target,
        provider.currentPageId,
        provider.currentPageSlug,
        provider.documentSessionRevision,
        provider.pageDocumentEpoch,
        provider.editorEntryLeaseGeneration,
        provider.editorEntryLeaseIdentityRevision,
        provider.sessionOwnerTenantId,
        provider.sessionOwnerLeaseFingerprint,
      ),
      capture: capture,
      commit: commit,
      beginContinuous: beginContinuous,
      updateContinuous: updateContinuous,
      finishContinuous: finishContinuous,
      cancelContinuous: cancelContinuous,
      remoteAuthority: remoteAuthority,
    );
  }

  /// Stable semantic owner of the field rendered by this binding.
  ///
  /// Transactional controls use it to cancel a draft when Flutter retains the
  /// same State while its provider or exact target changes. It is deliberately
  /// separate from the one-shot arm: identity detects replacement during a
  /// synchronous gesture; the canonical provider token admits the later
  /// asynchronous commit.
  final Object identity;
  final Object? ownerRevision;
  Object get readOwnerIdentity => ownerRevision ?? identity;
  final WebsiteAsyncFieldArmCapture capture;
  final WebsiteAsyncFieldArmCommit commit;
  final WebsiteContinuousFieldBegin? beginContinuous;
  final WebsiteContinuousFieldUpdate? updateContinuous;
  final WebsiteContinuousFieldClose? finishContinuous;
  final WebsiteContinuousFieldClose? cancelContinuous;
  final WebsiteAsyncRemoteAuthority? remoteAuthority;
}

WebsiteMediaRemoteAuthorityResolver? websiteRemoteAuthorityResolver({
  required WebsiteAsyncFieldBinding? openingBinding,
  required WebsiteAsyncFieldArm? remoteArm,
  required WebsiteAsyncFieldBinding? Function() liveBinding,
  required bool Function() isMounted,
  required String operation,
}) {
  if (openingBinding == null || remoteArm == null) return null;
  final openingIdentity = openingBinding.identity;
  return () {
    if (!isMounted()) return null;
    final live = liveBinding();
    return live?.remoteAuthority?.call(
      remoteArm,
      operation,
      () => isMounted() && liveBinding()?.identity == openingIdentity,
    );
  };
}

final class _WebsitePageBlockFieldIdentity {
  const _WebsitePageBlockFieldIdentity(this.provider, this.target);

  final WebsiteEditModeProvider provider;
  final WebsiteAsyncFieldTarget target;

  @override
  bool operator ==(Object other) =>
      other is _WebsitePageBlockFieldIdentity &&
      identical(provider, other.provider) &&
      target == other.target;

  @override
  int get hashCode => Object.hash(identityHashCode(provider), target);
}

final class _WebsitePageBlockFieldArm implements WebsiteAsyncFieldArm {
  const _WebsitePageBlockFieldArm({
    required this.provider,
    required this.target,
    required this.intent,
  });

  final WebsiteEditModeProvider provider;
  final WebsiteAsyncFieldTarget target;
  final WebsiteEditorAsyncIntent intent;
}

final class _WebsitePageBlockContinuousArm
    implements WebsiteContinuousFieldArm {
  const _WebsitePageBlockContinuousArm({
    required this.provider,
    required this.target,
    required this.edit,
  });

  final WebsiteEditModeProvider provider;
  final WebsiteAsyncFieldTarget target;
  final WebsiteContinuousFieldEdit edit;
}

enum WebsiteMediaPickerTab { library, products, upload, url }

typedef WebsiteMediaRemoteAuthorityResolver = WebsiteEditorRemoteWriteAuthority?
    Function();

/// Opens the canonical Website Builder image picker.
Future<WebsiteMediaAsset?> showWebsiteMediaPicker({
  required BuildContext context,
  String? currentUrl,
  WebsiteMediaService? mediaService,
  bool allowProductLink = false,
  WebsiteMediaRemoteAuthorityResolver? remoteWriteAuthority,
}) {
  final editing = Provider.of<WebsiteEditModeProvider?>(
        context,
        listen: false,
      )?.isInEditorContext ??
      false;
  return showDialog<WebsiteMediaAsset>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final dialog = WebsiteMediaPickerDialog(
        currentUrl: currentUrl,
        mediaService: mediaService,
        allowProductLink: allowProductLink,
        remoteWriteAuthority: remoteWriteAuthority,
      );
      // Asked for in the site's editor (its panel or the page itself), it is
      // one more of its tools.
      return editing
          ? Theme(
              data: WebsiteEditorInspectorTheme.resolveFrom(dialogContext),
              child: dialog,
            )
          : dialog;
    },
  );
}

class WebsiteMediaPickerDialog extends StatefulWidget {
  const WebsiteMediaPickerDialog({
    super.key,
    this.currentUrl,
    this.mediaService,
    this.allowProductLink = false,
    this.remoteWriteAuthority,
  });

  final String? currentUrl;
  final WebsiteMediaService? mediaService;
  final bool allowProductLink;
  final WebsiteMediaRemoteAuthorityResolver? remoteWriteAuthority;

  @override
  State<WebsiteMediaPickerDialog> createState() =>
      _WebsiteMediaPickerDialogState();
}

class _WebsiteMediaPickerDialogState extends State<WebsiteMediaPickerDialog> {
  late final WebsiteMediaService _service;
  late Future<List<WebsiteMediaAsset>> _assetsFuture;

  /// Asked for with its tab, which is mostly not looked at.
  WebsiteCatalogSearch<WebsiteProductMediaItem>? _products;
  final _searchController = TextEditingController();
  final _productSearchController = TextEditingController();
  final _urlController = TextEditingController();
  WebsiteMediaPickerTab _tab = WebsiteMediaPickerTab.library;
  WebsiteMediaAsset? _selected;
  WebsiteProductMediaItem? _selectedProduct;
  bool _uploading = false;
  bool _optimizing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = widget.mediaService ?? WebsiteMediaService();
    _urlController.text = widget.currentUrl ?? '';
    _reloadLibrary();
  }

  @override
  void dispose() {
    _products?.dispose();
    _searchController.dispose();
    _productSearchController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  void _reloadLibrary() {
    _assetsFuture = _service.listAssets();
  }

  void _openProducts() {
    if (_products != null) return;
    _products = WebsiteCatalogSearch<WebsiteProductMediaItem>(
      (query, offset) => _service.searchProductMedia(
        query: query,
        offset: offset,
      ),
    )
      ..addListener(() {
        if (mounted) setState(() {});
      })
      ..read();
  }

  Future<void> _upload() async {
    if (_uploading) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final picked = await ImageService.pickImage();
      if (picked == null) return;
      final authority = widget.remoteWriteAuthority?.call();
      if (widget.remoteWriteAuthority != null && authority == null) {
        throw const WebsiteEditorWriteSupersededException(
          'La sesión del editor cambió antes de subir la imagen.',
        );
      }
      final writeGuard = authority?.claimForWrite();
      final asset = await _service.uploadImage(
        bytes: picked.bytes,
        fileName: picked.name,
        tenantId: authority?.tenantId,
        writeGuard: writeGuard,
      );
      authority?.ensureCurrent();
      if (!mounted) return;
      setState(() {
        _selected = asset;
        _tab = WebsiteMediaPickerTab.library;
        _reloadLibrary();
      });
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// Una imagen antigua de la biblioteca se optimiza antes de usarla, igual
  /// que una subida nueva. Si no se puede preparar (más de 15 MB, bytes que
  /// no son una imagen legible), se avisa en vez de publicar el original.
  /// Mientras optimiza, el diálogo no se cierra, no cambia de pestaña ni
  /// acepta otra elección.
  Future<void> _useLibraryAsset(WebsiteMediaAsset asset) async {
    if (_uploading || _optimizing) return;
    if (!_service.needsWebOptimization(asset)) {
      Navigator.of(context).pop(asset);
      return;
    }
    setState(() {
      _optimizing = true;
      _error = null;
    });
    try {
      final authority = widget.remoteWriteAuthority?.call();
      if (widget.remoteWriteAuthority != null && authority == null) {
        throw const WebsiteEditorWriteSupersededException(
          'La sesión del editor cambió antes de optimizar la imagen.',
        );
      }
      final writeGuard = authority?.claimForWrite();
      final result = await _service.optimizeLibraryAsset(
        asset,
        tenantId: authority?.tenantId,
        writeGuard: writeGuard,
      );
      authority?.ensureCurrent();
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      if (mounted) setState(() => _optimizing = false);
    }
  }

  void _useAdvancedUrl() {
    final value = _urlController.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Ingresa una URL de imagen válida.');
      return;
    }
    Navigator.of(context).pop(
      WebsiteMediaAsset(name: 'Imagen externa', path: value, publicUrl: value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final maxDialogHeight = screen.height * .86;
    final minDialogHeight = maxDialogHeight < 560 ? maxDialogHeight : 560.0;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_optimizing,
      child: Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 920,
            maxHeight: maxDialogHeight,
            minHeight: minDialogHeight,
          ),
          child: Column(
            children: [
              _buildHeader(),
              if (_error != null) _buildError(),
              Expanded(
                child: IgnorePointer(
                  ignoring: _optimizing,
                  child: _buildBody(),
                ),
              ),
              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  /// What it is, where the photos come from and what closes it.
  Widget _buildHeader() {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 18,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Elegir imagen',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _buildTabs(),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cerrar',
            onPressed: _optimizing ? null : () => Navigator.of(context).pop(),
            iconSize: 18,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs() {
    final colors = Theme.of(context).colorScheme;
    Color? chosen(Set<WidgetState> states, Color on, [Color? off]) =>
        states.contains(WidgetState.selected) ? on : off;
    return SegmentedButton<WebsiteMediaPickerTab>(
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 14),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: colors.outlineVariant)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => chosen(
            states,
            colors.surfaceContainerHighest,
            Colors.transparent,
          ),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => chosen(states, colors.onSurface, colors.onSurfaceVariant),
        ),
      ),
      segments: const [
        ButtonSegment(
          value: WebsiteMediaPickerTab.library,
          label: Text('Biblioteca'),
        ),
        ButtonSegment(
          value: WebsiteMediaPickerTab.products,
          label: Text('Productos'),
        ),
        ButtonSegment(
          value: WebsiteMediaPickerTab.upload,
          label: Text('Subir'),
        ),
        ButtonSegment(
          value: WebsiteMediaPickerTab.url,
          label: Text('Enlace'),
        ),
      ],
      selected: {_tab},
      onSelectionChanged: _optimizing
          ? null
          : (value) => setState(() {
                _tab = value.first;
                if (_tab == WebsiteMediaPickerTab.products) _openProducts();
                _selected = null;
                _selectedProduct = null;
                _error = null;
              }),
    );
  }

  Widget _buildError() {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.error.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _error!,
        style: TextStyle(color: colors.error, fontSize: 12.5),
      ),
    );
  }

  /// A field to look for one, as the editor's panel draws its fields.
  Widget _searchField({
    Key? key,
    required TextEditingController controller,
    required String hint,
    required ValueChanged<String> onChanged,
    bool enabled = true,
  }) {
    return TextField(
      key: key,
      controller: controller,
      enabled: enabled,
      style: WebsiteEditorLook.value(context),
      decoration: WebsiteEditorLook.search(context, hint: hint),
      onChanged: onChanged,
    );
  }

  /// A photo to choose: the photo, its name and the mark of the chosen one.
  Widget _tile({
    required String? imageUrl,
    required bool selected,
    Widget? badge,
  }) {
    final colors = Theme.of(context).colorScheme;
    final empty = Icon(
      imageUrl == null
          ? Icons.image_not_supported_outlined
          : Icons.broken_image_outlined,
      size: 22,
      color: colors.onSurfaceVariant.withValues(alpha: .7),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            // A ground where a dark drawing and a white one both show.
            color: Color.lerp(colors.surface, colors.onSurface, .1),
            borderRadius: BorderRadius.circular(10),
          ),
          foregroundDecoration: selected
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: websiteEditorAccent(context),
                    width: 2.5,
                  ),
                )
              : null,
          child: imageUrl == null
              ? empty
              : Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => empty,
                ),
        ),
        if (selected)
          Positioned(
            top: 8,
            right: 8,
            child: CircleAvatar(
              radius: 10,
              backgroundColor: websiteEditorAccent(context),
              child: Icon(
                Icons.check_rounded,
                size: 14,
                color: colors.onPrimary,
              ),
            ),
          ),
        if (badge != null) Positioned(left: 8, bottom: 8, child: badge),
      ],
    );
  }

  Widget _buildBody() {
    switch (_tab) {
      case WebsiteMediaPickerTab.library:
        return _buildLibrary();
      case WebsiteMediaPickerTab.products:
        return _buildProducts();
      case WebsiteMediaPickerTab.upload:
        return _buildUpload();
      case WebsiteMediaPickerTab.url:
        return _buildUrl();
    }
  }

  Widget _buildLibrary() {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          _searchField(
            controller: _searchController,
            hint: 'Buscar en la biblioteca',
            enabled: !_optimizing,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: FutureBuilder<List<WebsiteMediaAsset>>(
              future: _assetsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final query = RowSearch(_searchController.text);
                final assets = [
                  for (final asset
                      in snapshot.data ?? const <WebsiteMediaAsset>[])
                    if (query.matches([asset.name])) asset,
                ];
                if (assets.isEmpty) {
                  return _EmptyPicker(
                    icon: Icons.photo_library_outlined,
                    title: 'Sin resultados',
                    action: TextButton(
                      onPressed: () =>
                          setState(() => _tab = WebsiteMediaPickerTab.upload),
                      child: const Text('Subir una'),
                    ),
                  );
                }
                return GridView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 170,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 12,
                    childAspectRatio: .86,
                  ),
                  itemCount: assets.length,
                  itemBuilder: (context, index) {
                    final asset = assets[index];
                    final selected = _selected?.publicUrl == asset.publicUrl;
                    return Semantics(
                      button: true,
                      selected: selected,
                      label: 'Seleccionar ${asset.name}',
                      child: InkWell(
                        key: ValueKey('website_media_${asset.path}'),
                        onTap: () => setState(() => _selected = asset),
                        onDoubleTap: () => _useLibraryAsset(asset),
                        borderRadius: BorderRadius.circular(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _tile(
                                imageUrl: asset.thumbnailUrl,
                                selected: selected,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              asset.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: selected
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _selectProduct(WebsiteProductMediaItem product) {
    if (product.imageUrls.isEmpty) return;
    setState(() {
      _selectedProduct = product;
      _selected = product.assetFor(product.imageUrls.first);
    });
  }

  void _selectProductImage(
    WebsiteProductMediaItem product,
    String imageUrl,
  ) {
    setState(() {
      _selectedProduct = product;
      _selected = product.assetFor(imageUrl);
    });
  }

  Widget _buildProducts() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _searchField(
            key: const ValueKey('website_product_media_search'),
            controller: _productSearchController,
            hint: 'Nombre, SKU, marca o categoría',
            onChanged: (text) => _products?.write(text),
          ),
          const SizedBox(height: 12),
          if (_selectedProduct != null &&
              _selectedProduct!.imageUrls.length > 1)
            _buildSelectedProductImages(_selectedProduct!),
          Expanded(
            child: _buildProductResults(),
          ),
        ],
      ),
    );
  }

  Widget _buildProductResults() {
    final products = _products;
    if (products == null || products.found.isEmpty) {
      if (products?.error case final error?) {
        return _EmptyPicker(
          icon: Icons.error_outline_rounded,
          title: 'No se pudieron cargar los productos',
          detail: _cleanError(error),
          action: TextButton(
            onPressed: products!.read,
            child: const Text('Reintentar'),
          ),
        );
      }
      return products == null || products.reading
          ? const Center(child: CircularProgressIndicator())
          : const _EmptyPicker(
              icon: Icons.inventory_2_outlined,
              title: 'Sin resultados',
            );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: products.follow,
      child: GridView.builder(
        key: const ValueKey('website_product_media_grid'),
        padding: const EdgeInsets.only(bottom: 16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 190,
          mainAxisSpacing: 16,
          crossAxisSpacing: 12,
          childAspectRatio: .74,
        ),
        itemCount: products.found.length,
        itemBuilder: (context, index) =>
            _buildProductCard(products.found[index]),
      ),
    );
  }

  Widget _buildSelectedProductImages(WebsiteProductMediaItem product) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Imágenes del producto',
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 72,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: product.imageUrls.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final imageUrl = product.imageUrls[index];
                final selected = _selected?.publicUrl == imageUrl;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: 'Imagen ${index + 1} de ${product.name}',
                  child: InkWell(
                    key: ValueKey(
                      'website_product_media_${product.id}_image_$index',
                    ),
                    onTap: () => _selectProductImage(product, imageUrl),
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 72,
                      child: _tile(imageUrl: imageUrl, selected: selected),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductCard(WebsiteProductMediaItem product) {
    final colors = Theme.of(context).colorScheme;
    final hasImage = product.imageUrls.isNotEmpty;
    final selected = _selectedProduct?.id == product.id;
    final stock = product.availableStockQuantity;
    return Semantics(
      button: hasImage,
      enabled: hasImage,
      selected: selected,
      label: hasImage
          ? 'Seleccionar imagen de ${product.name}'
          : '${product.name}, sin imagen',
      child: InkWell(
        key: ValueKey('website_product_media_${product.id}'),
        onTap: hasImage ? () => _selectProduct(product) : null,
        borderRadius: BorderRadius.circular(10),
        child: Opacity(
          opacity: hasImage ? 1 : .55,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _tile(
                  imageUrl: hasImage ? product.imageUrls.first : null,
                  selected: selected,
                  badge: product.imageUrls.length < 2
                      ? null
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.inverseSurface.withValues(alpha: .82),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${product.imageUrls.length} imágenes',
                            style: TextStyle(
                              color: colors.onInverseSurface,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (!hasImage) 'Sin imagen',
                  if (product.sku.isNotEmpty) product.sku,
                  stock > 0 ? 'Stock $stock' : 'Sin stock',
                  if (!product.isPublished) 'No publicado',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUpload() {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Material(
        color: colors.onSurface.withValues(alpha: .04),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('website_media_upload'),
          onTap: _uploading ? null : _upload,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_uploading)
                  const SizedBox.square(
                    dimension: 28,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                else
                  Icon(
                    Icons.upload_rounded,
                    size: 28,
                    color: colors.onSurfaceVariant,
                  ),
                const SizedBox(height: 12),
                Text(
                  _uploading ? 'Subiendo…' : 'Elegir del equipo',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'JPG, PNG o WebP',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUrl() {
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: TextField(
          controller: _urlController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Enlace de la imagen',
            hintText: 'https://…',
          ),
          onSubmitted: (_) => _useAdvancedUrl(),
        ),
      ),
    );
  }

  void _finishProductSelection({required bool linkProduct}) {
    final product = _selectedProduct;
    final imageUrl = _selected?.publicUrl;
    if (product == null || imageUrl == null || imageUrl.isEmpty) return;
    Navigator.of(context).pop(
      product.assetFor(imageUrl, linkProduct: linkProduct),
    );
  }

  Widget _buildFooter() {
    final canApply = !_optimizing &&
        (_tab == WebsiteMediaPickerTab.url || _selected != null);
    final actions = <Widget>[
      TextButton(
        onPressed: _optimizing ? null : () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      if (_tab == WebsiteMediaPickerTab.products &&
          widget.allowProductLink) ...[
        OutlinedButton(
          key: const ValueKey('website_product_media_use_only'),
          onPressed: !canApply
              ? null
              : () => _finishProductSelection(linkProduct: false),
          child: const Text('Usar sólo imagen'),
        ),
        FilledButton.icon(
          key: const ValueKey('website_product_media_link'),
          onPressed: !canApply
              ? null
              : () => _finishProductSelection(linkProduct: true),
          icon: const Icon(Icons.link_rounded, size: 17),
          label: const Text('Vincular producto'),
        ),
      ] else
        FilledButton(
          onPressed: !canApply
              ? null
              : _tab == WebsiteMediaPickerTab.url
                  ? _useAdvancedUrl
                  : _tab == WebsiteMediaPickerTab.products
                      ? () => _finishProductSelection(linkProduct: false)
                      : () => _useLibraryAsset(_selected!),
          child: Text(_optimizing ? 'Optimizando…' : 'Usar imagen'),
        ),
    ];

    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final actionBar = Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: actions,
          );
          final selectedLabel = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_selected != null && _selectedIsWebReady) ...[
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  _selected == null
                      ? ''
                      : _service.needsWebOptimization(_selected!)
                          ? '${_selected!.name} · Se optimiza al usarla'
                          : _selectedIsWebReady
                              ? '${_selected!.name} · Optimizada para web'
                              : _selected!.name,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style:
                      TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
              ),
            ],
          );

          if (constraints.maxWidth < 760) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selected != null) ...[
                  selectedLabel,
                  const SizedBox(height: 8),
                ],
                Align(alignment: Alignment.centerRight, child: actionBar),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: selectedLabel),
              const SizedBox(width: 12),
              actionBar,
            ],
          );
        },
      ),
    );
  }

  bool get _selectedIsWebReady =>
      _selected!.isWebOptimized && !_service.needsWebOptimization(_selected!);

  static String _cleanError(Object error) =>
      error is FormatException ? error.message : errorSentence(error);
}

class WebsiteImagePickerField extends StatefulWidget {
  const WebsiteImagePickerField({
    super.key,
    required this.onChanged,
    this.currentUrl,
    this.enableBackgroundRemoval = true,
    this.asyncBinding,
  });

  final String? currentUrl;
  final ValueChanged<String> onChanged;
  final bool enableBackgroundRemoval;
  final WebsiteAsyncFieldBinding? asyncBinding;

  @override
  State<WebsiteImagePickerField> createState() =>
      _WebsiteImagePickerFieldState();
}

class _WebsiteImagePickerFieldState extends State<WebsiteImagePickerField> {
  bool _removingBackground = false;

  Future<void> _openPicker() async {
    final currentUrl = widget.currentUrl;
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
      operation: 'subir una imagen del sitio web',
    );
    final selection = await showWebsiteMediaPicker(
      context: context,
      currentUrl: currentUrl,
      remoteWriteAuthority: remoteAuthority,
    );
    if (!mounted) return;
    if (widget.currentUrl != currentUrl) {
      if (arm != null) {
        widget.asyncBinding?.commit(
          arm,
          () => WebsiteInlineMutationResult.rejected,
        );
      }
      return;
    }
    if (selection == null) {
      if (arm != null) {
        widget.asyncBinding?.commit(
          arm,
          () => WebsiteInlineMutationResult.unchanged,
        );
      }
      return;
    }
    if (arm != null) {
      final liveBinding = widget.asyncBinding;
      if (liveBinding == null) return;
      liveBinding.commit(arm, () {
        if (selection.publicUrl == currentUrl) {
          return WebsiteInlineMutationResult.unchanged;
        }
        widget.onChanged(selection.publicUrl);
        return WebsiteInlineMutationResult.committed;
      });
      return;
    }
    if (!identical(widget.onChanged, openingCallback)) return;
    widget.onChanged(selection.publicUrl);
  }

  Future<void> _removeBackground() async {
    final url = widget.currentUrl?.trim() ?? '';
    if (url.isEmpty || _removingBackground) return;
    final openingCallback = widget.onChanged;
    final enableBackgroundRemoval = widget.enableBackgroundRemoval;
    final openingBinding = widget.asyncBinding;
    final arm = openingBinding?.capture();
    final remoteArm = openingBinding?.capture();
    if (openingBinding != null && (arm == null || remoteArm == null)) return;
    final remoteAuthority = websiteRemoteAuthorityResolver(
      openingBinding: openingBinding,
      remoteArm: remoteArm,
      liveBinding: () => widget.asyncBinding,
      isMounted: () => mounted,
      operation: 'quitar el fondo de una imagen del sitio web',
    );
    setState(() => _removingBackground = true);
    try {
      final selection = await showWebsiteBackgroundRemovalDialog(
        context: context,
        imageUrl: url,
        remoteWriteAuthority: remoteAuthority,
      );
      if (!mounted) return;
      if (selection == null) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.unchanged,
          );
        }
        return;
      }
      String resultUrl;
      if (selection.imageUrl != null) {
        resultUrl = selection.imageUrl!;
      } else {
        final authority = remoteAuthority?.call();
        if (remoteAuthority != null && authority == null) {
          throw const WebsiteEditorWriteSupersededException(
            'La sesión del editor cambió antes de guardar la imagen.',
          );
        }
        final writeGuard = authority?.claimForWrite();
        resultUrl =
            await WebsiteBackgroundRemovalService().uploadTransparentPng(
          selection.pngBytes!,
          prefix: 'block-no-bg',
          originalUrl: url,
          tenantId: authority?.tenantId,
          writeGuard: writeGuard,
        );
        authority?.ensureCurrent();
      }
      if (!mounted) return;
      if (widget.currentUrl?.trim() != url ||
          widget.enableBackgroundRemoval != enableBackgroundRemoval) {
        if (arm != null) {
          widget.asyncBinding?.commit(
            arm,
            () => WebsiteInlineMutationResult.rejected,
          );
        }
        return;
      }
      var accepted = false;
      if (arm != null) {
        final liveBinding = widget.asyncBinding;
        accepted = liveBinding != null &&
            liveBinding.commit(arm, () {
              if (resultUrl == url) {
                return WebsiteInlineMutationResult.unchanged;
              }
              widget.onChanged(resultUrl);
              return WebsiteInlineMutationResult.committed;
            }).accepted;
      } else if (identical(widget.onChanged, openingCallback)) {
        widget.onChanged(resultUrl);
        accepted = true;
      }
      if (accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Imagen sin fondo optimizada y guardada.'),
          ),
        );
      }
    } catch (error) {
      var accepted = mounted && identical(widget.onChanged, openingCallback);
      if (mounted && arm != null) {
        final liveBinding = widget.asyncBinding;
        accepted = liveBinding != null &&
            liveBinding
                .commit(
                  arm,
                  () => WebsiteInlineMutationResult.unchanged,
                )
                .accepted;
      }
      if (accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(errorSentence(error)), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _removingBackground = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = widget.currentUrl?.trim().isNotEmpty == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: const ValueKey('website_image_picker_field'),
          onTap: _openPicker,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 140,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: .06),
              borderRadius: BorderRadius.circular(8),
            ),
            child: hasImage
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        widget.currentUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: double.infinity,
                          color: Colors.black.withValues(alpha: .62),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: const Text(
                            'Cambiar imagen',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_photo_alternate_outlined,
                          color: websiteEditorAccent(context), size: 30),
                      const SizedBox(height: 8),
                      Text('Biblioteca, productos o subir',
                          style: TextStyle(
                              color: websiteEditorAccent(context),
                              fontSize: 12)),
                    ],
                  ),
          ),
        ),
        if (hasImage) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: _openPicker,
                icon: const Icon(Icons.swap_horiz, size: 16),
                label: const Text('Reemplazar'),
              ),
              if (widget.enableBackgroundRemoval)
                TextButton.icon(
                  onPressed: _removingBackground ? null : _removeBackground,
                  icon: Icon(
                    _removingBackground
                        ? Icons.hourglass_top
                        : Icons.auto_fix_high,
                    size: 16,
                  ),
                  label: const Text('Quitar fondo'),
                ),
              TextButton.icon(
                onPressed: () => widget.onChanged(''),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Quitar'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Nothing to show: what is missing and what can be done about it.
class _EmptyPicker extends StatelessWidget {
  const _EmptyPicker({
    required this.icon,
    required this.title,
    this.detail,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28, color: colors.onSurfaceVariant),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (detail case final detail?) ...[
              const SizedBox(height: 4),
              Text(
                detail,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ],
            if (action case final action?) ...[
              const SizedBox(height: 8),
              action,
            ],
          ],
        ),
      ),
    );
  }
}
