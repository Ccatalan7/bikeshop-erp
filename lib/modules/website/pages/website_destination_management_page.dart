import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../models/website_destination.dart';
import '../services/website_destination_audit_service.dart';
import '../widgets/website_admin_ui.dart';
import '../widgets/website_editor_look.dart';

/// «Enlaces»: everything the site's buttons and menus lead to, what leads
/// nowhere first, and where each one is put in order.
class WebsiteDestinationManagementPage extends StatefulWidget {
  const WebsiteDestinationManagementPage({
    super.key,
    this.embedded = false,
    this.onOpenPages,
    this.onOpenNavigation,
    this.onOpenCatalogProducts,
    this.onOpenCatalogCategories,
    this.loadAudit,
  });

  final bool embedded;
  final VoidCallback? onOpenPages;
  final VoidCallback? onOpenNavigation;
  final VoidCallback? onOpenCatalogProducts;
  final VoidCallback? onOpenCatalogCategories;
  final Future<WebsiteDestinationAudit> Function()? loadAudit;

  @override
  State<WebsiteDestinationManagementPage> createState() =>
      _WebsiteDestinationManagementPageState();
}

class _WebsiteDestinationManagementPageState
    extends State<WebsiteDestinationManagementPage> {
  late Future<WebsiteDestinationAudit> _audit = _read();
  String _query = '';

  /// Only the ones with something wrong; chosen on its own while there are.
  bool? _onlyWrong;

  Future<WebsiteDestinationAudit> _read() =>
      widget.loadAudit?.call() ?? WebsiteDestinationAuditService().load();

  @override
  Widget build(BuildContext context) => WebsiteAdminShell(
        embedded: widget.embedded,
        title: 'Enlaces',
        column: WebsiteAdminBody.column,
        actions: [
          IconButton(
            tooltip: 'Revisar de nuevo',
            onPressed: () => setState(() => _audit = _read()),
            icon: const Icon(Icons.refresh_rounded, size: 19),
          ),
        ],
        child: FutureBuilder<WebsiteDestinationAudit>(
          future: _audit,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: BrandedLoading());
            }
            if (snapshot.hasError) {
              debugPrint('No se revisaron los enlaces: ${snapshot.error}');
              return Center(
                child: OutlinedButton(
                  onPressed: () => setState(() => _audit = _read()),
                  child: const Text('Reintentar'),
                ),
              );
            }
            return _list(
              context,
              snapshot.data ?? const WebsiteDestinationAudit(items: []),
            );
          },
        ),
      );

  Widget _list(BuildContext context, WebsiteDestinationAudit audit) {
    final wrong = audit.items.where((item) => item.needsAttention).length;
    final onlyWrong = (_onlyWrong ?? wrong > 0) && wrong > 0;
    final words = _query.trim().toLowerCase();
    final items = [
      for (final item in audit.items)
        if (!onlyWrong || item.needsAttention)
          if ('${item.title} ${item.href} ${item.message} '
                  '${_placesOf(item)}'
              .toLowerCase()
              .contains(words))
            item,
    ];
    return WebsiteAdminBody(
      maxWidth: WebsiteAdminBody.column,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 300,
                child: TextField(
                  key: const ValueKey<String>('website-links-search'),
                  style: WebsiteEditorLook.value(context),
                  decoration:
                      WebsiteEditorLook.search(context, hint: 'Buscar enlace'),
                  onChanged: (text) => setState(() => _query = text),
                ),
              ),
              if (wrong > 0) ...[
                WebsiteEditorChip(
                  label: wrong == 1 ? '1 por revisar' : '$wrong por revisar',
                  selected: onlyWrong,
                  onTap: () => setState(() => _onlyWrong = true),
                ),
                WebsiteEditorChip(
                  label: 'Todos ${audit.items.length}',
                  selected: !onlyWrong,
                  onTap: () => setState(() => _onlyWrong = false),
                ),
              ] else if (audit.items.isNotEmpty)
                _allRight(context, audit.items.length),
            ],
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  audit.items.isEmpty ? 'Sin enlaces' : 'Sin resultados',
                  style: WebsiteEditorLook.label(context),
                ),
              ),
            )
          else
            for (final item in items) _row(context, item),
        ],
      ),
    );
  }

  Widget _allRight(BuildContext context, int count) {
    final accent = VinabikeThemeRoles.maybeOf(context)?.success.accent ??
        Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_circle_outline_rounded, size: 17, color: accent),
        const SizedBox(width: 7),
        Text(
          '$count en orden',
          style: WebsiteEditorLook.value(context)
              .copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, WebsiteDestinationAuditItem item) {
    final colors = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    final tone = switch (item.health) {
      WebsiteDestinationHealth.ready => colors.onSurfaceVariant,
      WebsiteDestinationHealth.warning =>
        roles?.warning.accent ?? colors.tertiary,
      WebsiteDestinationHealth.broken => colors.error,
    };
    final open = item.needsAttention ? _ownerOf(item) : null;
    return WebsiteEditorRow(
      key: ValueKey<String>('website-link-${item.href}'),
      title: item.title,
      detail: item.needsAttention ? item.message : null,
      detailStyle: TextStyle(color: tone, fontWeight: FontWeight.w700),
      aside: _placesOf(item),
      tall: true,
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Icon(
          switch (item.health) {
            WebsiteDestinationHealth.broken => Icons.link_off_rounded,
            WebsiteDestinationHealth.warning => Icons.error_outline_rounded,
            WebsiteDestinationHealth.ready => switch (item.kind) {
                WebsiteDestinationKind.external => Icons.open_in_new_rounded,
                WebsiteDestinationKind.category ||
                WebsiteDestinationKind.custom =>
                  Icons.category_outlined,
                WebsiteDestinationKind.product => Icons.sell_outlined,
                _ => Icons.article_outlined,
              },
          },
          size: 17,
          color: tone,
        ),
      ),
      onTap: open?.$2,
      mark: open == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(open.$1, style: WebsiteEditorLook.label(context)),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 17,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
    );
  }

  /// Where it is: the pages that hold it and the menus.
  static String _placesOf(WebsiteDestinationAuditItem item) => [
        ...item.navigationLocations,
        ...item.pageNames,
      ].join(' · ');

  /// Where what is wrong is put in order: what is gone, where it is linked
  /// from; what a customer cannot see, where it is.
  (String, VoidCallback)? _ownerOf(WebsiteDestinationAuditItem item) {
    if (item.health == WebsiteDestinationHealth.broken) {
      return item.appearsInNavigation ? ('Menús', _openNavigation) : null;
    }
    return switch (item.owner) {
      WebsiteDestinationOwner.pages => ('Páginas', _openPages),
      WebsiteDestinationOwner.catalogCategories => (
          'Catálogo',
          _openCatalogCategories
        ),
      WebsiteDestinationOwner.catalogProducts => (
          'Catálogo',
          _openCatalogProducts
        ),
      WebsiteDestinationOwner.navigation ||
      WebsiteDestinationOwner.advanced =>
        item.appearsInNavigation ? ('Menús', _openNavigation) : null,
      WebsiteDestinationOwner.none => null,
    };
  }

  void _openPages() =>
      (widget.onOpenPages ?? () => unawaited(context.push('/website/pages')))();

  void _openNavigation() => (widget.onOpenNavigation ??
      () => unawaited(context.push('/website/navigation')))();

  void _openCatalogProducts() => (widget.onOpenCatalogProducts ??
      () => unawaited(
            context.push('/website/product-visibility?tab=products'),
          ))();

  void _openCatalogCategories() => (widget.onOpenCatalogCategories ??
      () => unawaited(
            context.push('/website/product-visibility?tab=categories'),
          ))();
}
