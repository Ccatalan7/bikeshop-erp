import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/website_block_catalog.dart';
import '../models/website_block_type.dart';
import 'website_editor_contextual_operation_scope.dart';
import 'website_editor_control_density.dart';
import 'website_editor_host_theme.dart';
import 'website_editor_look.dart';

/// What the catalog sheet resolves to. Null means the operator cancelled.
@immutable
class WebsiteBlockCatalogSelection {
  const WebsiteBlockCatalogSelection({
    required this.type,
    required this.atIndex,
    required this.side,
  });

  final WebsiteBlockType type;

  /// The canonical `atIndex` for `onAddBlock(type, atIndex:)`, computed against
  /// the document as it was when the sheet opened.
  ///
  /// Callers that own an anchor block should prefer [side] and re-resolve the
  /// index themselves: `Posición` is editable inside the sheet (t11a), and the
  /// page underneath stays live while it is open, so this number can be stale
  /// by the time it is read.
  final int atIndex;

  /// Which side of the anchor the operator finally chose.
  ///
  /// Returned explicitly instead of being inferred from [atIndex]: the segment
  /// is part of the task and the operator can change it after the sheet opened,
  /// and a caller re-resolving a live index cannot recover the side from a
  /// number computed against a different order.
  final WebsiteBlockInsertSide side;
}

/// Opens the blocks a page can have, at a place of it, and answers the one
/// chosen with the side of the place it goes on.
///
/// Closing it answers null and writes nothing: whoever opened it does the
/// one `onAddBlock`.
Future<WebsiteBlockCatalogSelection?> showWebsiteBlockCatalogSheet({
  required BuildContext context,
  required Iterable<String> presentBlockTypes,
  WebsiteBlockInsertionAnchor? anchor,
  int fallbackIndex = 0,
}) async {
  final lease = WebsiteEditorContextualOperationScope.maybeControllerOf(
    context,
  )?.acquire();
  // It wears the editor's look, whatever it is opened over: the page is the
  // customer's brand.
  final theme = WebsiteEditorInspectorTheme.resolveFrom(context);
  final touch = VbDensity.resolve(context).isTouch;
  Widget catalog(BuildContext context) => Theme(
        data: theme,
        child: WebsiteBlockCatalogSheet(
          presentBlockTypes: presentBlockTypes.toList(growable: false),
          anchor: anchor,
          fallbackIndex: fallbackIndex,
        ),
      );
  try {
    if (!touch) {
      return await showDialog<WebsiteBlockCatalogSelection>(
        context: context,
        // The page stays in sight: it is where the block goes.
        barrierColor: Colors.black26,
        builder: (context) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
              child: catalog(context),
            ),
          ),
        ),
      );
    }
    return await showModalBottomSheet<WebsiteBlockCatalogSelection>(
      context: context,
      // Opened from a marker inside the canvas, which is under the Navigator the
      // contextual dock paints over. Without this the catalog would render
      // *below* the dock — the same failure the inline CTA editor had.
      useRootNavigator: true,
      barrierColor: Colors.transparent,
      backgroundColor: Colors.transparent,
      elevation: 0,
      isScrollControlled: true,
      useSafeArea: false,
      builder: (context) {
        // The keyboard is part of it: the search is the first thing a finger
        // touches, so it is as tall as the keyboard leaves and stays over it.
        final media = MediaQuery.of(context);
        final keyboard = media.viewInsets.bottom;
        final left = media.size.height - keyboard;
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: WebsiteBlockCatalogSheet.maxHeightFor(
                left <= 0 ? media.size.height : left,
              ),
            ),
            child: catalog(context),
          ),
        );
      },
    );
  } finally {
    lease?.release();
  }
}

/// The `+ Agregar aquí` affordance that lives in a gap between blocks.
///
/// Design source: t11 frame **11a** — 48 tall, centred, `accentSoft` band with
/// an `accentBorder` hairline top and bottom, a 22 accent dot with a `+`, and
/// the label that names it. The rule the frame states: *"La entrada nace en la
/// posición: el + vive en el hueco, no en una barra global."*
///
/// It performs no write. It opens the shared catalog and, only if the operator
/// chose something, calls the one canonical `onAddBlock` exactly once.
class WebsiteInsertBlockAffordance extends StatelessWidget {
  const WebsiteInsertBlockAffordance({
    super.key,
    required this.anchor,
    required this.onTap,
  });

  /// Null only on an empty page.
  final WebsiteBlockInsertionAnchor? anchor;

  /// Reports the operator's intent upward. **This widget opens nothing.**
  ///
  /// It used to call the catalog and then `onAddBlock` itself, which made every
  /// marker a separate entry point into the same operation — with nowhere to
  /// put the reentrancy guard or the index re-resolution that operation needs.
  /// One owner does that now; this is the leaf that says "here".
  final VoidCallback onTap;

  /// t11a · `insert_affordance: 48`.
  static const double height = 48;

  @visibleForTesting
  static const Key affordanceKey = Key('website-insert-block-affordance');

  /// Distinguishes the affordances of a page in tests and in semantics.
  static Key keyForIndex(int index) =>
      Key('website-insert-block-affordance-$index');

