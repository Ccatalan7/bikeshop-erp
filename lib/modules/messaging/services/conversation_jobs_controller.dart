import 'dart:async';

import 'package:flutter/foundation.dart';

import 'conversation_jobs_service.dart';

/// Los trabajos de un chat abierto (B2.2): los lee al abrirlo, los vuelve a
/// leer cuando llega un mensaje o cambia el trabajo desde la franja, y
/// recuerda cuál eligió quien atiende mientras la app sigue abierta. Si la
/// lectura falla, la franja no aparece y el chat sigue igual.
class ConversationJobsController extends ChangeNotifier {
  ConversationJobsController({
    required this.conversationId,
    ConversationJobsService? service,
    this.refreshDelay = const Duration(milliseconds: 700),
  }) : _service = service ?? ConversationJobsService();

  final String conversationId;
  final ConversationJobsService _service;
  final Duration refreshDelay;

  /// Lo elegido por chat, mientras dura la sesión de la app.
  static final Map<String, String> _selectionByConversation = {};

  List<ConversationJob> _jobs = const [];
  bool _loaded = false;
  bool _disposed = false;
  int _request = 0;
  Timer? _refreshTimer;

  List<ConversationJob> get jobs => _jobs;
  bool get loaded => _loaded;

  ConversationJob? get focus => conversationFocusJob(
        _jobs,
        selectedJobId: _selectionByConversation[conversationId],
      );

  Future<void> load() async {
    final request = ++_request;
    try {
      final jobs = await _service.forConversation(conversationId);
      if (_disposed || request != _request) return;
      _jobs = List.unmodifiable(jobs);
    } catch (error) {
      debugPrint('Conversation jobs read failed: $error');
      if (_disposed || request != _request) return;
    }
    _loaded = true;
    notifyListeners();
  }

  /// Una relectura que junta los avisos seguidos (varios mensajes llegan
  /// juntos) en un solo viaje.
  void refreshSoon() {
    if (_disposed) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(refreshDelay, () => unawaited(load()));
  }

  void select(String jobId) {
    _selectionByConversation[conversationId] = jobId;
    notifyListeners();
  }

  /// Vuelve a la regla: el vínculo principal abierto o el abierto más nuevo.
  void clearSelection() {
    if (_selectionByConversation.remove(conversationId) != null) {
      notifyListeners();
    }
  }

  @visibleForTesting
  static void clearSelections() => _selectionByConversation.clear();

  @override
  void dispose() {
    _disposed = true;
    _refreshTimer?.cancel();
    super.dispose();
  }
}
