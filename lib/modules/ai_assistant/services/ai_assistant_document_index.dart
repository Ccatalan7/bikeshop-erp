import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/ai_assistant_document_link.dart';
import '../models/ai_assistant_reference.dart';

/// Pregunta a la base qué registro es cada número, por su nombre
/// («GTO-01171», «compra 13394»). Lo que no viene no es un documento.
typedef AIAssistantDocumentLookup = Future<Map<String, AIAssistantReference>>
    Function(List<String> names);

Future<Map<String, AIAssistantReference>> lookUpAIAssistantDocuments(
  List<String> names,
) async {
  final answer = await Supabase.instance.client.rpc<dynamic>(
    'assistant_named_documents_v1',
    params: <String, dynamic>{'p_names': names},
  );
  if (answer is! Map || answer['items'] is! List) {
    throw const FormatException('Invalid named documents answer');
  }
  final found = <String, AIAssistantReference>{};
  for (final item in answer['items'] as List) {
    if (item is! Map) continue;
    final name = item['name'];
    final kind = AIAssistantReferenceKind.fromWire(item['kind']);
    final id = item['id'];
    if (name is! String || kind == null || id is! String) continue;
    found[name] = AIAssistantReference(kind: kind, id: id, label: name);
  }
  return found;
}

/// Los documentos que nombran las respuestas de esta conversación. Se pregunta
/// una vez por cada número, todos los de un cuadro juntos, así al tocar uno ya
/// se sabe qué abrir.
class AIAssistantDocumentIndex extends ChangeNotifier {
  AIAssistantDocumentIndex({
    AIAssistantDocumentLookup lookUp = lookUpAIAssistantDocuments,
  }) : _lookUp = lookUp;

  /// Los que acepta la base por pregunta.
  static const int _maxPerLookup = 60;

  final AIAssistantDocumentLookup _lookUp;

  /// Con null, se preguntó y no es un documento.
  final Map<String, AIAssistantReference?> _known =
      <String, AIAssistantReference?>{};
  final Set<String> _waiting = <String>{};
  bool _scheduled = false;
  int _generation = 0;
  bool _disposed = false;

  AIAssistantReference? operator [](AIAssistantDocumentLink link) =>
      _known[link.label];

  /// Averigua los que falten de [text].
  void learn(String text) {
    for (final (_, _, link) in AIAssistantDocumentLink.within(text)) {
      if (!_known.containsKey(link.label)) _waiting.add(link.label);
    }
    if (_waiting.isEmpty || _scheduled) return;
    _scheduled = true;
    scheduleMicrotask(_ask);
  }

  Future<void> _ask() async {
    _scheduled = false;
    if (_disposed) return;
    final names = _waiting.take(_maxPerLookup).toList(growable: false);
    _waiting.removeAll(names);
    if (names.isEmpty) return;
    if (_waiting.isNotEmpty) {
      _scheduled = true;
      scheduleMicrotask(_ask);
    }
    final generation = _generation;
    // Mientras llega no se vuelve a preguntar.
    for (final name in names) {
      _known[name] = null;
    }
    Map<String, AIAssistantReference> found;
    try {
      found = await _lookUp(names);
    } catch (error) {
      if (!kReleaseMode) {
        debugPrint('[AIAssistantDocuments] ${error.runtimeType}');
      }
      // Sin respuesta quedan como texto, y la próxima vez se pregunta de nuevo.
      if (generation == _generation) names.forEach(_known.remove);
      return;
    }
    if (_disposed || generation != _generation || found.isEmpty) return;
    _known.addAll(found);
    notifyListeners();
  }

  /// Otra cuenta u otro taller: nada de lo anterior sirve.
  void clear() {
    _generation++;
    _known.clear();
    _waiting.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
