import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/row_search.dart';
import '../models/ai_assistant_reference.dart';
import '../services/ai_assistant_reference_picker.dart';

/// Citar registros en el asistente (dueño, 2026-12-22): la caja donde lo citado
/// es una pieza del texto, la lista que se abre con «#» y la pieza misma.

/// Lo que se manda: el texto con el nombre de cada registro en su lugar, dónde
/// quedó cada uno y cuáles son, sin repetir.
typedef AIAssistantComposedMessage = ({
  String text,
  List<AIAssistantReferenceMention> mentions,
});

/// El texto de la caja con sus citas.
///
/// Cada cita es **un solo carácter** de uso privado que se dibuja como pieza. Así
/// un retroceso la borra entera, el cursor no entra en ella, y deshacer la
/// conserva sin llevar posiciones aparte.
///
/// Ese carácter sólo significa algo en esta caja. Cada una parte de un número al
/// azar, para que el de otra no caiga aquí en otro registro; afuera sale el
/// nombre ([readable]), y al volver a pegarlo es otra vez la pieza ([adopt]).
class AIAssistantReferenceTextController extends TextEditingController {
  static const int _areaStart = 0xE000;
  static const int _areaEnd = 0xF8FE;

  final int _firstMark = _areaStart + math.Random().nextInt(0x1400);
  final List<AIAssistantReference> _known = <AIAssistantReference>[];

  AIAssistantReference? _at(int unit) {
    final index = unit - _firstMark;
    return index >= 0 && index < _known.length ? _known[index] : null;
  }

  /// Los registros citados, en el orden del texto y sin repetir.
  List<AIAssistantReference> get references {
    final found = <AIAssistantReference>[];
    for (final unit in text.codeUnits) {
      final reference = _at(unit);
      if (reference != null && !found.any(reference.sameRecord)) {
        found.add(reference);
      }
    }
    return found;
  }

  /// Un número completo y la frase que sigue: «764 está», «PG-764 quedó». El
  /// número se encuentra solo al mandar, así que ya no se está eligiendo. «700 x
  /// 25» es una medida y se sigue buscando.
  static final RegExp _numberThenPhrase = RegExp(
    r'^(?:[A-Za-z]{2,4}[ -]?)?\d{3,}\s+(?![xX](?:\s|\d|$))\S',
  );

  /// Lo que hay entre un «#» y el cursor, y lo escrito antes de él; null si no
  /// se está citando. El «#» abre una palabra: «C#» o «a#1» no cuentan.
  ({int start, String query, String before})? get openCitation {
    final caret = selection;
    if (!caret.isValid || !caret.isCollapsed) return null;
    final before = text.substring(0, caret.baseOffset);
    final start = before.lastIndexOf('#');
    if (start < 0) return null;
    if (start > 0) {
      final previous = before.codeUnitAt(start - 1);
      final opensWord = _at(previous) != null ||
          RegExp(r'[\s(¿¡"«]').hasMatch(String.fromCharCode(previous));
      if (!opensWord) return null;
    }
    final query = before.substring(start + 1);
    if (query.length > 40 ||
        query.startsWith(' ') ||
        query.contains('\n') ||
        _numberThenPhrase.hasMatch(query) ||
        query.codeUnits.any((unit) => _at(unit) != null)) {
      return null;
    }
    return (
      start: start,
      query: query,
      before: readable(before.substring(math.max(0, start - 40), start)),
    );
  }

  /// [part] con el nombre de cada registro en vez de su carácter.
  String readable(String part) {
    final buffer = StringBuffer();
    for (final unit in part.codeUnits) {
      final reference = _at(unit);
      if (reference == null) {
        buffer.writeCharCode(unit);
      } else {
        buffer.write(reference.label);
      }
    }
    return buffer.toString();
  }

