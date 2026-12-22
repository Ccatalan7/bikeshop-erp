import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'bike_framing.dart';
import 'bike_wheels.dart';

/// Mira los cuadros fuera de la pantalla: buscar ruedas toma entre 15 y 40 ms, y
/// en el hilo de la pantalla eso es un tirón en cada cuadro.
abstract class FramingEye {
  factory FramingEye() => kIsWeb ? InlineFramingEye() : _IsolateEye();

  void Function(FramingState state)? onState;

  /// Empieza de nuevo con la bici entera.
  void restart();

  /// Un cuadro que llega mientras se mira otro se bota: importa el de ahora.
  void look(LumaFrame frame, Duration at);
  void dispose();
}

/// En la misma pantalla: para las pruebas y la web.
class InlineFramingEye implements FramingEye {
  @override
  void Function(FramingState state)? onState;
  BikeFramer _framer = BikeFramer();

  @override
  void restart() => _framer = BikeFramer();

  @override
  void look(LumaFrame frame, Duration at) =>
      onState?.call(_framer.look(frame, at));

  @override
  void dispose() => onState = null;
}

class _IsolateEye implements FramingEye {
  _IsolateEye() {
    unawaited(_start());
  }

  @override
  void Function(FramingState state)? onState;
  final _inbox = ReceivePort();
  Isolate? _isolate;
  SendPort? _eye;
  bool _busy = false, _gone = false;

  /// Un estado pedido antes de empezar de nuevo habla de lo anterior.
  int _turn = 0;

  Future<void> _start() async {
    _inbox.listen((message) {
      if (_gone) return;
      if (message is SendPort) {
        _eye = message;
        message.send(_turn);
      } else if (message is (FramingState, int)) {
        _busy = false;
        if (message.$2 == _turn) onState?.call(message.$1);
      }
    });
    final isolate = await Isolate.spawn(_run, _inbox.sendPort,
        debugName: 'ruedas', errorsAreFatal: false);
    if (_gone) {
      isolate.kill(priority: Isolate.immediate);
    } else {
      _isolate = isolate;
    }
  }

  @override
  void restart() => _eye?.send(++_turn);

  @override
  void look(LumaFrame frame, Duration at) {
    final eye = _eye;
    if (eye == null || _busy || _gone) return;
    _busy = true;
    eye.send((
      TransferableTypedData.fromList([frame.luma]),
      frame.width,
      frame.height,
      at.inMicroseconds
    ));
  }

  @override
  void dispose() {
    _gone = true;
    onState = null;
    _inbox.close();
    _isolate?.kill(priority: Isolate.immediate);
  }

  static void _run(SendPort out) {
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    final inline = InlineFramingEye();
    var turn = 0;
    inline.onState = (state) => out.send((state, turn));
    inbox.listen((message) {
      if (message is int) {
        turn = message;
        inline.restart();
      } else if (message is (TransferableTypedData, int, int, int)) {
        try {
          inline.look(
              LumaFrame(message.$2, message.$3,
                  message.$1.materialize().asUint8List()),
              Duration(microseconds: message.$4));
        } on Object {
          // Un cuadro raro no puede dejar la guía muerta: se pide el siguiente.
          out.send((const FramingState(FramingHint.aim), turn));
        }
      }
    });
  }
}
