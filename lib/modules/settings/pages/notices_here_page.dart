import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/web_notices/notices_browser.dart';
import '../../../shared/services/web_notices/web_notices.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';

/// Los avisos en este teléfono, paso a paso (20261231043000).
///
/// Un iPhone sólo los deja en la página agregada a la pantalla de inicio. En
/// Safari esta página muestra cómo agregarla; abierta desde el ícono, pide el
/// permiso y espera a que la persona toque un aviso de verdad: es la única
/// prueba de que suena.
class NoticesHerePage extends StatefulWidget {
  const NoticesHerePage({
    super.key,
    this.arrived = false,
    this.notices,
    this.patience = const Duration(seconds: 15),
  });

  /// Se abrió tocando el aviso de prueba.
  final bool arrived;
  final WebNotices? notices;

  /// Cuánto se espera el toque antes de ayudar.
  final Duration patience;

  @override
  State<NoticesHerePage> createState() => _NoticesHerePageState();
}

enum _Stage { icon, ask, touch, done, blocked, none }

class _NoticesHerePageState extends State<NoticesHerePage> {
  late final WebNotices _notices = widget.notices ?? WebNotices.instance;
  Timer? _wait;
  bool _late = false, _sending = false, _touching = false;

  @override
  void initState() {
    super.initState();
    if (widget.arrived) unawaited(_notices.prove());
  }