  /// Lo que entra a la caja desde el teclado o el portapapeles: un carácter de
  /// otra caja no dice nada aquí y se bota, y el nombre de un registro ya citado
  /// aquí, pegado, vuelve a ser su pieza.
  TextEditingValue adopt(TextEditingValue before, TextEditingValue after) {
    final text = after.text;
    if (after.isComposingRangeValid || text == before.text) return after;
    final old = before.text;
    var start = 0;
    while (start < old.length &&
        start < text.length &&
        old.codeUnitAt(start) == text.codeUnitAt(start)) {
      start++;
    }
    var end = text.length;
    var oldEnd = old.length;
    while (end > start &&
        oldEnd > start &&
        old.codeUnitAt(oldEnd - 1) == text.codeUnitAt(end - 1)) {
      end--;
      oldEnd--;
    }
    final entered = text.substring(start, end);
    if (entered.isEmpty) return after;
    var clean = String.fromCharCodes(entered.codeUnits.where(
        (unit) => unit < _areaStart || unit > _areaEnd || _at(unit) != null));
    if (clean.length > 4) {
      for (var index = 0; index < _known.length; index++) {
        clean = clean.replaceAll(
          RegExp('${RegExp.escape(_known[index].label)}(?![0-9A-Za-zÁ-ú])'),
          String.fromCharCode(_firstMark + index),
        );
      }
    }
    if (clean == entered) return after;
    return TextEditingValue(
      text: text.replaceRange(start, end, clean),
      selection: TextSelection.collapsed(offset: start + clean.length),
    );
  }

  /// Pone [reference] en el lugar de lo escrito desde el «#». False si ya no
  /// cabe otro registro.
  bool cite(AIAssistantReference reference) {
    final cited = references;
    if (cited.length >= AIAssistantReference.maxPerMessage &&
        !cited.any(reference.sameRecord)) {
      return false;
    }
    // Mil registros después, sin ninguno puesto, los de antes ya no hacen falta.
    if (_known.length > 1000 && cited.isEmpty) _known.clear();
    var index = _known.indexWhere(reference.sameRecord);
    if (index < 0) {
      if (_firstMark + _known.length > _areaEnd) return false;
      index = _known.length;
      _known.add(reference);
    }
    final open = openCitation;
    final end = selection.isValid ? selection.end : text.length;
    var start = open?.start ?? (selection.isValid ? selection.start : end);
    // «el trabajo #» + «Trabajo PG-00764»: la pieza ya dice qué es.
    final noun = reference.label.split(' ').first;
    final typed = text.substring(0, start).trimRight();
    final word = typed.length - noun.length;
    if (word >= 0 &&
        foldSearchText(typed.substring(word)) == foldSearchText(noun) &&
        (word == 0 || text[word - 1].trim().isEmpty)) {
      start = word;
    }
    final after = text.substring(end);
    final piece = String.fromCharCode(_firstMark + index);
    final space = after.startsWith(RegExp(r'\s')) ? '' : ' ';
    value = TextEditingValue(
      text: '${text.substring(0, start)}$piece$space$after',
      selection: TextSelection.collapsed(offset: start + 2),
    );
    return true;
  }

  void _remove(int offset) {
    if (offset >= text.length) return;
    var end = offset + 1;
    // Se lleva el espacio que la separaba, para no dejar dos seguidos.
    if (end < text.length &&
        text[end] == ' ' &&
        (offset == 0 || text[offset - 1] == ' ')) {
      end++;
    }
    value = TextEditingValue(
      text: text.replaceRange(offset, end, ''),
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  /// Quita las citas: cambió la cuenta o el taller y no son de esta persona.
  void dropReferences() {
    if (_known.isEmpty) return;
    final clean =
        String.fromCharCodes(text.codeUnits.where((unit) => _at(unit) == null));
    _known.clear();
    if (clean != text) {
      value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
    }
  }

  AIAssistantComposedMessage compose() {
    final buffer = StringBuffer();
    final mentions = <AIAssistantReferenceMention>[];
    for (final unit in text.trim().codeUnits) {
      final reference = _at(unit);
      if (reference == null) {
        buffer.writeCharCode(unit);
        continue;
      }
      final start = buffer.length;
      buffer.write(reference.label);
      mentions.add(AIAssistantReferenceMention(
        start: start,
        end: buffer.length,
        reference: reference,
      ));
    }
    return (text: buffer.toString(), mentions: mentions);
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!text.codeUnits.any((unit) => _at(unit) != null)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final composing = withComposing &&
            value.isComposingRangeValid &&
            !value.composing.isCollapsed
        ? value.composing
        : TextRange.empty;
    final children = <InlineSpan>[];
    void plain(int start, int end) {
      if (start >= end) return;
      final from = composing.start.clamp(start, end);
      final to = composing.end.clamp(from, end);
      void part(int a, int b, {bool underlined = false}) {
        if (a >= b) return;
        children.add(TextSpan(
          text: text.substring(a, b),
          style: underlined
              ? const TextStyle(decoration: TextDecoration.underline)
              : null,
        ));
      }

      part(start, from);
      part(from, to, underlined: true);
      part(to, end);
    }

    var pending = 0;
    for (var index = 0; index < text.length; index++) {
      final reference = _at(text.codeUnitAt(index));
      if (reference == null) continue;
      plain(pending, index);
      pending = index + 1;
      final offset = index;
      children.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: AIAssistantReferenceChip(
          key: ValueKey<String>('ai-reference-draft-$index'),
          reference: reference,
          onRemove: () => _remove(offset),
        ),
      ));
    }
    plain(pending, text.length);
    return TextSpan(style: style, children: children);
  }
}

