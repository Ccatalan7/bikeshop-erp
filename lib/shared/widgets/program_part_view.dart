import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/deferred_load_failure.dart';
import '../services/program_part.dart';
import '../utils/web_url.dart' show hideHtmlLoadingScreen;
import 'deferred_load_notice.dart';

/// Lo que vive en un [ProgramPart]: lo dibuja si ya está y, si no, espera.
///
/// Una vez dibujado, no vuelve a la espera aunque lo reconstruyan: con otro
/// widget en su lugar Flutter botaría el estado de la pantalla. Pasó el
/// 2026-08-01, al cruzar los 900 px: la conciliación de una cartola volvía al
/// paso 1.
class ProgramPartView extends StatefulWidget {
  const ProgramPartView({
    super.key,
    required this.part,
    required this.builder,
    this.frame,
  });

  final ProgramPart part;

  /// Nombra cosas de [part]: sólo se llama cuando ya está.
  final WidgetBuilder builder;

  /// Dónde va la espera, o el aviso si no se pudo bajar. Una página los pone en
  /// el marco del ERP; sin él, ocupan el lugar de lo que falta.
  final Widget Function(BuildContext context, Widget body)? frame;

  @override
  State<ProgramPartView> createState() => _ProgramPartViewState();
}

class _ProgramPartViewState extends State<ProgramPartView> {
  late bool _isLoaded;
  DeferredLoadFailure? _failure;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(ProgramPartView old) {
    super.didUpdateWidget(old);
    if (!identical(old.part, widget.part)) _start();
  }

  void _start() {
    final part = widget.part;
    _failure = null;
    _isLoaded = part.isLoaded;
    unawaited(part.rememberUse());
    _isLoaded ? _liftSplash() : unawaited(_wait(part));
  }

  static bool _splashIsUp = kIsWeb;

  /// En la web, el logo de carga de la página tapa el ERP hasta aquí: hasta que
  /// hay una pantalla que mostrar. Hasta el 2026-12-30 lo quitaba un plazo fijo
  /// de 4 segundos, con la pantalla ya dibujada debajo cada vez que se abría.
  void _liftSplash() {
    if (!_splashIsUp) return;
    _splashIsUp = false;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => hideHtmlLoadingScreen());
  }

  Future<void> _wait(ProgramPart part) async {
    DeferredLoadFailure? failure;
    try {
      await part.load();
    } catch (error) {
      failure =
          DeferredLoadFailure.of(error) ?? DeferredLoadFailure.unavailable;
    }
    if (!mounted || !identical(part, widget.part)) return;
    setState(() {
      _failure = failure;
      _isLoaded = failure == null;
    });
    // El aviso de que no se pudo bajar también tiene que verse.
    _liftSplash();
  }

  void _retry() {
    setState(() => _failure = null);
    unawaited(_wait(widget.part));
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoaded) return widget.builder(context);
    final failure = _failure;
    final body = failure != null
        ? DeferredLoadNotice(failure: failure, onRetry: _retry)
        : const Center(
            child: SizedBox.square(
              dimension: 40,
              child: CircularProgressIndicator(),
            ),
          );
    return widget.frame?.call(context, body) ?? body;
  }
}
