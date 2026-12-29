import 'package:flutter/foundation.dart';

/// Un documento que nombra el asistente se toca y abre su registro.
///
/// Los números salen en cualquier respuesta, también en una tabla que armó con
/// una consulta propia, y ahí no había nada que tocar: le pidieron «un acceso
/// directo» y contestó que no podía (2026-12-29). Aquí se reconoce lo que parece
/// un documento. Cuáles lo son de verdad lo dice la base
/// (`AIAssistantDocumentIndex`), y sólo ésos quedan como enlace.
@immutable
class AIAssistantDocumentLink {
  const AIAssistantDocumentLink._(this.noun, this.number);

  /// «compra» o «factura» si el número no lleva letras propias.
  final String noun;
  final String number;

  /// Cómo se le pregunta a la base, y cómo se nombra.
  String get label => noun.isEmpty ? number : '$noun $number';

  String get href => '$_scheme:${Uri.encodeComponent(label)}';

  static const String _scheme = 'documento';

  static AIAssistantDocumentLink? fromHref(String? href) {
    final value = href?.trim() ?? '';
    if (!value.startsWith('$_scheme:')) return null;
    final label = Uri.decodeComponent(value.substring(_scheme.length + 1));
    final match = _document.firstMatch(label);
    return match != null && match.start == 0 && match.end == label.length
        ? AIAssistantDocumentLink._of(match)
        : null;
  }

  factory AIAssistantDocumentLink._of(RegExpMatch match) {
    final code = match.group(1);
    if (code != null) return AIAssistantDocumentLink._('', code.toUpperCase());
    return AIAssistantDocumentLink._(
      match.group(2)!.toLowerCase().startsWith('c') ? 'compra' : 'factura',
      match.group(3)!,
    );
  }

  /// Lo que parece un documento en [text], con el lugar donde aparece.
  static Iterable<(int start, int end, AIAssistantDocumentLink link)> within(
    String text,
  ) sync* {
    for (final match in _document.allMatches(text)) {
      yield (match.start, match.end, AIAssistantDocumentLink._of(match));
    }
  }

  /// [markdown] con los documentos que [opens] acepta como enlaces. El código y
  /// los enlaces que ya trae se quedan como están.
  static String linked(
    String markdown,
    bool Function(AIAssistantDocumentLink link) opens,
  ) {
    final out = StringBuffer();
    void write(String text) {
      var from = 0;
      for (final (start, end, link) in within(text)) {
        if (!opens(link)) continue;
        out
          ..write(text.substring(from, start))
          ..write('[${text.substring(start, end)}](${link.href})');
        from = end;
      }
      out.write(text.substring(from));
    }

    var from = 0;
    for (final match in _untouched.allMatches(markdown)) {
      write(markdown.substring(from, match.start));
      out.write(match.group(0));
      from = match.end;
    }
    write(markdown.substring(from));
    return out.toString();
  }
}

/// Los folios del ERP, enteros. «PG-1230» es un piñón de SRAM y no un trabajo:
/// un folio lleva siempre sus cinco cifras. Una factura de compra sólo se
/// reconoce con la palabra adelante, porque su número es el que le puso el
/// proveedor.
final RegExp _document = RegExp(
  r'(?<![\w/#.-])(?:'
  r'((?:PG|FV|GTO|FC)-\d{5}|(?:COT|WEB|INV)-\d{2}-\d{5}|PED-\d{6}-\d{4,6}'
  r'|AE\d{6}(?:-\d{1,2})?)'
  r'|(facturas?(?:\s+de\s+compra)?|compras?)\s+(?:n[°º.]+\s*)?#?(\d{3,12})'
  r')(?![\w/-]|[.,]\d|\s*(?:mm|cm|un\.|unidades|pares|%))',
  caseSensitive: false,
);

final RegExp _untouched = RegExp(
  r'```[\s\S]*?```|`[^`]*`|\[[^\]]*\]\([^)]*\)|https?://\S+',
);
