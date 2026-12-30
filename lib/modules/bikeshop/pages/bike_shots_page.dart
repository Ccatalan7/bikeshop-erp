import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/bike_framing.dart' show BikeShot;
import '../services/bike_intake_photos.dart';

/// Las tres fotos de una bici con la cámara de siempre.
///
/// El navegador de un teléfono no deja mirar lo que ve la cámara, así que no hay
/// cómo guiarla (`BikeGuidedCameraPage`). Hasta el 2026-12-29 ahí se pedía una
/// sola, y las bicis que ingresó un mecánico desde su iPhone quedaron sin cambio,
/// mandos ni velocidades. Cada una se abre con un toque: el navegador no muestra
/// la cámara de otra forma.
class BikeShotsPage extends StatefulWidget {
  const BikeShotsPage({super.key, required this.full});

  /// La completa, que ya se sacó.
  final Uint8List full;

  static Future<BikeCapture?> open(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final full = await BikeIntakeSession.shoot();
    if (full == null || !navigator.mounted) return null;
    return navigator.push(MaterialPageRoute<BikeCapture>(
      fullscreenDialog: true,
      builder: (_) => BikeShotsPage(full: full),
    ));
  }

  @override
  State<BikeShotsPage> createState() => _BikeShotsPageState();
}

class _BikeShotsPageState extends State<BikeShotsPage> {
  late final _photos = <BikeShot, Uint8List>{BikeShot.full: widget.full};
  BikeShot _seen = BikeShot.full;
  bool _shooting = false;

  BikeShot? get _next =>
      BikeShot.values.where((shot) => !_photos.containsKey(shot)).firstOrNull;

  Future<void> _shoot(BikeShot shot) async {
    if (_shooting) return;
    setState(() => _shooting = true);
    try {
      final photo = await BikeIntakeSession.shoot();
      if (!mounted || photo == null) return;
      setState(() {
        _photos[shot] = photo;
        _seen = shot;
      });
    } on Exception catch (error) {
      debugPrint('La cámara no abrió: $error');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('No se pudo abrir la cámara')));
    } finally {
      if (mounted) setState(() => _shooting = false);
    }
  }

  void _done() =>
      Navigator.of(context).pop(BikeCapture(Map.unmodifiable(_photos)));

  static String _ask(BikeShot shot) => switch (shot) {
        BikeShot.full => 'Foto de la bici completa',
        BikeShot.drivetrain => 'Foto del cambio trasero',
        BikeShot.cockpit => 'Foto del mando derecho',
      };

  @override
  Widget build(BuildContext context) {
    const ink = Colors.white;
    final next = _next;
    // Un botón con su propio estilo no hereda la letra de la app.
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    return Theme(
      data: ThemeData(
        brightness: Brightness.dark,
        fontFamily: font,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(
                key: const ValueKey('bike-shots-close'),
                tooltip: 'Cancelar',
                constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, color: ink),
              ),
              Expanded(
                child: Text(
                  '${_photos.length} de ${BikeShot.values.length} fotos',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('bike-shots-again'),
                tooltip: 'Repetir ${_seen.short.toLowerCase()}',
                constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
                onPressed: _shooting ? null : () => unawaited(_shoot(_seen)),
                icon: const Icon(Icons.replay_rounded, color: ink),
              ),
            ]),
            Expanded(
              child: Semantics(
                image: true,
                label: _seen.label,
                child: Image.memory(
                  _photos[_seen]!,
                  key: ValueKey('bike-shots-seen-${_seen.file}'),
                  fit: BoxFit.contain,
                  width: double.infinity,
                  // Enteras, las tres pasan de 150 MB, y Safari recarga la
                  // página que se pasa de memoria: se perdían las fotos.
                  cacheWidth: math.min(
                      1600,
                      (MediaQuery.sizeOf(context).width *
                              MediaQuery.devicePixelRatioOf(context))
                          .round()),
                  gaplessPlayback: true,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(children: [
                for (final (index, shot) in BikeShot.values.indexed) ...[
                  if (index > 0) const SizedBox(width: 10),
                  Expanded(child: _tile(shot, isNext: shot == next)),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('bike-shots-next'),
                    style: FilledButton.styleFrom(
                      backgroundColor: ink,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(0, 56),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15)),
                      textStyle: TextStyle(
                          fontFamily: font,
                          fontSize: 16,
                          fontWeight: FontWeight.w700),
                    ),
                    onPressed: _shooting
                        ? null
                        : next == null
                            ? _done
                            : () => unawaited(_shoot(next)),
                    icon: Icon(next == null
                        ? Icons.check_rounded
                        : Icons.photo_camera_outlined),
                    label: Text(next == null ? 'Listo' : _ask(next)),
                  ),
                ),
                // Una bici sin cambio, o que ya se la llevan: se sigue igual.
                if (next != null) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    key: const ValueKey('bike-shots-done'),
                    style: TextButton.styleFrom(
                      foregroundColor: ink,
                      textStyle: TextStyle(
                          fontFamily: font,
                          fontSize: 15,
                          fontWeight: FontWeight.w600),
                      minimumSize: const Size(72, 56),
                    ),
                    onPressed: _shooting ? null : _done,
                    child: const Text('Seguir'),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _tile(BikeShot shot, {required bool isNext}) {
    final photo = _photos[shot];
    final selected = photo != null && shot == _seen;
    return Semantics(
      button: true,
      selected: selected,
      label: photo == null ? _ask(shot) : shot.label,
      excludeSemantics: true,
      child: Material(
        color: const Color(0xFF1B1D21),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(
            color: selected || isNext ? Colors.white : const Color(0xFF3A3E45),
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('bike-shots-${shot.file}'),
          onTap: _shooting
              ? null
              : photo == null
                  ? () => unawaited(_shoot(shot))
                  : () => setState(() => _seen = shot),
          child: SizedBox(
            height: 84,
            child: Stack(fit: StackFit.expand, children: [
              if (photo != null)
                Image.memory(photo,
                    fit: BoxFit.cover, cacheWidth: 400, gaplessPlayback: true)
              else
                const Padding(
                  padding: EdgeInsets.only(bottom: 20),
                  child: Icon(Icons.photo_camera_outlined,
                      color: Colors.white70, size: 24),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  color: Colors.black.withValues(alpha: .6),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    shot.short,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
