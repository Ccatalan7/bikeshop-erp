import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import '../services/phone_lock/phone_lock.dart';
import '../services/phone_sign_in_gateway.dart';
import '../widgets/shop_buttons.dart';
import '../widgets/shop_glyphs.dart';

/// En qué va la pregunta en este teléfono.
enum _Step {
  reading,

  /// Una vez por teléfono: se activa su huella o su cara.
  first,

  /// Los tres números.
  number,

  /// La firma va en camino.
  sending,
  done,

  /// Tocó otro número: el computador pide de nuevo solo.
  wrong,

  /// El teléfono no pudo demostrar quién es.
  unproved,
  refused,

  /// Ya no espera.
  over,

  /// Ya entra con otro teléfono.
  other,

  /// Este aparato no tiene con qué confirmar.
  unable,
  offline,
}

/// Confirmar en el teléfono que uno es quien está parado frente al computador del
/// taller: se toca el número que muestra la pantalla y se pone la huella.
///
/// La abren el aviso, el código que muestra el computador y la propia app cuando algo
/// espera (`PhoneSignInWatch`). Contrato: docs/architecture/quien-usa-el-computador.md.
class PhoneSignInPage extends StatefulWidget {
  const PhoneSignInPage({
    super.key,
    required this.signInId,
    this.gateway,
    this.lock,
    this.phoneName,
    this.lookEvery = const Duration(seconds: 3),
    this.leavesAfter = const Duration(milliseconds: 2600),
    this.onClose,
  });

  final String signInId;
  final Duration lookEvery, leavesAfter;

  /// Los reemplaza una prueba.
  final PhoneSignInGateway? gateway;
  final PhoneLock? lock;
  final Future<String> Function()? phoneName;
  final VoidCallback? onClose;

  static int _open = 0;
  static String? _left;

  /// Ya está abierta: el aviso y la propia app no la abren dos veces. Una sola atiende
  /// lo que venga después, porque cambia sola al pedido nuevo.
  static bool get isOpen => _open > 0;

  /// La persona cerró [id] sin contestar: no se le abre sola otra vez.
  static bool leftAlone(String id) => _left == id;

  @override
  State<PhoneSignInPage> createState() => _PhoneSignInPageState();
}

class _PhoneSignInPageState extends State<PhoneSignInPage> {
  late final _gateway = widget.gateway ?? const SupabasePhoneSignInGateway();
  late final _lock = widget.lock ?? PhoneLock.ofThisPhone();

  _Step _step = _Step.reading;
  PhoneSignIn? _asked;
  PhoneLockKind? _kind;
  bool _knows = false, _looking = false, _asking = false;
  String _phoneName = '';

  /// El que tocó, mientras se confirma.
  int? _picked;

  /// La huella no salió. El pedido sigue vivo: se toca de nuevo.
  bool _missed = false;

  /// Los teléfonos con que ya entra, y lo que falta mandar si reemplaza uno.
  List<ShopPhone> _others = const [];
  ({int number, Map<String, String> proof})? _held;
  Timer? _clock, _leaving;

  @override
  void initState() {
    super.initState();
    PhoneSignInPage._open++;
    unawaited(_read());
    _clock = Timer.periodic(widget.lookEvery, (_) => _look());
  }

  @override
  void dispose() {
    PhoneSignInPage._open--;
    PhoneSignInPage._left = _asked?.id ?? widget.signInId;
    _clock?.cancel();
    _leaving?.cancel();
    super.dispose();
  }

  void _go(_Step step) {
    if (mounted) setState(() => _step = step);
  }

  Future<void> _read() async {
    _go(_Step.reading);
    try {
      _kind = await _lock.kind();
      _phoneName = await (widget.phoneName ?? DeviceIdentity.name)();
      await _show(await _gateway.waiting(widget.signInId));
    } on Object catch (error) {
      debugPrint('No se leyó lo que espera: ${error.runtimeType}');
      _go(_Step.offline);
    }
  }

  /// Mientras la pregunta está a la vista puede vencerse, o cambiar por otra: el
  /// computador vuelve a pedir y los números son nuevos.
  Future<void> _look() async {
    if (_looking ||
        _asking ||
        const {
          _Step.reading,
          _Step.sending,
          _Step.done,
          _Step.other,
          _Step.offline,
        }.contains(_step)) {
      return;
    }
    _looking = true;
    try {
      final now = await _gateway.waiting(_asked?.id ?? widget.signInId);
      if (!mounted || _asking || _step == _Step.sending) return;
      final same = now?.id == _asked?.id;
      if (now != null && now.waits && !same) {
        await _show(now);
      } else if ((_step == _Step.number || _step == _Step.first) &&
          !(now?.waits ?? false)) {
        await _show(now);
      }
    } on Object catch (error) {
      debugPrint('No se supo si sigue esperando: ${error.runtimeType}');
    } finally {
      _looking = false;
    }
  }

