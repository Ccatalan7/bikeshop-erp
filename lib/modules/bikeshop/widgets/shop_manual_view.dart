import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_search_field.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../messaging/services/spoken_draft.dart';
import '../models/shop_manual.dart';
import '../services/shop_manual_controller.dart';
import 'shop_manual_editor.dart';

/// El manual del taller, para leerlo y para quien llega (lienzo
/// 5P3nShCQ9x4yBUCJeQ5afb, página 8): los temas a un lado, cada regla entera
/// con su porqué y de dónde sale, y a la derecha sólo el «Así es» de las que
/// nadie ha confirmado. Tocar una la abre para corregirla.
class ShopManualView extends StatefulWidget {
  const ShopManualView({
    super.key,
    required this.controller,
    required this.search,
    this.showsTitle = true,
  });

  final ShopManualController controller;
  final TextEditingController search;
  final bool showsTitle;

  static const String title = 'Manual del taller';
  static const String searchHint = 'Buscar en el manual';

  /// Con los temas a un lado.
  static const double wide = 860;

  /// Con el botón a un lado del texto y no debajo.
  static const double beside = 600;

  @override
  State<ShopManualView> createState() => _ShopManualViewState();
}

class _ShopManualViewState extends State<ShopManualView>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();

  ShopManualController get _manual => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _manual.addListener(_changed);
    widget.search.addListener(_typed);
    unawaited(_manual.load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _manual.removeListener(_changed);
    widget.search.removeListener(_typed);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_manual.load());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _typed() => _manual.search(widget.search.text);

  void _show({
    ShopManualShelf shelf = ShopManualShelf.all,
    ShopManualArea? area,
  }) {
    _manual.show(shelf: shelf, area: area);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _confirm(ShopManualEntry entry) async {
    if (await _manual.confirm(entry) != null) _toast('No se guardó');
  }

  Future<void> _open({
    ShopManualEntry? entry,
    ShopManualQuestion? question,
  }) async {
    final gone = await showShopManualEditor(
      context,
      controller: _manual,
      entry: entry,
      question: question,
      area: _manual.area,
    );
    // Una respuesta a medias se dice en su fila.
    if (question != null && mounted) setState(() {});
    if (gone != ShopManualEditorResult.removed) return;
    if (entry != null) {
      _toast('Fuera del manual', undo: () => _manual.restore(entry));
    } else if (question != null) {
      _toast('Descartada', undo: () => _manual.reopen(question));
    }
  }

  void _toast(String message, {Future<Object?> Function()? undo}) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(message),
        duration: const Duration(seconds: 8),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () => unawaited(() async {
                  if (await undo() != null) _toast('No se pudo deshacer');
                }()),
              ),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final whole = _manual.whole;
    if (whole == null && _manual.shown == null) {
      return Center(
        child: _manual.error == null
            ? const BrandedLoading()
            : _Nothing(
                icon: Icons.cloud_off_outlined,
                text: 'No cargó',
                onRetry: () => unawaited(_manual.load()),
              ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= ShopManualView.wide;
        final hairline = VinabikeThemeRoles.of(context).hairline;
        final list = _list(
          context,
          wide: wide,
          beside: constraints.maxWidth >= ShopManualView.beside,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(
              manual: whole,
              search: widget.search,
              showsTitle: widget.showsTitle,
              onAdd: () => unawaited(_open()),
            ),
            if (!wide) _chips(context),
            Divider(height: 1, thickness: 1, color: hairline),
            if (_manual.isStale)
              _Stale(
                text: _manual.isSearching
                    ? 'No se pudo buscar'
                    : 'No se pudo actualizar',
                onRetry: () => unawaited(_manual.load()),
              ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _shelves(context),
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: hairline,
                            ),
                            Expanded(child: list),
                          ],
                        )
                      : list,
                  // Buscando, lo de antes sigue a la vista.
                  if (_manual.isLoading)
                    const Align(
                      alignment: Alignment.topCenter,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// Lo que se puede mirar: todo, lo que espera y cada tema con su cuenta.
  List<_Shelf> _shelfList() {
    final whole = _manual.whole;
    final shown = _manual.shown;
    final searching = _manual.isSearching;
    final pending = shown?.pendingCount ?? 0;
    final questions = whole?.questions.length ?? 0;
    final all = _manual.shelf == ShopManualShelf.all;
    return [
      _Shelf(
        label: 'Todo',
        count: shown?.entries.length ?? 0,
        selected: all && _manual.area == null,
        onTap: _show,
      ),
      if (pending > 0 || _manual.shelf == ShopManualShelf.pending)
        _Shelf(
          label: 'Por confirmar',
          count: pending,
          selected: _manual.shelf == ShopManualShelf.pending,
          onTap: () => _show(shelf: ShopManualShelf.pending),
        ),
      if (!searching && questions > 0 ||
          _manual.shelf == ShopManualShelf.questions)
        _Shelf(
          label: 'Preguntas',
          count: questions,
          selected: _manual.shelf == ShopManualShelf.questions,
          onTap: () => _show(shelf: ShopManualShelf.questions),
        ),
      for (final area in ShopManualArea.values)
        if (_manual.countOf(area) case final count
            when count > 0 || _manual.area == area)
          _Shelf(
            label: area.label,
            count: count,
            selected: all && _manual.area == area,
            isArea: true,
            onTap: () => _show(area: area),
          ),
    ];
  }

  Widget _shelves(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shelves = _shelfList();
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: SizedBox(
        width: 232,
        child: ListView(
          key: const ValueKey('shop-manual-shelves'),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
          children: [
            for (final (index, shelf) in shelves.indexed) ...[
              if (shelf.isArea && index > 0 && !shelves[index - 1].isArea)
                const SizedBox(height: 12),
              _ShelfRow(shelf: shelf),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chips(BuildContext context) => SizedBox(
        height: 64,
        child: ListView(
          key: const ValueKey('shop-manual-shelves'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          children: [
            for (final shelf in _shelfList())
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _ShelfChip(shelf: shelf),
              ),
          ],
        ),
      );

  Widget _list(
    BuildContext context, {
    required bool wide,
    required bool beside,
  }) {
    final touch = ResponsiveViewport.usesCompactShell(context);
    final entries = _manual.entries;
    final questions = _manual.questions;
    final searching = _manual.isSearching;
    if (entries.isEmpty && questions.isEmpty) {
      return _Nothing(
        icon: searching ? Icons.search_off : Icons.done_all,
        text: searching
            ? 'Nada sobre «${_manual.query.trim()}»'
            : 'Nada por confirmar',
      );
    }
    // La búsqueda va en el orden en que responde; lo demás, por tema.
    final rows = <_Line>[
      if (searching)
        for (final entry in entries) _Line.entry(entry)
      else
        for (final area in ShopManualArea.values) ...[
          if (entries.any((entry) => entry.area == area) ||
              questions.any((question) => question.area == area))
            _Line.title(area),
          for (final entry in entries)
            if (entry.area == area) _Line.entry(entry),
          for (final question in questions)
            if (question.area == area) _Line.question(question),
        ],
    ];
    return RefreshIndicator(
      onRefresh: _manual.load,
      child: ListView.builder(
        key: const ValueKey('shop-manual-list'),
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(wide ? 26 : 6, 8, wide ? 26 : 6, 40),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final line = rows[index];
          if (line.area case final area?) {
            return _AreaTitle(area: area, first: index == 0);
          }
          final ruled = index + 1 < rows.length && rows[index + 1].area == null;
          if (line.question case final question?) {
            return _QuestionRow(
              key: ValueKey('shop-manual-question-${question.id}'),
              question: question,
              beside: beside,
              touch: touch,
              ruled: ruled,
              busy: _manual.isBusy(question.id),
              onOpen: () => unawaited(_open(question: question)),
            );
          }
          final entry = line.entry!;
          return _EntryRow(
            key: ValueKey('shop-manual-entry-${entry.id}'),
            entry: entry,
            beside: beside,
            touch: touch,
            ruled: ruled,
            showsArea: searching,
            busy: _manual.isBusy(entry.id),
            onOpen: () => unawaited(_open(entry: entry)),
            onConfirm: () => unawaited(_confirm(entry)),
          );
        },
      ),
    );
  }
}

/// `141 reglas · 26 por confirmar · 10 preguntas`.
String shopManualCounts(ShopManual manual) {
  String count(int n, String one, String many) =>
      n == 1 ? '1 $one' : '$n $many';
  return [
    count(manual.entries.length, 'regla', 'reglas'),
    if (manual.pendingCount > 0) '${manual.pendingCount} por confirmar',
    if (manual.questions.isNotEmpty)
      count(manual.questions.length, 'pregunta', 'preguntas'),
  ].join(' · ');
}

class _Shelf {
  const _Shelf({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.isArea = false,
  });

  final String label;
  final int count;
  final bool selected;
  final bool isArea;
  final VoidCallback onTap;
}

class _Line {
  const _Line.title(ShopManualArea this.area)
      : entry = null,
        question = null;
  const _Line.entry(ShopManualEntry this.entry)
      : area = null,
        question = null;
  const _Line.question(ShopManualQuestion this.question)
      : area = null,
        entry = null;

  final ShopManualArea? area;
  final ShopManualEntry? entry;
  final ShopManualQuestion? question;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.manual,
    required this.search,
    required this.showsTitle,
    required this.onAdd,
  });

  final ShopManual? manual;
  final TextEditingController search;
  final bool showsTitle;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = ResponsiveViewport.usesCompactShell(context);
    final counts = manual;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            ShopManualView.title,
            style: TextStyle(
              fontSize: 24,
              height: 1.2,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (counts != null) ...[
          const SizedBox(height: 2),
          Text(
            shopManualCounts(counts),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              letterSpacing: 0,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
    final field = VbSearchField(
      fieldKey: const ValueKey('shop-manual-search'),
      controller: search,
      hint: ShopManualView.searchHint,
      onClear: search.clear,
      semanticLabel: ShopManualView.searchHint,
      height: touch ? VbSearchField.touchHeight : 40,
    );
    final add = VbButton(
      key: const ValueKey('shop-manual-add'),
      label: 'Agregar',
      onPressed: onAdd,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth >= ShopManualView.wide ? 40.0 : 20.0;
        // Con el título al lado, si caben.
        if (showsTitle && constraints.maxWidth >= 700) {
          return Padding(
            padding: EdgeInsets.fromLTRB(side, 16, side, 14),
            child: Row(
              children: [
                title,
                const SizedBox(width: 20),
                // Lo que sobra del título, hasta 320.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: field,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                add,
              ],
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(side, showsTitle ? 16 : 12, side, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showsTitle) ...[title, const SizedBox(height: 12)],
              Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 10),
                  add,
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ShelfRow extends StatelessWidget {
  const _ShelfRow({required this.shelf});

  final _Shelf shelf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final ink = shelf.selected ? roles.onSelectionContainer : scheme.onSurface;
    return Semantics(
      button: true,
      selected: shelf.selected,
      label: '${shelf.label}, ${shelf.count}',
      excludeSemantics: true,
      onTap: shelf.onTap,
      child: Material(
        color: shelf.selected ? roles.selectionContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: shelf.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    shelf.label,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.3,
                      fontWeight:
                          shelf.selected ? FontWeight.w700 : FontWeight.w500,
                      color: ink,
                    ),
                  ),
                ),
                Text(
                  '${shelf.count}',
                  style: TextStyle(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w600,
                    color: shelf.selected ? ink : scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShelfChip extends StatelessWidget {
  const _ShelfChip({required this.shelf});

  final _Shelf shelf;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = shelf.selected;
    final ink = selected ? scheme.onInverseSurface : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: '${shelf.label}, ${shelf.count}',
      excludeSemantics: true,
      onTap: shelf.onTap,
      child: Material(
        color: selected ? scheme.inverseSurface : AIRowButton.fillOf(scheme),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: shelf.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Center(
              child: Text.rich(
                TextSpan(
                  text: shelf.label,
                  children: [
                    TextSpan(
                      text: '  ${shelf.count}',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        color: selected
                            ? ink.withValues(alpha: 0.78)
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AreaTitle extends StatelessWidget {
  const _AreaTitle({required this.area, required this.first});

  final ShopManualArea area;
  final bool first;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(14, first ? 12 : 30, 14, 4),
        child: Semantics(
          header: true,
          child: Text(
            area.label,
            style: TextStyle(
              fontSize: 18.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      );
}

/// Una fila que se lee entera y, tocándola, se abre. A la derecha, un solo
/// botón; en el teléfono va debajo del texto.
class _Row extends StatelessWidget {
  const _Row({
    required this.beside,
    required this.ruled,
    required this.onOpen,
    required this.semanticLabel,
    required this.children,
    this.button,
  });

  final bool beside;
  final bool ruled;
  final VoidCallback onOpen;
  final String semanticLabel;
  final List<Widget> children;
  final Widget? button;

  /// El ancho cómodo para leer: unas 90 letras.
  static const double _reading = 760;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...children,
        if (!beside && button != null)
          Padding(padding: const EdgeInsets.only(top: 10), child: button),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Semantics(
            button: true,
            label: semanticLabel,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 15,
                ),
                child: beside
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            fit: FlexFit.tight,
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: _reading,
                                ),
                                child: text,
                              ),
                            ),
                          ),
                          const SizedBox(width: 24),
                          // La columna está siempre: los botones quedan en
                          // línea y el texto no cambia de ancho.
                          SizedBox(
                            width: AIRowButton.columnWidth,
                            child: button,
                          ),
                        ],
                      )
                    : text,
              ),
            ),
          ),
        ),
        if (ruled)
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: roles.hairline,
          ),
      ],
    );
  }
}

TextStyle _heading(BuildContext context) => TextStyle(
      fontSize: 16,
      height: 1.3,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
      color: Theme.of(context).colorScheme.onSurface,
    );

TextStyle _small(BuildContext context) => TextStyle(
      fontSize: 13,
      height: 1.4,
      letterSpacing: 0,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.beside,
    required this.touch,
    required this.ruled,
    required this.showsArea,
    required this.busy,
    required this.onOpen,
    required this.onConfirm,
  });

  final ShopManualEntry entry;
  final bool beside;
  final bool touch;
  final bool ruled;
  final bool showsArea;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = _small(context);
    return _Row(
      beside: beside,
      ruled: ruled,
      onOpen: onOpen,
      semanticLabel: 'Corregir',
      button: entry.pending
          ? AIRowButton(
              key: ValueKey('shop-manual-confirm-${entry.id}'),
              label: 'Así es',
              busy: busy,
              touch: touch,
              width: AIRowButton.columnWidth,
              semanticLabel: 'Así es: ${entry.title}',
              onPressed: onConfirm,
            )
          : null,
      children: [
        Text(entry.title, style: _heading(context)),
        const SizedBox(height: 4),
        Text(
          entry.body,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.5,
            letterSpacing: 0,
            color: scheme.onSurface,
          ),
        ),
        if (entry.why case final why?) ...[
          const SizedBox(height: 5),
          Text(
            why,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              letterSpacing: 0,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (entry.live)
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 6),
                child: Icon(Icons.autorenew, size: 14, color: small.color),
              ),
            Flexible(
              child: Text(
                [
                  if (showsArea) entry.area.label,
                  shopManualSource(entry),
                ].join(' · '),
                style: small,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _QuestionRow extends StatelessWidget {
  const _QuestionRow({
    super.key,
    required this.question,
    required this.beside,
    required this.touch,
    required this.ruled,
    required this.busy,
    required this.onOpen,
  });

  final ShopManualQuestion question;
  final bool beside;
  final bool touch;
  final bool ruled;
  final bool busy;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final small = _small(context);
    return _Row(
      beside: beside,
      ruled: ruled,
      onOpen: onOpen,
      semanticLabel: 'Contestar',
      button: AIRowButton(
        key: ValueKey('shop-manual-answer-${question.id}'),
        label: 'Contestar',
        busy: busy,
        touch: touch,
        width: AIRowButton.columnWidth,
        semanticLabel: 'Contestar: ${question.question}',
        onPressed: onOpen,
      ),
      children: [
        Text(question.question, style: _heading(context)),
        if (question.context case final context?) ...[
          const SizedBox(height: 4),
          Text(context, style: small.copyWith(fontSize: 14)),
        ],
        const SizedBox(height: 7),
        // Se empezó, aquí o en «Hoy», y falta guardarla.
        Text(
          SpokenDraft.isUnfinished(shopManualDraftKey(question.id))
              ? 'Sin guardar'
              : 'Sin contestar',
          style: small,
        ),
      ],
    );
  }
}

class _Stale extends StatelessWidget {
  const _Stale({required this.text, required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final warning = VinabikeThemeRoles.of(context).warning;
    return ColoredBox(
      color: warning.container,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 8, 2),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 13.5, color: warning.onContainer),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: warning.onContainer),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing({required this.icon, required this.text, this.onRetry});

  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 30, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: scheme.onSurface),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              VbButton(
                label: 'Reintentar',
                variant: VbButtonVariant.secondary,
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