  @override
  void didUpdateWidget(NoticesHerePage old) {
    super.didUpdateWidget(old);
    if (widget.arrived && !old.arrived) unawaited(_notices.prove());
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  _Stage get _stage => switch (_notices.state) {
        WebNoticesState.needsIcon => _Stage.icon,
        WebNoticesState.off => _Stage.ask,
        WebNoticesState.blocked => _Stage.blocked,
        WebNoticesState.on =>
          _notices.proved && !_touching ? _Stage.done : _Stage.touch,
        WebNoticesState.unavailable => _Stage.none,
      };

  void _expectTouch() {
    _wait?.cancel();
    setState(() {
      _touching = true;
      _late = false;
    });
    _wait = Timer(widget.patience, () {
      if (mounted) setState(() => _late = true);
    });
  }

  Future<void> _turnOn() async {
    if (await _notices.turnOn() && mounted) _expectTouch();
  }

  Future<void> _tryOne() async {
    setState(() => _sending = true);
    final sent = await _notices.tryOne();
    if (!mounted) return;
    setState(() => _sending = false);
    if (sent) {
      _expectTouch();
    } else {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(const SnackBar(content: Text('El aviso no salió')));
    }
  }

  void _leave() => ReturnNavigation.close(context, fallbackRoute: '/dashboard');

  String get _device => switch (defaultTargetPlatform) {
        TargetPlatform.iOS => 'este iPhone',
        TargetPlatform.android => 'este celular',
        _ => 'este computador',
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _notices,
        builder: (context, _) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final stage = _stage;
          final title = switch (stage) {
            _Stage.icon || _Stage.ask || _Stage.none => 'Avisos en $_device',
            _Stage.touch => 'Toca el aviso que llegó',
            _Stage.done => 'Avisos activados',
            _Stage.blocked => 'Avisos bloqueados',
          };
          return Scaffold(
            backgroundColor: scheme.surface,
            body: SafeArea(
              child: Stack(children: [
                Column(children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Cerrar',
                      constraints:
                          const BoxConstraints(minWidth: 56, minHeight: 56),
                      onPressed: _notices.busy ? null : _leave,
                      icon: const Icon(Icons.close_rounded, size: 26),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _LockScreen(stage: stage),
                              const SizedBox(height: 20),
                              Semantics(
                                liveRegion: true,
                                header: true,
                                child: Text(
                                  title,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          height: 1.15),
                                ),
                              ),
                              const SizedBox(height: 14),
                              ..._body(stage),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_action(stage) case final action?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: action,
                      ),
                    ),
                  // La flecha apunta al botón del navegador, que está fuera de
                  // la página.
                  if (stage == _Stage.icon &&
                      _notices.shareSpot != ShareSpot.address)
                    _Pointer(spot: _notices.shareSpot),
                ]),
              ]),
            ),
          );
        },
      );

  List<Widget> _body(_Stage stage) => switch (stage) {
        _Stage.icon => [
            _Step(
              number: 1,
              title: 'Compartir',
              detail: switch (_notices.shareSpot) {
                ShareSpot.bottom => 'abajo, al centro',
                ShareSpot.more => 'en los tres puntos, abajo a la derecha',
                ShareSpot.page => 'en el menú, al lado de la dirección',
                ShareSpot.address => 'al lado de la dirección',
              },
              art: _ShareArt(spot: _notices.shareSpot),
            ),
            const _Step(
              number: 2,
              title: 'Agregar a Inicio',
              detail: 'más abajo en la lista',
              art: _AddArt(),
            ),
            if (_notices.shareSpot.asksForApp)
              const _Step(
                number: 3,
                title: 'Dejar prendido',
                detail: 'y tocar Agregar',
                spoken: 'Abrir como app web, prendido, y tocar Agregar',
                art: _AsAppArt(),
              ),
            _Step(
              number: _notices.shareSpot.asksForApp ? 4 : 3,
              title: 'Entrar desde el ícono',
              detail: 'en la pantalla de inicio',
              art: const _HomeArt(),
              last: true,
            ),
          ],
        _Stage.ask => const [
            _What(icon: Icons.chat_bubble_rounded, text: 'Mensajes del equipo'),
            _What(icon: Icons.photo_camera_rounded, text: 'Fotos de bicis'),
            _What(icon: Icons.swap_horiz_rounded, text: 'Traspasos de turno'),
          ],
        _Stage.touch => [
            if (!_late)
              const Center(
                child: SizedBox.square(
                  dimension: 26,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              )
            else ...const [
              _What(
                  icon: Icons.settings_rounded,
                  text: 'Ajustes › Notificaciones › Viñabike'),
              _What(
                  icon: Icons.do_not_disturb_on_rounded,
                  text: 'Sin No molestar ni Concentración'),
              _What(
                  icon: Icons.volume_up_rounded, text: 'Con el sonido puesto'),
            ],
          ],
        _Stage.blocked => const [
            _Step(
                number: 1,
                title: 'Ajustes',
                art: _Tile(icon: Icons.settings_rounded)),
            _Step(
                number: 2,
                title: 'Notificaciones',
                art: _Tile(icon: Icons.notifications_rounded)),
            _Step(
                number: 3,
                title: 'Viñabike',
                detail: 'Permitir notificaciones',
                art: _AppIcon(size: 42),
                last: true),
          ],
        _Stage.none => const [
            _What(
                icon: Icons.notifications_off_outlined,
                text: 'Este navegador no los tiene'),
          ],
        _Stage.done => const [],
      };

  Widget? _action(_Stage stage) {
    if (stage == _Stage.icon) return null;
    final quiet = switch (stage) {
      _Stage.touch when _late => ('Mandar otro', _tryOne),
      _Stage.done => ('Mandar uno de prueba', _tryOne),
      _ => null,
    };
    final main = switch (stage) {
      _Stage.ask => (
          _notices.failed ? 'Reintentar' : 'Activar avisos',
          _turnOn
        ),
      _Stage.touch => null,
      _ => ('Listo', _leave),
    };
    if (quiet == null && main == null) return const SizedBox(height: 56);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (quiet case (final label, final onPressed))
          TextButton(
            key: const ValueKey('notices-here-try'),
            onPressed: _sending || _notices.busy ? null : onPressed,
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(label),
          ),
        if (main case (final label, final onPressed))
          FilledButton(
            key: const ValueKey('notices-here-main'),
            onPressed: _notices.busy ? null : onPressed,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              textStyle: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            child: _notices.busy
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 3))
                : Text(label),
          ),
      ],
    );
  }
}