  String get _semanticLabel {
    final target = anchor;
    if (target == null) return 'Agregar el primer bloque de la página';
    return 'Agregar bloque ${target.initialSide.label.toLowerCase()} '
        '${target.anchorTitle}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.maybeOf(context);
    final accent = roles?.info.accent ?? theme.colorScheme.primary;
    final band = roles?.info.container ?? theme.colorScheme.primaryContainer;
    final border = roles?.info.border ?? theme.colorScheme.outlineVariant;
    final onAccent = roles?.info.onAccent ?? theme.colorScheme.onPrimary;

    return Semantics(
      button: true,
      label: _semanticLabel,
      child: InkWell(
        key: anchor == null
            ? WebsiteInsertBlockAffordance.affordanceKey
            : keyForIndex(anchor!.indexFor(anchor!.initialSide)),
        onTap: onTap,
        child: Container(
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            color: band,
            border: Border(
              top: BorderSide(color: border),
              bottom: BorderSide(color: border),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Icon(Icons.add, size: 14, color: onAccent),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Agregar aquí',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The blocks a page can have, by what they do, with their search and the
/// place they go in.
class WebsiteBlockCatalogSheet extends StatefulWidget {
  const WebsiteBlockCatalogSheet({
    super.key,
    required this.presentBlockTypes,
    this.anchor,
    this.fallbackIndex = 0,
  });

  final List<String> presentBlockTypes;

  /// Null on an empty page: there is no block to be before or after, so the
  /// position control does not exist and [fallbackIndex] is used.
  final WebsiteBlockInsertionAnchor? anchor;
  final int fallbackIndex;

  /// How tall it is at most, over the page on a phone.
  static double maxHeightFor(double available) => available * .7;

  @visibleForTesting
  static const Key sheetKey = Key('website-block-catalog-sheet');

  @visibleForTesting
  static const Key cancelKey = Key('website-block-catalog-cancel');

  @visibleForTesting
  static const Key searchKey = Key('website-block-catalog-search');

  @visibleForTesting
  static const Key positionKey = Key('website-block-catalog-position');

  @visibleForTesting
  static const Key emptyKey = Key('website-block-catalog-empty');

  @visibleForTesting
  static Key rowKeyFor(WebsiteBlockType type) =>
      Key('website-block-catalog-row-${type.name}');

  @override
  State<WebsiteBlockCatalogSheet> createState() =>
      _WebsiteBlockCatalogSheetState();
}

class _WebsiteBlockCatalogSheetState extends State<WebsiteBlockCatalogSheet> {
  late WebsiteBlockInsertSide _side =
      widget.anchor?.initialSide ?? WebsiteBlockInsertSide.after;
  String _query = '';

  int get _atIndex => widget.anchor?.indexFor(_side) ?? widget.fallbackIndex;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final touch = VbDensity.resolve(context).isTouch;
    final anchor = widget.anchor;
    const corner = Radius.circular(14);
    return WebsiteEditorControlDensityScope.resolved(
      context: context,
      child: Material(
        key: WebsiteBlockCatalogSheet.sheetKey,
        color: colors.surface,
        elevation: 12,
        borderRadius: touch
            ? const BorderRadius.vertical(top: corner)
            : const BorderRadius.all(corner),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Agregar sección',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurface,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      key: WebsiteBlockCatalogSheet.cancelKey,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      tooltip: 'Cerrar',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: TextField(
                  key: WebsiteBlockCatalogSheet.searchKey,
                  autofocus: !touch,
                  style: WebsiteEditorLook.value(context),
                  textInputAction: TextInputAction.search,
                  decoration: WebsiteEditorLook.search(context, hint: 'Buscar'),
                  onChanged: (text) => setState(() => _query = text),
                ),
              ),
              if (anchor != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                  child: Row(
                    key: WebsiteBlockCatalogSheet.positionKey,
                    children: [
                      SizedBox(
                        width: 210,
                        child: VbSegmented<WebsiteBlockInsertSide>(
                          groupLabel: 'Dónde va',
                          value: _side,
                          options: [
                            for (final side in WebsiteBlockInsertSide.values)
                              VbSegmentedOption(
                                value: side,
                                label: side.label,
                              ),
                          ],
                          onChanged: (side) => setState(() => _side = side),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          anchor.anchorTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WebsiteEditorLook.value(context),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.outlineVariant),
              Flexible(child: _catalog(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _catalog(BuildContext context) {
    final groups = <String, List<WebsiteBlockCatalogEntry>>{};
    for (final entry in WebsiteBlockCatalog.filtered(
      presentBlockTypes: widget.presentBlockTypes,
      query: _query,
    )) {
      // What the site puts on every page (its footer) is not added to one.
      if (entry.isInsertable) {
        groups.putIfAbsent(entry.category, () => []).add(entry);
      }
    }
    if (groups.isEmpty) {
      return Padding(
        key: WebsiteBlockCatalogSheet.emptyKey,
        padding: const EdgeInsets.all(28),
        child: Text(
          'Sin resultados',
          textAlign: TextAlign.center,
          style: WebsiteEditorLook.label(context),
        ),
      );
    }
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
      children: [
        for (final category in <String>{
          ...WebsiteBlockCatalog.categoryOrder,
          ...groups.keys,
        })
          if (groups[category] case final entries?) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
              child: Text(category, style: WebsiteEditorLook.label(context)),
            ),
            WebsiteEditorTiles(
              children: [
                for (final entry in entries)
                  WebsiteEditorTile(
                    targetKey: WebsiteBlockCatalogSheet.rowKeyFor(entry.type),
                    icon: entry.icon,
                    label: entry.title,
                    onTap: () => Navigator.of(context).pop(
                      WebsiteBlockCatalogSelection(
                        side: _side,
                        type: entry.type,
                        atIndex: _atIndex,
                      ),
                    ),
                  ),
              ],
            ),
          ],
      ],
    );
  }
}
