import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'desktop_auto_update.dart' show longAbsence;

/// Hace cuánto que nadie toca la app.
///
/// Cuenta con el reloj, no con un temporizador: un computador que durmió toda
/// la noche despierta sabiendo que pasaron las horas.
class AppActivity {
  AppActivity({DateTime Function()? now}) : _now = now ?? DateTime.now {
    _lastInputAt = _now();
  }

  static final AppActivity instance = AppActivity();

  final DateTime Function() _now;
  late DateTime _lastInputAt;
  bool _touched = false;
  bool _attached = false;
  final StreamController<Duration> _returns =
      StreamController<Duration>.broadcast();

  Duration get idleFor => _now().difference(_lastInputAt);

  DateTime? _lastBrowsedAt;

  /// Una pestaña del navegador del ERP cargó una página. Lo que se aprieta
  /// dentro de ella no siempre le llega a la app.
  void noteBrowsing() => _lastBrowsedAt = _now();

  /// Hace cuánto que nadie usa la app ni navega en ella. Una página que se
  /// recarga sola cuenta como uso: sirve para no estorbar, no para saber si
  /// hay una persona.
  Duration get quietFor {
    final browsed = _lastBrowsedAt;
    final sinceBrowsing =
        browsed == null ? idleFor : _now().difference(browsed);
    return sinceBrowsing < idleFor ? sinceBrowsing : idleFor;
  }

  /// Si alguien apretó o escribió algo desde que se abrió.
  bool get touched => _touched;

  /// La ventana sigue visible, pero nadie la usa. No se emite un evento por
  /// cada movimiento del mouse, sólo el primero después de esta pausa.
  static const idleAfter = Duration(minutes: 5);
  bool get isIdle => idleFor >= idleAfter;
  Stream<Duration> get resumes => _returns.stream;

  /// El primer toque después de [longAbsence], con cuánto duró la ausencia.
  Stream<Duration> get returns =>
      resumes.where((absence) => absence >= longAbsence);

  /// Empieza a escuchar el mouse, el dedo y el teclado. Llamarlo otra vez no
  /// hace nada.
  void attach() {
    if (_attached) return;
    _attached = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  void _onPointer(PointerEvent event) {
    // Aparecer y desaparecer no son de una persona: los manda el sistema.
    if (event is PointerAddedEvent || event is PointerRemovedEvent) return;
    noteInput(
      pressed: event is PointerDownEvent || event is PointerSignalEvent,
    );
  }

  bool _onKey(KeyEvent event) {
    noteInput(pressed: true);
    return false;
  }

  /// Alguien movió el mouse o, con [pressed], apretó o escribió.
  void noteInput({required bool pressed}) {
    final absence = idleFor;
    _lastInputAt = _now();
    if (pressed) _touched = true;
    if (absence >= idleAfter) _returns.add(absence);
  }
}