/// Pasa por [AIAssistantReferenceTextController.adopt] lo que se escribe o pega.
class AIAssistantReferenceFormatter extends TextInputFormatter {
  AIAssistantReferenceFormatter(this.controller);

  final AIAssistantReferenceTextController controller;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) =>
      controller.adopt(oldValue, newValue);
}

/// Un registro citado, dentro del texto: en la caja se quita con un toque y en
/// el mensaje enviado se abre con un toque.
class AIAssistantReferenceChip extends StatelessWidget {
  const AIAssistantReferenceChip({
    super.key,
    required this.reference,
    this.onOpen,
    this.onRemove,
    this.foreground,
    this.background,
  });

  final AIAssistantReference reference;
  final VoidCallback? onOpen;
  final VoidCallback? onRemove;
  final Color? foreground;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = foreground ?? scheme.primary;
    final remove = onRemove;
    return Semantics(
      container: true,
      button: true,
      label: '${remove == null ? 'Abrir' : 'Quitar'} ${reference.label}',
      excludeSemantics: true,
      onTap: remove ?? onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 1.5),
        child: Material(
          color: background ?? scheme.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(7),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: remove ?? onOpen,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260, minHeight: 25),
              child: Padding(
                padding:
                    EdgeInsets.only(left: 7, right: remove == null ? 8 : 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(reference.kind.icon, size: 14, color: ink),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        reference.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (remove != null) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: ink.withValues(alpha: 0.75),
                      ),
                    ],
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

/// El mensaje enviado, con cada cita en su lugar.
TextSpan aiAssistantCitedText(
  String text,
  List<AIAssistantReferenceMention> mentions, {
  required ValueChanged<AIAssistantReference> onOpen,
  required Color foreground,
  required Color background,
}) {
  final children = <InlineSpan>[];
  var pending = 0;
  for (final mention in mentions) {
    if (mention.start < pending || mention.end > text.length) continue;
    if (mention.start > pending) {
      children.add(TextSpan(text: text.substring(pending, mention.start)));
    }
    children.add(WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: AIAssistantReferenceChip(
        key: ValueKey<String>('ai-reference-sent-${mention.start}'),
        reference: mention.reference,
        foreground: foreground,
        background: background,
        onOpen: () => onOpen(mention.reference),
      ),
    ));
    pending = mention.end;
  }
  if (pending < text.length) {
    children.add(TextSpan(text: text.substring(pending)));
  }
  return TextSpan(children: children);
}

/// La lista para citar, posada sobre la conversación y pegada a la caja.
class AIAssistantReferenceList extends StatefulWidget {
  const AIAssistantReferenceList({
    super.key,
    required this.picker,
    required this.touch,
    required this.onPick,
  });

  final AIAssistantReferencePicker picker;
  final bool touch;
  final ValueChanged<AIAssistantReferenceOption> onPick;

  @override
  State<AIAssistantReferenceList> createState() =>
      _AIAssistantReferenceListState();
}

class _AIAssistantReferenceListState extends State<AIAssistantReferenceList> {
  final ScrollController _scroll = ScrollController();
  double _headerHeight = 30;
  double _rowHeight = 48;
  int _shown = -1;