  Future<void> _show(PhoneSignIn? asked) async {
    final userId = _gateway.userId;
    if (asked == null || userId == null) return _go(_Step.over);
    final knows =
        asked.waits && _kind != null && await _lock.knows(asked, userId);
    if (!mounted) return;
    setState(() {
      // Quien ya apretó «Activar» no lo vuelve a apretar si el número cambió.
      final activating = _asked != null && _step != _Step.first && !_knows;
      _asked = asked;
      _knows = knows;
      _picked = null;
      _missed = false;
      _step = switch (asked.state) {
        'approved' || 'used' => _Step.done,
        'asked' when _kind == null => _Step.unable,
        'asked' => knows || activating ? _Step.number : _Step.first,
        _ => _Step.over,
      };
    });
    if (_step == _Step.done) _leaveSoon();
  }

  /// Tocó un número. La huella se pide de inmediato, sin esperar nada antes: Safari no
  /// la abre si pasó algo entre el toque y el pedido.
  Future<void> _pick(int number) async {
    final asked = _asked, userId = _gateway.userId;
    if (_asking || asked == null || userId == null) return;
    _asking = true;
    setState(() {
      _picked = number;
      _missed = false;
    });
    final Map<String, String> proof;
    try {
      proof =
          await _lock.sign(asked, number, userId: userId, activate: !_knows);
    } on Object catch (error) {
      // Lo que no se esperaba también suelta los números: se toca de nuevo.
      final trouble =
          error is PhoneLockException ? error.trouble : PhoneLockTrouble.failed;
      if (!mounted) return;
      setState(() {
        _asking = false;
        _picked = null;
        _missed = trouble == PhoneLockTrouble.failed;
        // La llave de este teléfono se perdió: se activa de nuevo.
        if (trouble == PhoneLockTrouble.lost) {
          _knows = false;
          _step = _Step.first;
        }
      });
      return;
    }
    _asking = false;
    await _send(asked, number, proof);
  }

  Future<void> _send(
      PhoneSignIn asked, int number, Map<String, String> proof) async {
    _go(_Step.sending);
    for (var turn = 0;; turn++) {
      try {
        final result = await _gateway.answer(
            id: asked.id, number: number, phone: _phoneName, proof: proof);
        if (!mounted) return;
        switch (result) {
          case 'approved':
            _knows = true;
            _go(_Step.done);
            _leaveSoon();
          case 'number':
            _go(_Step.wrong);
          case 'proof':
            _go(_Step.unproved);
          case 'no_key':
            _held = (number: number, proof: proof);
            await _askWhichPhone();
          default:
            _go(_Step.over);
        }
        return;
      } on Object catch (error) {
        debugPrint('No llegó la respuesta: ${error.runtimeType}');
        if (!mounted) return;
        // Pudo llegar igual y perderse la vuelta: la base sabe.
        final now = await _again(asked.id);
        if (!mounted) return;
        if (now != null && !now.waits) return _show(now);
        if (turn == 2) return _go(_Step.offline);
        await Future<void>.delayed(Duration(milliseconds: 700 * (turn + 1)));
      }
    }
  }

  Future<PhoneSignIn?> _again(String id) async {
    try {
      return await _gateway.waiting(id);
    } on Object {
      return null;
    }
  }

  /// Una persona entra con un teléfono. Para cambiarlo, el anterior se saca.
  Future<void> _askWhichPhone() async {
    try {
      final devices = await _gateway.devices();
      if (!mounted) return;
      setState(() {
        _others = devices.mine;
        _step = _Step.other;
      });
    } on Object {
      _go(_Step.offline);
    }
  }

  Future<void> _replace(ShopPhone phone) async {
    final asked = _asked, held = _held;
    if (asked == null || held == null) return;
    _go(_Step.sending);
    try {
      await _gateway.removePhone(phone.id);
    } on Object catch (error) {
      debugPrint('No se sacó el otro teléfono: ${error.runtimeType}');
      return _go(_Step.offline);
    }
    await _send(asked, held.number, held.proof);
  }

  Future<void> _notMe() async {
    final asked = _asked;
    if (asked == null) return;
    _go(_Step.sending);
    try {
      await _gateway.refuse(asked.id);
      _go(_Step.refused);
    } on Object catch (error) {
      debugPrint('No se pudo rechazar: ${error.runtimeType}');
      _go(_Step.offline);
    }
  }

  void _leaveSoon() {
    _leaving?.cancel();
    _leaving = Timer(widget.leavesAfter, _leave);
  }

