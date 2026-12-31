import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgresChangeEvent, PostgresChangePayload;

import '../models/message.dart';
import 'conversation_job_events.dart';
import 'conversation_jobs_service.dart';

/// Un mensaje que trae algo de un trabajo: un aviso, una tarjeta, su botón.
bool messageTellsOfAJob(Message message) =>
    message.type == 'system' ||
    const [
      'job_id',
      'jobId',
      'workshop_notice_id',
      'whatsapp_job_action',
      'reception_document_id',
      'card_kind',
      'card_reply_kind',
      'action_kind',
    ].any((key) => message.metadata[key] != null);

/// Los trabajos de un chat abierto (B2.2): los lee al abrirlo, los vuelve a
/// leer cuando cambia uno de ellos o llega un mensaje que habla de un trabajo,
/// y recuerda cuál eligió quien atiende mientras la app sigue abierta. Si la
/// lectura falla, la franja no aparece y el chat sigue igual.
///
/// Hasta el 2026-12-31 se leían con cada mensaje, también con un «gracias», y
/// lo que otra persona cambiaba en el trabajo no se veía hasta el siguiente.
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
  Future<void> Function()? _stopWatching;
  int? _readThrough;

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

  /// Oye los trabajos del taller mientras el chat está abierto.
  Future<void> watch() async {
    try {
      final stop = await _service.watch(_changed);
      _disposed ? await stop?.call() : _stopWatching = stop;
    } catch (error) {
      // Sin eso se lee con cada mensaje, como antes.
      debugPrint('Conversation jobs are not heard: $error');
    }
  }

  void _changed(PostgresChangePayload change) {
    final id = (change.newRecord['id'] ?? change.oldRecord['id'])?.toString();
    final isJob = change.table == 'mechanic_jobs';
    if (id == null ||
        // Uno nuevo puede ser de este cliente.
        isJob && change.eventType == PostgresChangeEvent.insert ||
        _jobs.any((job) => id == (isJob ? job.jobId : job.invoiceId))) {
      refreshSoon();
    }
  }

  /// Los mensajes del chat, cada vez que cambian. Los que había al abrirlo ya
  /// se contaron en la primera lectura.
  void messagesChanged(List<Message> messages) {
    final newest = messages.fold(
        0, (last, message) => math.max(last, message.messageSequence ?? 0));
    final before = _readThrough;
    if (newest == 0 || before != null && newest <= before) return;
    _readThrough = newest;
    if (before == null) return;
    if (_stopWatching == null ||
        messages.any((message) =>
            (message.messageSequence ?? 0) > before &&
            messageTellsOfAJob(message))) {
      refreshSoon();
    }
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
    unawaited(_stopWatching?.call());
    super.dispose();
  }
}
