import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../services/bike_camera.dart';
import '../services/bike_close_up.dart';
import '../services/bike_framing.dart';
import '../services/bike_framing_eye.dart';
import '../services/bike_intake_photos.dart';
import '../services/bike_photo_luma.dart';
import '../services/bike_wheels.dart';

/// La cámara que guía el ingreso de una bici (diseño de GPT aprobado por el
/// dueño el 2026-12-21). Se apunta, la foto sale sola y pasa a la siguiente.
/// Sólo la primera hace falta; el disparo a mano está siempre.
class BikeGuidedCameraPage extends StatefulWidget {
  const BikeGuidedCameraPage({
    super.key,
    this.camera,
    this.eye,
    this.wheelsIn = wheelsInPhoto,
    this.look = askPartLook,
  });

  final BikeCamera? camera;
  final FramingEye? eye;

  /// Busca las ruedas en la foto ya tomada.
  final Future<WheelPair?> Function(Uint8List photo) wheelsIn;

  /// Pregunta si en un acercamiento está la pieza.
  final PartLook look;

  /// Si este equipo saca la foto él mismo: un teléfono, con la app o desde su
  /// navegador. En un computador la saca el celular.
  static bool get supported => DeviceIdentity.isPhone;

  /// Si se puede abrir sin que la persona la toque. Un navegador sólo muestra la
  /// cámara en respuesta directa a un toque.
  static bool get opensAlone => DeviceBikeCamera.supported;

  /// En el navegador del teléfono no hay cuadros que mirar para guiar: abre la
  /// cámara de siempre, y con esa foto se sigue igual.
  static Future<BikeCapture?> open(BuildContext context,
      {BikeCamera? camera}) async {
    if (camera == null && !DeviceBikeCamera.supported) {
      final photo = await BikeIntakeSession.shoot();
      return photo == null ? null : BikeCapture.single(photo);
    }
    return Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<BikeCapture>(
        fullscreenDialog: true,
        builder: (_) => BikeGuidedCameraPage(camera: camera),
      ),
    );
  }

  @override
  State<BikeGuidedCameraPage> createState() => _BikeGuidedCameraPageState();
}

class _BikeGuidedCameraPageState extends State<BikeGuidedCameraPage> {
  late final BikeCamera _camera = widget.camera ?? DeviceBikeCamera();
  late final FramingEye _eye = widget.eye ?? FramingEye();
  final _photos = <BikeShot, Uint8List>{};
  BikeShot _shot = BikeShot.full;

  /// Quien guía el cambio y la manilla. Nulo con la bici entera.
  CloseUpGuide? _closeUp;
  FramingState _framing = const FramingState(FramingHint.aim);
  bool _shooting = false, _flash = false, _leaving = false;

  /// Una foto automática sin la bici entera se bota y se sigue mirando. A la
  /// segunda se acepta: peor que una foto regular es no poder avanzar.
  int _rejected = 0;

  @override
  void initState() {
    super.initState();
    _camera
      ..addListener(_refresh)
      ..onFrame = _onFrame;
    _eye.onState = _onFraming;
    unawaited(_camera.open());
    // Que la función ya esté despierta cuando llegue el primer acercamiento.
    unawaited(widget.look(BikeShot.drivetrain, null));
  }

