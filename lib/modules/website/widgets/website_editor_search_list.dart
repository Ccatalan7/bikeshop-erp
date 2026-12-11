import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import 'website_editor_host_theme.dart';
import 'website_editor_look.dart';

/// What a [WebsiteEditorSearchList] shows of each of its things.
class WebsiteEditorSearchItem {
  const WebsiteEditorSearchItem({
    required this.id,
    required this.name,
    required this.icon,
    this.detail,
    this.state,
  });

  final String id;
  final String name;
  final IconData icon;
  final String? detail;

  /// Why a customer could not see it yet («Borrador»): those come last.
  final String? state;
}

/// A list of the editor's with its search: what is touched is chosen.
class WebsiteEditorSearchList<T extends WebsiteEditorSearchItem>
    extends StatefulWidget {
  const WebsiteEditorSearchList({
    super.key,
    required this.hint,
    required this.items,
    required this.isCurrent,
    required this.onChoose,
    this.reading = false,
    this.error,
    this.onRetry,
    this.tool,
  });

  final String hint;
  final List<T> items;
  final bool Function(T) isCurrent;
  final ValueChanged<T> onChoose;
  final bool reading;
  final Object? error;
  final VoidCallback? onRetry;

  /// A choice of the whole list's, over it.
  final Widget? tool;

  @override
  State<WebsiteEditorSearchList<T>> createState() =>
      _WebsiteEditorSearchListState<T>();
}

class _WebsiteEditorSearchListState<T extends WebsiteEditorSearchItem>
    extends State<WebsiteEditorSearchList<T>> {
  String _query = '';

  static String _plain(String text) {
    const accented = 'áàäâãéèëêíìïîóòöôõúùüûñç';
    const bare = 'aaaaaeeeeiiiiooooouuuunc';
    final plain = StringBuffer();
    for (final rune in text.toLowerCase().runes) {
      final letter = String.fromCharCode(rune);
      final at = accented.indexOf(letter);
      plain.write(at < 0 ? letter : bare[at]);
    }
    return plain.toString();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final words = _plain(_query).split(RegExp(r'\s+'));
    // The one it leads to now comes first, and last the ones a customer
    // cannot see.
    final found = <T>[
      for (final item in widget.items)
        if (words.every(
          _plain('${item.name} ${item.detail ?? ''}').contains,
        ))
          item,
    ];
    final current = found.where(widget.isCurrent).toList(growable: false);
    final rows = <T>[
      ...current,
      for (final seen in const [true, false])
        for (final item in found)
          if (!current.contains(item) && (item.state == null) == seen) item,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
          child: TextField(
            key: const ValueKey<String>('website-editor-list-search'),
            autofocus: !VbDensity.resolve(context).isTouch,
            style: WebsiteEditorLook.value(context),
            decoration: WebsiteEditorLook.search(context, hint: widget.hint),
            onChanged: (text) => setState(() => _query = text.trim()),
          ),
        ),
        if (widget.tool case final tool?)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Row(children: [tool]),
          ),
        SizedBox(
          height: 2,
          child: widget.reading
              ? const LinearProgressIndicator(
                  minHeight: 2,
                  backgroundColor: Colors.transparent,
                )
              : Align(
                  alignment: Alignment.topCenter,
                  child: Divider(height: 1, color: colors.outlineVariant),
                ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            itemCount: rows.length + 1,
            itemBuilder: (context, index) => index < rows.length
                ? _row(context, rows[index], current.contains(rows[index]))
                : _end(context, rows.isEmpty),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, T item, bool current) {
    final colors = Theme.of(context).colorScheme;
    final about = <String>[
      if (item.state != null) item.state!,
      if ((item.detail ?? '').isNotEmpty) item.detail!,
    ];
    return WebsiteEditorRow(
      key: ValueKey<String>('search-item-${item.id}'),
      title: item.name,
      detail: about.isEmpty ? null : about.join(' · '),
      detailStyle: item.state == null
          ? null
          : TextStyle(
              color: VinabikeThemeRoles.maybeOf(context)?.warning.accent,
            ),
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Icon(item.icon, size: 16, color: colors.onSurfaceVariant),
      ),
      selected: current,
      faded: item.state != null,
      mark: current
          ? Icon(
              Icons.check_rounded,
              size: 17,
              color: websiteEditorAccent(context),
            )
          : null,
      onTap: () => widget.onChoose(item),
    );
  }

  Widget _end(BuildContext context, bool empty) {
    if (widget.error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('No se pudo leer', style: WebsiteEditorLook.label(context)),
            TextButton(
              onPressed: widget.onRetry,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }
    if (!empty || widget.reading) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text('Sin resultados', style: WebsiteEditorLook.label(context)),
      ),
    );
  }
}
