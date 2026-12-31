import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../../../shared/services/network/connection_status.dart';

/// De quién es un mensaje que está saliendo. Nunca sale con otra cuenta.
typedef MessageSender = ({String userId, String? tenantId});

/// Un mensaje que salió de la caja y que el servidor todavía no confirma.
@immutable
class OutgoingMessage {
  const OutgoingMessage({
    required this.key,
    required this.id,
    required this.conversationId,
    required this.content,
    required this.writtenAt,
    this.type = 'text',
    this.metadata = const {},
    this.threadRootMessageId,
  });

  factory OutgoingMessage.write({
    required String conversationId,
    required String content,
    String type = 'text',
    Map<String, dynamic>? metadata,
    String? threadRootMessageId,
  }) {
    final given = metadata?['client_message_id']?.toString().trim() ?? '';
    final key = given.isEmpty ? 'temp-${const Uuid().v4()}' : given;
    return OutgoingMessage(
      key: key,
      id: const Uuid().v4(),
      conversationId: conversationId,
      content: content,
      type: type,
      metadata: {
        ...?metadata,
        'client_message_id': key,
        if (threadRootMessageId != null)
          'thread_root_message_id': threadRootMessageId,
      },
      threadRootMessageId: threadRootMessageId,
      writtenAt: DateTime.now(),
    );
  }

  static OutgoingMessage? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'], id = json['id'], chat = json['conversation_id'];
    final content = json['content'], metadata = json['metadata'];
    final at = DateTime.tryParse('${json['written_at']}');
    if (key is! String ||
        id is! String ||
        chat is! String ||
        content is! String ||
        metadata is! Map ||
        at == null) {
      return null;
    }
    return OutgoingMessage(
      key: key,
      id: id,
      conversationId: chat,
      content: content,
      type: json['type'] as String? ?? 'text',
      metadata: Map<String, dynamic>.from(metadata),
      threadRootMessageId: json['thread_root_message_id'] as String?,
      writtenAt: at.toLocal(),
    );
  }

  /// `metadata.client_message_id`. La base no guarda dos con la misma, en ese
  /// chat y de esa persona (`messages_one_per_client_key`).
  final String key;

  /// El número con que queda guardado. Nace en el equipo: con él, el
  /// transporte sabe que repetir el envío no deja otro (`request_safety.dart`).
  final String id;
  final String conversationId;
  final String content;
  final String type;
  final Map<String, dynamic> metadata;
  final String? threadRootMessageId;
  final DateTime writtenAt;

  Map<String, dynamic> toJson() => {
        'key': key,
        'id': id,
        'conversation_id': conversationId,
        'content': content,
        'type': type,
        'metadata': metadata,
        'thread_root_message_id': threadRootMessageId,
        'written_at': writtenAt.toUtc().toIso8601String(),
      };

  Map<String, dynamic> toRow(String senderId) => {
        'id': id,
        'conversation_id': conversationId,
        'sender_id': senderId,
        'content': content,
        'type': type,
        'metadata': metadata,
        if (threadRootMessageId != null)
          'thread_root_message_id': threadRootMessageId,
      };
}

