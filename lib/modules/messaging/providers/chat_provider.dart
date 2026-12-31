import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_public_core/public_store/models/customer_chat_words.dart';
import '../../../shared/services/auth_service.dart';
import '../../../shared/services/realtime_health.dart';
import '../../../shared/services/tenant_broadcast_channel.dart';
import '../../../shared/services/tenant_service.dart';
import '../models/conversation.dart';
import '../models/conversation_context_hint.dart';
import '../models/message.dart';
import '../models/message_reaction.dart';
import '../services/team_chats.dart';
import '../services/conversation_context_hint_cache.dart';
import '../services/conversation_history_store.dart';
import '../services/message_outbox.dart';
import '../services/meta_messaging_service.dart';
import '../services/messaging_service.dart';
import '../utils/message_receipt_projection.dart';
import '../utils/message_side.dart';
import '../utils/message_receipt_refresh_coalescer.dart';
import '../utils/message_timeline_merge.dart';
import '../models/message_reply.dart';
import '../models/chat_attachment_draft.dart';
import '../../../shared/services/android_chat_notices.dart';
import '../../../shared/services/notification_service.dart';
import '../../../shared/services/whatsapp_service.dart';
import '../../../shared/utils/error_words.dart';

/// How the inbox learns about conversation, participant and message changes.
///
/// ERP staff join the tenant's private Broadcast topic fed by database
/// triggers (migration 20260916010000); store customers, who have no tenant
/// profile, keep the RLS-scoped postgres_changes subscriptions.
enum ChatInboxTransport { postgresChanges, tenantBroadcast }

/// Whether a degraded Broadcast join was the server refusing it (policy,
/// membership) rather than the network or the socket going away. Only a
/// refusal warrants the postgres_changes fallback.
@visibleForTesting
bool isRefusedRealtimeJoin(Object? error) => isRefusedBroadcastJoin(error);

class ConversationDraft {
  final String body;
  final String title;
  final String subtitle;

  const ConversationDraft({
    required this.body,
    required this.title,
    required this.subtitle,
  });
}

class _IncomingConversationPreview {
  final String content;
  final String messageType;
  final String? direction;
  final String? externalStatus;
  final DateTime createdAt;
  final int? messageSequence;
  final DateTime receivedAt;
  final int unreadCount;

  const _IncomingConversationPreview({
    required this.content,
    required this.messageType,
    required this.direction,
    required this.externalStatus,
    required this.createdAt,
    required this.messageSequence,
    required this.receivedAt,
    required this.unreadCount,
  });
}

class _OutgoingConversationPreview {
  final String clientMessageId;
  final String content;
  final String messageType;
  final Map<String, dynamic> metadata;
  final String? direction;
  final String? externalStatus;
  final DateTime createdAt;
  final Conversation previousConversation;

  const _OutgoingConversationPreview({
    required this.clientMessageId,
    required this.content,
    required this.messageType,
    required this.metadata,
    required this.direction,
    required this.externalStatus,
    required this.createdAt,
    required this.previousConversation,
  });
}

/// A full read covers any ids queued for the same inbox. A change received
/// during a read belongs to the next batch, even for the same conversation.
class _InboxRead {
  final String? type;
  final bool hints;
  final Set<String>? ids;

  const _InboxRead({this.type, required this.hints, this.ids});

  _InboxRead merge(_InboxRead other) {
    final current = ids;
    final next = other.ids;
    return _InboxRead(
      type: current != null
          ? other.type
          : next != null || type == other.type
              ? type
              : null,
      hints: hints || other.hints,
      ids: current != null && next != null ? {...current, ...next} : null,
    );
  }
}

class ChatProvider extends ChangeNotifier {
  final MessagingService _service;

  /// Recent timeline of each conversation on this device, so a chat opens on
  /// what it already has instead of on a spinner. See the store's note.
  final ConversationHistoryStore _historyStore = ConversationHistoryStore();
  MetaMessagingService? _metaMessagingService;
  final ConversationContextHintCache _contextHintCache =
      ConversationContextHintCache();
  final TenantService _tenantService;
  late final MessageReceiptRefreshCoalescer _messageReceiptRefreshCoalescer;

  // State
  List<Conversation> _conversations = [];
  List<Message> _activeMessages = [];
  final Map<String, List<Message>> _messageCacheByConversation = {};
  final List<String> _messageCacheOrder = [];
  final Map<Object, String> _conversationViewByOwner = {};
  final List<Object> _visibleConversationOwnerOrder = [];
  bool _didPrefetchInbox = false;
  final Map<String, int> _messageTimelineRevisionByConversation = {};
  final Map<String, bool> _hasMoreMessagesByConversation = {};
  final Map<String, bool> _loadingOlderMessagesByConversation = {};
  final Map<String, String> _olderMessagesErrorByConversation = {};
  final Map<String, String> _messageStreamErrorByConversation = {};
  final Map<String, int> _historyLoadEpochByConversation = {};
  final Map<String, int> _historyCursorByConversation = {};
  final Map<String, Message> _optimisticMessages = {};

  /// Quiénes son o fueron del taller, por su cuenta.
  final Map<String, String> _staffNames = {};
  final Map<String, ConversationDraft> _conversationDrafts = {};
  final Map<String, ChatComposerDraft> _composerDrafts = {};
  final Map<String, List<PendingChatAttachment>> _composerAttachments = {};

  /// Lo que dejó a medio escribir cada persona que salió del computador del taller.
  final Map<
      String,
      ({
        Map<String, ChatComposerDraft> texts,
        Map<String, List<PendingChatAttachment>> files,
      })> _composersOf = {};
  final Map<String, List<PendingChatAttachment>> _offeredComposerAttachments =
      {};
  final Map<String, String> _offeredComposerText = {};
  final Map<String, MetaConversationTransport> _metaConversationTransports = {};
  final Set<String> _metaOutboundReceiptSnapshots = {};
  final Set<String> _metaConversationTransportSnapshots = {};
  final Map<String, String> _metaConversationStateErrors = {};
  final Map<String, Future<void>> _metaConversationStateRefreshes = {};
  final Set<String> _pendingMetaConversationStateRefreshes = {};
  final Map<String, int> _conversationOpeningUnreadCounts = {};
  final Map<String, DateTime> _localReadAtByConversation = {};
  final Map<String, int> _localReadMessageSequenceByConversation = {};
  final Map<String, DateTime> _lastReadSyncByConversation = {};
  final Map<String, String> _lastReadSyncMessageIdByConversation = {};
  final Map<String, _IncomingConversationPreview>
      _incomingConversationPreviews = {};
  final Map<String, _OutgoingConversationPreview>
      _outgoingConversationPreviews = {};
  final Set<String> _recentIncomingNotificationKeys = {};
  final List<String> _recentIncomingNotificationKeyOrder = [];
  bool _isLoading = false;
  bool _isLoadingConversations = false;
  _InboxRead? _pendingInboxRead;

  /// Los que se están leyendo; null, todos.
  Set<String>? _readingInboxIds;
  Completer<void>? _activeConversationLoadCompleter;
  Completer<void>? _pendingConversationRefreshCompleter;
  Future<void>? _contextHintCacheLoadFuture;
  Future<void>? _contextHintsRefreshFuture;
  final Map<String, ConversationContextHint> _cachedContextHints = {};
  String? _contextHintCacheTenantId;
  String? _contextHintCacheUserId;
  String? _activeConversationId;

  // Subscriptions
  StreamSubscription? _messagesSubscription;
  StreamSubscription? _reactionsSubscription;

  /// My reaction as I just set it, per message, until the server's snapshot
  /// carries it. `null` means «removed». Painted at once, like WhatsApp; a
  /// refused write puts the previous state back.
  final Map<String, String?> _pendingReactionOverrides = <String, String?>{};
  // Reacciones del chat abierto, por id de mensaje. Viven aparte del timeline
  // porque son de otra tabla: `messages` se transmite por realtime y un stream
  // de Supabase no trae relaciones embebidas.
  Map<String, List<MessageReaction>> _reactionsByMessageId = const {};

  /// Última foto conocida de reacciones por conversación. Sobrevive al cierre
  /// del chat para que reabrirlo pinte los chips en la primera trama, en vez de
  /// dejarlos aparecer cuando llega la consulta inicial del stream. Es el mismo
  /// principio que el estado de vista del panel: el widget es desechable, lo
  /// que se muestra no tiene por qué reconstruirse desde cero.
  final Map<String, Map<String, List<MessageReaction>>>
      _reactionsByConversation = {};
  RealtimeChannel? _conversationsSubscription;
  TenantBroadcastListener? _inboxBroadcastListener;

  /// How the staff inbox learns about changes; see [ChatInboxTransport].
  final ChatInboxTransport inboxTransport;
  StreamSubscription? _notificationSubscription;
  StreamSubscription<AuthState>? _authStateSubscription;
  Timer? _conversationsRefreshTimer;
  final Set<String> _changedConversationIds = {};
  bool _fullInboxScheduled = false;
  bool _hasInboxSnapshot = false;
  String? _inboxType;
  Timer? _messagesRetryTimer;
  Timer? _contextHintCachePersistTimer;
  Timer? _safetyRefreshTimer;
  StreamSubscription<void>? _realtimeRecoverySubscription;
  DateTime? _lastResyncAt;
  DateTime? _safetyRefreshedAt;
  DateTime? _topicRejoinResyncAt;
  bool _messagingTopicLive = false;

  /// The server refused this session's join of the messaging topic: the open
  /// conversation falls back to the RLS-scoped stream with the inbox.
  bool _messagingBroadcastRefused = false;
  int _messagesRetryAttempt = 0;
  int _sessionEpoch = 0;
  int _sessionResolutionEpoch = 0;
  String? _sessionUserId;
  String? _sessionTenantId;
  bool _hasObservedSession = false;
  bool _sessionReady = false;
  bool _disposed = false;
  bool _isApplicationForeground = true;
  bool _awaitingForegroundFrame = false;
  int _applicationForegroundEpoch = 0;
  static const int _maxMessageStreamRetryAttempts = 4;
  static const int _recentMessageCacheLimit =
      MessagingService.recentMessageStreamLimit;
  static const String _missingHistoryCursorMessage =
      'No pudimos ubicar el inicio de este historial.';

  // Getters
  List<Conversation> get conversations => _conversations;
  List<Message> get activeMessages => _mergedActiveMessages;
  bool get isLoading => _isLoading;
  String? get activeConversationId => _activeConversationId;
  bool get isApplicationForeground => _isApplicationForeground;

  bool hasMetaReplyWindowSnapshot(String conversationId) =>
      _metaConversationTransportSnapshots.contains(conversationId);

  bool hasMetaOutboundReceiptSnapshot(String conversationId) =>
      _metaOutboundReceiptSnapshots.contains(conversationId);

  bool hasCompleteMetaConversationStateSnapshot(String conversationId) =>
      hasMetaOutboundReceiptSnapshot(conversationId) &&
      hasMetaReplyWindowSnapshot(conversationId);

  String? metaConversationStateError(String conversationId) =>
      _metaConversationStateErrors[conversationId];

  DateTime? metaReplyWindowExpiresAt(String conversationId) =>
      _metaConversationTransports[conversationId]?.replyWindowExpiresAt;

  bool canReplyToMetaConversation(String conversationId) {
    final transport = _metaConversationTransports[conversationId];
    return hasCompleteMetaConversationStateSnapshot(conversationId) &&
        transport?.canReply == true &&
        MetaMessagingService.isReplyWindowOpenFromExpiry(
          transport?.replyWindowExpiresAt,
        );
  }

  bool isMetaConversationStateLoading(String conversationId) =>
      _metaConversationStateRefreshes.containsKey(conversationId);

  bool hasMoreMessages(String conversationId) {
    final known = _hasMoreMessagesByConversation[conversationId];
    if (known != null) return known;
    return (_messageCacheByConversation[conversationId]?.isNotEmpty ?? false);
  }

  bool isLoadingOlderMessages(String conversationId) =>
      _loadingOlderMessagesByConversation[conversationId] ?? false;

  String? olderMessagesErrorForConversation(String conversationId) =>
      _olderMessagesErrorByConversation[conversationId];

  String? messageStreamErrorForConversation(String conversationId) =>
      _messageStreamErrorByConversation[conversationId];

  List<Message> messagesForConversation(String conversationId) {
    final cached = _messageCacheByConversation[conversationId] ?? const [];
    final merged = <Message>[...cached];
    for (final message in _optimisticMessages.values) {
      if (message.conversationId != conversationId) continue;
      if (hasMatchingServerMessage(
        optimistic: message,
        serverMessages: merged,
      )) {
        continue;
      }
      merged.add(message);
    }
    merged.sort(compareMessageTimelineOrder);
    return merged;
  }

  bool isConversationLoading(String conversationId) {
    return _activeConversationId == conversationId && _isLoading;
  }

  bool isConversationVisible(String conversationId) {
    if (!_isApplicationForeground || _awaitingForegroundFrame) return false;
    if (_visibleConversationOwnerOrder.isEmpty) return false;
    final foregroundOwner = _visibleConversationOwnerOrder.last;
    return _conversationViewByOwner[foregroundOwner] == conversationId;
  }

  List<Message> get _mergedActiveMessages {
    final activeId = _activeConversationId;
    return activeId == null ? const [] : messagesForConversation(activeId);
  }

  bool _isWhatsAppStatusMessage(Message message) {
    final metadata = message.metadata;
    final provider = metadata['external_provider']?.toString() ??
        metadata['provider']?.toString();
    final channel = metadata['channel']?.toString();
    final externalMessageId = metadata['external_message_id']?.toString();

    return provider == 'whatsapp' ||
        channel == 'whatsapp' ||
        (externalMessageId != null && externalMessageId.startsWith('wamid.'));
  }

  String? _whatsAppStatusForDebug(Message message) {
    if (message.metadata['pending'] == true) {
      return 'pending';
    }

    return message.metadata['external_status']?.toString() ??
        message.metadata['whatsapp_status']?.toString();
  }

  String _shortDebugId(String? value) {
    if (value == null || value.isEmpty) return '-';
    if (value.length <= 18) return value;
    return '${value.substring(0, 8)}...${value.substring(value.length - 6)}';
  }

  String _debugDuration(DateTime startedAt) {
    return '${DateTime.now().difference(startedAt).inMilliseconds}ms';
  }

  void _debugInboxSync(
    String event, {
    String? conversationId,
    String? messageId,
    DateTime? startedAt,
    Map<String, Object?> details = const {},
  }) {
    if (!kDebugMode) return;

    final parts = <String>[
      event,
      if (conversationId != null)
        'conversation=${_shortDebugId(conversationId)}',
      if (messageId != null) 'message=${_shortDebugId(messageId)}',
      if (startedAt != null) 'elapsed=${_debugDuration(startedAt)}',
      ...details.entries.map((entry) => '${entry.key}=${entry.value}'),
    ];

    debugPrint('[InboxSync] ${parts.join(' ')}');
  }

  String? _textValue(dynamic value) {
    final text = value?.toString().trim();
    if (text == null || text.isEmpty || text == 'null') return null;
    return text;
  }

  DateTime? _dateValue(dynamic value) {
    final text = _textValue(value);
    if (text == null) return null;
    return DateTime.tryParse(text)?.toLocal();
  }