/// La pantalla bloqueada con un mensaje encima: lo que se gana, sin explicarlo.
class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.stage});

  final _Stage stage;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final off = stage == _Stage.blocked || stage == _Stage.none;
    // En un iPhone chico con las barras de Safari, los pasos primero.
    final tight =
        stage == _Stage.icon && MediaQuery.sizeOf(context).height < 620;
    return ExcludeSemantics(
      child: Container(
        height: tight ? 92 : (stage == _Stage.icon ? 150 : 188),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [roles.shell.canvas, roles.info.accent],
          ),
        ),
        child: Stack(children: [
          if (!tight)
            Align(
              alignment: const Alignment(0, -0.72),
              child: Text(
                '15:05',
                style: TextStyle(
                  fontSize: 46,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -1,
                  color:
                      roles.shell.foreground.withValues(alpha: off ? .5 : .95),
                ),
              ),
            ),
          Align(
            alignment: Alignment(0, tight ? 0 : .72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Opacity(
                opacity: off ? .35 : 1,
                child: _Banner(done: stage == _Stage.done),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.done});

  final bool done;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF16202B);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .93),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
              color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 8)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
        child: Row(children: [
          const _AppIcon(size: 38),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: const [
                  Expanded(
                    child: Text('Mensaje del equipo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 14.5,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: ink)),
                  ),
                  SizedBox(width: 8),
                  Text('ahora',
                      style:
                          TextStyle(fontSize: 12.5, color: Color(0xFF5B6673))),
                ]),
                const Text('¿Quedó lista la bici roja?',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, height: 1.3, color: ink)),
              ],
            ),
          ),
          if (done) ...[
            const SizedBox(width: 8),
            const Icon(Icons.check_circle_rounded,
                size: 24, color: Color(0xFF1E8E5A)),
          ],
        ]),
      ),
    );
  }
}

/// El ícono que queda en la pantalla de inicio (`web/icons/Icon-192.png`).
class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .08),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(size * .24),
          border: Border.all(color: const Color(0x1F000000)),
        ),
        child: Image.asset('assets/images/app_icon_source.png',
            fit: BoxFit.contain),
      );
}

class _Step extends StatelessWidget {
  const _Step({
    required this.number,
    required this.title,
    required this.art,
    this.detail,
    this.spoken,
    this.last = false,
  });

  final int number;
  final String title;
  final String? detail;

  /// Lo que se lee en voz alta cuando el dibujo dice algo que el texto no.
  final String? spoken;

  /// Cómo se ve en el iPhone lo que hay que tocar.
  final Widget art;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    return Semantics(
      container: true,
      label: [
        number,
        spoken ?? title,
        if (spoken == null && detail != null) detail,
      ].join('. '),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border:
              last ? null : Border(bottom: BorderSide(color: roles.hairline)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(children: [
            SizedBox(
              width: 26,
              child: Text('$number',
                  style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.primary, fontWeight: FontWeight.w800)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700, height: 1.2)),
                  if (detail case final detail?)
                    Text(detail,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            art,
          ]),
        ),
      ),
    );
  }
}

/// Un trozo de la pantalla del iPhone. Sus colores son los de iOS y no los del
/// ERP: se tiene que reconocer.
class _PhonePiece extends StatelessWidget {
  const _PhonePiece({required this.width, required this.child});

  static const blue = Color(0xFF0A7AFF);
  static const ink = Color(0xFF1C1C1E);

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F4F7),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x1F000000)),
        ),
        child: child,
      );
}

/// La barra del navegador, con «Compartir» marcado.
class _ShareArt extends StatelessWidget {
  const _ShareArt({required this.spot});

  final ShareSpot spot;