/// Lo que escribió una persona en un chat del equipo, o de la página, y el
/// servidor todavía no confirma. WhatsApp tiene la suya (`whatsapp_service`).
///
/// **Por qué existe (2026-12-31).** Un mensaje salía una vez. Si se perdía la
/// respuesta, volvía a la caja como si no se hubiera enviado, y mandarlo otra
/// vez lo dejaba dos veces, con dos avisos. En un teléfono es lo normal:
/// escribir, enviar y guardarlo en el bolsillo. Y mientras no había respuesta la
/// caja no dejaba mandar el siguiente: hasta 40 segundos con mala señal.
///
/// - Se guarda en el equipo antes de salir y se manda otra vez, con la misma
///   llave, hasta que el servidor contesta. Sobrevive a cerrar la app.
/// - Los de un chat salen de a uno, en el orden en que se escribieron.
/// - Sólo vuelve a la persona lo que el servidor rechaza.
class MessageOutbox {
  MessageOutbox({
    required Future<void> Function(Map<String, dynamic> row) insert,
    required MessageSender? Function() sender,
    Stream<void> Function()? reconnections,
    this.waits = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
    ],
    this.patience = const Duration(seconds: 15),
  })  : _insert = insert,
        _sender = sender,
        _reconnections =
            reconnections ?? (() => ConnectionStatus.instance.reconnections);

  static const _storageKey = 'messages.waiting.v1';

  final Future<void> Function(Map<String, dynamic> row) _insert;
  final MessageSender? Function() _sender;
  final Stream<void> Function() _reconnections;

  /// Cuánto se espera entre un intento y otro. Se corta si vuelve la conexión.
  final List<Duration> waits;

  /// Un envío sin respuesta en este plazo se repite: una conexión que murió
  /// mientras el teléfono dormía no avisa.
  final Duration patience;

  /// El último de cada chat: el siguiente parte cuando ése termina.
  final Map<String, Future<void>> _last = {};
  final Map<String, Future<void>> _sending = {};
  final Set<Completer<void>> _resting = {};

  /// Termina cuando el servidor lo tiene. Lanza lo que contestó la base si lo
  /// rechazó. Pedir dos veces el mismo es un solo envío.
  Future<void> send(OutgoingMessage message) {
    final already = _sending[message.key];
    if (already != null) return already;
    final sender = _sender();
    if (sender == null) throw StateError('No hay una sesión para enviarlo');
    final before = _last[message.conversationId] ?? Future<void>.value();
    final kept = _change((all) => all[message.key] = {
          'user_id': sender.userId,
          'tenant_id': sender.tenantId,
          'message': message.toJson(),
        });
    final sent = Future.wait([before, kept])
        .then((_) => _deliver(message, sender))
        // Con llaves: `remove` devuelve este mismo envío, y se esperaría a sí
        // mismo.
        .whenComplete(() {
      _sending.remove(message.key);
    });
    _sending[message.key] = sent;
    late final Future<void> turn;
    turn = _last[message.conversationId] =
        sent.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_last[message.conversationId], turn)) {
        _last.remove(message.conversationId);
      }
    });
    return sent;
  }

  Future<void> _deliver(OutgoingMessage message, MessageSender sender) async {
    for (var attempt = 0;; attempt++) {
      // Queda guardado para su dueño: sale cuando vuelva a entrar.
      if (_sender() != sender) throw StateError('Cambió la cuenta');
      try {
        await _insert(message.toRow(sender.userId)).timeout(patience);
        break;
      } on PostgrestException catch (error) {
        // Ya estaba: se había perdido la respuesta.
        if (error.code == '23505') break;
        if (!_canPass(error.code)) {
          await forget(message.key);
          rethrow;
        }
      } catch (error) {
        debugPrint('⏳ [Mensajes] sin respuesta, intento ${attempt + 1}: '
            '${error.runtimeType}');
      }
      await _rest(waits[math.min(attempt, waits.length - 1)]);
    }
    await forget(message.key);
  }

  /// No es un rechazo: la sesión se está renovando, la base está ocupada o el
  /// servidor no alcanzó a contestar.
  static bool _canPass(String? code) =>
      code == null ||
      code.isEmpty ||
      code.startsWith('08') ||
      code.startsWith('53') ||
      code.startsWith('57') ||
      code.startsWith('PGRST0') ||
      code.startsWith('PGRST3') ||
      const {'40001', '40P01', '55P03', '401', '408', '429'}.contains(code) ||
      RegExp(r'^5\d\d$').hasMatch(code);

  Future<void> _rest(Duration wait) async {
    final woken = Completer<void>();
    _resting.add(woken);
    final timer = Timer(wait, () => _wake(woken));
    final back = _reconnections().listen((_) => _wake(woken));
    await woken.future;
    timer.cancel();
    unawaited(back.cancel());
  }

  void _wake(Completer<void> woken) {
    _resting.remove(woken);
    if (!woken.isCompleted) woken.complete();
  }

  /// La app volvió al frente o la señal en vivo volvió: lo que espera su
  /// próximo intento sale ahora.
  void wake() => List.of(_resting).forEach(_wake);

  /// Lo de quien está ahora que quedó de una vez anterior, por orden.
  Future<List<OutgoingMessage>> waiting() async {
    final sender = _sender();
    if (sender == null) return const [];
    final all = await _read(await _preferences());
    return [
      for (final one in all.values)
        if (one is Map &&
            one['user_id'] == sender.userId &&
            one['tenant_id'] == sender.tenantId)
          if (OutgoingMessage.fromJson(one['message']) case final message?
              when !_sending.containsKey(message.key))
            message
    ]..sort((a, b) => a.writtenAt.compareTo(b.writtenAt));
  }

  Future<void> forget(String key) => _change((all) => all.remove(key));

  /// Cada cambio lee, modifica y escribe un solo valor: van de a uno, o dos
  /// envíos juntos se pisarían.
  Future<void> _tail = Future<void>.value();

  Future<void> _change(void Function(Map<String, Object?> all) change) =>
      _tail = _tail.then((_) async {
        try {
          final preferences = await _preferences();
          final all = await _read(preferences);
          change(all);
          await preferences.setString(_storageKey, jsonEncode(all));
        } catch (error) {
          // Sin espacio en el equipo sale igual: sólo no sobrevive a cerrar.
          debugPrint('ℹ️ [Mensajes] no se anotó en el equipo: $error');
        }
      });

  /// En la página pudo escribirlo otra pestaña, y la copia en memoria no se
  /// entera: sin releer, ésta le borraba lo que tenía esperando.
  Future<SharedPreferences> _preferences() async {
    final preferences = await SharedPreferences.getInstance();
    if (kIsWeb) await preferences.reload();
    return preferences;
  }

  Future<Map<String, Object?>> _read(SharedPreferences preferences) async {
    final kept = preferences.getString(_storageKey);
    if (kept == null || kept.isEmpty) return {};
    try {
      final all = jsonDecode(kept);
      return all is Map ? Map<String, Object?>.from(all) : {};
    } catch (_) {
      return {};
    }
  }
}
