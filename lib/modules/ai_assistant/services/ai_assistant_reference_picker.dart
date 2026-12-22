import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/ai_assistant_reference.dart';

/// Lee en el servidor qué se puede citar: con texto busca, sin texto trae lo
/// abierto ([open]) y lo reciente.
typedef AIAssistantReferenceSearch = Future<List<AIAssistantReferenceOption>>
    Function(String query, List<AIAssistantReference> open);

Future<List<AIAssistantReferenceOption>> searchAIAssistantReferences(
  String query,
  List<AIAssistantReference> open,
) async =>
    AIAssistantReferenceOption.parse(
      await Supabase.instance.client.rpc<dynamic>(
        'assistant_reference_search_v1',
        params: <String, dynamic>{
          'p_query': query,
          'p_open': [for (final reference in open) reference.toWireJson()],
        },
      ),
    );

/// La lista que se abre con «#»: qué se busca, qué llegó y qué fila está
/// marcada. Una respuesta que llega tarde no reemplaza a la de lo escrito.
class AIAssistantReferencePicker extends ChangeNotifier {
  AIAssistantReferencePicker({
    AIAssistantReferenceSearch search = searchAIAssistantReferences,
    this.debounce = const Duration(milliseconds: 160),
  }) : _search = search;

  final AIAssistantReferenceSearch _search;
  final Duration debounce;

  Timer? _timer;
  int _sequence = 0;
  String? _query;
  List<AIAssistantReference> _open = const <AIAssistantReference>[];
  List<AIAssistantReferenceOption> _options =
      const <AIAssistantReferenceOption>[];
  bool _loading = false;
  bool _failed = false;
  int _highlight = -1;
  bool _pickWhenReady = false;

  /// Se marcó una fila con el teclado o se apretó Enter mientras llegaba.
  void Function(AIAssistantReferenceOption option)? onPick;

  bool get isOpen => _query != null;
  List<AIAssistantReferenceOption> get options => _options;
  bool get loading => _loading;
  bool get failed => _failed;
  int get highlight => _highlight;

  /// Con varias palabras y nada que calce, lo que sigue al «#» es la frase y no
  /// una búsqueda: la lista se corre sola, y no vuelve a asomarse vacía con cada
  /// letra mientras el servidor contesta.
  bool get isVisible => isOpen && (_options.isNotEmpty || !_isPhrase(_query!));

  static bool _isPhrase(String query) => query.trim().contains(RegExp(r'\s'));

  /// Busca [query]. [open] son los registros abiertos ahora.
  void show(String query, {required List<AIAssistantReference> open}) {
    if (query == _query) return;
    final opening = !isOpen;
    _query = query;
    if (opening) {
      _open = open;
      _options = const <AIAssistantReferenceOption>[];
    }
    _pickWhenReady = false;
    _failed = false;
    _loading = true;
    // Lo de la búsqueda anterior se sigue viendo, sin marca: Enter no puede
    // elegir una fila que no es de lo escrito.
    _highlight = -1;
    _timer?.cancel();
    final sequence = ++_sequence;
    if (query.trim().isEmpty) {
      unawaited(_run(query, sequence));
    } else {
      _timer = Timer(debounce, () => unawaited(_run(query, sequence)));
    }
    notifyListeners();
  }

  Future<void> _run(String query, int sequence) async {
    List<AIAssistantReferenceOption> found;
    var failed = false;
    try {
      found = await _search(query.trim(), _open);
    } catch (error) {
      if (!kReleaseMode) {
        debugPrint('[AIAssistantReferences] ${error.runtimeType}');
      }
      found = const <AIAssistantReferenceOption>[];
      failed = true;
    }
    if (sequence != _sequence || !isOpen) return;
    _options = found;
    _failed = failed;
    _loading = false;
    // Una sola palabra es una búsqueda y parte con la primera marcada. Con más
    // puede ser la frase que sigue («#764 está listo?»): ahí Enter manda el
    // mensaje, salvo que se elija con las flechas.
    _highlight = found.isNotEmpty && !_isPhrase(query) ? 0 : -1;
    final pick = _pickWhenReady && _highlight == 0;
    _pickWhenReady = false;
    notifyListeners();
    if (pick) onPick?.call(found.first);
  }

  void close() {
    if (!isOpen) return;
    _timer?.cancel();
    _sequence++;
    _query = null;
    _options = const <AIAssistantReferenceOption>[];
    _loading = false;
    _failed = false;
    _highlight = -1;
    _pickWhenReady = false;
    notifyListeners();
  }

  void retry() {
    final query = _query;
    if (query == null) return;
    _failed = false;
    _loading = true;
    notifyListeners();
    unawaited(_run(query, ++_sequence));
  }

  void move(int step) {
    if (_options.isEmpty || _loading) return;
    _highlight = _highlight < 0
        ? (step > 0 ? 0 : _options.length - 1)
        : (_highlight + step) % _options.length;
    notifyListeners();
  }

  void highlightAt(int index) {
    if (_loading || index == _highlight || index >= _options.length) return;
    _highlight = index;
    notifyListeners();
  }

  /// Enter. True si la lista lo usó; si no, el mensaje se manda.
  bool submit() {
    if (!isVisible) return false;
    if (_loading) {
      if (_isPhrase(_query!)) return false;
      _pickWhenReady = true;
      return true;
    }
    if (_highlight < 0 || _highlight >= _options.length) return false;
    onPick?.call(_options[_highlight]);
    return true;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sequence++;
    super.dispose();
  }
}