  void _leave() {
    if (!mounted) return;
    if (widget.onClose case final close?) return close();
    ReturnNavigation.close(context, fallbackRoute: '/dashboard');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final asked = _asked;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, room) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: room.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        key: const ValueKey('phone-sign-in-close'),
                        tooltip: 'Cerrar',
                        constraints:
                            const BoxConstraints(minWidth: 56, minHeight: 56),
                        onPressed: _step == _Step.sending ? null : _leave,
                        icon: Icon(Icons.close_rounded,
                            size: 26, color: scheme.onSurfaceVariant),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                        child: switch (_step) {
                          _Step.reading || _Step.sending => const Center(
                              child: SizedBox.square(
                                dimension: 40,
                                child: CircularProgressIndicator(),
                              ),
                            ),
                          _Step.first => _First(
                              kind: _kind!,
                              onActivate: () => _go(_Step.number),
                              onLater: _leave,
                            ),
                          _Step.number => _Ask(
                              asked: asked!,
                              kind: _kind!,
                              picked: _picked,
                              missed: _missed,
                              onPick: _pick,
                              onRefuse: _notMe,
                            ),
                          _Step.other => _OtherPhone(
                              phones: _others,
                              onReplace: _replace,
                              onLater: _leave,
                            ),
                          _ => _ending(asked),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _ending(PhoneSignIn? asked) {
    final roles = VinabikeThemeRoles.of(context);
    final scheme = Theme.of(context).colorScheme;
    const again = 'Se pide de nuevo en el computador';
    final quiet = (fill: scheme.surfaceContainerHigh, ink: scheme.onSurface);
    final bad = (
      fill: roles.danger.container,
      ink: roles.danger.onContainer,
    );
    return switch (_step) {
      _Step.done => _Ending(
          icon: Icons.check_rounded,
          fill: roles.success.container,
          ink: roles.success.onContainer,
          title: 'Listo',
          line: asked?.confirms ?? false
              ? 'Confirmado en el computador'
              : 'El computador ya está con tu cuenta',
        ),
      _Step.wrong => _Ending(
          icon: Icons.close_rounded,
          fill: bad.fill,
          ink: bad.ink,
          title: 'Ese no era',
          line: again,
        ),
      _Step.unproved => _Ending(
          icon: Icons.close_rounded,
          fill: bad.fill,
          ink: bad.ink,
          title: 'No se pudo confirmar',
          line: again,
        ),
      _Step.refused => _Ending(
          icon: Icons.block_rounded,
          fill: bad.fill,
          ink: bad.ink,
          title: 'Rechazado',
          line: 'No se entró con esta cuenta',
          action: ('Cerrar', _leave),
        ),
      _Step.unable => _Ending(
          icon: Icons.phonelink_lock_rounded,
          fill: quiet.fill,
          ink: quiet.ink,
          title: DeviceIdentity.isPhone
              ? 'Sin huella en este teléfono'
              : 'Se confirma en el teléfono',
          line: 'En el computador: usar contraseña',
          action: ('Cerrar', _leave),
        ),
      _Step.offline => _Ending(
          icon: Icons.cloud_off_rounded,
          fill: quiet.fill,
          ink: quiet.ink,
          title: 'Sin conexión',
          action: ('Reintentar', _read),
        ),
      _ => _Ending(
          icon: Icons.schedule_rounded,
          fill: quiet.fill,
          ink: quiet.ink,
          title: 'Ya no espera',
          line: again,
          action: ('Cerrar', _leave),
        ),
    };
  }
}

/// El cuadro de color con que parte cada pantalla.
class _Tile extends StatelessWidget {
  const _Tile({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(22),
          ),
          child: child,
        ),
      );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, required this.line});
  final String title, line;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: 27,
              height: 1.14,
              letterSpacing: -.6,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          line,
          style: TextStyle(
            fontSize: 16,
            height: 1.4,
            letterSpacing: 0,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _First extends StatelessWidget {
  const _First({
    required this.kind,
    required this.onActivate,
    required this.onLater,
  });

  final PhoneLockKind kind;
  final VoidCallback onActivate, onLater;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Tile(
            child: PhoneLockGlyph(
                kind: kind,
                size: 42,
                color: Theme.of(context).colorScheme.primary),
          ),
          _Heading(
            title: switch (kind) {
              PhoneLockKind.finger => 'Entrar con la huella',
              PhoneLockKind.code => 'Entrar con el código del teléfono',
              _ => 'Entrar con ${kind.label}',
            },
            line: switch (kind) {
              PhoneLockKind.face ||
              PhoneLockKind.touch =>
                'Una vez en este iPhone',
              _ => 'Una vez en este teléfono',
            },
          ),
          const Spacer(),
          const SizedBox(height: 24),
          ShopButton(
            key: const ValueKey('phone-sign-in-activate'),
            label: 'Activar',
            onPressed: onActivate,
          ),
          const SizedBox(height: 8),
          Center(child: ShopLink(label: 'Ahora no', onPressed: onLater)),
        ],
      );
}

