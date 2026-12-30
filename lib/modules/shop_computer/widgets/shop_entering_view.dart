import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../shared/services/route_share_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/notification_deep_link.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import '../services/shop_computer_controller.dart';
import 'shop_buttons.dart';
import 'shop_face.dart';

/// Alguien entrando: el número que tiene que tocar en su teléfono y el código para
/// abrirlo con la cámara, o su contraseña. La misma vista en la pantalla de entrada
/// ([big]) y en el cuadro sobre el ERP abierto.
class ShopEnteringView extends StatefulWidget {
  const ShopEnteringView({
    super.key,
    required this.controller,
    required this.entering,
    this.big = false,
  });

  final ShopComputerController controller;
  final ShopEntering entering;
  final bool big;

  @override
  State<ShopEnteringView> createState() => _ShopEnteringViewState();
}

class _ShopEnteringViewState extends State<ShopEnteringView> {
  final _field = TextEditingController();
  bool _keptRefused = false;

  ShopEntering get _now => widget.entering;
  ShopComputerController get _shop => widget.controller;

  /// Con el campo a la vista: la escribe, o la que puso no era.
  bool get _password =>
      _now.stage == ShopEnterStage.password ||
      _now.failure == ShopEnterFailure.password;

  @override
  void didUpdateWidget(ShopEnteringView old) {
    super.didUpdateWidget(old);
    if (old.entering.person.employeeId != _now.person.employeeId) {
      _field.clear();
      _keptRefused = false;
    }
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _usePassword() =>
      _shop.usePassword(_now.person, confirms: _now.confirms);

  void _useThePhone() => _shop.ask(_now.person, confirms: _now.confirms);

  void _enter() {
    final typed = _field.text;
    if (typed.isEmpty) return;
    _field.clear();
    _shop.enterWithPassword(_now.person, typed, confirms: _now.confirms);
  }

  Future<void> _asItWas() async {
    final opened = await _shop.openAsItWas();
    if (!opened && mounted) setState(() => _keptRefused = true);
  }

  static String _failed(ShopEnterFailure? failure) => switch (failure) {
        ShopEnterFailure.refused => 'Rechazado en su teléfono',
        ShopEnterFailure.number => 'Ese no era el número',
        ShopEnterFailure.proof => 'Su teléfono no lo confirmó',
        ShopEnterFailure.expired => 'Se venció',
        ShopEnterFailure.tooMany => 'Muchos intentos seguidos',
        ShopEnterFailure.noAccount => 'Sin cuenta activa',
        ShopEnterFailure.password => 'Contraseña incorrecta',
        ShopEnterFailure.offline => 'Sin conexión',
        ShopEnterFailure.failed || null => 'No se pudo entrar',
      };

  String get _status {
    if (_now.offline) return 'Sin conexión';
    return switch (_now.stage) {
      ShopEnterStage.leaving => 'Sin guardar',
      ShopEnterStage.entering => 'Entrando…',
      ShopEnterStage.failed => _failed(_now.failure),
      ShopEnterStage.password => 'Sin su teléfono',
      ShopEnterStage.asking ||
      ShopEnterStage.waiting when _now.again =>
        'Ese no era · número nuevo',
      ShopEnterStage.asking => 'Confirmar en su teléfono',
      ShopEnterStage.waiting => switch (_now.rang) {
          null => 'Confirmar en su teléfono',
          0 => 'Abrir el ERP en su teléfono',
          _ => 'Sonó en su teléfono',
        },
    };
  }

  @override
  Widget build(BuildContext context) => _now.stage == ShopEnterStage.leaving
      ? _Losing(controller: _shop, entering: _now)
      : _enteringNow(context);

  Widget _enteringNow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final person = _now.person;
    final failed = _now.stage == ShopEnterStage.failed;
    final entering = _now.stage == ShopEnterStage.entering;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // La entrada quedó marcada, entre o no al computador.
        if (_now.clocked case final clocked?) ...[
          _Clocked(at: clocked),
          const SizedBox(height: 18),
        ],
        Row(children: [
          ShopFace(
            id: person.userId ?? person.employeeId,
            name: person.firstName,
            photo: person.photo,
            size: 46,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.firstName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.2,
                    letterSpacing: -.2,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _status,
                    key: const ValueKey('shop-entering-status'),
                    style: TextStyle(
                      fontSize: 15.5,
                      letterSpacing: 0,
                      fontWeight: failed ? FontWeight.w600 : FontWeight.w400,
                      color: failed || _now.offline
                          ? VinabikeThemeRoles.of(context).danger.accent
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ]),
        SizedBox(height: widget.big ? 26 : 18),
        if (entering)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_password)
          ..._passwordForm(scheme)
        else if (failed)
          ..._again()
        else
          _Number(
            number: _now.number,
            route: _now.id == null ? null : '$shopSignInRoutePrefix${_now.id}',
            big: widget.big,
          ),
        if (!entering) ...[
          SizedBox(height: widget.big ? 22 : 14),
          _links(),
        ],
        if (failed && _shop.computer.keeps && !_now.confirms && !_keptRefused)
          _AsItWas(computer: _shop.computer, onOpen: _asItWas),
      ],
    );
  }

  List<Widget> _again() => [
        ShopButton(
          key: const ValueKey('shop-entering-again'),
          label: _now.failure == ShopEnterFailure.offline ||
                  _now.failure == ShopEnterFailure.failed
              ? 'Reintentar'
              : 'Pedir de nuevo',
          // Tras «No fui yo» y con muchos intentos la base espera unos minutos.
          onPressed: const {
            ShopEnterFailure.refused,
            ShopEnterFailure.tooMany,
            ShopEnterFailure.noAccount,
          }.contains(_now.failure)
              ? null
              : _useThePhone,
        ),
      ];

  List<Widget> _passwordForm(ColorScheme scheme) => [
        Text(
          'Contraseña',
          style: TextStyle(
            fontSize: 14.5,
            letterSpacing: 0,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('shop-password'),
          controller: _field,
          autofocus: true,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _enter(),
          style: const TextStyle(fontSize: 18, letterSpacing: 1),
          decoration: InputDecoration(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
          ),
        ),
        const SizedBox(height: 14),
        ShopButton(
          key: const ValueKey('shop-password-enter'),
          label: 'Entrar',
          onPressed: _enter,
        ),
      ];

  Widget _links() => Wrap(
        alignment: WrapAlignment.spaceBetween,
        children: [
          ShopLink(
            key: const ValueKey('shop-entering-other'),
            label: _password ? 'Con su teléfono' : 'Usar contraseña',
            onPressed: _password ? _useThePhone : _usePassword,
          ),
          ShopLink(
            key: const ValueKey('shop-entering-leave'),
            label: _now.clocked == null ? 'Volver' : 'Entrar después',
            onPressed: _shop.cancel,
          ),
        ],
      );
}

