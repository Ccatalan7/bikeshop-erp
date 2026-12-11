part of '../public_store_layout.dart';

class _PreviewNavAction {
  final String id;
  final String label;
  final IconData icon;

  const _PreviewNavAction({
    required this.id,
    required this.label,
    required this.icon,
  });
}

enum _PageNavKind {
  core,
  published,
  draft,
  legal,
  system,
  category,
}

/// A page the editor can go to.
class _PageNavTarget extends WebsiteEditorSearchItem {
  const _PageNavTarget({
    required String key,
    required super.name,
    required super.icon,
    required this.href,
    required this.kind,
    super.detail,
    super.state,
  }) : super(id: key);

  final String href;
  final _PageNavKind kind;

  _PageNavTarget leadingTo(String href) => _PageNavTarget(
        key: id,
        name: name,
        icon: icon,
        href: href,
        kind: kind,
        detail: detail,
        state: state,
      );
}

/// The product page: one design for every product, changed on one of them.
const _productPageKey = 'ficha';

/// «Ir a página»: the site's pages, and what is touched opens. Over them,
/// the address of the one in hand.
class _PageNavigatorDialog extends StatelessWidget {
  const _PageNavigatorDialog({
    required this.currentKey,
    required this.targets,
    required this.onNewPage,
    required this.onCopyLink,
    required this.onOpenNewTab,
  });

  final String currentKey;
  final List<_PageNavTarget> targets;
  final VoidCallback onNewPage;
  final Future<void> Function() onCopyLink;
  final Future<void> Function() onOpenNewTab;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    IconButton tool(IconData icon, String name, VoidCallback onPressed) =>
        IconButton(
          icon: Icon(icon, size: 18),
          tooltip: name,
          color: colors.onSurfaceVariant,
          onPressed: onPressed,
        );
    return WebsiteEditorDialog(
      title: 'Ir a página',
      height: 620,
      tools: [
        tool(Icons.add_rounded, 'Nueva página', onNewPage),
        tool(
          Icons.link_rounded,
          'Copiar la dirección de esta página',
          () => unawaited(onCopyLink()),
        ),
        tool(
          Icons.open_in_new_rounded,
          'Abrir esta página en el navegador',
          () => unawaited(onOpenNewTab()),
        ),
      ],
      child: WebsiteEditorSearchList<_PageNavTarget>(
        hint: 'Buscar página',
        items: targets,
        isCurrent: (page) => page.id == currentKey,
        onChoose: (page) => Navigator.of(context).pop(page),
      ),
    );
  }
}