  int? _intValue(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  void _debugLogWhatsAppStatusChanges(List<Message> nextMessages) {
    if (!kDebugMode) return;

    final previousMessages = <Message>[
      ..._activeMessages,
      ..._optimisticMessages.values,
    ];
    if (previousMessages.isEmpty) return;

    final previousById = <String, Message>{
      for (final message in previousMessages) message.id: message,
    };
    final previousByExternalId = <String, Message>{};
    final previousByClientId = <String, Message>{};

    for (final message in previousMessages) {
      final externalMessageId =
          message.metadata['external_message_id']?.toString();
      if (externalMessageId != null && externalMessageId.isNotEmpty) {
        previousByExternalId[externalMessageId] = message;
      }

      final clientMessageId = message.metadata['client_message_id']?.toString();
      if (clientMessageId != null && clientMessageId.isNotEmpty) {
        previousByClientId[clientMessageId] = message;
      }
    }

    final candidates = nextMessages.where(_isWhatsAppStatusMessage).toList();
    final visibleCandidates = candidates.length > 30
        ? candidates.skip(candidates.length - 30)
        : candidates;

    for (final message in visibleCandidates) {
      final nextStatus = _whatsAppStatusForDebug(message);
      if (nextStatus == null || nextStatus.isEmpty) continue;

      final externalMessageId =
          message.metadata['external_message_id']?.toString();
      final clientMessageId = message.metadata['client_message_id']?.toString();
      final previous = previousById[message.id] ??
          (externalMessageId != null
              ? previousByExternalId[externalMessageId]
              : null) ??
          (clientMessageId != null
              ? previousByClientId[clientMessageId]
              : null);
      final previousStatus =
          previous == null ? null : _whatsAppStatusForDebug(previous);

      if (previousStatus == nextStatus) continue;

      debugPrint(
        '🔎 [WhatsAppStatus] message=${_shortDebugId(message.id)} external=${_shortDebugId(externalMessageId)} client=${_shortDebugId(clientMessageId)} status=${previousStatus ?? 'none'}->$nextStatus created=${message.createdAt.toIso8601String()}',
      );
    }
  }

  void _pruneConfirmedOptimisticMessages(List<Message> serverMessages) {
    _optimisticMessages.removeWhere(
      (_, optimistic) => hasMatchingServerMessage(
        optimistic: optimistic,
        serverMessages: serverMessages,
      ),
    );
  }

  /// Quién del equipo le escribió directo a esta persona y no lo ha visto, el
  /// último. Un chat de tareas o de grupo no es alguien esperándola a ella.
  ({String from, DateTime at})? get teamMessageWaiting {
    Conversation? latest;
    for (final chat in _conversations) {
      if (!chat.isInternal ||
          chat.isGroup ||
          chat.unreadCount == 0 ||
          chat.lastMessageAt == null ||
          chat.lastMessageSenderId == _sessionUserId) {
        continue;
      }
      if (latest == null ||
          chat.lastMessageAt!.isAfter(latest.lastMessageAt!)) {
        latest = chat;
      }
    }
    if (latest == null) return null;
    final name = getChatTitle(latest).trim().split(RegExp(r'\s+')).first;
    return name.isEmpty ? null : (from: name, at: latest.lastMessageAt!);
  }

  /// Total unread messages across all conversations + pending requests
  int get totalUnreadCount => _conversations.fold(0, (sum, c) {
        // If it's a pending support chat, count it as at least 1 (even if unreadCount is 0 because user isn't participant)
        if (c.type == 'support' && c.status == 'pending') {
          return sum + (c.unreadCount > 0 ? c.unreadCount : 1);
        }
        return sum + c.unreadCount;
      });

  ChatProvider([
    TenantService? tenantService,
    this.inboxTransport = ChatInboxTransport.postgresChanges,
  ])  : _service = MessagingService(),
        _tenantService = tenantService ?? TenantService() {
    _messageReceiptRefreshCoalescer = MessageReceiptRefreshCoalescer(
      onRefresh: _refreshMessageReceipts,
    );
    _authStateSubscription =
        Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      final mustClearBeforeResolution =
          state.event == AuthChangeEvent.signedOut ||
              state.session?.user.id != _sessionUserId;
      // Another person signing in on this device must not open the previous
      // person's chats from disk.
      if (mustClearBeforeResolution) unawaited(_historyStore.clear());
      unawaited(
        synchronizeSessionScope(
          clearBeforeResolution: mustClearBeforeResolution,
        ),
      );
    });
    unawaited(synchronizeSessionScope());
  }

  /// Exercise the real inbox queue without opening sockets or reading a device.
  @visibleForTesting
  ChatProvider.forInbox(this._service, this._tenantService)
      : inboxTransport = ChatInboxTransport.tenantBroadcast {
    _messageReceiptRefreshCoalescer = MessageReceiptRefreshCoalescer(
      onRefresh: _refreshMessageReceipts,
    );
    _sessionReady = true;
    _dropReadAlertsAfterLoad = false;
  }

  /// Synchronizes all in-memory messaging state with the authenticated user and
  /// tenant. The provider deliberately survives route changes, so a session
  /// boundary must invalidate every cache and every asynchronous callback.
  Future<void> synchronizeSessionScope({
    bool clearBeforeResolution = false,
  }) async {
    if (_disposed) return;

    final resolutionEpoch = ++_sessionResolutionEpoch;
    final userId = _service.currentUserId;
    final userChanged = !_hasObservedSession || _sessionUserId != userId;

    if (userChanged || clearBeforeResolution) {
      _invalidateSessionState(nextUserId: userId);
    }
    _hasObservedSession = true;

    if (userId == null || userId.isEmpty) return;

    final tenantId =
        _tenantService.currentTenantId ?? await _tenantService.getTenantId();
    if (_disposed ||
        resolutionEpoch != _sessionResolutionEpoch ||
        _service.currentUserId != userId) {
      return;
    }

    final tenantChanged = _sessionReady && _sessionTenantId != tenantId;
    if (tenantChanged) {
      _invalidateSessionState(nextUserId: userId);
    }
    if (_sessionReady &&
        _sessionUserId == userId &&
        _sessionTenantId == tenantId) {
      return;
    }

    _sessionUserId = userId;
    _sessionTenantId = tenantId;
    _sessionReady = true;
    final epoch = _sessionEpoch;
    _contextHintCacheLoadFuture = _loadContextHintCache(
      epoch: epoch,
      userId: userId,
      tenantId: tenantId,
    );
    unawaited(_loadStaffNames(epoch));
    _initConversationsListener(epoch);
  }

  bool _isCurrentSession(int epoch) {
    return !_disposed && _sessionReady && epoch == _sessionEpoch;
  }

  void _cancelInboxRefreshes() {
    _conversationsRefreshTimer?.cancel();
    _conversationsRefreshTimer = null;
    _changedConversationIds.clear();
    _fullInboxScheduled = false;
    _pendingInboxRead = null;
    _isLoadingConversations = false;
    for (final waiter in [
      _activeConversationLoadCompleter,
      _pendingConversationRefreshCompleter,
    ]) {
      if (waiter != null && !waiter.isCompleted) waiter.complete();
    }
    _activeConversationLoadCompleter = null;
    _pendingConversationRefreshCompleter = null;
  }

  void _invalidateSessionState({required String? nextUserId}) {
    final previous = _sessionUserId;
    if (AuthService.changingShift &&
        previous != null &&
        previous != nextUserId &&
        (_composerDrafts.isNotEmpty || _composerAttachments.isNotEmpty)) {
      _composersOf[previous] = (
        texts: Map.of(_composerDrafts),
        files: Map.of(_composerAttachments),
      );
    }
    _composerDrafts.clear();
    _composerAttachments.clear();
    if (_composersOf.remove(nextUserId) case final kept?) {
      _composerDrafts.addAll(kept.texts);
      _composerAttachments.addAll(kept.files);
    }
    _offeredComposerAttachments.clear();
    _offeredComposerText.clear();
    _sessionEpoch += 1;
    _sessionReady = false;
    _sessionUserId = nextUserId;
    _sessionTenantId = null;

    _cancelInboxRefreshes();
    _messageReceiptRefreshCoalescer.clear();
    _messagesRetryTimer?.cancel();
    _contextHintCachePersistTimer?.cancel();
    _safetyRefreshTimer?.cancel();
    _safetyRefreshTimer = null;
    unawaited(_realtimeRecoverySubscription?.cancel() ?? Future<void>.value());
    _realtimeRecoverySubscription = null;
    _lastResyncAt = null;
    _safetyRefreshedAt = null;
    _topicRejoinResyncAt = null;
    _messagingTopicLive = false;
    _messagingBroadcastRefused = false;
    unawaited(_messagesSubscription?.cancel() ?? Future<void>.value());
    unawaited(_reactionsSubscription?.cancel() ?? Future<void>.value());
    unawaited(_notificationSubscription?.cancel() ?? Future<void>.value());
    final conversationsSubscription = _conversationsSubscription;
    if (conversationsSubscription != null) {
      unawaited(conversationsSubscription.unsubscribe());
    }
    final inboxBroadcastListener = _inboxBroadcastListener;
    _inboxBroadcastListener = null;
    if (inboxBroadcastListener != null) {
      unawaited(inboxBroadcastListener.cancel());
    }
    _messagesSubscription = null;
    _reactionsSubscription = null;
    _reactionsByMessageId = const {};
    _reactionsByConversation.clear();
    _notificationSubscription = null;
    _conversationsSubscription = null;

    _conversations = [];
    _activeMessages = [];
    _messageCacheByConversation.clear();
    _messageCacheOrder.clear();
    _messageTimelineRevisionByConversation.clear();
    _hasMoreMessagesByConversation.clear();
    _loadingOlderMessagesByConversation.clear();
    _olderMessagesErrorByConversation.clear();
    _messageStreamErrorByConversation.clear();
    _historyLoadEpochByConversation.clear();
    _historyCursorByConversation.clear();
    _conversationViewByOwner.clear();
    _visibleConversationOwnerOrder.clear();
    _didPrefetchInbox = false;
    _hasInboxSnapshot = false;
    _inboxType = null;
    _optimisticMessages.clear();
    _staffNames.clear();
    _conversationDrafts.clear();
    _metaConversationTransports.clear();
    _metaOutboundReceiptSnapshots.clear();
    _metaConversationTransportSnapshots.clear();
    _metaConversationStateErrors.clear();
    _metaConversationStateRefreshes.clear();
    _pendingMetaConversationStateRefreshes.clear();
    _conversationOpeningUnreadCounts.clear();
    _localReadAtByConversation.clear();
    _localReadMessageSequenceByConversation.clear();
    _lastReadSyncByConversation.clear();
    _lastReadSyncMessageIdByConversation.clear();
    _incomingConversationPreviews.clear();
    _outgoingConversationPreviews.clear();
    _recentIncomingNotificationKeys.clear();
    _recentIncomingNotificationKeyOrder.clear();
    _cachedContextHints.clear();
    _contextHintCacheTenantId = null;
    _contextHintCacheUserId = null;
    _activeConversationId = null;
    _isLoading = false;
    _contextHintCacheLoadFuture = null;
    _contextHintsRefreshFuture = null;
    _messagesRetryAttempt = 0;
    notifyListeners();
  }

  Future<void> _loadContextHintCache({
    required int epoch,
    required String userId,
    required String? tenantId,
  }) async {
    if (tenantId == null || tenantId.isEmpty || !_isCurrentSession(epoch)) {
      return;
    }

    _contextHintCacheUserId = userId;
    _contextHintCacheTenantId = tenantId;
    final cached = await _contextHintCache.read(
      tenantId: tenantId,
      userId: userId,
    );
    if (!_isCurrentSession(epoch)) return;
    _cachedContextHints
      ..clear()
      ..addAll(cached);

    if (_conversations.isNotEmpty && cached.isNotEmpty) {
      _conversations = _mergeCachedContextHints(_conversations);
      notifyListeners();
    }
  }

  void _scheduleContextHintCachePersist() {
    final tenantId = _contextHintCacheTenantId;
    final userId = _contextHintCacheUserId;
    if (tenantId == null || userId == null) return;
    final epoch = _sessionEpoch;

    _contextHintCachePersistTimer?.cancel();
    _contextHintCachePersistTimer = Timer(
      const Duration(milliseconds: 180),
      () {
        if (_isCurrentSession(epoch)) {
          unawaited(_persistContextHintCache(tenantId, userId));
        }
      },
    );
  }

  Future<void> _persistContextHintCache(
    String tenantId,
    String userId,
  ) async {
    try {
      await _contextHintCache.write(
        tenantId: tenantId,
        userId: userId,
        hints: Map.unmodifiable(_cachedContextHints),
      );
    } catch (error) {
      debugPrint('⚠️ Could not persist messaging context hints: $error');
    }
  }

  /// Los nombres del equipo. Salían de una lista de administración: a un
  /// mecánico le fallaba en cada lectura de la bandeja, y sin saber quién es del
  /// taller lo que contestaba un compañero parecía del cliente (R-330).
  Future<void> _loadStaffNames(int epoch) async {
    // La tienda, donde escribe un cliente, no la necesita.
    if (inboxTransport != ChatInboxTransport.tenantBroadcast) return;
    try {
      final names = await _service.staffNames();
      if (!_isCurrentSession(epoch) || names.isEmpty) return;
      _staffNames
        ..clear()
        ..addAll(names);
      notifyListeners();
    } catch (error) {
      debugPrint('Staff names unavailable: ${error.runtimeType}');
    }
  }

  /// Initialize listener for conversation list updates
  void _initConversationsListener(int epoch) {
    if (!_isCurrentSession(epoch)) return;
    // Keep the first inbox pass focused on badges and previews. Context chips
    // are useful, but they should not block message delivery feedback.
    loadConversations(refreshContextHints: false);

    final tenantId = _sessionTenantId;
    if (inboxTransport == ChatInboxTransport.tenantBroadcast &&
        tenantId != null &&
        tenantId.isNotEmpty) {
      unawaited(_initTenantBroadcastListener(epoch, tenantId));
    } else {
      _initPostgresChangesListener(epoch);
    }

    // Also listen to NotificationService for realtime alerts (triggers badge update)
    _notificationSubscription = NotificationService().onMessageReceived.listen(
      (message) {
        if (!_isCurrentSession(epoch)) return;
        applyIncomingNotification(message);
      },
    );

    // Un envío que la app no alcanzó a entregar antes de cerrarse sale ahora.
    unawaited(_replayPendingWhatsAppSends(epoch));
    unawaited(_resumeUnsentMessages(epoch));

    // A revived socket replays nothing: what arrived while it was dead is
    // read again.
    _realtimeRecoverySubscription =
        RealtimeHealth.instance.recoveries.listen((_) {
      if (!_isCurrentSession(epoch)) return;
      resyncAfterRealtimeGap(reason: 'socket revived');
    });

    // Red de seguridad: aunque el aviso en vivo funcione, una señal perdida
    // no puede dejar una bandeja atrasada mucho tiempo. Es una lectura de la
    // bandeja (~47 kB con 41 conversaciones) y sólo con la app al frente:
    // cada minuto y medio sin el tema en vivo, cada cinco con él. Cada 90 s
    // siempre eran ~960 lecturas al día en el computador del taller, que
    // queda abierto de noche (2026-10-31).
    _safetyRefreshTimer?.cancel();
    _safetyRefreshTimer = Timer.periodic(safetyRefreshInterval, (_) {
      if (!_isCurrentSession(epoch) || !_isApplicationForeground) return;
      final last = _safetyRefreshedAt;
      if (_messagingTopicLive &&
          last != null &&
          DateTime.now().difference(last) < liveSafetyRefreshInterval) {
        return;
      }
      _safetyRefreshedAt = DateTime.now();
      _scheduleConversationRefresh(const Duration(milliseconds: 50));
    });
  }

  bool _replayingPendingSends = false;

  /// Retries WhatsApp sends that never reached the server (see
  /// [WhatsAppPendingSendStore]). One the database refuses comes back to the
  /// operator as a prepared message in its chat, never silently lost.
  Future<void> _replayPendingWhatsAppSends(int epoch) async {
    if (_replayingPendingSends || !_isCurrentSession(epoch)) return;
    if (inboxTransport != ChatInboxTransport.tenantBroadcast) return;
    _replayingPendingSends = true;
    try {
      final refused = await WhatsAppService().replayPendingSends();
      if (!_isCurrentSession(epoch)) return;
      for (final send in refused) {
        final conversationId = send.conversationId;
        if (conversationId == null) continue;
        setConversationDraft(
          conversationId,
          send.text,
          title: 'Mensaje sin enviar',
          subtitle: 'WhatsApp no lo aceptó cuando volvió la conexión. '
              'Revísalo y envíalo de nuevo.',
        );
      }
    } catch (error) {
      debugPrint('⚠️ [ChatProvider] pending WhatsApp sends: $error');
    } finally {
      _replayingPendingSends = false;
    }
  }

  /// Hasta cuándo sale solo lo que quedó escrito. Después espera a la persona:
  /// de un día para otro, lo que dice puede ya no ir.
  static const Duration unsentGoesAloneFor = Duration(hours: 24);

  /// Lo que se escribió en un chat del equipo y no alcanzó a llegar antes de que
  /// se cerrara la app: vuelve a su chat, con su reloj, y sale.
  Future<void> _resumeUnsentMessages(int epoch) async {
    try {
      final left = await _service.messagesLeftToSend();
      for (final message in left) {
        if (!_isCurrentSession(epoch)) return;
        if (DateTime.now().difference(message.writtenAt) > unsentGoesAloneFor) {
          await _service.forgetUnsent(message);
          giveBackUnsent(message.conversationId, message.content);
          continue;
        }
        addOptimisticMessage(Message(
          id: message.key,
          conversationId: message.conversationId,
          senderId: _service.currentUserId,
          content: message.content,
          type: message.type,
          metadata: {...message.metadata, 'pending': true},
          createdAt: message.writtenAt,
          threadRootMessageId: message.threadRootMessageId,
          isMe: true,
        ));
        unawaited(_sendAgain(message, epoch));
      }
    } catch (error) {
      debugPrint('ℹ️ [ChatProvider] unsent messages: ${error.runtimeType}');
    }
  }

  @visibleForTesting
  Future<void> resumeUnsentMessages() => _resumeUnsentMessages(_sessionEpoch);

  Future<void> _sendAgain(OutgoingMessage message, int epoch) async {
    try {
      await _service.sendAgain(message);
      if (!_isCurrentSession(epoch)) return;
      updateMessageMetadataById(message.key, {'pending': false});
    } catch (error) {
      if (!_isCurrentSession(epoch)) return;
      debugPrint('❌ Unsent message refused: ${error.runtimeType}');
      removeMessageById(message.key);
      giveBackUnsent(message.conversationId, message.content,
          why: errorSentence(error));
    }
  }

  /// Lo que no salió queda a la vista en su chat, para usarlo o descartarlo.
  void giveBackUnsent(String conversationId, String text, {String? why}) =>
      addConversationDraft(
        conversationId,
        text,
        title: 'Quedó sin enviar',
        subtitle: why ?? 'No alcanzó a salir',
      );

  /// How often a foreground inbox re-reads itself even if Realtime is quiet.
  static const Duration safetyRefreshInterval = Duration(seconds: 90);

  /// The same, while the messaging topic is joined and delivering.
  static const Duration liveSafetyRefreshInterval = Duration(minutes: 5);

  /// A topic joined again this soon after the last join that re-read the
  /// inbox does not re-read it: a socket cut every 51 s by missed heartbeats
  /// read the inbox and the open conversation on every join (2026-10-31).
  /// What a short gap missed comes with the next safety refresh, in 90 s at
  /// most; the open conversation reads its own right away (`openChatStream`).
  static const Duration topicRejoinResyncSpacing = Duration(minutes: 5);

  /// Al chat abierto: el número del mensaje que la lista muestra y él no tiene.
  final StreamController<int> _openChatMissed =
      StreamController<int>.broadcast();

  /// La lista trae de ese chat un mensaje que él no tiene.
  void _catchUpOpenChat() {
    final id = _activeConversationId;
    if (id == null || _messagesSubscription == null) return;
    final listed = _conversations
        .where((chat) => chat.id == id)
        .firstOrNull
        ?.lastMessageSequence;
    final known = latestMessageByTimelineOrder(
            (_messageCacheByConversation[id] ?? const <Message>[])
                .where((message) => message.messageSequence != null))
        ?.messageSequence;
    if (listed != null && known != null && known < listed) {
      _openChatMissed.add(listed);
    }
  }

  /// Re-reads the inbox and the open conversation after Realtime was away.
  ///
  /// Broadcast no guarda lo que se envió mientras nadie escuchaba: un mensaje
  /// que llega con el socket caído, el Mac dormido o la app en segundo plano no
  /// vuelve a avisarse. Antes la bandeja sólo se ponía al día si llegaba OTRO
  /// aviso después; el 2026-10-08 la foto de un proveedor llegó al teléfono y
  /// no al escritorio. Ahora toda vuelta —el tema se une otra vez, el vigilante
  /// revive el socket, la app vuelve al frente— lee de nuevo.
  void resyncAfterRealtimeGap({required String reason}) {
    if (_disposed || !_sessionReady) return;
    final now = DateTime.now();
    final last = _lastResyncAt;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      return;
    }
    _lastResyncAt = now;
    _debugInboxSync('resync', details: {'reason': reason});
    unawaited(_replayPendingWhatsAppSends(_sessionEpoch));
    MessagingService.outbox.wake();
    _scheduleConversationRefresh(const Duration(milliseconds: 80));
    if (TeamChats.shared.on) unawaited(TeamChats.shared.start());
    final activeId = _activeConversationId;
    if (activeId != null) {
      // Un stream nuevo lee el timeline entero antes de escuchar.
      retryConversationMessages(activeId);
    }
  }

  /// Store customers and any session without a tenant profile keep the
  /// RLS-scoped postgres_changes inbox; it is also the fallback when the
  /// private Broadcast topic refuses the join.
  void _initPostgresChangesListener(int epoch) {
    if (!_isCurrentSession(epoch) || _conversationsSubscription != null) {
      return;
    }
    _conversationsSubscription = _service.subscribeToConversationsUpdates(
      () {
        if (!_isCurrentSession(epoch)) return;
        _scheduleConversationRefresh(const Duration(milliseconds: 80));
      },
      onMessageReceiptUpdate: (update) {
        if (!_isCurrentSession(epoch)) return;
        _applyRealtimeReceipt(update);
        _messageReceiptRefreshCoalescer.schedule(
          conversationId: update.conversationId,
          messageId: update.messageId,
        );
      },
    );
  }

  /// ERP staff inbox: one private Broadcast topic per tenant fed by the
  /// database (migration 20260916010000) instead of three unfiltered
  /// postgres_changes subscriptions. A receipt arrives without the row but
  /// with its status ([receiptSignalled]); the optimistic merge of the whole
  /// row stays on the postgres_changes path only.
  Future<void> _initTenantBroadcastListener(int epoch, String tenantId) async {
    var fellBack = false;
    var everSubscribed = false;
    var awayFromTopic = false;
    final listener = await _service.subscribeToTenantMessagingUpdates(
      tenantId: tenantId,
      onConversationUpdate: (id) {
        if (!_isCurrentSession(epoch) || fellBack) return;
        conversationChanged(id);
      },
      onUpdate: () {
        if (!_isCurrentSession(epoch) || fellBack) return;
        _scheduleConversationRefresh(const Duration(milliseconds: 80));
      },
      onTeamUpdate: (id, {required isReceipt}) {
        if (!_isCurrentSession(epoch) || fellBack) return;
        TeamChats.shared.changed(id, receipt: isReceipt);
      },
      onRead: (id, {through}) {
        if (!_isCurrentSession(epoch) || fellBack) return;
        conversationRead(id, through: through);
      },
      onMessageReceiptUpdate: (update) {
        if (!_isCurrentSession(epoch)) return;
        receiptSignalled(update);
      },
      onStatus: (status, error) {
        if (!_isCurrentSession(epoch) || fellBack) return;
        _messagingTopicLive = status == TenantBroadcastStatus.subscribed;
        if (status == TenantBroadcastStatus.subscribed) {
          final lastRejoinResync = _topicRejoinResyncAt;
          if (awayFromTopic &&
              (lastRejoinResync == null ||
                  DateTime.now().difference(lastRejoinResync) >=
                      topicRejoinResyncSpacing)) {
            _topicRejoinResyncAt = DateTime.now();
            resyncAfterRealtimeGap(reason: 'messaging topic joined again');
          } else if (awayFromTopic) {
            _safetyRefreshedAt = null;
          }
          everSubscribed = true;
          awayFromTopic = false;
          return;
        }
        awayFromTopic = true;
        // Una caída del socket también llega como «degraded», y el hub y el
        // SDK la reintentan solos. Caer a postgres_changes por eso volvía a
        // pagar RLS por cada cambio del WAL y, peor, era quitar y crear
        // canales justo cuando el SDK los recorre (ver RealtimeHealth). Sólo
        // un join rechazado de entrada —sin membresía, política revocada—
        // justifica el camino alternativo.
        if (status == TenantBroadcastStatus.degraded &&
            !everSubscribed &&
            isRefusedRealtimeJoin(error)) {
          // A refused join (no tenant membership, revoked policy) must not
          // leave the inbox blind: fall back to the RLS-scoped subscription.
          fellBack = true;
          _messagingBroadcastRefused = true;
          debugPrint(
            '💬 [ChatProvider] messaging broadcast degraded ($error); '
            'falling back to postgres_changes',
          );
          final current = _inboxBroadcastListener;
          _inboxBroadcastListener = null;
          if (current != null) unawaited(current.cancel());
          _initPostgresChangesListener(epoch);
          // The open conversation was listening to the same refused topic.
          final activeId = _activeConversationId;
          if (activeId != null) retryConversationMessages(activeId);
        }
      },
    );
    if (!_isCurrentSession(epoch) || fellBack) {
      await listener.cancel();
      return;
    }
    _inboxBroadcastListener = listener;
  }

  void applyIncomingNotification(RemoteMessage message) {
    final data = message.data;
    if (_isNonChatNotification(data)) return;

    final conversationId = _textValue(data['conversation_id']) ??
        _textValue(data['chat_id']) ??
        _conversationIdFromRoute(_textValue(data['route']));

    if (conversationId == null) {
      _scheduleConversationRefresh(const Duration(milliseconds: 80));
      return;
    }

    final content = _textValue(data['content']) ??
        _textValue(data['body']) ??
        message.notification?.body ??
        '';
    final createdAt = _dateValue(data['created_at']) ?? DateTime.now();
    final notificationKey = _incomingNotificationKey(
      message: message,
      data: data,
      conversationId: conversationId,
      content: content,
      createdAt: createdAt,
    );

    if (!_rememberIncomingNotificationKey(notificationKey)) {
      return;
    }

    // La lista ya lo trajo con la señal en vivo: pintarlo otra vez sumaría dos
    // sin leer, y pedirlo otra vez no trae nada.
    final sequence = _intValue(data['message_sequence']);
    final messageId = _textValue(data['id']) ?? _textValue(data['message_id']);
    final listed =
        _conversations.where((chat) => chat.id == conversationId).firstOrNull;
    if (listed != null &&
        (messageId != null && messageId == listed.lastMessageId ||
            sequence != null &&
                sequence <= (listed.lastMessageSequence ?? 0))) {
      return;
    }

    _applyIncomingMessagePreview(
      conversationId: conversationId,
      content: content,
      messageType: _textValue(data['type']) ?? 'text',
      senderId: _textValue(data['sender_id']),
      direction: _textValue(data['message_direction']),
      externalStatus: _textValue(data['external_status']),
      createdAt: createdAt,
      messageSequence: sequence,
    );

    // Con la señal en vivo, ella ya pidió este chat y viene en camino.
    if (_messagingTopicLive && _inboxAwaits(conversationId)) return;
    conversationChanged(conversationId);
  }

  /// La lista todavía no trae lo último de ese chat: se está leyendo, o está
  /// por leerse.
  bool _inboxAwaits(String id) {
    if (_fullInboxScheduled || _changedConversationIds.contains(id)) {
      return true;
    }
    if (!_isLoadingConversations) return false;
    final pending = _pendingInboxRead;
    return (_readingInboxIds?.contains(id) ?? true) ||
        pending != null && (pending.ids?.contains(id) ?? true);
  }

  bool _isNonChatNotification(Map<String, dynamic> data) {
    final notificationType = _textValue(data['notification_type']);
    final type = _textValue(data['type']);
    final route = _textValue(data['route']);
    return notificationType == 'mail' || type == 'mail' || route == '/mail';
  }

  String? _conversationIdFromRoute(String? route) {
    if (route == null || route.isEmpty) return null;
    final uri = Uri.tryParse(route);
    return uri?.queryParameters['conversation'];
  }

  String _incomingNotificationKey({
    required RemoteMessage message,
    required Map<String, dynamic> data,
    required String conversationId,
    required String content,
    required DateTime createdAt,
  }) {
    final explicitId = _textValue(data['id']) ??
        _textValue(data['message_id']) ??
        message.messageId;
    if (explicitId != null && explicitId.isNotEmpty) return explicitId;
    return [
      conversationId,
      _textValue(data['sender_id']) ?? '',
      createdAt.toIso8601String(),
      content,
    ].join('|');
  }

  bool _rememberIncomingNotificationKey(String key) {
    if (!_recentIncomingNotificationKeys.add(key)) return false;
    _recentIncomingNotificationKeyOrder.add(key);
    while (_recentIncomingNotificationKeyOrder.length > 80) {
      final oldest = _recentIncomingNotificationKeyOrder.removeAt(0);
      _recentIncomingNotificationKeys.remove(oldest);
    }
    return true;
  }

  void _applyIncomingMessagePreview({
    required String conversationId,
    required String content,
    required String messageType,
    required String? senderId,
    required String? direction,
    required String? externalStatus,
    required DateTime createdAt,
    required int? messageSequence,
  }) {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) return;

    final old = _conversations[index];
    final isCurrentUserSender =
        senderId != null && senderId == _service.currentUserId;
    // Lo que escribe un compañero a un cliente sale de Viñabike: no es un
    // mensaje entrante ni suma no leídos.
    final isBusinessSender = isCurrentUserSender ||
        (old.isSupport && senderId != null && isTenantStaffUser(senderId));
    final isIncoming =
        messageType != 'system' && direction != 'outbound' && !isBusinessSender;
    final shouldIncrementUnread =
        isIncoming && !isConversationVisible(conversationId);
    final existingPreview = _incomingConversationPreviews[conversationId];
    final nextUnreadCount = shouldIncrementUnread
        ? _maxInt(
            old.unreadCount + 1,
            (existingPreview?.unreadCount ?? 0) + 1,
          )
        : old.unreadCount;
    final nextDirection = direction ??
        (isCurrentUserSender
            ? 'outbound'
            : old.isSupport
                ? 'inbound'
                : null);

    if (shouldIncrementUnread) {
      _localReadAtByConversation.remove(conversationId);
      _localReadMessageSequenceByConversation.remove(conversationId);
      _lastReadSyncByConversation.remove(conversationId);
      _lastReadSyncMessageIdByConversation.remove(conversationId);
      _outgoingConversationPreviews.remove(conversationId);
      _incomingConversationPreviews[conversationId] =
          _IncomingConversationPreview(
        content: content,
        messageType: messageType,
        direction: nextDirection,
        externalStatus: externalStatus,
        createdAt: createdAt,
        messageSequence: messageSequence,
        receivedAt: DateTime.now(),
        unreadCount: nextUnreadCount,
      );
    } else if (isConversationVisible(conversationId) || isCurrentUserSender) {
      _incomingConversationPreviews.remove(conversationId);
    }

    _conversations[index] = Conversation(
      id: old.id,
      type: old.type,
      channel: old.channel,
      isGroup: old.isGroup,
      counterpartyType: old.counterpartyType,
      status: old.status,
      title: old.title,
      contextType: old.contextType,
      contextId: old.contextId,
      updatedAt: createdAt,
      lastMessageAt: createdAt,
      staffLastReadAt: old.staffLastReadAt,
      staffLastReadMessageSequence: old.staffLastReadMessageSequence,
      lastMessageId: old.lastMessageId,
      lastMessageSequence: messageSequence ?? old.lastMessageSequence,
      lastMessageContent: content.isNotEmpty ? content : old.lastMessageContent,
      lastMessageType: messageType,
      lastMessageMetadata: old.lastMessageMetadata,
      lastMessageIsMine: isCurrentUserSender,
      lastMessageSenderId: senderId,
      lastMessageDirection: nextDirection,
      lastMessageExternalStatus:
          externalStatus ?? old.lastMessageExternalStatus,
      unreadCount: nextUnreadCount,
      participantIds: old.participantIds,
      createdBy: old.createdBy,
      creatorName: old.creatorName,
      contextHint: old.contextHint,
      taskThreadContexts: old.taskThreadContexts,
    );

    _sortConversationsByRecentActivity();
    notifyListeners();
  }

  void _sortConversationsByRecentActivity() {
    _conversations.sort(Conversation.compareActivity);
  }

  /// Broadcast, a push and the local read cursor often describe the same chat.
  /// Use one bounded window so a busy conversation cannot starve another.
  void conversationChanged(String id) {
    if (!_sessionReady || _disposed) return;
    // Un chat del equipo trae además sus vistos y sus preguntas. Uno que la
    // lista todavía no conoce puede ser del equipo.
    if (_conversations.where((chat) => chat.id == id).firstOrNull
        case Conversation(isInternal: true) || null when id.isNotEmpty) {
      TeamChats.shared.changed(id);
    }
    if (id.isEmpty || inboxTransport != ChatInboxTransport.tenantBroadcast) {
      _scheduleConversationRefresh();
      return;
    }
    _changedConversationIds.add(id);
    _startInboxTimer(const Duration(milliseconds: 80));
  }

  /// Alguien leyó ese chat. En uno del equipo sin nada por leer aquí, fue la
  /// otra persona: cambian los vistos, no la bandeja.
  ///
  /// En uno con clientes lo leído es de todo el taller, y el aviso dice hasta
  /// qué mensaje ([through]): el «sin leer» se borra sin volver a pedirlo.
  void conversationRead(String id, {int? through}) {
    if (!_sessionReady || _disposed) return;
    final chat = _conversations.where((chat) => chat.id == id).firstOrNull;
    if (chat == null) return conversationChanged(id);
    if (chat.isInternal) {
      return chat.unreadCount == 0
          ? TeamChats.shared.changed(id)
          : conversationChanged(id);
    }
    if (through == null) return;
    final last = chat.lastMessageSequence ?? 0;
    final awaits = _inboxAwaits(id);
    // Leyeron uno que aquí no está ni viene en camino: su aviso se perdió.
    if (through > last && !awaits) return conversationChanged(id);
    if (through >= last) {
      _markConversationLocallyRead(
        id,
        readAt: chat.lastMessageAt,
        readThroughMessageSequence: through,
      );
    } else if (chat.unreadCount > 0 || awaits) {
      conversationChanged(id);
    }
  }

  void _scheduleConversationRefresh([
    Duration delay = const Duration(milliseconds: 80),
  ]) {
    if (!_sessionReady || _disposed) return;
    _fullInboxScheduled = true;
    _startInboxTimer(delay);
  }

  void _startInboxTimer(Duration delay) {
    final epoch = _sessionEpoch;
    _conversationsRefreshTimer ??= Timer(delay, () {
      _conversationsRefreshTimer = null;
      if (!_isCurrentSession(epoch)) return;
      final full = _fullInboxScheduled;
      final ids = Set<String>.of(_changedConversationIds);
      _fullInboxScheduled = false;
      _changedConversationIds.clear();
      if (full) {
        unawaited(
            loadConversations(type: _inboxType, refreshContextHints: false));
      } else if (ids.isNotEmpty) {
        unawaited(_readInbox(_InboxRead(ids: ids, hints: false)));
      }
    });
  }

  /// Avanzó el visto de un mensaje que salió. El aviso dice en qué quedó: se
  /// pinta con eso, y sólo se lee si no alcanza.
  void receiptSignalled(MessageReceiptRealtimeUpdate update) {
    if (!_sessionReady || _disposed || _paintReceipt(update)) return;
    _messageReceiptRefreshCoalescer.schedule(
      conversationId: update.conversationId,
      messageId: update.messageId,
    );
  }

  /// Falso si hay que leerlo: falló, no avanzó (cambió otra cosa del mensaje) o
  /// la lista todavía no lo trae.
  bool _paintReceipt(MessageReceiptRealtimeUpdate update) {
    final id = update.conversationId;
    final status = update.externalStatus;
    if (!isPlainReceipt(status)) return false;
    final at = _conversations.indexWhere((chat) => chat.id == id);
    final chat = at == -1 ? null : _conversations[at];
    final isLast = chat?.lastMessageId == update.messageId;
    if (isLast) {
      if (receiptRank(status) <= receiptRank(chat?.lastMessageExternalStatus)) {
        return false;
      }
    } else {
      final number = update.messageSequence;
      if (number == null ||
          _inboxAwaits(id) ||
          _outgoingConversationPreviews.containsKey(id)) {
        return false;
      }
      // Más nuevo que el último de la lista: el aviso de ese mensaje se perdió.
      if (number > (chat?.lastMessageSequence ?? 0)) conversationChanged(id);
    }
    // El chat abierto oye sus propios vistos (`openChatStream`).
    final cached = _activeConversationId == id
        ? null
        : _cachedMessageLocation(update.messageId);
    if (cached case (final messages, final index)) {
      final painted = paintedReceipt(messages[index], status);
      if (painted == null) return false;
      messages[index] = painted;
    }
    if (isLast) _conversations[at] = paintedInboxReceipt(chat!, status);
    if (isLast || cached != null) notifyListeners();
    return true;
  }

  /// Paints a provider receipt straight from the realtime row, on the bubble
  /// and on the inbox tile. The coalesced server read that follows stays
  /// authoritative, but it costs 1.0–1.25 s of round trips (measured
  /// 2026-09-03); the double check must not wait for it.
  void _applyRealtimeReceipt(MessageReceiptRealtimeUpdate update) {
    if (update.record.isEmpty) return;
    final Message message;
    try {
      message = Message.fromJson(
        Map<String, dynamic>.from(update.record),
        currentUserId: _service.currentUserId,
      );
    } catch (_) {
      return;
    }

    Message merge(Message existing) => Message(
          id: existing.id,
          conversationId: existing.conversationId,
          senderId: existing.senderId ?? message.senderId,
          content: message.content,
          type: message.type,
          metadata: Map<String, dynamic>.from(existing.metadata)
            ..addAll(message.metadata),
          createdAt: existing.createdAt,
          messageSequence: existing.messageSequence ?? message.messageSequence,
          threadRootMessageId:
              existing.threadRootMessageId ?? message.threadRootMessageId,
          isMe: existing.isMe,
        );

    var changed = false;
    final cached = _cachedMessageLocation(message.id);
    if (cached != null) {
      cached.$1[cached.$2] = merge(cached.$1[cached.$2]);
      changed = true;
    }
    final activeIndex = _activeMessages.indexWhere((m) => m.id == message.id);
    if (activeIndex != -1) {
      _activeMessages = List<Message>.of(_activeMessages)
        ..[activeIndex] = merge(_activeMessages[activeIndex]);
      changed = true;
    }

    var tile = false;
    final index =
        _conversations.indexWhere((c) => c.id == message.conversationId);
    if (index != -1) {
      final old = _conversations[index];
      final clientMessageId = message.metadata['client_message_id']?.toString();
      final preview = _outgoingConversationPreviews[message.conversationId];
      final previewOwns = preview != null &&
          clientMessageId != null &&
          preview.clientMessageId == clientMessageId;
      final sequenceOwns = old.lastMessageSequence != null &&
          message.messageSequence != null &&
          message.messageSequence! >= old.lastMessageSequence!;
      tile = old.lastMessageId == message.id || previewOwns || sequenceOwns;
      if (tile) {
        _conversations[index] = projectLatestMessageReceipt(old, message);
        if (previewOwns) {
          _outgoingConversationPreviews.remove(message.conversationId);
        }
        changed = true;
      }
    }

    _debugInboxSync(
      'messageReceipts:realtime',
      conversationId: message.conversationId,
      messageId: message.id,
      details: {
        'status': update.externalStatus,
        'bubble': cached != null || activeIndex != -1,
        'tile': tile,
      },
    );
    if (changed) notifyListeners();
  }

  Future<void> _refreshMessageReceipts(
    MessageReceiptRefreshBatch batch,
  ) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch) || batch.isEmpty) return;

    final conversationIds = batch.keys.toSet();
    final messageIds = batch.values.expand((ids) => ids).toSet();
    final startedAt = DateTime.now();
    _debugInboxSync(
      'messageReceipts:start',
      details: {
        'conversations': conversationIds.length,
        'messages': messageIds.length,
      },
    );

    try {
      final results = await Future.wait<dynamic>([
        _service.getMessagesByIds(messageIds),
        _service.getLatestMessagesForConversations(conversationIds),
      ]);
      if (!_isCurrentSession(operationEpoch)) return;

      final refreshedMessages = results[0] as Map<String, Message>;
      final latestMessages = results[1] as Map<String, Message>;
      var changed = false;

      for (final conversationId in conversationIds) {
        final cached = _messageCacheByConversation[conversationId];
        if (cached == null) continue;
        final receiptRows = refreshedMessages.values.where(
          (message) => message.conversationId == conversationId,
        );
        if (receiptRows.isEmpty) continue;
        _debugLogWhatsAppStatusChanges(receiptRows.toList(growable: false));
        final preserveFullHistory = _activeConversationId == conversationId;
        _cacheMessages(
          conversationId,
          mergeMessageTimelinesMonotonically(
            olderSnapshot: cached,
            currentTimeline: receiptRows,
            limit: preserveFullHistory ? null : _recentMessageCacheLimit,
          ),
          preserveFullHistory: preserveFullHistory,
        );
        changed = true;
      }

      if (refreshedMessages.isNotEmpty) {
        _pruneConfirmedOptimisticMessages(refreshedMessages.values.toList());
      }

      for (final entry in latestMessages.entries) {
        final conversationId = entry.key;
        final latest = entry.value;
        final index = _conversations.indexWhere(
          (conversation) => conversation.id == conversationId,
        );
        if (index == -1) continue;

        final old = _conversations[index];
        _conversations[index] = projectLatestMessageReceipt(
          old,
          latest,
        );

        final preview = _outgoingConversationPreviews[conversationId];
        final latestClientMessageId =
            latest.metadata['client_message_id']?.toString();
        if (preview != null &&
            latestClientMessageId == preview.clientMessageId) {
          _outgoingConversationPreviews.remove(conversationId);
        }
        changed = true;
      }

      if (changed) notifyListeners();
      _debugInboxSync(
        'messageReceipts:applied',
        startedAt: startedAt,
        details: {
          'receiptRows': refreshedMessages.length,
          'latestRows': latestMessages.length,
          'changed': changed,
        },
      );
    } catch (error) {
      if (!_isCurrentSession(operationEpoch)) return;
      _debugInboxSync(
        'messageReceipts:error',
        startedAt: startedAt,
        details: {'error': error},
      );
      // A later receipt or opening the conversation will read the canonical
      // server row. Do not replace this focused path with a high-volume reload.
    }
  }

  /// Get display title for a conversation
  String getChatTitle(Conversation c) {
    // For support chats, use customer name
    if (c.type == 'support') {
      final hintedSupplier = c.contextHint?.supplierLabel;
      if (c.isSupplierConversation &&
          hintedSupplier != null &&
          hintedSupplier.isNotEmpty) {
        // La empresa y, cuando se sabe, la persona: dos hilos del mismo
        // proveedor con distinto vendedor se veían idénticos en la bandeja.
        final person = c.contextHint?.contactPersonName?.trim();
        if (person == null || person.isEmpty) return hintedSupplier;
        // Un contacto desactivado conserva su hilo, pero ya no es a quien se
        // le escribe: la bandeja lo dice en el título.
        final former = c.contextHint?.contactPersonIsActive == false;
        return former
            ? '$hintedSupplier · $person (anterior)'
            : '$hintedSupplier · $person';
      }
      if (c.creatorName != null && c.creatorName!.isNotEmpty) {
        return c.creatorName ?? 'Cliente';
      }
      final hintedCustomer = c.contextHint?.customerLabel;
      if (hintedCustomer != null && hintedCustomer.isNotEmpty) {
        return hintedCustomer;
      }
      if (c.title != null && c.title!.trim().isNotEmpty) {
        return c.title!.trim();
      }
      return 'Cliente';
    }

    if (c.title != null && c.title!.isNotEmpty) return c.title ?? '';

    // Internal chat - find other participant
    final myId = _service.currentUserId;
    final otherId = c.participantIds.firstWhere(
      (id) => id != myId,
      orElse: () => '',
    );

    if (otherId.isEmpty) return 'Chat Personal';

    return _staffNames[otherId] ?? 'Usuario Desconocido';
  }

  void setConversationDraft(
    String conversationId,
    String draft, {
    String title = 'Mensaje preparado',
    String subtitle = 'Nada se ha enviado todavía.',
  }) {
    if (_disposed) return;
    final trimmed = draft.trim();
    if (trimmed.isEmpty) return;
    _conversationDrafts[conversationId] = ConversationDraft(
      body: trimmed,
      title: title,
      subtitle: subtitle,
    );
    notifyListeners();
  }

  /// Suma [draft] a lo que ya estaba preparado para ese chat. Pedirlo otra vez no
  /// lo escribe dos veces.
  void addConversationDraft(
    String conversationId,
    String draft, {
    required String title,
    String subtitle = 'Sin enviar',
  }) {
    final text = draft.trim();
    final before = _conversationDrafts[conversationId]?.body ?? '';
    if (before.contains(text)) return;
    setConversationDraft(
      conversationId,
      before.isEmpty ? text : '$before\n\n$text',
      title: title,
      subtitle: subtitle,
    );
  }

  ConversationDraft? getConversationDraft(String conversationId) {
    return _conversationDrafts[conversationId];
  }

  int get composerSession => _sessionEpoch;

  List<PendingChatAttachment> getComposerAttachments(String conversationId) =>
      List.unmodifiable(_composerAttachments[conversationId] ?? const []);

  void saveComposerAttachments(
      String conversationId, List<PendingChatAttachment> attachments,
      {required int session}) {
    if (_disposed || session != _sessionEpoch) return;
    if (attachments.isEmpty) {
      _composerAttachments.remove(conversationId);
    } else {
      _composerAttachments[conversationId] = List.of(attachments);
    }
  }

  /// Archivos —y, al reenviar, el texto de los mensajes— que llegan desde
  /// fuera del chat para el compositor de [conversationId]: el menú
  /// «Compartir» del teléfono o «Reenviar» desde otro chat.
  ///
  /// **Por qué no van por [saveComposerAttachments].** Si ese chat ya está
  /// abierto, su `ChatWindow` no vuelve a leer el borrador guardado y al
  /// cerrarse lo sobrescribe con lo que tenía. Una oferta la toma el
  /// compositor visible, una sola vez, y la suma a lo que ya había. Elegir el
  /// chat nunca envía: el operador revisa, escribe y aprieta enviar.
  void offerComposerAttachments(
    String conversationId,
    List<PendingChatAttachment> attachments, {
    String? text,
  }) {
    final offeredText = text?.trim() ?? '';
    if (_disposed || (attachments.isEmpty && offeredText.isEmpty)) return;
    if (attachments.isNotEmpty) {
      _offeredComposerAttachments[conversationId] = [
        ...?_offeredComposerAttachments[conversationId],
        ...attachments,
      ];
    }
    if (offeredText.isNotEmpty) {
      final previous = _offeredComposerText[conversationId];
      _offeredComposerText[conversationId] =
          previous == null ? offeredText : '$previous\n\n$offeredText';
    }
    notifyListeners();
  }

  bool hasOfferedComposerAttachments(String conversationId) =>
      _offeredComposerAttachments.containsKey(conversationId) ||
      _offeredComposerText.containsKey(conversationId);

  /// Lo entrega UNA vez.
  List<PendingChatAttachment> takeOfferedComposerAttachments(
    String conversationId,
  ) =>
      _offeredComposerAttachments.remove(conversationId) ?? const [];

  /// Lo entrega UNA vez.
  String? takeOfferedComposerText(String conversationId) =>
      _offeredComposerText.remove(conversationId);

  /// Abre —o encuentra— el chat de WhatsApp con un teléfono sin escribir nada
  /// ni cambiar el chat activo: el destino de «Compartir» o «Reenviar» a un
  /// cliente o proveedor que todavía no tiene chat. Devuelve el id **sólo si
  /// ya está en [conversations]**: la bandeja dibuja únicamente lo que tiene
  /// ahí, y `loadConversations` se traga sus errores. Un chat creado que no
  /// llegó a la lista es un error para quien llama, que conserva los archivos.
  Future<String> openWhatsAppConversationForHandoff({
    required String phoneNumber,
    required String contactName,
    String? customerId,
    String? contextType,
    String? contextId,
  }) async {
    final operationEpoch = _sessionEpoch;
    final conversationId = await _service.openWhatsAppSupportConversation(
      phoneNumber: phoneNumber,
      contactName: contactName,
      customerId: customerId,
      contextType: contextType,
      contextId: contextId,
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      if (!_isCurrentSession(operationEpoch)) {
        throw StateError('La sesión cambió. No se abrió el chat.');
      }
      if (_conversations.any((c) => c.id == conversationId)) {
        return conversationId;
      }
      await loadConversations(refreshContextHints: true);
    }
    if (!_isCurrentSession(operationEpoch)) {
      throw StateError('La sesión cambió. No se abrió el chat.');
    }
    if (_conversations.any((c) => c.id == conversationId)) {
      return conversationId;
    }
    throw StateError(
      'El chat quedó creado, pero la bandeja no lo cargó. Revisa la conexión '
      'e intenta de nuevo.',
    );
  }

  /// Loads the inbox until it lists [conversationId] (two reads at most) and
  /// says whether it did. A notification or a share can name a thread before
  /// the list that carries it arrived.
  Future<bool> ensureConversationListed(String conversationId) async {
    bool listed() => _conversations.any((c) => c.id == conversationId);
    // Al arrancar en frío la sesión todavía se está resolviendo.
    for (var wait = 0; wait < 15 && !_sessionReady && !_disposed; wait++) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      if (_disposed || !_sessionReady) return false;
      if (listed()) return true;
      await loadConversations(refreshContextHints: false);
    }
    return !_disposed && listed();
  }

  /// Por chat de WhatsApp: el número del hilo y cuándo escribió por última
  /// vez ese contacto (la ventana de 24 h en la que Meta deja mandar archivos
  /// sin plantilla).
  Future<Map<String, ({String? phone, DateTime? lastInboundAt})>>
      whatsAppBindingSummaries(Iterable<String> conversationIds) =>
          _service.getWhatsAppBindingSummaries(conversationIds);

  /// Cuántos archivos esperan en la oferta de [conversationId].
  int offeredComposerAttachmentCount(String conversationId) =>
      _offeredComposerAttachments[conversationId]?.length ?? 0;

  ChatComposerDraft? getComposerDraft(String conversationId) =>
      _composerDrafts[conversationId];

  /// Storage only: typing and disposal must not rebuild the provider's tree.
  void saveComposerDraft(String conversationId, ChatComposerDraft draft,
      {required int session}) {
    if (_disposed || session != _sessionEpoch) return;
    if (draft.text.isEmpty && draft.reply == null) {
      _composerDrafts.remove(conversationId);
    } else {
      _composerDrafts[conversationId] = draft;
    }
  }

  int takeOpeningUnreadCount(String conversationId, {int fallback = 0}) {
    return _conversationOpeningUnreadCounts.remove(conversationId) ?? fallback;
  }

  String? takeConversationDraft(String conversationId) {
    final draft = _conversationDrafts.remove(conversationId);
    if (draft != null) notifyListeners();
    return draft?.body;
  }

  void clearConversationDraft(String conversationId) {
    if (_disposed) return;
    if (_conversationDrafts.remove(conversationId) != null) {
      notifyListeners();
    }
  }

  /// All reads, including explicit reloads, share the same session queue.
  Future<void> loadConversations({
    String? type,
    bool refreshContextHints = true,
  }) {
    // A full snapshot requested after a signal covers that signal. A later
    // signal starts a fresh batch even while this request is still in flight.
    _conversationsRefreshTimer?.cancel();
    _conversationsRefreshTimer = null;
    _fullInboxScheduled = false;
    _changedConversationIds.clear();
    return _readInbox(_InboxRead(type: type, hints: refreshContextHints));
  }

  Future<void> _readInbox(_InboxRead request) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    if (_isLoadingConversations) {
      _pendingInboxRead = _pendingInboxRead?.merge(request) ?? request;
      final pendingCompleter =
          _pendingConversationRefreshCompleter ??= Completer<void>();
      return pendingCompleter.future;
    }

    _isLoadingConversations = true;
    final active = Completer<void>();
    _activeConversationLoadCompleter = active;
    final startedAt = DateTime.now();
    final ids = _hasInboxSnapshot ? request.ids : null;
    final type = request.ids == null ? request.type : _inboxType;
    _readingInboxIds = ids;
    try {
      // The device and the server can answer independently. Only the merge
      // needs both, and only within the session that started the read.
      final cachedHints = _contextHintCacheLoadFuture;
      final newConversations = ids == null
          ? await _service.getConversations(
              type: type,
              includeContextHints: request.hints,
            )
          : await _service.getConversationsByIds(
              ids,
              type: type,
              includeContextHints: request.hints,
            );
      await cachedHints;
      if (!_isCurrentSession(operationEpoch)) return;

      if (ids == null) {
        _hasInboxSnapshot = true;
        _inboxType = type;
        if (request.hints) _replaceCachedContextHints(newConversations);
      } else {
        // An absent requested row left this inbox. No inference about any
        // other id is valid, including its unread count and cached context.
        final missing =
            ids.difference(newConversations.map((c) => c.id).toSet());
        for (final id in missing) {
          _cachedContextHints.remove(id);
          _incomingConversationPreviews.remove(id);
          _outgoingConversationPreviews.remove(id);
        }
        for (final row in newConversations) {
          final hint = row.contextHint;
          if (hint != null) _cachedContextHints[row.id] = hint;
        }
        if (missing.isNotEmpty || request.hints) {
          _scheduleContextHintCachePersist();
        }
      }
      final rows = _applyOutgoingConversationPreviews(
        _applyIncomingConversationPreviews(
          _applyLocalReadOverrides(
            _mergeCachedContextHints(
              _keepFresherLocalLastMessage(newConversations),
            ),
          ),
        ),
      );
      _conversations = [
        if (ids != null)
          for (final c in _conversations)
            if (!ids.contains(c.id)) c,
        ...rows,
      ];
      _sortConversationsByRecentActivity();
      _debugInboxSync(
        'loadConversations:applied',
        startedAt: startedAt,
        details: {
          'rows': rows.length,
          'requested': ids?.length ?? 'all',
          'refreshContextHints': request.hints,
        },
      );
      notifyListeners();
      _catchUpOpenChat();
      if (ids == null && _isCurrentSession(operationEpoch)) {
        _dropAlertsOfReadConversationsIfDue();
        unawaited(_prefetchRecentConversations(operationEpoch));
        if (_staffNames.isEmpty) await _loadStaffNames(operationEpoch);
      }
    } catch (error) {
      if (!_isCurrentSession(operationEpoch)) return;
      _debugInboxSync('loadConversations:error',
          startedAt: startedAt, details: {'error': error});
      // An unavailable RPC or failed batch is never a deletion. Reconcile
      // once through the complete read; its own failure cannot loop.
      if (ids != null) {
        final recovery = _InboxRead(type: type, hints: request.hints);
        _pendingInboxRead = _pendingInboxRead?.merge(recovery) ?? recovery;
      }
    } finally {
      if (!active.isCompleted) active.complete();
      if (_isCurrentSession(operationEpoch)) {
        _isLoadingConversations = false;
        _activeConversationLoadCompleter = null;
        final pending = _pendingInboxRead;
        final pendingCompleter = _pendingConversationRefreshCompleter;
        _pendingInboxRead = null;
        _pendingConversationRefreshCompleter = null;
        if (pending != null) {
          unawaited(_readInbox(pending).whenComplete(() {
            if (pendingCompleter != null && !pendingCompleter.isCompleted) {
              pendingCompleter.complete();
            }
          }));
        }
      }
    }
  }

  Future<void> _prefetchRecentConversations(int operationEpoch) async {
    if (!_isCurrentSession(operationEpoch) ||
        _didPrefetchInbox ||
        _conversations.isEmpty) {
      return;
    }
    _didPrefetchInbox = true;
    // Pick the first three once per session. Eviction is not a new request.
    final candidates = _conversations.take(3).toList(growable: false);
    for (final conversation in candidates) {
      if (!_isCurrentSession(operationEpoch)) return;
      if (!_conversations.any((row) => row.id == conversation.id) ||
          _messageCacheByConversation.containsKey(conversation.id) ||
          _activeConversationId == conversation.id ||
          isConversationVisible(conversation.id)) {
        continue;
      }
      final revisionAtRequest =
          _messageTimelineRevisionByConversation[conversation.id] ?? 0;
      try {
        final messages = await _service.getRecentMessages(conversation.id);
        if (!_isCurrentSession(operationEpoch)) return;
        final revisionNow =
            _messageTimelineRevisionByConversation[conversation.id] ?? 0;
        if (messages.isNotEmpty &&
            revisionNow == revisionAtRequest &&
            _conversations.any((row) => row.id == conversation.id) &&
            _activeConversationId != conversation.id &&
            !isConversationVisible(conversation.id)) {
          final merged = mergeMessageTimelinesMonotonically(
            olderSnapshot: messages,
            currentTimeline:
                _messageCacheByConversation[conversation.id] ?? const [],
          );
          _cacheMessages(conversation.id, merged);
          notifyListeners();
        }
      } catch (error) {
        if (!_isCurrentSession(operationEpoch)) return;
        debugPrint(
          '⚠️ Could not preload conversation ${conversation.id}: $error',
        );
      }
    }
  }

  /// Refresh only the derived job, bike, invoice, and supplier context.
  /// Repeated callers share one authoritative refresh.
  Future<void> refreshConversationContextHints() {
    final activeRefresh = _contextHintsRefreshFuture;
    if (activeRefresh != null) return activeRefresh;

    final refresh = _refreshConversationContextHints();
    _contextHintsRefreshFuture = refresh;
    unawaited(
      refresh.whenComplete(() {
        if (identical(_contextHintsRefreshFuture, refresh)) {
          _contextHintsRefreshFuture = null;
        }
      }),
    );
    return refresh;
  }

  Future<void> _refreshConversationContextHints() async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    final activeConversationLoad = _activeConversationLoadCompleter?.future;
    if (activeConversationLoad != null) await activeConversationLoad;
    if (!_isCurrentSession(operationEpoch)) return;
    if (_conversations.isEmpty) {
      await loadConversations(refreshContextHints: false);
    }
    if (!_isCurrentSession(operationEpoch)) return;

    final snapshot = List<Conversation>.of(_conversations);
    if (snapshot.isEmpty) return;
    final snapshotIds = snapshot.map((conversation) => conversation.id).toSet();
    final startedAt = DateTime.now();
    _debugInboxSync(
      'refreshContextHints:start',
      details: {'rows': snapshot.length},
    );

    try {
      final hints = await _service.getConversationContextHints(snapshot);
      if (!_isCurrentSession(operationEpoch)) return;
      var changed = false;
      _conversations = _conversations.map((conversation) {
        if (!snapshotIds.contains(conversation.id)) return conversation;
        final hint = hints[conversation.id];
        // A missing row can also mean one of the best-effort enrichment reads
        // failed. Keep the last truthful hint until the server returns an
        // explicit replacement (including a customer-only hint).
        if (hint == null) return conversation;
        if (mapEquals(
          conversation.contextHint?.toJson(),
          hint.toJson(),
        )) {
          return conversation;
        }
        changed = true;
        return _withContextHint(conversation, hint);
      }).toList(growable: false);

      for (final entry in hints.entries) {
        _cachedContextHints[entry.key] = entry.value;
      }
      _scheduleContextHintCachePersist();
      if (changed) notifyListeners();
      _debugInboxSync(
        'refreshContextHints:applied',
        startedAt: startedAt,
        details: {'rows': hints.length, 'changed': changed},
      );
    } catch (error) {
      if (!_isCurrentSession(operationEpoch)) return;
      _debugInboxSync(
        'refreshContextHints:error',
        startedAt: startedAt,
        details: {'error': error},
      );
      debugPrint('❌ Error refreshing conversation context hints: $error');
    }
  }

  void _replaceCachedContextHints(List<Conversation> conversations) {
    final conversationIds =
        conversations.map((conversation) => conversation.id).toSet();
    _cachedContextHints.removeWhere(
      (conversationId, _) => !conversationIds.contains(conversationId),
    );
    for (final conversation in conversations) {
      final hint = conversation.contextHint;
      if (hint != null) {
        _cachedContextHints[conversation.id] = hint;
      }
    }
    _scheduleContextHintCachePersist();
  }

  List<Conversation> _mergeCachedContextHints(
    List<Conversation> conversations,
  ) {
    final currentById = {
      for (final conversation in _conversations) conversation.id: conversation,
    };

    return conversations.map((conversation) {
      if (conversation.contextHint != null) return conversation;

      final current = currentById[conversation.id];
      final cachedHint =
          current?.contextHint ?? _cachedContextHints[conversation.id];
      // Lightweight reads omit contact names too. An unlinked chat still
      // has a name even if it never had a job or customer hint.
      final creator = conversation.creatorName ??
          (current?.createdBy == conversation.createdBy
              ? current?.creatorName
              : null);
      if (cachedHint == null && creator == conversation.creatorName) {
        return conversation;
      }

      return _withContextHint(
        conversation,
        cachedHint,
        creatorName: creator,
      );
    }).toList(growable: false);
  }

  Conversation _withContextHint(
    Conversation conversation,
    ConversationContextHint? contextHint, {
    String? creatorName,
  }) {
    return Conversation(
      id: conversation.id,
      type: conversation.type,
      channel: conversation.channel,
      isGroup: conversation.isGroup,
      counterpartyType: conversation.counterpartyType,
      status: conversation.status,
      title: conversation.title,
      contextType: conversation.contextType,
      contextId: conversation.contextId,
      updatedAt: conversation.updatedAt,
      lastMessageAt: conversation.lastMessageAt,
      staffLastReadAt: conversation.staffLastReadAt,
      staffLastReadMessageSequence: conversation.staffLastReadMessageSequence,
      lastMessageId: conversation.lastMessageId,
      lastMessageSequence: conversation.lastMessageSequence,
      lastMessageContent: conversation.lastMessageContent,
      lastMessageType: conversation.lastMessageType,
      lastMessageMetadata: conversation.lastMessageMetadata,
      lastMessageIsMine: conversation.lastMessageIsMine,
      lastMessageSenderId: conversation.lastMessageSenderId,
      lastMessageDirection: conversation.lastMessageDirection,
      lastMessageExternalStatus: conversation.lastMessageExternalStatus,
      unreadCount: conversation.unreadCount,
      participantIds: conversation.participantIds,
      createdBy: conversation.createdBy,
      creatorName: creatorName ?? conversation.creatorName,
      contextHint: contextHint,
      taskThreadContexts: conversation.taskThreadContexts,
    );
  }

  /// Suspends visible-thread ownership while the application is not in the
  /// foreground. A resume waits for a rendered frame before reusing the last
  /// host report, so background Realtime events can never be acknowledged as
  /// read merely because an IndexedStack branch remains mounted.
  /// The first inbox read and the first after each return to the foreground
  /// also clear alerts of chats the team already read.
  bool _dropReadAlertsAfterLoad = true;

  void _dropAlertsOfReadConversationsIfDue() {
    if (!_dropReadAlertsAfterLoad || !_isApplicationForeground) return;
    _dropReadAlertsAfterLoad = false;
    final readThrough = <String, int>{
      for (final conversation in _conversations)
        if (conversation.unreadCount == 0 && conversation.status != 'pending')
          // Con clientes y proveedores lo leído es de todos y tiene su marca; en
          // un chat del equipo, sin nada por leer se leyó hasta el último.
          if (conversation.isSupport
                  ? conversation.staffLastReadMessageSequence
                  : conversation.lastMessageSequence
              case final sequence?)
            conversation.id: sequence,
    };
    unawaited(
      NotificationService().dropAlertsForReadConversations(readThrough),
    );
  }

  void setApplicationForeground(bool isForeground) {
    if (_disposed || _isApplicationForeground == isForeground) return;

    _isApplicationForeground = isForeground;
    final foregroundEpoch = ++_applicationForegroundEpoch;
    if (!isForeground) {
      _awaitingForegroundFrame = false;
      notifyListeners();
      return;
    }

    _awaitingForegroundFrame = true;
    notifyListeners();
    // Volver al frente es la vuelta más común: el teléfono suspende la app y
    // el Mac duerme. El socket pudo morir sin que el SDK lo notara.
    _dropReadAlertsAfterLoad = true;
    unawaited(RealtimeHealth.instance.check(appResumed: true));
    resyncAfterRealtimeGap(reason: 'application foreground');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed ||
          !_isApplicationForeground ||
          foregroundEpoch != _applicationForegroundEpoch) {
        return;
      }

      _awaitingForegroundFrame = false;
      notifyListeners();
      final conversationId = _activeConversationId;
      if (conversationId != null && isConversationVisible(conversationId)) {
        unawaited(refreshMetaConversationState(conversationId));
        _markActiveConversationReadIfNeeded(
          conversationId,
          _messageCacheByConversation[conversationId] ?? const [],
        );
      }
    });
  }

  /// Registers a concrete timeline host. Only hosts reported as visible may
  /// clear unread state or suppress an incoming notification. This is crucial
  /// because workspace routers remain mounted inside an IndexedStack.
  void updateConversationView({
    required Object owner,
    required String conversationId,
    required bool visible,
  }) {
    final previousConversation = _conversationViewByOwner[owner];
    _conversationViewByOwner[owner] = conversationId;
    if (visible) {
      if (_isApplicationForeground) {
        _awaitingForegroundFrame = false;
      }
      _visibleConversationOwnerOrder
        ..remove(owner)
        ..add(owner);
      if (_activeConversationId != conversationId ||
          _messagesSubscription == null) {
        setActiveConversation(conversationId);
      } else {
        _markActiveConversationReadIfNeeded(
          conversationId,
          _messageCacheByConversation[conversationId] ?? const [],
        );
      }
      return;
    }

    final wasForeground = _visibleConversationOwnerOrder.isNotEmpty &&
        identical(_visibleConversationOwnerOrder.last, owner);
    _visibleConversationOwnerOrder.remove(owner);
    if (wasForeground && _visibleConversationOwnerOrder.isNotEmpty) {
      final restoredOwner = _visibleConversationOwnerOrder.last;
      final restoredConversation = _conversationViewByOwner[restoredOwner];
      if (restoredConversation != null) {
        setActiveConversation(restoredConversation);
      }
    }
    if (previousConversation != null &&
        previousConversation != conversationId &&
        !isConversationVisible(previousConversation)) {
      _trimMessageCache();
    }
  }

  void detachConversationView(Object owner) {
    final conversationId = _conversationViewByOwner.remove(owner);
    final wasForeground = _visibleConversationOwnerOrder.isNotEmpty &&
        identical(_visibleConversationOwnerOrder.last, owner);
    _visibleConversationOwnerOrder.remove(owner);
    if (wasForeground && _visibleConversationOwnerOrder.isNotEmpty) {
      final restoredOwner = _visibleConversationOwnerOrder.last;
      final restoredConversation = _conversationViewByOwner[restoredOwner];
      if (restoredConversation != null) {
        setActiveConversation(restoredConversation);
      }
    }
    if (conversationId != null &&
        _activeConversationId == conversationId &&
        !isConversationVisible(conversationId)) {
      _messagesSubscription?.cancel();
      _messagesSubscription = null;
      _isLoading = false;
      _compactConversationHistory(conversationId);
    }
    _trimMessageCache();
  }

  /// Hands the on-device tail to a chat whose memory cache is empty, unless
  /// the live stream got there first. The stream's snapshot then merges over
  /// these rows exactly as it merges over the memory cache.
  Future<void> _restoreConversationHistory(String conversationId) async {
    final epoch = _sessionEpoch;
    final restored = await _historyStore.read(
      conversationId,
      currentUserId: _service.currentUserId,
    );
    if (_disposed ||
        !_isCurrentSession(epoch) ||
        restored.isEmpty ||
        (_messageCacheByConversation[conversationId]?.isNotEmpty ?? false)) {
      return;
    }
    _cacheMessages(conversationId, restored, preserveFullHistory: true);
    if (_activeConversationId == conversationId) {
      _isLoading = false;
    }
    notifyListeners();
  }

  void _cacheMessages(
    String conversationId,
    List<Message> messages, {
    bool preserveFullHistory = false,
  }) {
    final bounded =
        !preserveFullHistory && messages.length > _recentMessageCacheLimit
            ? messages.sublist(messages.length - _recentMessageCacheLimit)
            : List<Message>.of(messages);
    _messageCacheByConversation[conversationId] = bounded;
    _historyStore.scheduleWrite(conversationId, bounded);
    _messageTimelineRevisionByConversation[conversationId] =
        (_messageTimelineRevisionByConversation[conversationId] ?? 0) + 1;
    _messageCacheOrder
      ..remove(conversationId)
      ..add(conversationId);
    if (_activeConversationId == conversationId) {
      _activeMessages = bounded;
    }
    _trimMessageCache();
  }

  void _compactConversationHistory(String conversationId) {
    final cached = _messageCacheByConversation[conversationId];
    final truncated =
        cached != null && cached.length > _recentMessageCacheLimit;
    if (truncated) {
      _messageCacheByConversation[conversationId] = cached.sublist(
        cached.length - _recentMessageCacheLimit,
      );
    }
    if (_activeConversationId == conversationId) {
      _activeMessages =
          _messageCacheByConversation[conversationId] ?? const <Message>[];
    }
    if (truncated) {
      _hasMoreMessagesByConversation.remove(conversationId);
      _historyCursorByConversation.remove(conversationId);
    }
    _loadingOlderMessagesByConversation.remove(conversationId);
    _olderMessagesErrorByConversation.remove(conversationId);
    _historyLoadEpochByConversation[conversationId] =
        (_historyLoadEpochByConversation[conversationId] ?? 0) + 1;
  }

  void _trimMessageCache() {
    const maxCachedConversations = 12;
    while (_messageCacheOrder.length > maxCachedConversations) {
      final candidate = _messageCacheOrder.first;
      if (candidate == _activeConversationId ||
          isConversationVisible(candidate)) {
        _messageCacheOrder
          ..removeAt(0)
          ..add(candidate);
        if (_messageCacheOrder.every(
          (id) => id == _activeConversationId || isConversationVisible(id),
        )) {
          break;
        }
        continue;
      }
      _messageCacheOrder.removeAt(0);
      _messageCacheByConversation.remove(candidate);
      _messageTimelineRevisionByConversation.remove(candidate);
      _hasMoreMessagesByConversation.remove(candidate);
      _loadingOlderMessagesByConversation.remove(candidate);
      _olderMessagesErrorByConversation.remove(candidate);
      _messageStreamErrorByConversation.remove(candidate);
      _historyLoadEpochByConversation.remove(candidate);
      _historyCursorByConversation.remove(candidate);
    }
  }

  /// Lo que alguien contestó desde el aviso de este chat en el teléfono y no
  /// salió, para revisarlo y mandarlo desde aquí.
  Future<void> _bringUnsentReply(String conversationId) async {
    // El teléfono la entrega una vez: antes de la sesión se perdería.
    if (!_isCurrentSession(_sessionEpoch)) return;
    final text = await AndroidChatNotices.takeUnsent(conversationId);
    if (text == null) return;
    addConversationDraft(
      conversationId,
      text,
      title: 'Quedó sin enviar',
      subtitle: 'Escrito desde el aviso',
    );
  }

  /// Open a conversation and subscribe to updates
  void setActiveConversation(String conversationId) {
    unawaited(_bringUnsentReply(conversationId));
    if (_activeConversationId == conversationId) {
      unawaited(refreshMetaConversationState(conversationId));
      if (_messagesSubscription == null) {
        _isLoading = _activeMessages.isEmpty;
        notifyListeners();
        _subscribeToActiveMessages(conversationId);
      }
      return;
    }

    final previousConversationId = _activeConversationId;
    if (previousConversationId != null) {
      _compactConversationHistory(previousConversationId);
    }

    _activeConversationId = conversationId;
    _activeMessages =
        _messageCacheByConversation[conversationId] ?? <Message>[];
    _isLoading = _activeMessages.isEmpty;
    notifyListeners();
    if (_activeMessages.isEmpty) {
      unawaited(_restoreConversationHistory(conversationId));
    }

    // Keep the unread badge until the visible message stream confirms the chat
    // is actually open. This prevents stale selections in compact panels from
    // marking coworker/customer replies as read too early.
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index != -1) {
      final old = _conversations[index];
      if (old.unreadCount > 0) {
        _conversationOpeningUnreadCounts[conversationId] = old.unreadCount;
      } else {
        _conversationOpeningUnreadCounts.remove(conversationId);
      }
    }

    // 1. Unsubscribe from old message stream
    _messagesRetryTimer?.cancel();
    _messagesRetryAttempt = 0;
    _messagesSubscription?.cancel();

    // 2. Subscribe to new message stream
    _subscribeToActiveMessages(conversationId);
    unawaited(refreshMetaConversationState(conversationId));
  }

  MetaMessagingService get _resolvedMetaMessagingService =>
      _metaMessagingService ??= MetaMessagingService();

  /// Rehydrates durable, unresolved Meta sends and the authoritative reply
  /// window when a conversation opens or the application resumes.
  Future<void> refreshMetaConversationState(String conversationId) {
    final existing = _metaConversationStateRefreshes[conversationId];
    if (existing != null) {
      _pendingMetaConversationStateRefreshes.add(conversationId);
      return existing;
    }

    final conversation = _conversations
        .where((candidate) => candidate.id == conversationId)
        .firstOrNull;
    if (!_sessionReady || conversation?.isMetaMessaging != true) {
      return Future<void>.value();
    }

    late final Future<void> refresh;
    refresh = _loadMetaConversationState(
      conversation: conversation!,
      operationEpoch: _sessionEpoch,
    );
    _metaConversationStateRefreshes[conversationId] = refresh;
    unawaited(
      refresh.whenComplete(() {
        if (identical(
          _metaConversationStateRefreshes[conversationId],
          refresh,
        )) {
          _metaConversationStateRefreshes.remove(conversationId);
          if (!_disposed) notifyListeners();
          if (_pendingMetaConversationStateRefreshes.remove(conversationId) &&
              !_disposed) {
            unawaited(refreshMetaConversationState(conversationId));
          }
        }
      }),
    );
    return refresh;
  }

  Future<void> _loadMetaConversationState({
    required Conversation conversation,
    required int operationEpoch,
  }) async {
    List<MetaOutboundSendReceipt>? receipts;
    MetaConversationTransport? transport;
    var receiptsFailed = false;
    var transportFailed = false;

    try {
      receipts = await _resolvedMetaMessagingService.listOutboundSendReceipts(
        conversationId: conversation.id,
      );
    } catch (error) {
      receiptsFailed = true;
      debugPrint(
        '[MetaRecovery] receipt_read_failed errorType=${error.runtimeType}',
      );
    }

    try {
      final loadedTransport =
          await _resolvedMetaMessagingService.getConversationTransport(
        conversationId: conversation.id,
      );
      if (loadedTransport.provider != conversation.channel) {
        throw const FormatException('Meta transport provider mismatch');
      }
      transport = loadedTransport;
    } catch (error) {
      transportFailed = true;
      debugPrint(
        '[MetaRecovery] window_read_failed errorType=${error.runtimeType}',
      );
    }

    if (!_isCurrentSession(operationEpoch)) return;

    var changed = false;
    if (receipts != null) {
      changed = _reconcileMetaOutboundReceipts(
            conversation: conversation,
            receipts: receipts,
          ) ||
          changed;
      changed = _metaOutboundReceiptSnapshots.add(conversation.id) || changed;
    } else {
      changed =
          _metaOutboundReceiptSnapshots.remove(conversation.id) || changed;
    }
    if (transport != null) {
      final previous = _metaConversationTransports[conversation.id];
      _metaConversationTransports[conversation.id] = transport;
      changed = previous?.provider != transport.provider ||
          previous?.replyWindowExpiresAt != transport.replyWindowExpiresAt ||
          previous?.canReply != transport.canReply ||
          changed;
      changed =
          _metaConversationTransportSnapshots.add(conversation.id) || changed;
    } else {
      changed = _metaConversationTransportSnapshots.remove(conversation.id) ||
          changed;
    }

    final nextError = switch ((receiptsFailed, transportFailed)) {
      (true, true) =>
        'No se pudieron verificar los envíos pendientes ni la ventana de Meta.',
      (true, false) =>
        'No se pudieron verificar los envíos pendientes de Meta.',
      (false, true) => 'No se pudo verificar la ventana de respuesta de Meta.',
      (false, false) => null,
    };
    final previousError = _metaConversationStateErrors[conversation.id];
    if (nextError == null) {
      changed = _metaConversationStateErrors.remove(conversation.id) != null ||
          changed;
    } else if (previousError != nextError) {
      _metaConversationStateErrors[conversation.id] = nextError;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  bool _reconcileMetaOutboundReceipts({
    required Conversation conversation,
    required List<MetaOutboundSendReceipt> receipts,
  }) {
    final unresolved = receipts
        .where((receipt) => receipt.shouldRecover)
        .toList(growable: false);
    final unresolvedClientIds =
        unresolved.map((receipt) => receipt.clientMessageId).toSet();
    var changed = false;

    _optimisticMessages.removeWhere((_, message) {
      final shouldRemove = message.conversationId == conversation.id &&
          message.metadata['recovered_outbound_attempt'] == true &&
          !unresolvedClientIds.contains(
            message.metadata['client_message_id']?.toString(),
          );
      changed = changed || shouldRemove;
      return shouldRemove;
    });

    for (final receipt in unresolved) {
      MapEntry<String, Message>? existingEntry;
      for (final entry in _optimisticMessages.entries) {
        if (entry.value.conversationId == conversation.id &&
            entry.value.metadata['client_message_id']?.toString() ==
                receipt.clientMessageId) {
          existingEntry = entry;
          break;
        }
      }

      final recovered = buildRecoveredMetaAttemptMessage(
        receipt: receipt,
        channel: conversation.channel,
        currentUserId: _service.currentUserId,
        optimisticMessageId: existingEntry?.key,
        existingMetadata: existingEntry?.value.metadata ?? const {},
      );
      _optimisticMessages[recovered.id] = recovered;

      _optimisticMessages.removeWhere((id, message) {
        if (id == recovered.id || message.conversationId != conversation.id) {
          return false;
        }
        return message.metadata['client_message_id']?.toString() ==
            receipt.clientMessageId;
      });
      changed = true;
    }

    final serverMessages =
        _messageCacheByConversation[conversation.id] ?? const <Message>[];
    final optimisticCountBeforePrune = _optimisticMessages.length;
    _pruneConfirmedOptimisticMessages(serverMessages);
    return changed || _optimisticMessages.length != optimisticCountBeforePrune;
  }

  void clearActiveConversation({
    String? conversationId,
    bool notify = true,
  }) {
    if (_activeConversationId == null) return;
    if (conversationId != null && _activeConversationId != conversationId) {
      return;
    }
    final activeId = _activeConversationId;
    if (activeId != null && isConversationVisible(activeId)) return;

    if (activeId != null) {
      _compactConversationHistory(activeId);
    }

    _messagesRetryTimer?.cancel();
    _messagesRetryAttempt = 0;
    _messagesSubscription?.cancel();
    _messagesSubscription = null;
    _reactionsSubscription?.cancel();
    _reactionsSubscription = null;
    _reactionsByMessageId = const {};

    _activeConversationId = null;
    _activeMessages = [];
    _isLoading = false;
    if (notify) {
      notifyListeners();
    }
  }

  /// Reacciones del mensaje, ya agrupadas por emoji y sabiendo si el usuario
  /// actual está dentro.
  List<MessageReactionGroup> reactionGroupsFor(String messageId) {
    final reactions = _reactionsByMessageId[messageId];
    if (reactions == null || reactions.isEmpty) {
      return const <MessageReactionGroup>[];
    }
    return MessageReactionGroup.group(
      reactions,
      currentUserId: _service.currentUserId,
    );
  }

  /// El emoji con el que el usuario actual reaccionó a este mensaje, si hay.
  String? myReactionFor(String messageId) {
    final userId = _service.currentUserId;
    if (userId == null) return null;
    for (final reaction in _reactionsByMessageId[messageId] ?? const []) {
      if (reaction.reactorUserId == userId) return reaction.emoji;
    }
    return null;
  }

  /// Pone, reemplaza o quita la reacción del usuario sobre un mensaje.
  ///
  /// Tocar el mismo emoji que ya pusiste la retira, como en WhatsApp. El
  /// chip se pinta en el acto con la reacción del usuario y el servidor
  /// confirma detrás; si rechaza la escritura —permisos, o Meta no aceptó la
  /// reacción— el estado anterior vuelve y el error sube al que llamó.
  Future<void> toggleMyReaction({
    required Message message,
    required String emoji,
  }) async {
    // Tocar el emoji que ya pusiste lo retira, como en WhatsApp.
    final isRemoval = myReactionFor(message.id) == emoji;
    final userId = _service.currentUserId;

    final index =
        _conversations.indexWhere((c) => c.id == message.conversationId);
    final conversation = index == -1 ? null : _conversations[index];

    final previousReactions =
        List<MessageReaction>.of(_reactionsByMessageId[message.id] ?? const []);
    final previousOverride = _pendingReactionOverrides[message.id];
    final hadOverride = _pendingReactionOverrides.containsKey(message.id);
    if (userId != null) {
      _pendingReactionOverrides[message.id] = isRemoval ? null : emoji;
      _applyMyReactionLocally(
        messageId: message.id,
        userId: userId,
        emoji: isRemoval ? null : emoji,
      );
      notifyListeners();
    }

    try {
      // En una conversación de WhatsApp la reacción tiene que llegarle al
      // contacto. Escribirla sólo en nuestra base mostraría en el ERP algo
      // que el proveedor nunca vio, que es peor que no tener la función.
      if (conversation != null && conversation.isWhatsApp) {
        await _service.sendWhatsAppReaction(
          message: message,
          emoji: isRemoval ? '' : emoji,
        );
      } else if (isRemoval) {
        await _service.removeMyReaction(messageId: message.id);
      } else {
        await _service.setMyReaction(
          messageId: message.id,
          conversationId: message.conversationId,
          emoji: emoji,
        );
      }
    } catch (_) {
      if (hadOverride) {
        _pendingReactionOverrides[message.id] = previousOverride;
      } else {
        _pendingReactionOverrides.remove(message.id);
      }
      if (_activeConversationId == message.conversationId) {
        final restored =
            Map<String, List<MessageReaction>>.from(_reactionsByMessageId);
        if (previousReactions.isEmpty) {
          restored.remove(message.id);
        } else {
          restored[message.id] = previousReactions;
        }
        _reactionsByMessageId = restored;
        _reactionsByConversation[message.conversationId] = restored;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Rewrites my entry for [messageId] in the reactions in memory.
  void _applyMyReactionLocally({
    required String messageId,
    required String userId,
    required String? emoji,
  }) {
    final updated =
        Map<String, List<MessageReaction>>.from(_reactionsByMessageId);
    final others = (updated[messageId] ?? const <MessageReaction>[])
        .where((reaction) => reaction.reactorUserId != userId)
        .toList();
    if (emoji != null) {
      others.add(
        MessageReaction(
          id: 'local-$messageId-$userId',
          messageId: messageId,
          emoji: emoji,
          reactorUserId: userId,
          createdAt: DateTime.now(),
        ),
      );
    }
    if (others.isEmpty) {
      updated.remove(messageId);
    } else {
      updated[messageId] = others;
    }
    _reactionsByMessageId = updated;
    final conversationId = _activeConversationId;
    if (conversationId != null) {
      _reactionsByConversation[conversationId] = updated;
    }
  }

  /// A server snapshot that still lacks a reaction I set a moment ago keeps
  /// my version; one that carries it (or its removal) settles the override.
  Map<String, List<MessageReaction>> _overlayPendingReactions(
    Map<String, List<MessageReaction>> grouped,
  ) {
    final userId = _service.currentUserId;
    if (userId == null || _pendingReactionOverrides.isEmpty) return grouped;
    final merged = Map<String, List<MessageReaction>>.from(grouped);
    for (final entry in List.of(_pendingReactionOverrides.entries)) {
      final messageId = entry.key;
      final expected = entry.value;
      final serverMine = (grouped[messageId] ?? const <MessageReaction>[])
          .where((reaction) => reaction.reactorUserId == userId)
          .map((reaction) => reaction.emoji)
          .firstOrNull;
      if (serverMine == expected) {
        _pendingReactionOverrides.remove(messageId);
        continue;
      }
      final others = (grouped[messageId] ?? const <MessageReaction>[])
          .where((reaction) => reaction.reactorUserId != userId)
          .toList();
      if (expected != null) {
        others.add(
          MessageReaction(
            id: 'local-$messageId-$userId',
            messageId: messageId,
            emoji: expected,
            reactorUserId: userId,
            createdAt: DateTime.now(),
          ),
        );
      }
      if (others.isEmpty) {
        merged.remove(messageId);
      } else {
        merged[messageId] = others;
      }
    }
    return merged;
  }

  /// The tenant whose Broadcast topics feed the open conversation, or null
  /// when this session reads it through the RLS-scoped stream: a store
  /// customer, or staff whose join the server refused.
  String? get _staffStreamTenantId {
    if (inboxTransport != ChatInboxTransport.tenantBroadcast) return null;
    if (_messagingBroadcastRefused) return null;
    final tenantId = _sessionTenantId;
    return tenantId == null || tenantId.isEmpty ? null : tenantId;
  }

  void _subscribeToActiveReactions(String conversationId, int operationEpoch) {
    _reactionsSubscription?.cancel();
    _reactionsByMessageId =
        _reactionsByConversation[conversationId] ?? const {};
    _reactionsSubscription = _service
        .getReactionsStream(conversationId, staffTenantId: _staffStreamTenantId)
        .listen(
      (snapshot) {
        // Un evento tardío de una conversación que ya se cerró no debe pintar
        // reacciones sobre la que está abierta.
        if (!_isCurrentSession(operationEpoch) ||
            _activeConversationId != conversationId) {
          return;
        }
        final grouped = _overlayPendingReactions(snapshot);
        _reactionsByConversation[conversationId] = grouped;
        _reactionsByMessageId = grouped;
        notifyListeners();
      },
      onError: (Object error) {
        debugPrint('Error en el realtime de reacciones: $error');
      },
    );
  }

  void _subscribeToActiveMessages(String conversationId) {
    if (_activeConversationId != conversationId) return;
    final operationEpoch = _sessionEpoch;
    _subscribeToActiveReactions(conversationId, operationEpoch);

    _messagesRetryTimer?.cancel();
    _messagesSubscription?.cancel();

    try {
      _messagesSubscription = _service
          .getMessagesStream(conversationId,
              staffTenantId: _staffStreamTenantId,
              missed: _openChatMissed.stream)
          .listen(
        (messages) {
          if (!_isCurrentSession(operationEpoch) ||
              _activeConversationId != conversationId) {
            return;
          }

          _messagesRetryTimer?.cancel();
          _messagesRetryAttempt = 0;
          _debugLogWhatsAppStatusChanges(messages);
          _pruneConfirmedOptimisticMessages(messages);
          final cached =
              _messageCacheByConversation[conversationId] ?? const <Message>[];
          final merged = mergeMessageTimelinesMonotonically(
            olderSnapshot: cached,
            currentTimeline: messages,
            limit: null,
          );
          final knownHasMore = _hasMoreMessagesByConversation[conversationId];
          final oldestStreamSequence = oldestDurableMessageSequence(messages);
          if (knownHasMore == null) {
            final streamPageIsFull =
                messages.length >= MessagingService.recentMessageStreamLimit;
            _hasMoreMessagesByConversation[conversationId] =
                streamPageIsFull && oldestStreamSequence != null;
            if (streamPageIsFull && oldestStreamSequence == null) {
              _olderMessagesErrorByConversation[conversationId] =
                  _missingHistoryCursorMessage;
            }
          } else if (messages.length <
              MessagingService.recentMessageStreamLimit) {
            _hasMoreMessagesByConversation[conversationId] = false;
          }
          if (!_historyCursorByConversation.containsKey(conversationId) &&
              oldestStreamSequence != null) {
            _historyCursorByConversation[conversationId] = oldestStreamSequence;
          }
          if (oldestStreamSequence != null &&
              _olderMessagesErrorByConversation[conversationId] ==
                  _missingHistoryCursorMessage) {
            _olderMessagesErrorByConversation.remove(conversationId);
            _hasMoreMessagesByConversation[conversationId] =
                messages.length >= MessagingService.recentMessageStreamLimit;
          }
          _messageStreamErrorByConversation.remove(conversationId);
          _cacheMessages(
            conversationId,
            merged,
            preserveFullHistory: true,
          );
          _isLoading = false;
          _markActiveConversationReadIfNeeded(conversationId, merged);
          unawaited(refreshMetaConversationState(conversationId));
          notifyListeners();
        },
        onError: (error) {
          if (_isCurrentSession(operationEpoch)) {
            _handleMessageStreamError(conversationId, error);
          }
        },
      );
    } catch (error) {
      if (_isCurrentSession(operationEpoch)) {
        _handleMessageStreamError(conversationId, error);
      }
    }
  }

  /// Loads the next older immutable page without changing the selected chat.
  /// A session, conversation or request-epoch change discards the late result.
  Future<void> loadOlderMessages(String conversationId) async {
    if (!_sessionReady || _activeConversationId != conversationId) return;
    if (_loadingOlderMessagesByConversation[conversationId] == true ||
        _hasMoreMessagesByConversation[conversationId] == false) {
      return;
    }

    final current =
        _messageCacheByConversation[conversationId] ?? const <Message>[];
    if (current.isEmpty) return;

    final beforeSequence = _historyCursorByConversation[conversationId] ??
        oldestDurableMessageSequence(current);
    if (beforeSequence == null) {
      _hasMoreMessagesByConversation[conversationId] = false;
      _olderMessagesErrorByConversation[conversationId] =
          _missingHistoryCursorMessage;
      notifyListeners();
      return;
    }

    final operationEpoch = _sessionEpoch;
    final requestEpoch =
        (_historyLoadEpochByConversation[conversationId] ?? 0) + 1;
    _historyLoadEpochByConversation[conversationId] = requestEpoch;
    _loadingOlderMessagesByConversation[conversationId] = true;
    _olderMessagesErrorByConversation.remove(conversationId);
    notifyListeners();

    try {
      final page = await _service.getMessagesBefore(
        conversationId,
        beforeSequence: beforeSequence,
      );
      if (!_isCurrentSession(operationEpoch) ||
          _activeConversationId != conversationId ||
          _historyLoadEpochByConversation[conversationId] != requestEpoch) {
        return;
      }

      final latestTimeline =
          _messageCacheByConversation[conversationId] ?? const <Message>[];
      final merged = mergeMessageTimelinesMonotonically(
        olderSnapshot: page.messages,
        currentTimeline: latestTimeline,
        limit: null,
      );
      final nextCursor = page.nextBeforeSequence;
      if (nextCursor != null) {
        final currentCursor = _historyCursorByConversation[conversationId];
        _historyCursorByConversation[conversationId] =
            currentCursor == null || nextCursor < currentCursor
                ? nextCursor
                : currentCursor;
      }
      if (_hasMoreMessagesByConversation[conversationId] != false) {
        _hasMoreMessagesByConversation[conversationId] =
            page.hasMore && nextCursor != null && nextCursor < beforeSequence;
      }
      _cacheMessages(
        conversationId,
        merged,
        preserveFullHistory: true,
      );
    } catch (error) {
      if (!_isCurrentSession(operationEpoch) ||
          _activeConversationId != conversationId ||
          _historyLoadEpochByConversation[conversationId] != requestEpoch) {
        return;
      }
      debugPrint('❌ Error loading older messages: $error');
      _olderMessagesErrorByConversation[conversationId] =
          customerChatOlderFailed;
    } finally {
      if (_isCurrentSession(operationEpoch) &&
          _historyLoadEpochByConversation[conversationId] == requestEpoch) {
        _loadingOlderMessagesByConversation.remove(conversationId);
        notifyListeners();
      }
    }
  }

  Future<void> retryOlderMessages(String conversationId) {
    _olderMessagesErrorByConversation.remove(conversationId);
    _hasMoreMessagesByConversation[conversationId] = true;
    return loadOlderMessages(conversationId);
  }

  void retryConversationMessages(String conversationId) {
    if (_activeConversationId != conversationId) return;
    _messagesRetryTimer?.cancel();
    _messagesRetryAttempt = 0;
    _messageStreamErrorByConversation.remove(conversationId);
    _isLoading = messagesForConversation(conversationId).isEmpty;
    notifyListeners();
    _subscribeToActiveMessages(conversationId);
  }

  void _markActiveConversationReadIfNeeded(
    String conversationId,
    List<Message> messages,
  ) {
    if (!_isOpenHere(conversationId) || messages.isEmpty) return;

    final latestVisibleMessage =
        _latestVisibleMessageFromAnotherSender(messages);
    if (latestVisibleMessage == null ||
        _isReadThrough(conversationId, latestVisibleMessage)) {
      return;
    }

    // En el computador del taller, con la cuenta de quien ya salió, un chat del
    // equipo abierto no es alguien leyéndolo: quedaría «Visto» y su celular
    // soltaría el aviso.
    final isTeam = _conversations
        .any((chat) => chat.id == conversationId && chat.isInternal);
    final areElsewhere =
        isTeam ? NotificationService().teamMessagesAreElsewhere : null;
    if (areElsewhere == null) {
      _markConversationReadAndRefresh(
        conversationId,
        readThroughMessage: latestVisibleMessage,
      );
      return;
    }
    final operationEpoch = _sessionEpoch;
    unawaited(areElsewhere().then((elsewhere) {
      if (elsewhere ||
          !_isCurrentSession(operationEpoch) ||
          !_isOpenHere(conversationId) ||
          _isReadThrough(conversationId, latestVisibleMessage)) {
        return;
      }
      _markConversationReadAndRefresh(
        conversationId,
        readThroughMessage: latestVisibleMessage,
      );
    }));
  }

  bool _isOpenHere(String conversationId) =>
      _activeConversationId == conversationId &&
      isConversationVisible(conversationId);

  /// Ya se avisó que se leyó hasta [message], o hasta uno posterior.
  bool _isReadThrough(String conversationId, Message message) {
    final lastSync = _lastReadSyncByConversation[conversationId];
    if (lastSync == null) return false;
    return message.createdAt.isBefore(lastSync) ||
        (message.createdAt.isAtSameMomentAs(lastSync) &&
            _lastReadSyncMessageIdByConversation[conversationId] == message.id);
  }

  /// The newest message the reader can mark as read: one from the other side.
  ///
  /// Con un cliente o proveedor el otro lado es el contacto, no «cualquiera
  /// menos yo». Tomar el mensaje de un compañero hacía que la base rechazara
  /// la lectura («Read-through message is not visible unread evidence»): el
  /// chat quedaba no leído para todo el equipo aunque alguien lo hubiera
  /// abierto.
  Message? _latestVisibleMessageFromAnotherSender(List<Message> messages) {
    final conversationId =
        messages.isEmpty ? null : messages.first.conversationId;
    final conversation = conversationId == null
        ? null
        : _conversations.where((c) => c.id == conversationId).firstOrNull;
    return latestMessageByTimelineOrder(
      messages.where((message) {
        if (message.type == 'system' || message.isMe) return false;
        if (conversation == null) return true;
        return !isWrittenByBusiness(
          message,
          conversation,
          isStaffUser: isTenantStaffUser,
        );
      }),
    );
  }

  /// The team member's name, as the shop knows it.
  String? tenantUserDisplayName(String userId) => _staffNames[userId];

  /// Whether [userId] is a member of the team (not a customer with a portal
  /// account). Known once the tenant's users loaded; unknown counts as no.
  bool isTenantStaffUser(String userId) =>
      userId == _sessionUserId || _staffNames.containsKey(userId);

  void _handleMessageStreamError(String conversationId, Object error) {
    if (_activeConversationId != conversationId) return;
    final operationEpoch = _sessionEpoch;

    if (_messagesRetryAttempt >= _maxMessageStreamRetryAttempts) {
      debugPrint('❌ Error stream messages after retries: $error');
      _messageStreamErrorByConversation[conversationId] = customerChatOffline;
      _isLoading = false;
      notifyListeners();
      return;
    }

    _messagesRetryAttempt += 1;
    final delay = _messageStreamRetryDelay(_messagesRetryAttempt);
    debugPrint(
      '⚠️ Message stream interrupted; retrying in ${delay.inSeconds}s '
      '($_messagesRetryAttempt/$_maxMessageStreamRetryAttempts): $error',
    );

    _isLoading = messagesForConversation(conversationId).isEmpty;
    notifyListeners();

    _messagesRetryTimer?.cancel();
    _messagesRetryTimer = Timer(delay, () {
      if (_isCurrentSession(operationEpoch) &&
          _activeConversationId == conversationId) {
        _subscribeToActiveMessages(conversationId);
      }
    });
  }

  Duration _messageStreamRetryDelay(int attempt) {
    return switch (attempt) {
      1 => const Duration(seconds: 1),
      2 => const Duration(seconds: 2),
      3 => const Duration(seconds: 5),
      _ => const Duration(seconds: 10),
    };
  }

  void _markConversationReadAndRefresh(
    String conversationId, {
    required Message readThroughMessage,
  }) {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    final readMarker = readThroughMessage.createdAt;
    final readThroughMessageId = readThroughMessage.id;
    _lastReadSyncByConversation[conversationId] = readMarker;
    _lastReadSyncMessageIdByConversation[conversationId] = readThroughMessageId;
    // Leído aquí: la notificación de este chat sobra en este dispositivo. Los
    // demás la sueltan con la señal que manda la base al avanzar el cursor.
    unawaited(
      NotificationService().dismissConversationNotifications(conversationId),
    );
    _markConversationLocallyRead(
      conversationId,
      readAt: readMarker,
      readThroughMessageSequence: readThroughMessage.messageSequence,
    );

    _service
        .markAsRead(
      conversationId,
      readThroughMessageId: readThroughMessageId,
    )
        .then((_) {
      // Con la señal en vivo, la base ya lo está diciendo.
      if (!_isCurrentSession(operationEpoch) || _messagingTopicLive) return;
      conversationChanged(conversationId);
    }).catchError((error) {
      if (!_isCurrentSession(operationEpoch)) return;
      if (_lastReadSyncByConversation[conversationId] == readMarker &&
          _lastReadSyncMessageIdByConversation[conversationId] ==
              readThroughMessageId) {
        _lastReadSyncByConversation.remove(conversationId);
        _lastReadSyncMessageIdByConversation.remove(conversationId);
      }
      if (_localReadAtByConversation[conversationId] == readMarker) {
        _localReadAtByConversation.remove(conversationId);
        _localReadMessageSequenceByConversation.remove(conversationId);
      }
      debugPrint('⚠️ Error marking conversation as read: $error');
      conversationChanged(conversationId);
    });
  }

  /// A conversation read can answer after a receipt that arrived by realtime
  /// while it was in flight. The list it brings is then behind the tile: the
  /// same message with a weaker receipt, or a last message older than the one
  /// already shown. Neither moves a tile backwards (the owner watched
  /// 1 → 2 → 1 → 2 checks, 2026-09-03). Unread counts, read cursors and
  /// context still come from the server row.
  List<Conversation> _keepFresherLocalLastMessage(List<Conversation> loaded) {
    if (_conversations.isEmpty) return loaded;
    final localById = {for (final c in _conversations) c.id: c};
    return loaded.map((server) {
      final local = localById[server.id];
      if (local == null || local.lastMessageId == null) return server;
      final localSequence = local.lastMessageSequence;
      final serverSequence = server.lastMessageSequence;
      final localIsNewer = localSequence != null &&
          serverSequence != null &&
          localSequence > serverSequence;
      final localReceiptStronger =
          local.lastMessageId == server.lastMessageId &&
              receiptRank(local.lastMessageExternalStatus) >
                  receiptRank(server.lastMessageExternalStatus);
      if (!localIsNewer && !localReceiptStronger) return server;

      _debugInboxSync(
        'loadConversations:keptLocalReceipt',
        conversationId: server.id,
        messageId: local.lastMessageId,
        details: {
          'localIsNewer': localIsNewer,
          'local': local.lastMessageExternalStatus,
          'server': server.lastMessageExternalStatus,
        },
      );
      return Conversation(
        id: server.id,
        type: server.type,
        channel: server.channel,
        isGroup: server.isGroup,
        counterpartyType: server.counterpartyType,
        status: server.status,
        title: server.title,
        contextType: server.contextType,
        contextId: server.contextId,
        updatedAt: local.updatedAt.isAfter(server.updatedAt)
            ? local.updatedAt
            : server.updatedAt,
        lastMessageAt: local.lastMessageAt ?? server.lastMessageAt,
        staffLastReadAt: server.staffLastReadAt,
        staffLastReadMessageSequence: server.staffLastReadMessageSequence,
        lastMessageId: local.lastMessageId,
        lastMessageSequence: local.lastMessageSequence,
        lastMessageContent: local.lastMessageContent,
        lastMessageType: local.lastMessageType,
        lastMessageMetadata: local.lastMessageMetadata,
        lastMessageIsMine: local.lastMessageIsMine,
        lastMessageSenderId: local.lastMessageSenderId,
        lastMessageDirection: local.lastMessageDirection,
        lastMessageExternalStatus: local.lastMessageExternalStatus,
        unreadCount: server.unreadCount,
        participantIds: server.participantIds,
        createdBy: server.createdBy,
        creatorName: server.creatorName,
        contextHint: server.contextHint,
        taskThreadContexts: server.taskThreadContexts,
      );
    }).toList(growable: false);
  }

  List<Conversation> _applyLocalReadOverrides(
      List<Conversation> conversations) {
    if (_localReadAtByConversation.isEmpty) return conversations;

    return conversations.map((conversation) {
      final localReadAt = _localReadAtByConversation[conversation.id];
      if (localReadAt == null || conversation.unreadCount == 0) {
        return conversation;
      }

      final localReadSequence =
          _localReadMessageSequenceByConversation[conversation.id];
      final lastMessageSequence = conversation.lastMessageSequence;
      final lastActivity = conversation.lastMessageAt ?? conversation.updatedAt;
      if (hasMessageAfterReadCursor(
        latestSequence: lastMessageSequence,
        readSequence: localReadSequence,
        latestCreatedAt: lastActivity,
        readCreatedAt: localReadAt,
      )) {
        return conversation;
      }

      return _conversationWithUnreadCount(conversation, 0);
    }).toList(growable: false);
  }

  List<Conversation> _applyIncomingConversationPreviews(
    List<Conversation> conversations,
  ) {
    if (_incomingConversationPreviews.isEmpty) return conversations;

    final previewsToClear = <String>[];
    final updated = conversations.map((conversation) {
      final preview = _incomingConversationPreviews[conversation.id];
      if (preview == null) return conversation;

      if (_shouldClearIncomingPreview(conversation, preview)) {
        _debugInboxSync(
          'incomingPreview:clear',
          conversationId: conversation.id,
          details: {
            'serverUnread': conversation.unreadCount,
            'serverLast': _conversationReadThroughAt(conversation),
          },
        );
        previewsToClear.add(conversation.id);
        return conversation;
      }

      _debugInboxSync(
        'incomingPreview:keep',
        conversationId: conversation.id,
        details: {
          'previewUnread': preview.unreadCount,
          'serverUnread': conversation.unreadCount,
        },
      );
      return _conversationWithIncomingPreview(conversation, preview);
    }).toList(growable: false);

    for (final conversationId in previewsToClear) {
      _incomingConversationPreviews.remove(conversationId);
    }

    return updated;
  }

  List<Conversation> _applyOutgoingConversationPreviews(
    List<Conversation> conversations,
  ) {
    if (_outgoingConversationPreviews.isEmpty) return conversations;

    final previewsToClear = <String>[];
    final updated = conversations.map((conversation) {
      final preview = _outgoingConversationPreviews[conversation.id];
      if (preview == null) return conversation;

      final clearReason = _outgoingPreviewClearReason(conversation, preview);
      if (clearReason != null) {
        _debugInboxSync(
          'outgoingPreview:clear',
          conversationId: conversation.id,
          messageId: preview.clientMessageId,
          details: {
            'reason': clearReason,
            'serverMine': conversation.lastMessageIsMine,
            'serverLast': _conversationReadThroughAt(conversation),
          },
        );
        previewsToClear.add(conversation.id);
        return conversation;
      }

      _debugInboxSync(
        'outgoingPreview:keep',
        conversationId: conversation.id,
        messageId: preview.clientMessageId,
        details: {
          'serverMine': conversation.lastMessageIsMine,
          'serverLast': _conversationReadThroughAt(conversation),
        },
      );
      return _conversationWithOutgoingPreview(conversation, preview);
    }).toList(growable: false);

    for (final conversationId in previewsToClear) {
      _outgoingConversationPreviews.remove(conversationId);
    }

    return updated;
  }

  bool _shouldClearIncomingPreview(
    Conversation conversation,
    _IncomingConversationPreview preview,
  ) {
    if (isConversationVisible(conversation.id)) return true;

    final serverHasUnread = conversation.unreadCount > 0;
    final lastActivity = _conversationReadThroughAt(conversation);
    final serverLastSequence = conversation.lastMessageSequence;
    final serverHasPreviewMessage =
        serverLastSequence != null && preview.messageSequence != null
            ? serverLastSequence >= preview.messageSequence!
            : lastActivity != null && !lastActivity.isBefore(preview.createdAt);
    if (serverHasUnread && serverHasPreviewMessage) return true;

    final staffLastReadAt = conversation.staffLastReadAt;
    final staffLastReadSequence = conversation.staffLastReadMessageSequence;
    if (conversation.isSupport &&
        conversation.unreadCount == 0 &&
        ((staffLastReadSequence != null &&
                preview.messageSequence != null &&
                staffLastReadSequence >= preview.messageSequence!) ||
            (staffLastReadAt != null &&
                staffLastReadAt.isAfter(preview.receivedAt)))) {
      return true;
    }

    return false;
  }

  String? _outgoingPreviewClearReason(
    Conversation conversation,
    _OutgoingConversationPreview preview,
  ) {
    final serverClientMessageId =
        conversation.lastMessageMetadata['client_message_id']?.toString();
    if (serverClientMessageId == preview.clientMessageId) {
      return 'server_confirmed_client_id';
    }

    final lastActivity = _conversationReadThroughAt(conversation);
    if (lastActivity != null &&
        lastActivity.isAfter(preview.createdAt) &&
        !conversation.lastMessageIsMine) {
      return 'newer_incoming_message';
    }

    return null;
  }

  Conversation _conversationWithIncomingPreview(
    Conversation old,
    _IncomingConversationPreview preview,
  ) {
    final lastActivity = _conversationReadThroughAt(old);
    final previewActivity = preview.receivedAt;
    final nextActivity =
        lastActivity == null || previewActivity.isAfter(lastActivity)
            ? previewActivity
            : lastActivity;

    return Conversation(
      id: old.id,
      type: old.type,
      channel: old.channel,
      isGroup: old.isGroup,
      counterpartyType: old.counterpartyType,
      status: old.status,
      title: old.title,
      contextType: old.contextType,
      contextId: old.contextId,
      updatedAt:
          nextActivity.isAfter(old.updatedAt) ? nextActivity : old.updatedAt,
      lastMessageAt:
          old.lastMessageAt == null || nextActivity.isAfter(old.lastMessageAt!)
              ? nextActivity
              : old.lastMessageAt,
      staffLastReadAt: old.staffLastReadAt,
      staffLastReadMessageSequence: old.staffLastReadMessageSequence,
      lastMessageId: old.lastMessageId,
      lastMessageSequence: preview.messageSequence ?? old.lastMessageSequence,
      lastMessageContent:
          preview.content.isNotEmpty ? preview.content : old.lastMessageContent,
      lastMessageType: preview.messageType,
      lastMessageMetadata: old.lastMessageMetadata,
      lastMessageIsMine: false,
      lastMessageSenderId: null,
      lastMessageDirection: preview.direction ?? old.lastMessageDirection,
      lastMessageExternalStatus:
          preview.externalStatus ?? old.lastMessageExternalStatus,
      unreadCount: _maxInt(old.unreadCount, preview.unreadCount),
      participantIds: old.participantIds,
      createdBy: old.createdBy,
      creatorName: old.creatorName,
      contextHint: old.contextHint,
      taskThreadContexts: old.taskThreadContexts,
    );
  }

  Conversation _conversationWithOutgoingPreview(
    Conversation old,
    _OutgoingConversationPreview preview,
  ) {
    final lastActivity = _conversationReadThroughAt(old);
    final nextActivity =
        lastActivity == null || preview.createdAt.isAfter(lastActivity)
            ? preview.createdAt
            : lastActivity;

    return Conversation(
      id: old.id,
      type: old.type,
      channel: old.channel,
      isGroup: old.isGroup,
      counterpartyType: old.counterpartyType,
      status: old.status,
      title: old.title,
      contextType: old.contextType,
      contextId: old.contextId,
      updatedAt:
          nextActivity.isAfter(old.updatedAt) ? nextActivity : old.updatedAt,
      lastMessageAt:
          old.lastMessageAt == null || nextActivity.isAfter(old.lastMessageAt!)
              ? nextActivity
              : old.lastMessageAt,
      staffLastReadAt: old.staffLastReadAt,
      staffLastReadMessageSequence: old.staffLastReadMessageSequence,
      lastMessageId: old.lastMessageId,
      lastMessageSequence: old.lastMessageSequence,
      lastMessageContent: preview.content,
      lastMessageType: preview.messageType,
      lastMessageMetadata: preview.metadata,
      lastMessageIsMine: true,
      lastMessageSenderId: _sessionUserId,
      lastMessageDirection: preview.direction ?? old.lastMessageDirection,
      lastMessageExternalStatus:
          preview.externalStatus ?? old.lastMessageExternalStatus,
      unreadCount: 0,
      participantIds: old.participantIds,
      createdBy: old.createdBy,
      creatorName: old.creatorName,
      contextHint: old.contextHint,
      taskThreadContexts: old.taskThreadContexts,
    );
  }

  void _markConversationLocallyRead(
    String conversationId, {
    DateTime? readAt,
    int? readThroughMessageSequence,
  }) {
    _localReadAtByConversation[conversationId] = readAt ?? DateTime.now();
    if (readThroughMessageSequence != null) {
      _localReadMessageSequenceByConversation[conversationId] =
          readThroughMessageSequence;
    } else {
      _localReadMessageSequenceByConversation.remove(conversationId);
    }
    _incomingConversationPreviews.remove(conversationId);
    _clearLocalUnreadCount(conversationId);
  }

  DateTime? _conversationReadThroughAt(Conversation conversation) {
    return conversation.lastMessageAt ?? conversation.updatedAt;
  }

  int _maxInt(int a, int b) => a > b ? a : b;

  void _clearLocalUnreadCount(String conversationId) {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1 || _conversations[index].unreadCount == 0) return;

    _conversations[index] =
        _conversationWithUnreadCount(_conversations[index], 0);
    notifyListeners();
  }

  Conversation _conversationWithUnreadCount(
    Conversation old,
    int unreadCount,
  ) {
    return Conversation(
      id: old.id,
      type: old.type,
      channel: old.channel,
      isGroup: old.isGroup,
      counterpartyType: old.counterpartyType,
      status: old.status,
      title: old.title,
      contextType: old.contextType,
      contextId: old.contextId,
      lastMessageAt: old.lastMessageAt,
      staffLastReadAt: old.staffLastReadAt,
      staffLastReadMessageSequence: old.staffLastReadMessageSequence,
      lastMessageId: old.lastMessageId,
      lastMessageSequence: old.lastMessageSequence,
      lastMessageContent: old.lastMessageContent,
      lastMessageType: old.lastMessageType,
      lastMessageMetadata: old.lastMessageMetadata,
      lastMessageIsMine: old.lastMessageIsMine,
      lastMessageSenderId: old.lastMessageSenderId,
      lastMessageDirection: old.lastMessageDirection,
      lastMessageExternalStatus: old.lastMessageExternalStatus,
      updatedAt: old.updatedAt,
      participantIds: old.participantIds,
      unreadCount: unreadCount,
      createdBy: old.createdBy,
      creatorName: old.creatorName,
      contextHint: old.contextHint,
      taskThreadContexts: old.taskThreadContexts,
    );
  }

  /// Create a new internal chat
  Future<void> createInternalChat(String otherUserId) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    try {
      _isLoading = true;
      notifyListeners();

      final conversationId = await _service.createInternalChat(otherUserId);
      if (!_isCurrentSession(operationEpoch)) return;
      // No need to manually load conversations, the realtime listener will pick it up
      setActiveConversation(conversationId);
    } catch (e) {
      debugPrint('❌ Error creating internal chat: $e');
      rethrow;
    } finally {
      // _isLoading handled by stream listener in setActiveConversation
      // But if we fail before that:
      if (_isCurrentSession(operationEpoch) && _activeConversationId == null) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Create a new internal group chat
  Future<void> createGroupChat(List<String> userIds, String title) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    try {
      _isLoading = true;
      notifyListeners();

      final conversationId = await _service.createGroupChat(
        participantIds: userIds,
        title: title,
      );
      if (!_isCurrentSession(operationEpoch)) return;
      setActiveConversation(conversationId);
    } catch (e) {
      debugPrint('❌ Error creating group chat: $e');
      rethrow;
    } finally {
      if (_isCurrentSession(operationEpoch) && _activeConversationId == null) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Create a new support chat with a customer
  Future<void> createCustomerChat(String customerUserId,
      {String? contextType, String? contextId}) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    try {
      _isLoading = true;
      notifyListeners();

      final conversationId = await _service.createOutboundSupportChat(
          customerUserId,
          contextType: contextType,
          contextId: contextId);
      if (!_isCurrentSession(operationEpoch)) return;
      setActiveConversation(conversationId);
    } catch (e) {
      debugPrint('❌ Error creating customer chat: $e');
      rethrow;
    } finally {
      if (_isCurrentSession(operationEpoch) && _activeConversationId == null) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Open or create a WhatsApp-backed support conversation with a CRM customer.
  Future<void> openWhatsAppCustomerChat({
    required String phoneNumber,
    required String contactName,
    String? customerId,
    String? contextType,
    String? contextId,
  }) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    try {
      _isLoading = true;
      notifyListeners();

      final conversationId = await _service.openWhatsAppSupportConversation(
        phoneNumber: phoneNumber,
        contactName: contactName,
        customerId: customerId,
        contextType: contextType,
        contextId: contextId,
      );
      if (!_isCurrentSession(operationEpoch)) return;

      await loadConversations(refreshContextHints: true);
      if (!_isCurrentSession(operationEpoch)) return;
      setActiveConversation(conversationId);
    } catch (e) {
      debugPrint('❌ Error opening WhatsApp customer chat: $e');
      rethrow;
    } finally {
      if (_isCurrentSession(operationEpoch) && _activeConversationId == null) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Lo que demora un envío que nadie nota. Pasado eso, la burbuja muestra su
  /// reloj.
  static const Duration unnoticedSend = Duration(seconds: 1);

  /// Send a message in the active conversation. Termina cuando el servidor lo
  /// tiene; sin conexión sigue intentando, y lanza sólo si lo rechazó.
  Future<void> sendMessage(
    String content, {
    String type = 'text',
    Map<String, dynamic>? metadata,
    String? conversationId,
    String? threadRootMessageId,
  }) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    final targetConversationId = conversationId ?? _activeConversationId;
    if (targetConversationId == null || content.trim().isEmpty) return;
    final targetConversation = _conversations
        .where((candidate) => candidate.id == targetConversationId)
        .firstOrNull;
    if (targetConversation?.isMetaMessaging == true) {
      throw StateError(
        'Instagram y Messenger requieren el transporte Meta server-side.',
      );
    }
    final sendStartedAt = DateTime.now();

    final tempId = 'temp-${DateTime.now().microsecondsSinceEpoch}';
    final messageMetadata = <String, dynamic>{
      ...?metadata,
      'client_message_id': tempId,
    };

    // 1. Optimistic Update: Add message immediately
    final tempMessage = Message(
      id: tempId,
      conversationId: targetConversationId,
      senderId: _service.currentUserId,
      content: content,
      type: type,
      metadata: messageMetadata,
      createdAt: DateTime.now(),
      threadRootMessageId: threadRootMessageId,
      isMe: true,
    );

    _debugInboxSync(
      'sendMessage:start',
      conversationId: targetConversationId,
      messageId: tempId,
      details: {
        'type': type,
        'characterCount': content.length,
      },
    );

    final previousConversation = addOptimisticMessage(tempMessage);
    _debugInboxSync(
      'sendMessage:optimisticApplied',
      conversationId: targetConversationId,
      messageId: tempId,
      startedAt: sendStartedAt,
      details: {'hadPreviousRow': previousConversation != null},
    );

    final noticed = Timer(unnoticedSend,
        () => updateMessageMetadataById(tempId, {'pending': true}));
    try {
      await _service.sendMessage(
        conversationId: targetConversationId,
        content: content,
        type: type,
        metadata: messageMetadata,
        threadRootMessageId: threadRootMessageId,
      );
      if (!noticed.isActive) {
        updateMessageMetadataById(tempId, {'pending': false});
      }
      // Sin la señal en vivo nadie más va a decir que cambió.
      if (inboxTransport == ChatInboxTransport.tenantBroadcast &&
          !_messagingTopicLive) {
        conversationChanged(targetConversationId);
      }
      _debugInboxSync(
        'sendMessage:serverDone',
        conversationId: targetConversationId,
        messageId: tempId,
        startedAt: sendStartedAt,
      );
      // Realtime stream will handle the validation/replacement
    } catch (e) {
      _debugInboxSync(
        'sendMessage:error',
        conversationId: targetConversationId,
        messageId: tempId,
        startedAt: sendStartedAt,
        details: {'error': e},
      );
      debugPrint('❌ Error sending message: $e');
      if (_isCurrentSession(operationEpoch)) {
        // On error, remove the temp message only from the originating session.
        removeMessageById(tempId);
        _restoreOutgoingMessagePreview(tempMessage, previousConversation);
      }
      // The host owns the user-facing recovery affordance. Propagating the
      // failure is essential: otherwise it clears the composer while the
      // insert was rolled back and the user has no way to distinguish that
      // from a committed message.
      rethrow;
    } finally {
      noticed.cancel();
    }
  }

  Conversation? _applyOutgoingMessagePreview(
    Message message, {
    bool notify = true,
    String source = 'unknown',
  }) {
    final index =
        _conversations.indexWhere((c) => c.id == message.conversationId);
    if (index == -1) {
      _debugInboxSync(
        'outgoingPreview:missingConversation',
        conversationId: message.conversationId,
        messageId: message.id,
        details: {'source': source},
      );
      return null;
    }

    final old = _conversations[index];
    final externalStatus = message.metadata['external_status']?.toString() ??
        message.metadata['whatsapp_status']?.toString();
    final direction = message.metadata['message_direction']?.toString() ??
        (old.isSupport ? 'outbound' : old.lastMessageDirection);

    _incomingConversationPreviews.remove(message.conversationId);
    _localReadAtByConversation[message.conversationId] = message.createdAt;
    _localReadMessageSequenceByConversation.remove(message.conversationId);
    _outgoingConversationPreviews[message.conversationId] =
        _OutgoingConversationPreview(
      clientMessageId: message.id,
      content: message.content,
      messageType: message.type,
      metadata: message.metadata,
      direction: direction,
      externalStatus: externalStatus,
      createdAt: message.createdAt,
      previousConversation: old,
    );

    _conversations[index] = _conversationWithOutgoingPreview(
      old,
      _outgoingConversationPreviews[message.conversationId]!,
    );

    _sortConversationsByRecentActivity();
    _debugInboxSync(
      'outgoingPreview:apply',
      conversationId: message.conversationId,
      messageId: message.id,
      details: {
        'source': source,
        'type': message.type,
        'direction': direction,
        'characterCount': message.content.length,
      },
    );
    if (notify) notifyListeners();
    return old;
  }

  void _restoreOutgoingMessagePreview(
    Message failedMessage,
    Conversation? previousConversation,
  ) {
    if (previousConversation == null) return;

    final index =
        _conversations.indexWhere((c) => c.id == failedMessage.conversationId);
    if (index == -1) return;

    final restored =
        _restoreOutgoingMessagePreviewById(failedMessage.id, notify: false);
    if (restored) {
      notifyListeners();
    }
  }

  bool _restoreOutgoingMessagePreviewById(
    String messageId, {
    bool notify = true,
  }) {
    String? conversationId;
    _OutgoingConversationPreview? preview;
    for (final entry in _outgoingConversationPreviews.entries) {
      if (entry.value.clientMessageId == messageId) {
        conversationId = entry.key;
        preview = entry.value;
        break;
      }
    }

    if (conversationId == null || preview == null) return false;

    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) {
      _outgoingConversationPreviews.remove(conversationId);
      return false;
    }

    final current = _conversations[index];
    final currentClientMessageId =
        current.lastMessageMetadata['client_message_id']?.toString();
    if (currentClientMessageId != messageId) return false;

    _debugInboxSync(
      'outgoingPreview:restore',
      conversationId: conversationId,
      messageId: messageId,
    );
    _outgoingConversationPreviews.remove(conversationId);
    _conversations[index] = preview.previousConversation;
    _sortConversationsByRecentActivity();
    if (notify) notifyListeners();
    return true;
  }

  Conversation? addOptimisticMessage(Message message) {
    if (_disposed) return null;
    final startedAt = DateTime.now();
    _debugInboxSync(
      'optimisticMessage:add',
      conversationId: message.conversationId,
      messageId: message.id,
      details: {
        'activeMatches': _activeConversationId == message.conversationId,
        'isMe': message.isMe,
        'type': message.type,
        'pending': message.metadata['pending'],
      },
    );

    Conversation? previousConversation;
    _optimisticMessages[message.id] = message;

    if (message.isMe) {
      previousConversation = _applyOutgoingMessagePreview(
        message,
        notify: false,
        source: 'addOptimisticMessage',
      );
    }

    notifyListeners();
    _debugInboxSync(
      'optimisticMessage:notified',
      conversationId: message.conversationId,
      messageId: message.id,
      startedAt: startedAt,
      details: {'hadPreviousRow': previousConversation != null},
    );
    return previousConversation;
  }

  /// The inbox tile shows the same optimistic row as the bubble, so a receipt
  /// that the bubble learns locally (database acceptance, provider acceptance,
  /// failure) has to reach the tile the same instant. Without this the tile
  /// kept the clock until the next server reload, one or two seconds after
  /// the bubble had already shown its check.
  bool _syncOutgoingPreviewWithMessage(
    String messageId, {
    String? content,
    Map<String, dynamic>? metadataUpdates,
  }) {
    String? conversationId;
    _OutgoingConversationPreview? preview;
    for (final entry in _outgoingConversationPreviews.entries) {
      if (entry.value.clientMessageId == messageId) {
        conversationId = entry.key;
        preview = entry.value;
        break;
      }
    }
    if (conversationId == null || preview == null) return false;

    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) return false;
    final current = _conversations[index];
    // A newer row already owns the tile: leave it alone.
    if (current.lastMessageMetadata['client_message_id']?.toString() !=
        messageId) {
      return false;
    }

    final metadata = Map<String, dynamic>.from(preview.metadata);
    if (metadataUpdates != null) metadata.addAll(metadataUpdates);
    final externalStatus = metadata['external_status']?.toString() ??
        metadata['whatsapp_status']?.toString() ??
        preview.externalStatus;
    final next = _OutgoingConversationPreview(
      clientMessageId: preview.clientMessageId,
      content: content ?? preview.content,
      messageType: preview.messageType,
      metadata: metadata,
      direction: preview.direction,
      externalStatus: externalStatus,
      createdAt: preview.createdAt,
      previousConversation: preview.previousConversation,
    );
    _outgoingConversationPreviews[conversationId] = next;
    _conversations[index] = _conversationWithOutgoingPreview(current, next);
    _debugInboxSync(
      'outgoingPreview:receipt',
      conversationId: conversationId,
      messageId: messageId,
      details: {
        'externalStatus': externalStatus,
        'pending': metadata['pending'],
      },
    );
    return true;
  }

  void removeMessageById(String messageId) {
    if (_disposed) return;
    final removedOptimistic = _optimisticMessages.remove(messageId) != null;
    var removedCached = false;
    for (final messages in _messageCacheByConversation.values) {
      final previousLength = messages.length;
      messages.removeWhere((message) => message.id == messageId);
      removedCached |= messages.length != previousLength;
    }
    final previousLength = _activeMessages.length;
    _activeMessages.removeWhere((message) => message.id == messageId);
    final restoredOutgoingPreview =
        _restoreOutgoingMessagePreviewById(messageId, notify: false);
    _debugInboxSync(
      'optimisticMessage:remove',
      messageId: messageId,
      details: {
        'removedBubble': removedOptimistic,
        'removedActive': previousLength != _activeMessages.length,
        'restoredInboxPreview': restoredOutgoingPreview,
      },
    );
    if (removedOptimistic ||
        removedCached ||
        _activeMessages.length != previousLength ||
        restoredOutgoingPreview) {
      notifyListeners();
    }
  }

  void updateMessageMetadataById(
    String messageId,
    Map<String, dynamic> metadataUpdates,
  ) {
    if (_disposed) return;
    final optimisticMessage = _optimisticMessages[messageId];
    if (optimisticMessage != null) {
      final updatedMetadata = Map<String, dynamic>.from(
        optimisticMessage.metadata,
      )..addAll(metadataUpdates);

      _optimisticMessages[messageId] = Message(
        id: optimisticMessage.id,
        conversationId: optimisticMessage.conversationId,
        senderId: optimisticMessage.senderId,
        content: optimisticMessage.content,
        type: optimisticMessage.type,
        metadata: updatedMetadata,
        createdAt: optimisticMessage.createdAt,
        messageSequence: optimisticMessage.messageSequence,
        threadRootMessageId: optimisticMessage.threadRootMessageId,
        isMe: optimisticMessage.isMe,
      );
      _syncOutgoingPreviewWithMessage(messageId,
          metadataUpdates: metadataUpdates);
      notifyListeners();
      return;
    }

    final cachedLocation = _cachedMessageLocation(messageId);
    if (cachedLocation == null) return;
    final messages = cachedLocation.$1;
    final index = cachedLocation.$2;
    final existing = messages[index];
    final updatedMetadata = Map<String, dynamic>.from(existing.metadata)
      ..addAll(metadataUpdates);

    messages[index] = Message(
      id: existing.id,
      conversationId: existing.conversationId,
      senderId: existing.senderId,
      content: existing.content,
      type: existing.type,
      metadata: updatedMetadata,
      createdAt: existing.createdAt,
      messageSequence: existing.messageSequence,
      threadRootMessageId: existing.threadRootMessageId,
      isMe: existing.isMe,
    );

    _syncOutgoingPreviewWithMessage(messageId,
        metadataUpdates: metadataUpdates);
    notifyListeners();
  }

  void updateMessageById(
    String messageId, {
    String? content,
    Map<String, dynamic>? metadataUpdates,
  }) {
    if (_disposed) return;
    final optimisticMessage = _optimisticMessages[messageId];
    if (optimisticMessage != null) {
      final updatedMetadata = Map<String, dynamic>.from(
        optimisticMessage.metadata,
      );
      if (metadataUpdates != null) {
        updatedMetadata.addAll(metadataUpdates);
      }

      _optimisticMessages[messageId] = Message(
        id: optimisticMessage.id,
        conversationId: optimisticMessage.conversationId,
        senderId: optimisticMessage.senderId,
        content: content ?? optimisticMessage.content,
        type: optimisticMessage.type,
        metadata: updatedMetadata,
        createdAt: optimisticMessage.createdAt,
        messageSequence: optimisticMessage.messageSequence,
        threadRootMessageId: optimisticMessage.threadRootMessageId,
        isMe: optimisticMessage.isMe,
      );
      _syncOutgoingPreviewWithMessage(
        messageId,
        content: content,
        metadataUpdates: metadataUpdates,
      );
      notifyListeners();
      return;
    }

    final cachedLocation = _cachedMessageLocation(messageId);
    if (cachedLocation == null) return;
    final messages = cachedLocation.$1;
    final index = cachedLocation.$2;
    final existing = messages[index];
    final updatedMetadata = Map<String, dynamic>.from(existing.metadata);
    if (metadataUpdates != null) {
      updatedMetadata.addAll(metadataUpdates);
    }

    messages[index] = Message(
      id: existing.id,
      conversationId: existing.conversationId,
      senderId: existing.senderId,
      content: content ?? existing.content,
      type: existing.type,
      metadata: updatedMetadata,
      createdAt: existing.createdAt,
      messageSequence: existing.messageSequence,
      threadRootMessageId: existing.threadRootMessageId,
      isMe: existing.isMe,
    );

    _syncOutgoingPreviewWithMessage(
      messageId,
      content: content,
      metadataUpdates: metadataUpdates,
    );
    notifyListeners();
  }

  (List<Message>, int)? _cachedMessageLocation(String messageId) {
    for (final messages in _messageCacheByConversation.values) {
      final index = messages.indexWhere((message) => message.id == messageId);
      if (index != -1) return (messages, index);
    }
    return null;
  }

  /// Create a new support ticket
  Future<void> createTicket(String title) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    try {
      final id = await _service.createSupportTicket(title: title);
      if (!_isCurrentSession(operationEpoch)) return;
      setActiveConversation(id);
    } catch (e) {
      debugPrint('❌ Error creating ticket: $e');
    }
  }

  /// Accept a pending chat request
  Future<void> acceptChatRequest(String conversationId) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    try {
      await _service.acceptChatRequest(conversationId);
      if (!_isCurrentSession(operationEpoch)) return;
      await loadConversations(); // Refresh to update status
    } catch (e) {
      debugPrint('❌ Error accepting chat request: $e');
      rethrow;
    }
  }

  /// Reject a pending chat request
  Future<void> rejectChatRequest(String conversationId, String reason) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return;
    try {
      await _service.rejectChatRequest(conversationId, reason);
      if (!_isCurrentSession(operationEpoch)) return;
      await loadConversations(); // Refresh to update status
    } catch (e) {
      debugPrint('❌ Error rejecting chat request: $e');
      rethrow;
    }
  }

  /// Archive a conversation without destroying messages or audit evidence.
  Future<bool> archiveConversation(String conversationId) async {
    final operationEpoch = _sessionEpoch;
    if (!_isCurrentSession(operationEpoch)) return false;
    try {
      // If archiving the active conversation, detach its live stream first.
      if (_activeConversationId == conversationId) {
        _messagesRetryTimer?.cancel();
        _messagesSubscription?.cancel();
        _activeConversationId = null;
        _activeMessages = [];
      }

      // Optimistic update - remove from local list immediately
      _conversations.removeWhere((c) => c.id == conversationId);
      notifyListeners();

      await _service.archiveConversation(conversationId);
      return _isCurrentSession(operationEpoch);
    } catch (e) {
      if (!_isCurrentSession(operationEpoch)) return false;
      debugPrint('❌ Error archiving conversation: $e');
      // Reload to restore state on error
      await loadConversations();
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionResolutionEpoch += 1;
    _historyStore.dispose();
    _cancelInboxRefreshes();
    _messagesRetryTimer?.cancel();
    _contextHintCachePersistTimer?.cancel();
    _safetyRefreshTimer?.cancel();
    _realtimeRecoverySubscription?.cancel();
    _messageReceiptRefreshCoalescer.dispose();
    _messagesSubscription?.cancel();
    _reactionsSubscription?.cancel();
    unawaited(_openChatMissed.close());
    _conversationsSubscription?.unsubscribe();
    _inboxBroadcastListener?.cancel();
    _notificationSubscription?.cancel();
    _authStateSubscription?.cancel();
    super.dispose();
  }
}
