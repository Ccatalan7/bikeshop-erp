import 'dart:async';

import 'package:flutter/foundation.dart';

import 'conversation_job_events.dart';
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
  List<ConversationJobEvent> _events = const [];
  int _eventsVersion = 0;
  bool _loaded = false;
  bool _disposed = false;
  int _request = 0;
  Timer? _refreshTimer;

  List<ConversationJob> get jobs => _jobs;
  List<ConversationJobEvent> get events => _events;
  bool get loaded => _loaded;

  ConversationJob? get focus => conversationFocusJob(
        _jobs,
        selectedJobId: _selectionByConversation[conversationId],
      );

  Future<void> load() async {
    final request = ++_request;
    // Las dos lecturas van juntas; si los hechos fallan, la franja igual
    // aparece (y al revés).
    final jobsRead = _service.forConversation(conversationId);
    final eventsRead = _service.eventsForConversation(conversationId);
    try {
      final jobs = await jobsRead;
      if (_disposed || request != _request) return;
      _jobs = List.unmodifiable(jobs);
    } catch (error) {
      debugPrint('Conversation jobs read failed: $error');
      if (_disposed || request != _request) return;
    }
    try {
      final events = await eventsRead;
      if (_disposed || request != _request) return;
      _events = List.unmodifiable(events);
      _eventsVersion++;
    } catch (error) {
      debugPrint('Conversation job events read failed: $error');
      if (_disposed || request != _request) return;
    }
    _loaded = true;
    notifyListeners();
  }

  String? _placedKey;
  Map<String, List<ConversationJobEvent>> _placed = const {};

  /// Los hechos repartidos entre los mensajes cargados, recalculados sólo si
  /// cambian los mensajes o los hechos.
  Map<String, List<ConversationJobEvent>> placedEvents(
    List<({String id, DateTime at})> messages,
  ) {
    final key = messages.isEmpty
        ? '0:$_eventsVersion'
        : '${messages.length}:${messages.first.id}:${messages.last.id}'
            ':$_eventsVersion';
    if (key == _placedKey) return _placed;
    _placedKey = key;
    _placed = placeConversationJobEvents(events: _events, messages: messages);
    return _placed;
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