  void _onFrame(LumaFrame frame, Duration at) {
    final closeUp = _closeUp;
    closeUp == null ? _eye.look(frame, at) : _onFraming(closeUp.see(frame, at));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final shot in BikeShot.values) {
      for (final fits in const [false, true]) {
        unawaited(precacheImage(AssetImage(_guide(shot, fits)), context));
      }
    }
  }

  @override
  void dispose() {
    _eye.dispose();
    _camera.removeListener(_refresh);
    unawaited(_camera.close().whenComplete(_camera.dispose));
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _onFraming(FramingState state) {
    if (!mounted || _shooting || _leaving) return;
    if (state.fits && !_framing.fits) HapticFeedback.selectionClick();
    setState(() => _framing = state);
    if (state.shoot) unawaited(_shoot(byItself: true));
  }

  Future<void> _shoot({bool byItself = false}) async {
    if (_shooting || _leaving || !_camera.ready) return;
    final shot = _shot;
    setState(() => _shooting = _flash = true);
    unawaited(HapticFeedback.mediumImpact());
    unawaited(SystemSound.play(SystemSoundType.click));
    Timer(const Duration(milliseconds: 110), () {
      if (mounted) setState(() => _flash = false);
    });
    try {
      final photo = await _camera.shoot();
      if (!mounted || _leaving) return;
      if (shot == BikeShot.full && byItself && _rejected < 1) {
        final wheels = await widget.wheelsIn(photo);
        if (!mounted || _leaving) return;
        if (wheels == null) {
          _rejected++;
          _aim(shot);
          return;
        }
      }
      _photos[shot] = photo;
      _next();
    } on Object catch (error) {
      debugPrint('La foto no salió: $error');
      if (mounted) _aim(shot);
    } finally {
      if (mounted) setState(() => _shooting = false);
    }
  }

  void _aim(BikeShot shot) {
    setState(() {
      _shot = shot;
      _framing = const FramingState(FramingHint.aim);
      _closeUp = shot == BikeShot.full
          ? null
          : CloseUpGuide(shot, glimpse: _camera.glimpse, look: widget.look);
    });
    if (shot == BikeShot.full) _eye.restart();
  }

  void _next() {
    final left = BikeShot.values.where((s) => !_photos.containsKey(s));
    left.isEmpty ? _finish() : _aim(left.first);
  }

  void _finish() {
    if (_leaving || !_photos.containsKey(BikeShot.full)) return;
    _leaving = true;
    Navigator.of(context).pop(BikeCapture(Map.unmodifiable(_photos)));
  }

  static String _guide(BikeShot shot, bool fits) {
    final part = switch (shot) {
      BikeShot.full => 'bici',
      BikeShot.drivetrain => 'cambio',
      BikeShot.cockpit => 'mando',
    };
    return 'assets/images/bike_camera/guia-$part-${fits ? 'calza' : 'buscando'}.webp';
  }

  @override
  Widget build(BuildContext context) {
    final look = _Look.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light
          .copyWith(systemNavigationBarColor: look.night),
      child: Scaffold(
        backgroundColor: look.night,
        body: SafeArea(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: LayoutBuilder(builder: (context, box) {
              final view = _view(look);
              if (box.maxWidth > box.maxHeight) {
                return Row(children: [
                  Expanded(child: view),
                  SizedBox(
                    width: 216,
                    child: Column(children: [
                      _bar(look),
                      Expanded(
                          child: Center(child: _steps(look, column: true))),
                      _controls(look),
                    ]),
                  ),
                ]);
              }
              return Column(children: [
                _bar(look),
                Expanded(child: view),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                  child: _steps(look),
                ),
                _controls(look),
              ]);
            }),
          ),
        ),
      ),
    );
  }

  Widget _bar(_Look look) => SizedBox(
        height: 56,
        child: Row(children: [
          IconButton(
            tooltip: 'Cerrar',
            constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
            color: look.ink,
            icon: const Icon(Icons.close_rounded, size: 28),
            onPressed: () {
              _leaving = true;
              Navigator.of(context).pop();
            },
          ),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(_shot.label,
                    maxLines: 1,
                    style: TextStyle(
                        color: look.ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          SizedBox(
            width: 56,
            child: _camera.hasTorch
                ? IconButton(
                    tooltip: _camera.torch ? 'Apagar luz' : 'Prender luz',
                    constraints:
                        const BoxConstraints(minWidth: 56, minHeight: 56),
                    color: _camera.torch ? look.warm : look.ink,
                    icon: Icon(
                        _camera.torch
                            ? Icons.flash_on_rounded
                            : Icons.flash_off_rounded,
                        size: 26),
                    onPressed: () => _camera.setTorch(!_camera.torch),
                  )
                : null,
          ),
        ]),
      );

  Widget _view(_Look look) {
    final problem = _camera.problem;
    if (problem != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.no_photography_outlined, size: 44, color: look.soft),
          const SizedBox(height: 14),
          Text(problem, style: TextStyle(color: look.ink, fontSize: 16)),
          if (problem.contains('permiso')) ...[
            const SizedBox(height: 18),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(140, 48)),
              onPressed: openAppSettings,
              child: const Text('Abrir ajustes'),
            ),
          ],
        ]),
      );
    }
    if (!_camera.ready) {
      return Center(
        child: SizedBox.square(
          dimension: 30,
          child: CircularProgressIndicator(strokeWidth: 3, color: look.soft),
        ),
      );
    }
    return Center(
      child: AspectRatio(
        aspectRatio: 1 / _camera.tall,
        child: LayoutBuilder(builder: (context, box) {
          final size = box.biggest;
          return ClipRect(
            child: Stack(fit: StackFit.expand, children: [
              _camera.preview(),
              if (!_shooting)
                _GuideOverlay(
                  shot: _shot,
                  size: size,
                  framing: _framing,
                  asset: _guide,
                  green: look.green,
                ),
              Positioned(
                top: 14,
                left: 12,
                right: 12,
                child: Center(child: _hint(look)),
              ),
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _flash ? .85 : 0,
                  duration: Duration(milliseconds: _flash ? 0 : 160),
                  child: const ColoredBox(color: Colors.white),
                ),
              ),
            ]),
          );
        }),
      ),
    );
  }

  Widget _hint(_Look look) {
    final hint = _framing.hint;
    final text = _shooting
        ? 'Quieto'
        : hint != FramingHint.aim
            ? hint.label
            : switch (_shot) {
                BikeShot.full => hint.label,
                BikeShot.drivetrain => 'Apunta al cambio trasero',
                BikeShot.cockpit => 'Números del mando derecho',
              };
    final fits = _framing.fits || _shooting;
    return Semantics(
      liveRegion: true,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 140),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: look.night.withValues(alpha: .9),
            borderRadius: BorderRadius.circular(26),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 11, 22, 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                fits
                    ? Icons.check_rounded
                    : switch (hint) {
                        FramingHint.aim => Icons.center_focus_strong_rounded,
                        FramingHint.closer => Icons.zoom_in_map_rounded,
                        FramingHint.back => Icons.zoom_out_map_rounded,
                        FramingHint.left => Icons.arrow_back_rounded,
                        FramingHint.right => Icons.arrow_forward_rounded,
                        FramingHint.up => Icons.arrow_upward_rounded,
                        FramingHint.down => Icons.arrow_downward_rounded,
                        FramingHint.level => Icons.screen_rotation_alt_rounded,
                        FramingHint.light => Icons.wb_sunny_outlined,
                        FramingHint.still => Icons.back_hand_outlined,
                        FramingHint.tap => Icons.touch_app_outlined,
                      },
                size: 24,
                color: fits ? look.green : look.ink,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: look.ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _steps(_Look look, {bool column = false}) {
    final steps = [
      for (final shot in BikeShot.values)
        _StepButton(
          shot: shot,
          photo: _photos[shot],
          current: shot == _shot,
          look: look,
          onTap: _shooting ? null : () => _aim(shot),
        ),
    ];
    return column
        ? Column(mainAxisSize: MainAxisSize.min, children: [
            // Un teléfono acostado, con sus barras, no siempre deja 62 a cada uno.
            for (final step in steps)
              Flexible(
                child: Container(
                    width: 150,
                    height: 68,
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: step),
              ),
          ])
        : SizedBox(
            height: 78,
            child: Row(children: [
              for (final (i, step) in steps.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: step),
              ],
            ]),
          );
  }

  Widget _controls(_Look look) {
    final done = _photos.containsKey(BikeShot.full);
    return SizedBox(
      height: 108,
      child: Row(children: [
        const Expanded(child: SizedBox()),
        Semantics(
          button: true,
          label: 'Sacar foto',
          child: GestureDetector(
            key: const ValueKey('bike-camera-shutter'),
            behavior: HitTestBehavior.opaque,
            onTap: _shooting || !_camera.ready ? null : _shoot,
            child: SizedBox.square(
              dimension: 84,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _shooting ? 1 : _framing.hold),
                duration: Duration(
                    milliseconds: _framing.hold == 0 && !_shooting ? 0 : 110),
                builder: (context, hold, _) => CustomPaint(
                    painter: _Shutter(hold, look.green, look.night)),
              ),
            ),
          ),
        ),
        Expanded(
          child: done
              // Con el teléfono acostado le quedan unos 90 puntos.
              ? LayoutBuilder(
                  builder: (context, room) => Center(
                    child: FilledButton(
                      key: const ValueKey('bike-camera-done'),
                      style: FilledButton.styleFrom(
                        minimumSize: Size(math.min(96, room.maxWidth - 16), 50),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        backgroundColor: look.active,
                        foregroundColor: look.onActive,
                        textStyle: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(
                                fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      onPressed: _shooting ? null : _finish,
                      child: const Text('Listo', softWrap: false),
                    ),
                  ),
                )
              : const SizedBox(),
        ),
      ]),
    );
  }
}

