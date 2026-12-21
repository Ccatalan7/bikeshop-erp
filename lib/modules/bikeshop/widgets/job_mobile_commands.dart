import 'package:flutter/material.dart';

/// El buscador de esta lista sustituye su propia fila. Las acciones
/// globales del shell permanecen accesibles mientras se escribe.
class JobMobileCommands extends StatelessWidget {
  const JobMobileCommands({
    super.key,
    required this.scope,
    required this.view,
    required this.filters,
    required this.searching,
    required this.controller,
    required this.selectScope,
    required this.selectView,
    required this.openFilters,
    required this.newJob,
    required this.setSearching,
    required this.onChanged,
    required this.onClear,
  });
  final String scope, view;
  final int filters;
  final bool searching;
  final TextEditingController controller;
  final VoidCallback selectScope, selectView, openFilters, newJob, onClear;
  final ValueChanged<bool> setSearching;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label =
        theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);
    Widget divider() => Container(
        width: 1,
        height: 25,
        color: colors.outlineVariant.withValues(alpha: .5));
    Widget entry(
            String key, String semantics, VoidCallback onTap, Widget child) =>
        Semantics(
            button: true,
            label: semantics,
            excludeSemantics: true,
            onTap: onTap,
            child: Tooltip(
                message: semantics,
                excludeFromSemantics: true,
                child: InkWell(
                    key: ValueKey('workshop-mobile-$key'),
                    onTap: onTap,
                    child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(minWidth: 48, minHeight: 52),
                        child: Center(child: child)))));
    Widget picker(String key, String hint, String value, VoidCallback tap) =>
        entry(
            key,
            '$hint: $value',
            tap,
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child:
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(
                      child: Text(value,
                          style: label,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                          textAlign: TextAlign.center)),
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 16, color: colors.onSurfaceVariant),
                ])));
    Widget search() => Row(children: [
          Expanded(
              child: TextField(
                  key: const ValueKey('workshop-mobile-search-field'),
                  controller: controller,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: onChanged,
                  decoration: InputDecoration(
                      hintText: 'Buscar trabajos…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 12),
                      suffixIcon: controller.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Borrar búsqueda',
                              constraints: const BoxConstraints(
                                  minHeight: 48, minWidth: 48),
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: onClear)))),
          divider(),
          SizedBox(
              width: 48,
              child: entry(
                  'search-close',
                  'Cerrar búsqueda',
                  () => setSearching(false),
                  const Icon(Icons.keyboard_arrow_up_rounded))),
        ]);
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: colors.outlineVariant)),
      child: LayoutBuilder(builder: (context, box) {
        if (searching) return search();
        final wide = box.maxWidth >= 440;
        final text = MediaQuery.textScalerOf(context).scale(12);
        final newWidth = text > 14 ? 90.0 : 78.0;
        final filterLabel = filters == 0 ? 'Filtros' : 'Filtros · $filters';
        return Row(children: [
          Expanded(
              flex: view == 'Lista' ? 11 : 9,
              child: picker('scope', 'Ámbito', scope, selectScope)),
          divider(),
          Expanded(
              flex: view == 'Lista' ? 8 : 11,
              child: picker('view', 'Vista', view, selectView)),
          divider(),
          SizedBox(
              width: wide ? 104 : 48,
              child: entry(
                  'filters',
                  filterLabel,
                  openFilters,
                  wide
                      ? Text(filterLabel, style: label)
                      : Badge(
                          isLabelVisible: filters > 0,
                          label: Text('$filters'),
                          child: Icon(Icons.tune_rounded,
                              color: filters > 0
                                  ? colors.primary
                                  : colors.onSurface)))),
          divider(),
          SizedBox(
              width: 48,
              child: entry(
                  'search',
                  'Buscar trabajos',
                  () => setSearching(true),
                  Badge(
                      isLabelVisible: controller.text.isNotEmpty,
                      child: const Icon(Icons.search_rounded)))),
          SizedBox(
              width: newWidth,
              child: Ink(
                  color: colors.primary,
                  child: entry(
                      'new-job',
                      'Nuevo trabajo',
                      newJob,
                      Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_rounded,
                                color: colors.onPrimary, size: 18),
                            Flexible(
                                child: Text('Nuevo',
                                    style: label?.copyWith(
                                        color: colors.onPrimary),
                                    maxLines: 1)),
                          ])))),
        ]);
      }),
    );
  }
}
