import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const realtimeMessageId = 'mensaje-de-realtime';

Future<void> until(
  bool Function() condition, {
  Duration within = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(within);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('lo esperado no ocurrió en ${within.inSeconds} s');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// A Realtime server behind the socket: it accepts every join, answers
/// heartbeats and sends a Broadcast the way the real one does.
class FakeRealtimeServer {
  final List<_FakeConnection> _connections = [];
  int get connections => _connections.length;
  final Set<String> _joined = {};

  WebSocketChannel open(String url, Map<String, String> headers) {
    final connection = _FakeConnection(this);
    _connections.add(connection);
    return connection;
  }

  /// Waits until the client asked to join [topic] and got its answer.
  Future<void> joined(String topic) =>
      until(() => _joined.contains('realtime:$topic'));

  /// What `realtime.send(payload, 'changed', topic, true)` puts on the socket.
  void send(String topic, Map<String, dynamic> payload) {
    sendRaw(topic, {
      'type': 'broadcast',
      'event': 'changed',
      // Realtime le agrega su propio id a lo que mandó la base.
      'payload': {...payload, 'id': realtimeMessageId},
      'meta': {'id': realtimeMessageId},
    });
  }

  /// The socket goes away, as when the network does.
  void drop() {
    _joined.clear();
    _connections.last.dropFromServer();
  }

  void sendRaw(String topic, Map<String, dynamic> message) {
    _connections.last
        .push([null, null, 'realtime:$topic', 'broadcast', message]);
  }
}

class _FakeConnection implements WebSocketChannel {
  _FakeConnection(this._server);

  final FakeRealtimeServer _server;
  final StreamController<dynamic> _toClient = StreamController<dynamic>();
  late final _FakeSink _sink = _FakeSink(this);

  @override
  int? closeCode;

  @override
  String? closeReason;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  Stream<dynamic> get stream => _toClient.stream;

  @override
  WebSocketSink get sink => _sink;

  void push(List<Object?> frame) {
    if (!_toClient.isClosed) _toClient.add(jsonEncode(frame));
  }

  void _fromClient(Object? frame) {
    if (frame is! String) return;
    // Protocol 2.0.0 text frames are [join_ref, ref, topic, event, payload].
    final message = jsonDecode(frame);
    if (message is! List || message.length < 5) return;
    final event = message[3];
    if (event != 'phx_join' && event != 'phx_leave' && event != 'heartbeat') {
      return;
    }
    push([
      message[0],
      message[1],
      message[2],
      'phx_reply',
      {'status': 'ok', 'response': <String, dynamic>{}},
    ]);
    if (event == 'phx_join') _server._joined.add(message[2] as String);
    if (event == 'phx_leave') _server._joined.remove(message[2]);
  }

  void dropFromServer() {
    closeCode = 1006;
    unawaited(_toClient.close());
  }

  void _closeFromClient(int? code, String? reason) {
    if (_toClient.isClosed) return;
    closeCode = code;
    closeReason = reason;
    unawaited(_toClient.close());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this._connection);

  final _FakeConnection _connection;

  @override
  void add(Object? data) => _connection._fromClient(data);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async =>
      _connection._closeFromClient(closeCode, closeReason);

  @override
  Future<void> get done => Future<void>.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