class _Ask extends StatelessWidget {
  const _Ask({
    required this.asked,
    required this.kind,
    required this.picked,
    required this.missed,
    required this.onPick,
    required this.onRefuse,
  });

  final PhoneSignIn asked;
  final PhoneLockKind kind;
  final int? picked;
  final bool missed;
  final void Function(int number) onPick;
  final VoidCallback onRefuse;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final danger = VinabikeThemeRoles.of(context).danger.accent;
    final how = missed ? danger : scheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Tile(
          child: Icon(
            asked.confirms
                ? Icons.lock_outline_rounded
                : Icons.desktop_mac_outlined,
            size: 38,
            color: scheme.primary,
          ),
        ),
        _Heading(
          title: asked.confirms
              ? 'Confirmar en el computador del taller'
              : 'Entrar en el computador del taller',
          line: 'Hoy · ${ShopCopy.clock(asked.askedAt)}',
        ),
        const Spacer(),
        const SizedBox(height: 24),
        Text(
          'El número del computador',
          style: TextStyle(
            fontSize: 15.5,
            letterSpacing: 0,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          for (final (index, number) in asked.choices.indexed) ...[
            if (index > 0) const SizedBox(width: 10),
            Expanded(
              child: _NumberKey(
                number: number,
                picked: picked == number,
                onPressed: picked == null ? () => onPick(number) : null,
              ),
            ),
          ],
        ]),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PhoneLockGlyph(kind: kind, size: 19, color: how),
            const SizedBox(width: 8),
            Flexible(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  missed ? '${kind.label} · no se pudo confirmar' : kind.label,
                  style: TextStyle(fontSize: 14, letterSpacing: 0, color: how),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Center(
          child: ShopLink(
            key: const ValueKey('phone-sign-in-not-me'),
            label: 'No fui yo',
            color: danger,
            onPressed: picked == null ? onRefuse : null,
          ),
        ),
      ],
    );
  }
}

class _NumberKey extends StatelessWidget {
  const _NumberKey({
    required this.number,
    required this.picked,
    required this.onPressed,
  });

  final int number;
  final bool picked;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      key: ValueKey('phone-sign-in-$number'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 104),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        backgroundColor:
            picked ? scheme.primary : scheme.surfaceContainerLowest,
        foregroundColor: scheme.onSurface,
        disabledForegroundColor:
            picked ? scheme.onPrimary : scheme.onSurfaceVariant,
        side: BorderSide(
          width: 1.5,
          color: picked ? scheme.primary : scheme.outline,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: Theme.of(context).textTheme.headlineLarge?.copyWith(
          fontSize: 38,
          letterSpacing: -1,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('$number', maxLines: 1),
      ),
    );
  }
}

class _OtherPhone extends StatelessWidget {
  const _OtherPhone({
    required this.phones,
    required this.onReplace,
    required this.onLater,
  });

  final List<ShopPhone> phones;
  final void Function(ShopPhone phone) onReplace;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Tile(
          child: Icon(Icons.phonelink_rounded, size: 38, color: scheme.primary),
        ),
        const _Heading(
          title: 'Ya entra con otro teléfono',
          line: 'Éste todavía no está activado',
        ),
        const SizedBox(height: 22),
        for (final phone in phones)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
              ),
            ),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      phone.name ?? 'Teléfono',
                      style: TextStyle(
                        fontSize: 17,
                        letterSpacing: 0,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      'Desde el ${ShopCopy.day(phone.addedAt)}',
                      style: TextStyle(
                        fontSize: 14,
                        letterSpacing: 0,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ShopQuietButton(
                key: ValueKey('phone-sign-in-replace-${phone.id}'),
                label: 'Reemplazar',
                main: phones.length == 1,
                onPressed: () => onReplace(phone),
              ),
            ]),
          ),
        const Spacer(),
        const SizedBox(height: 16),
        Center(child: ShopLink(label: 'Ahora no', onPressed: onLater)),
      ],
    );
  }
}

class _Ending extends StatelessWidget {
  const _Ending({
    required this.icon,
    required this.fill,
    required this.ink,
    required this.title,
    this.line,
    this.action,
  });

  final IconData icon;
  final Color fill, ink;
  final String title;
  final String? line;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(shape: BoxShape.circle, color: fill),
          child: Icon(icon, size: 60, color: ink),
        ),
        const SizedBox(height: 16),
        Semantics(
          liveRegion: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              height: 1.15,
              letterSpacing: -.5,
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (line case final line?) ...[
          const SizedBox(height: 8),
          Text(
            line,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              height: 1.4,
              letterSpacing: 0,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (action case (final label, final onPressed)?) ...[
          const SizedBox(height: 26),
          ShopButton(
            key: const ValueKey('phone-sign-in-end'),
            label: label,
            quiet: true,
            onPressed: onPressed,
          ),
        ],
      ],
    );
  }
}