  /// Dos líneas y su aire: con la letra grande del teléfono la fila crece.
  void _measure(BuildContext context) {
    final letter = MediaQuery.textScalerOf(context);
    _rowHeight = math.max(
      widget.touch ? 56 : 48,
      letter.scale(13.8) * 1.25 + letter.scale(12.5) * 1.3 + 12,
    );
    _headerHeight = math.max(30, letter.scale(12) * 1.4 + 10);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Trae a la vista la fila marcada con las flechas.
  void _reveal(List<double> tops) {
    final index = widget.picker.highlight;
    if (index == _shown) return;
    _shown = index;
    if (index < 0 || index >= tops.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || index >= tops.length) return;
      final position = _scroll.position;
      final top = index == 0 ? 0.0 : tops[index];
      final bottom = tops[index] + _rowHeight + 6;
      if (top < position.pixels) {
        _scroll.jumpTo(top);
      } else if (bottom > position.pixels + position.viewportDimension) {
        _scroll.jumpTo((bottom - position.viewportDimension)
            .clamp(0.0, position.maxScrollExtent));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final picker = widget.picker;
    final options = picker.options;
    _measure(context);
    final rows = <Widget>[];
    final tops = <double>[];
    var top = 6.0;
    AIAssistantReferenceGroup? group;
    for (var index = 0; index < options.length; index++) {
      final option = options[index];
      if (option.group != group) {
        group = option.group;
        final title = switch (group) {
          AIAssistantReferenceGroup.open => 'Abierto',
          AIAssistantReferenceGroup.recent => 'Reciente',
          AIAssistantReferenceGroup.other => 'Otros',
          AIAssistantReferenceGroup.match => null,
        };
        if (title != null) {
          rows.add(_Header(title: title, height: _headerHeight));
          top += _headerHeight;
        }
      }
      tops.add(top);
      top += _rowHeight;
      rows.add(_OptionRow(
        key: ValueKey<String>(
            'ai-reference-option-${option.reference.kind.name}-'
            '${option.reference.id}'),
        option: option,
        height: _rowHeight,
        touch: widget.touch,
        highlighted: index == picker.highlight,
        onHover: () => picker.highlightAt(index),
        onTap: picker.loading ? null : () => widget.onPick(option),
      ));
    }
    _reveal(tops);

    final Widget body;
    if (rows.isNotEmpty) {
      body = Scrollbar(
        controller: _scroll,
        child: ListView(
          controller: _scroll,
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 6),
          children: rows,
        ),
      );
    } else {
      body = SizedBox(
        height: _rowHeight + 8,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 6),
          child: Row(
            children: [
              if (picker.loading)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Expanded(
                  child: Text(
                    picker.failed ? 'Sin conexión' : 'Sin resultados',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (picker.failed)
                TextButton(
                  onPressed: picker.retry,
                  child: const Text('Reintentar'),
                ),
            ],
          ),
        ),
      );
    }
    final roles = VinabikeThemeRoles.maybeOf(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Citar un registro',
      child: Material(
        key: const ValueKey<String>('ai-reference-list'),
        color: scheme.surface,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: roles?.hairline ?? scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Se sigue viendo lo anterior mientras llega lo de ahora.
            SizedBox(
              height: 2,
              child: picker.loading && rows.isNotEmpty
                  ? const LinearProgressIndicator()
                  : null,
            ),
            Flexible(child: body),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.height});

  final String title;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, top: 8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    super.key,
    required this.option,
    required this.height,
    required this.touch,
    required this.highlighted,
    required this.onHover,
    required this.onTap,
  });

  final AIAssistantReferenceOption option;
  final double height;
  final bool touch;
  final bool highlighted;
  final VoidCallback onHover;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = scheme.onSurfaceVariant;
    final subtitle = option.subtitle?.trim() ?? '';
    final status = option.status?.trim() ?? '';
    return Semantics(
      container: true,
      button: true,
      selected: highlighted,
      label: [option.reference.label, subtitle, status]
          .where((part) => part.isNotEmpty)
          .join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: MouseRegion(
        // Sólo cuando el mouse se mueve: la lista que aparece bajo un mouse
        // quieto no le quita la marca al teclado.
        onHover: (_) => onHover(),
        child: InkWell(
          canRequestFocus: false,
          hoverColor: Colors.transparent,
          onTap: onTap,
          child: Container(
            height: height,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: highlighted
                  ? scheme.primary.withValues(
                      alpha: scheme.brightness == Brightness.dark ? 0.16 : 0.10)
                  : null,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                Icon(
                  option.reference.kind.icon,
                  size: 19,
                  color: highlighted ? scheme.primary : quiet,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(
                            text: option.noun,
                            style: TextStyle(color: quiet),
                          ),
                          TextSpan(
                            text: option.title,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.8,
                          height: 1.25,
                          color: scheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            color: quiet,
                          ),
                        ),
                    ],
                  ),
                ),
                if (status.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  // En dos líneas si no cabe: cortado no dice en qué está.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: touch ? 100 : 124),
                    child: Text(
                      status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        color: quiet,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