/// Los colores de esta pantalla. Va siempre oscura, también con el tema claro:
/// lo que manda es la imagen de la cámara.
class _Look {
  const _Look(this.night, this.raised, this.active, this.onActive);
  factory _Look.of(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final scheme = Theme.of(context).colorScheme;
    final dark = shell.canvas.computeLuminance() < .08;
    return _Look(
      dark ? shell.canvas : const Color(0xFF07131F),
      dark ? shell.raised : const Color(0xFF16293B),
      scheme.brightness == Brightness.light
          ? scheme.primary
          : scheme.primaryContainer,
      scheme.brightness == Brightness.light
          ? scheme.onPrimary
          : scheme.onPrimaryContainer,
    );
  }

  final Color night, raised, active, onActive;
  Color get ink => Colors.white;
  Color get soft => const Color(0xFFB7C5D3);
  Color get green => const Color(0xFF19E08A);
  Color get warm => const Color(0xFFFFD166);
}

class _StepButton extends StatelessWidget {
  const _StepButton(
      {required this.shot,
      required this.photo,
      required this.current,
      required this.look,
      required this.onTap});
  final BikeShot shot;
  final Uint8List? photo;
  final bool current;
  final _Look look;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final taken = photo;
    final icon = switch (shot) {
      BikeShot.full => 'bici',
      BikeShot.drivetrain => 'cambio',
      BikeShot.cockpit => 'mando',
    };
    return Semantics(
      button: true,
      selected: current,
      label: taken == null ? shot.label : '${shot.label}, lista. Repetir',
      excludeSemantics: true,
      child: Material(
        color: current ? look.active : look.raised,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(fit: StackFit.expand, children: [
            if (taken != null)
              Opacity(
                opacity: current ? .35 : .6,
                child: Image.memory(taken,
                    fit: BoxFit.cover, cacheWidth: 320, gaplessPlayback: true),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(
                      child: taken != null
                          ? Icon(Icons.check_circle_rounded,
                              color: look.green, size: 26)
                          : Image.asset(
                              'assets/images/bike_camera/paso-$icon.webp',
                              height: 30),
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(shot.label,
                          maxLines: 1,
                          style: TextStyle(
                              color: current && taken == null
                                  ? look.onActive
                                  : look.ink,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600)),
                    ),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Dónde va dibujada la guía: su centro, su ancho y su giro.
class _Pose {
  const _Pose(this.center, this.width, this.angle);
  final Offset center;
  final double width, angle;
}

class _PoseTween extends Tween<_Pose> {
  _PoseTween({super.end});
  @override
  _Pose lerp(double t) {
    final a = begin ?? end!, b = end!;
    return _Pose(Offset.lerp(a.center, b.center, t)!,
        a.width + (b.width - a.width) * t, a.angle + (b.angle - a.angle) * t);
  }
}

/// La guía sobre la imagen. Mientras busca, marca dónde poner la bici. Cuando
/// calza se pega a las ruedas de verdad y pasa a verde, con línea continua: el
/// color no es la única señal.
class _GuideOverlay extends StatelessWidget {
  const _GuideOverlay(
      {required this.shot,
      required this.size,
      required this.framing,
      required this.asset,
      required this.green});
  final BikeShot shot;
  final Size size;
  final FramingState framing;
  final String Function(BikeShot shot, bool fits) asset;
  final Color green;

  /// En el dibujo de la bici, de 1200 x 800: las ruedas van a 686 una de otra y
  /// su punto medio, 155 bajo el centro.
  static const _span = 686 / 1200, _drop = 155 / 1200;

  _Pose get _pose {
    if (shot != BikeShot.full) {
      return _Pose(
          size.center(Offset.zero), math.min(size.width, size.height) * .84, 0);
    }
    final wheels = framing.wheels;
    if (framing.fits && wheels != null) {
      final a = Offset(wheels.left.x, wheels.left.y) * size.width;
      final b = Offset(wheels.right.x, wheels.right.y) * size.width;
      final angle = wheels.tilt * math.pi / 180;
      final width = (b - a).distance / _span;
      final middle = (a + b) / 2;
      return _Pose(
          middle - Offset(-math.sin(angle), math.cos(angle)) * (width * _drop),
          width,
          angle);
    }
    final width = math.min(size.width * .95, size.height * .92 * 1.5);
    return _Pose(size.center(Offset(0, size.height * .03)), width, 0);
  }

  @override
  Widget build(BuildContext context) {
    final tall = shot == BikeShot.full ? 800 / 1200 : 1.0;
    final still = MediaQuery.disableAnimationsOf(context);
    Widget line(bool fits, Color color) => Image.asset(asset(shot, fits),
        fit: BoxFit.fill, color: color, excludeFromSemantics: true);
    return IgnorePointer(
      child: TweenAnimationBuilder<_Pose>(
        key: ValueKey(shot),
        tween: _PoseTween(end: _pose),
        duration: Duration(milliseconds: still ? 0 : 200),
        curve: Curves.easeOut,
        builder: (context, pose, _) => Stack(children: [
          Positioned(
            left: pose.center.dx - pose.width / 2,
            top: pose.center.dy - pose.width * tall / 2,
            width: pose.width,
            height: pose.width * tall,
            child: Transform.rotate(
              angle: pose.angle,
              child: Stack(fit: StackFit.expand, children: [
                // Una sombra corrida: el blanco se pierde contra un muro claro.
                Transform.translate(
                    offset: const Offset(1.2, 1.6),
                    child:
                        line(framing.fits, Colors.black.withValues(alpha: .5))),
                line(framing.fits, framing.fits ? green : Colors.white),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Shutter extends CustomPainter {
  const _Shutter(this.hold, this.green, this.night);
  final double hold;
  final Color green, night;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas
      ..drawCircle(
          center,
          r - 3,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..color = Colors.white)
      ..drawCircle(center, r - 9, Paint()..color = Colors.white);
    if (hold > 0) {
      canvas.drawArc(
          Rect.fromCircle(center: center, radius: r - 3),
          -math.pi / 2,
          2 * math.pi * hold,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..strokeCap = StrokeCap.round
            ..color = green);
    }
  }

  @override
  bool shouldRepaint(_Shutter old) => old.hold != hold || old.green != green;
}
