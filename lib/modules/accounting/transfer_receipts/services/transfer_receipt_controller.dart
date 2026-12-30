import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/receipt_option.dart';
import '../models/transfer_receipt.dart';
import 'transfer_receipt_matcher.dart';
import 'transfer_receipt_service.dart';

enum TransferReceiptStage {
  /// Está apagado, o no le toca a esta persona: no se dice nada.
  none,
  reading,

  /// La imagen no es el comprobante de una transferencia hecha.
  other,

  /// No se pudo leer: se puede intentar otra vez.
  unread,

  /// Leído y sin anotar.
  ready,
  noted,
}

enum ReceiptImageState { none, saving, saved, failed }

/// Un comprobante desde que llega la imagen hasta que queda anotado. Lo usan el
/// menú Compartir del teléfono, «Hoy» y el asistente.
class TransferReceiptController extends ChangeNotifier {
  TransferReceiptController({
    required this.load,
    TransferReceiptService? service,
  }) : _service = service ?? TransferReceiptService.shared;

  final TransferReceiptService _service;

  /// La imagen, recién cuando se sabe que hace falta.
  final Future<ReceiptImage> Function() load;

  ReceiptImage? _image;
  ReceiptImage? get image => _image;

  TransferReceiptStage _stage = TransferReceiptStage.none;
  TransferReceiptStage get stage => _stage;

  TransferReceiptReading? _reading;
  TransferReceiptReading? get reading => _reading;
  TransferReceiptSheet? _sheet;
  TransferReceiptSheet? get sheet => _sheet;
  ReceiptMatch? _match;
  ReceiptMatch? get match => _match;

  /// Lo que se va a anotar. Nulo mientras nadie elige.
  ReceiptOption? _option;
  ReceiptOption? get option => _option;

  NotedReceipt? _noted;
  NotedReceipt? get noted => _noted;
  ReceiptImageState _imageState = ReceiptImageState.none;
  ReceiptImageState get imageState => _imageState;

  bool _busy = false;
  bool get isBusy => _busy;
  TransferReceiptProblem? _problem;
  TransferReceiptProblem? get problem => _problem;

  /// Salió de otra cuenta: la cartola del taller no la va a mostrar. Lo dice una
  /// persona si igual se anota.
  bool _isOwnAnyway = false;
  bool get isForeign => _reading?.own == false && !_isOwnAnyway;

  /// Un reintento lleva la misma: dos toques, o una respuesta que se perdió, son
  /// un solo pago.
  String _key = const Uuid().v4();
  bool _isDisposed = false;
  Future<void>? _started;

  /// Cuando se termina de leer: si es el comprobante de una transferencia.
  Future<bool> get isReceipt async {
    if (_stage == TransferReceiptStage.none ||
        _stage == TransferReceiptStage.reading) {
      await _started;
    }
    return _stage == TransferReceiptStage.ready ||
        _stage == TransferReceiptStage.noted;
  }

  bool get canNote =>
      !_busy &&
      !isForeign &&
      switch (_option) {
        null || PayrollOption() => false,
        ExpenseOption(:final account) => account != null,
        _ => true,
      };

  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    if (!await _service.isOn() || _isDisposed) return;
    await read();
  }

  Future<void> read() async {
    _to(TransferReceiptStage.reading);
    try {
      final image = _image ??= await load();
      final reading = _reading ??= await _service.read(image);
      if (_isDisposed) return;
      if (reading == null) return _to(TransferReceiptStage.other);
      await _look();
    } catch (error) {
      debugPrint('[TransferReceipt] unread: ${error.runtimeType}');
      _to(TransferReceiptStage.unread);
    }
  }

  Future<void> _look({ReceiptParty? party}) async {
    final sheet = await _service.sheet(_reading!);
    if (_isDisposed) return;
    _sheet = sheet;
    if (sheet.noted case final noted?) {
      _noted = noted;
      _to(TransferReceiptStage.noted);
      // La que no alcanzó a subir la primera vez.
      if (noted.fileId == null) unawaited(_saveImage());
      return;
    }
    _noted = null;
    _place(party: party);
    _to(TransferReceiptStage.ready);
  }

  void _place({ReceiptParty? party}) {
    final match =
        _match = TransferReceiptMatcher.match(_reading!, _sheet!, party: party);
    _option = match.chosen;
  }

  void choose(ReceiptOption option) {
    if (_busy) return;
    _option = option;
    _problem = null;
    _tell();
  }

  /// A quién fue, cuando el nombre no se reconoce o no es ése.
  void chooseParty(ReceiptParty party) {
    if (_busy) return;
    _problem = null;
    _place(party: party);
    _tell();
  }

  void noteAnyway() {
    _isOwnAnyway = true;
    _tell();
  }

  Future<void> note() async {
    final option = _option;
    if (!canNote || option == null) return;
    _begin();
    try {
      final noted = await _service.note(
          operationKey: _key, reading: _reading!, option: option);
      _noted = noted;
      _busy = false;
      _to(TransferReceiptStage.noted);
      // El pago ya quedó; la imagen sube después, aunque se cierre la pantalla.
      if (noted.fileId == null) {
        unawaited(_saveImage());
      }
    } on TransferReceiptException catch (error) {
      _busy = false;
      _problem = error.problem;
      if (error.problem == TransferReceiptProblem.changed) {
        // Con otra llave: lo que se mira ahora es otra cosa.
        _key = const Uuid().v4();
        try {
          await _look();
          _problem =
              _stage == TransferReceiptStage.ready ? error.problem : null;
        } on TransferReceiptException catch (_) {}
      }
      _tell();
    }
  }

  Future<void> retryImage() => _saveImage();

  Future<void> _saveImage() async {
    final noted = _noted;
    final image = _image;
    if (noted == null ||
        image == null ||
        _imageState == ReceiptImageState.saving) {
      return;
    }
    _imageState = ReceiptImageState.saving;
    _tell();
    try {
      _noted = await _service.attach(noted, image);
      _imageState = ReceiptImageState.saved;
    } on TransferReceiptException catch (_) {
      _imageState = ReceiptImageState.failed;
    }
    _tell();
  }

  Future<void> undo() async {
    final noted = _noted;
    if (noted == null || _busy) return;
    _begin();
    try {
      await _service.undo(noted.id);
    } on TransferReceiptException catch (error) {
      _busy = false;
      _problem = error.problem;
      return _tell();
    }
    _imageState = ReceiptImageState.none;
    _key = const Uuid().v4();
    // Se sigue mostrando el que se deshizo hasta saber qué puede ser: «anotado»
    // sin un pago no tiene qué dibujar.
    try {
      await _look();
    } on TransferReceiptException catch (_) {
      // Deshecho ya está: lo que falta es volver a mirar.
      _noted = null;
      _stage = TransferReceiptStage.unread;
    }
    _busy = false;
    _tell();
  }

  void _begin() {
    _busy = true;
    _problem = null;
    _tell();
  }

  void _to(TransferReceiptStage stage) {
    _stage = stage;
    _tell();
  }

  void _tell() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