  @override
  Widget build(BuildContext context) {
    const quiet = Color(0xFFB4B8C0);
    Widget dim(IconData icon) => Icon(icon, size: 17, color: quiet);
    Widget lit(IconData icon) => Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: _PhonePiece.blue.withValues(alpha: .14),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 20, color: _PhonePiece.blue),
        );
    final address = Expanded(
      child: Container(
        height: 20,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFE3E5EA),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
    return _PhonePiece(
      width: 138,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: switch (spot) {
          ShareSpot.bottom => [
              dim(Icons.arrow_back_ios_new_rounded),
              dim(Icons.arrow_forward_ios_rounded),
              lit(Icons.ios_share_rounded),
              dim(Icons.menu_book_rounded),
              dim(Icons.filter_none_rounded),
            ],
          ShareSpot.more => [
              dim(Icons.arrow_back_ios_new_rounded),
              address,
              lit(Icons.more_horiz_rounded),
            ],
          ShareSpot.page => [
              dim(Icons.arrow_back_ios_new_rounded),
              const SizedBox(width: 6),
              lit(Icons.notes_rounded),
              address,
              dim(Icons.filter_none_rounded),
            ],
          ShareSpot.address => [address, lit(Icons.ios_share_rounded)],
        },
      ),
    );
  }
}

/// La fila «Agregar a Inicio» de la hoja de compartir.
class _AddArt extends StatelessWidget {
  const _AddArt();

  @override
  Widget build(BuildContext context) => const _PhonePiece(
        width: 138,
        child: Row(children: [
          Expanded(
            child: Text('Agregar a Inicio',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _PhonePiece.ink)),
          ),
          SizedBox(width: 4),
          Icon(Icons.add_box_outlined, size: 20, color: _PhonePiece.ink),
        ]),
      );
}

/// El interruptor que iOS pone al agregarla, prendido.
class _AsAppArt extends StatelessWidget {
  const _AsAppArt();

  @override
  Widget build(BuildContext context) => _PhonePiece(
        width: 138,
        child: Row(children: [
          const Expanded(
            child: Text('Abrir como\napp web',
                maxLines: 2,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: FontWeight.w500,
                    color: _PhonePiece.ink)),
          ),
          const SizedBox(width: 4),
          Container(
            width: 40,
            height: 24,
            padding: const EdgeInsets.all(2),
            alignment: Alignment.centerRight,
            decoration: BoxDecoration(
              color: const Color(0xFF34C759),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const DecoratedBox(
              decoration:
                  BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: SizedBox.square(dimension: 20),
            ),
          ),
        ]),
      );
}

/// El ícono con su nombre, como queda en la pantalla de inicio.
class _HomeArt extends StatelessWidget {
  const _HomeArt();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 72,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const _AppIcon(size: 44),
          const SizedBox(height: 3),
          Text('Viñabike',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                  fontSize: 11.5,
                  height: 1.2,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 24, color: color),
    );
  }
}

class _What extends StatelessWidget {
  const _What({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Icon(icon, size: 22, color: theme.colorScheme.primary),
        const SizedBox(width: 14),
        Expanded(
          child: Text(text,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

/// Apunta al botón del navegador donde está «Compartir», que queda justo debajo
/// de la página.
class _Pointer extends StatefulWidget {
  const _Pointer({required this.spot});

  final ShareSpot spot;

  @override
  State<_Pointer> createState() => _PointerState();
}

class _PointerState extends State<_Pointer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _bounce.stop();
    } else if (!_bounce.isAnimating) {
      _bounce.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Align(
          // A lo ancho, donde cada Safari pone el suyo.
          alignment: Alignment(
              switch (widget.spot) {
                ShareSpot.more => .78,
                ShareSpot.page => -.46,
                _ => 0,
              },
              0),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: SizedBox(
              height: 48,
              child: AnimatedBuilder(
                animation: _bounce,
                builder: (context, child) => Transform.translate(
                  offset:
                      Offset(0, 8 * Curves.easeInOut.transform(_bounce.value)),
                  child: child,
                ),
                child: Icon(Icons.arrow_downward_rounded,
                    size: 38, color: Theme.of(context).colorScheme.primary),
              ),
            ),
          ),
        ),
      );
}