/// «Entrada 11:02», con su visto.
class _Clocked extends StatelessWidget {
  const _Clocked({required this.at});

  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    return Row(children: [
      Icon(Icons.check_rounded, size: 22, color: tone.accent),
      const SizedBox(width: 9),
      Text(
        'Entrada ${ShopCopy.clock(at)}',
        style: TextStyle(
          fontSize: 16,
          letterSpacing: 0,
          fontWeight: FontWeight.w700,
          color: tone.accent,
        ),
      ),
    ]);
  }
}

/// Quien está dejó algo que no le vuelve solo: se ve antes de cambiar la cuenta.
class _Losing extends StatelessWidget {
  const _Losing({required this.controller, required this.entering});

  final ShopComputerController controller;
  final ShopEntering entering;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desk = controller.computer.desk;
    // Con la pantalla de entrada puesta quien mira es la persona que llega, y lo que
    // está sin guardar no es suyo.
    final arriving = controller.covers;
    final change = arriving
        ? 'Entrar igual'
        : 'Cambiar a ${entering.person.firstName} igual';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          if (desk != null) ...[
            ShopFace(
              id: desk.userId,
              name: desk.name,
              photo: controller.person?.photo,
              size: 46,
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  desk == null ? 'Sin guardar' : 'Sin guardar de ${desk.name}',
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.2,
                    letterSpacing: -.2,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'No vuelve al cambiar de cuenta',
                  style: TextStyle(
                    fontSize: 15.5,
                    letterSpacing: 0,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 18),
        for (final (index, name) in entering.losing.indexed)
          Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: index == 0
                  ? null
                  : Border(
                      top: BorderSide(
                          color: VinabikeThemeRoles.of(context).hairline)),
            ),
            child: Row(children: [
              Icon(Icons.edit_note_rounded,
                  size: 24,
                  color: VinabikeThemeRoles.of(context).warning.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 16,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ]),
          ),
        const SizedBox(height: 18),
        ShopButton(
          key: const ValueKey('shop-losing-main'),
          label: arriving ? change : 'Volver',
          onPressed: arriving ? controller.changeAnyway : controller.cancel,
        ),
        const SizedBox(height: 6),
        Center(
          child: ShopLink(
            key: const ValueKey('shop-losing-other'),
            label: arriving ? 'Volver' : change,
            onPressed: arriving ? controller.cancel : controller.changeAnyway,
          ),
        ),
      ],
    );
  }
}

/// El número, y el código que abre en el teléfono la misma pregunta.
class _Number extends StatelessWidget {
  const _Number({required this.number, required this.route, required this.big});

  final int? number;
  final String? route;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = big ? 164.0 : 132.0;
    final height = big ? 170.0 : 128.0;
    return Row(children: [
      Expanded(
        child: SizedBox(
          height: height,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Semantics(
              label: number == null ? 'Pidiendo' : 'El número es $number',
              excludeSemantics: true,
              child: Text(
                number?.toString() ?? '··',
                key: const ValueKey('shop-entering-number'),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: big ? 176 : 128,
                  height: .96,
                  letterSpacing: big ? -7 : -5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color:
                      number == null ? scheme.outlineVariant : scheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 24),
      Column(children: [
        // Siempre negro sobre blanco: en oscuro la cámara no lo lee.
        Container(
          width: side,
          height: side,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: route == null
              ? null
              : QrImageView(
                  data: _link(route!),
                  padding: EdgeInsets.zero,
                  semanticsLabel: 'Código para abrirlo en su teléfono',
                ),
        ),
        const SizedBox(height: 8),
        Text(
          'Con la cámara',
          style: TextStyle(
            fontSize: 13.5,
            letterSpacing: 0,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ]),
    ]);
  }

  /// Sin el título: mientras más corto, más grandes los cuadros del código.
  static String _link(String route) => Uri(
        scheme: RouteShareService.publicScheme,
        host: RouteShareService.publicHost,
        path: RouteShareService.publicOpenPath,
        query: 'route=$route',
      ).toString();
}

/// Nadie se pudo confirmar y hay que atender: se abre con la cuenta que quedó.
class _AsItWas extends StatelessWidget {
  const _AsItWas({required this.computer, required this.onOpen});

  final ShopComputer computer;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final owner = computer.desk?.name;
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Abrir como quedó',
                style: TextStyle(
                  fontSize: 16,
                  letterSpacing: 0,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (owner != null && owner.isNotEmpty) 'Cuenta de $owner',
                  'sin sueldos ni banco',
                ].join(' · '),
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
          key: const ValueKey('shop-as-it-was'),
          label: 'Abrir',
          onPressed: onOpen,
        ),
      ]),
    );
  }
}
