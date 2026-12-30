import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/return_navigation.dart';
import '../models/shop_computer.dart';
import '../models/shop_computer_copy.dart';
import '../services/phone_sign_in_gateway.dart';
import '../services/shop_computer_controller.dart';
import '../widgets/shop_buttons.dart';
import '../widgets/shop_device_rows.dart';

/// Configuración › Computador del taller. Quien maneja al equipo enciende que cada persona
/// entre con su cuenta, dice qué computadores son del taller y saca teléfonos; el resto ve
/// y saca el suyo.
class ShopComputersPage extends StatefulWidget {
  const ShopComputersPage({
    super.key,
    this.gateway = const SupabasePhoneSignInGateway(),
    this.deviceKey = DeviceIdentity.key,
    this.now = DateTime.now,
  });

  final PhoneSignInGateway gateway;
  final Future<String> Function() deviceKey;
  final DateTime Function() now;

  @override
  State<ShopComputersPage> createState() => _ShopComputersPageState();
}

class _ShopComputersPageState extends State<ShopComputersPage> {
  ShopDevices? _devices;
  String? _here;
  bool _failed = false;

  /// La fila que está cambiando.
  String? _busy;

  static const _mode = 'encendido', _thisOne = 'este';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final here = _here ??= await widget.deviceKey();
      final devices = await widget.gateway.devices();
      if (mounted) {
        setState(() {
          _here = here;
          _devices = devices;
          _failed = false;
        });
      }
    } on Object catch (error) {
      debugPrint('No se leyeron los equipos: ${error.runtimeType}');
      if (mounted) setState(() => _failed = _devices == null);
    }
  }

  /// Cambia algo, lo relee y, si este equipo es del taller, lo pone al día.
  Future<void> _change(String row, Future<void> Function() change) async {
    if (_busy != null) return;
    setState(() => _busy = row);
    final shop = context.read<ShopComputerController?>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await change();
      await shop?.look();
    } on Object catch (error) {
      debugPrint('No se cambió el equipo: ${error.runtimeType}');
      messenger.showSnackBar(
          const SnackBar(content: Text('No se guardó el cambio')));
    }
    await _load();
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _rename(ShopDesk desk) async {
    final answer = await showDialog<_Named>(
      context: context,
      builder: (_) => _NameDialog(
          title: 'Cambiar nombre',
          name: desk.name,
          action: 'Guardar',
          removes: true),
    );
    if (answer == null || !mounted) return;
    if (!answer.remove) {
      if (answer.name == desk.name) return;
      return _change(
          desk.id, () => widget.gateway.renameDesk(desk.id, answer.name));
    }
    if (await confirmShopRemoval(context, 'Quitar ${desk.name} del taller') &&
        mounted) {
      await _change(desk.id, () => widget.gateway.removeDesk(desk.id));
    }
  }

  Future<void> _add(ShopComputerController shop) async {
    final answer = await showDialog<_Named>(
      context: context,
      builder: (_) => const _NameDialog(
          title: 'Agregar este computador',
          name: 'Computador del taller',
          action: 'Agregar'),
    );
    if (answer == null || !mounted) return;
    await _change(_thisOne, () => shop.mark(answer.name));
  }

  Future<void> _removePhone(ShopPhone phone) async {
    if (await confirmShopRemoval(
            context, 'Quitar ${ShopPhoneCard.nameOf(phone)}') &&
        mounted) {
      await _change(phone.id, () => widget.gateway.removePhone(phone.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final devices = _devices;
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 20, 10),
              child: Row(children: [
                IconButton(
                  tooltip: 'Volver',
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: () => ReturnNavigation.close(context,
                      fallbackRoute: '/settings'),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Computador del taller',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ]),
            ),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            Expanded(
              child: devices == null
                  ? Center(
                      child: _failed
                          ? TextButton.icon(
                              onPressed: _load,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Reintentar'))
                          : const CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.all(20),
                      children: _sections(theme, devices),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _sections(ThemeData theme, ShopDevices devices) {
    final shop = context.watch<ShopComputerController?>();
    final adds = shop != null &&
        devices.manages &&
        !devices.desks.any((desk) => desk.key == _here);
    return [
      if (devices.manages)
        ShopDeviceCard(rows: [
          SwitchListTile(
            key: const ValueKey('shift-session-mode'),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
            title: Text(
              'Cada persona entra con su cuenta',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            value: devices.started,
            onChanged: _busy != null
                ? null
                : (on) => unawaited(
                    _change(_mode, () => widget.gateway.turn(on: on))),
          ),
        ]),
      if (devices.on && (devices.desks.isNotEmpty || adds)) ...[
        const SizedBox(height: 16),
        ShopDeviceCard(rows: [
          for (final desk in devices.desks) _desk(desk),
          if (adds)
            ShopDeviceRow(
              icon: Icons.add_to_queue_rounded,
              title: 'Este computador',
              detail: 'Con una sola cuenta',
              action: ShopQuietButton(
                key: const ValueKey('shop-computer-add'),
                label: 'Agregar',
                width: ShopDeviceRow.actionWidth(context),
                main: devices.desks.isEmpty,
                busy: _busy == _thisOne,
                onPressed: _busy == null ? () => unawaited(_add(shop)) : null,
              ),
            ),
        ]),
      ],
      if (devices.on) ...[
        if (devices.phones.isNotEmpty) ...[
          _title(theme, 'Entran con su teléfono'),
          ShopPhoneCard(
            phones: devices.phones,
            now: widget.now(),
            busy: _busy,
            onRemove: (phone) => unawaited(_removePhone(phone)),
          ),
        ] else if (!devices.manages)
          _none(theme),
      ],
      if (!devices.on && !devices.manages) _none(theme),
    ];
  }

  Widget _desk(ShopDesk desk) {
    final since = desk.since;
    final rename = _busy == null ? () => unawaited(_rename(desk)) : null;
    final key = ValueKey('shop-computer-name-${desk.id}');
    return ShopDeviceRow(
      icon: Icons.desktop_mac_outlined,
      title: desk.name,
      detail: [
        if (desk.key == _here) 'Este computador',
        if (desk.person case final person?)
          since == null
              ? person
              : '$person, desde ${ShopCopy.moment(since, widget.now())}'
        else
          'Cerrado',
      ].join(' · '),
      // En un teléfono el nombre del equipo no cabe al lado de las palabras.
      action: MediaQuery.sizeOf(context).width < 600
          ? IconButton(
              key: key,
              tooltip: 'Cambiar nombre',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: rename,
              icon: const Icon(Icons.edit_outlined),
            )
          : ShopQuietButton(
              key: key,
              label: 'Cambiar nombre',
              width: ShopDeviceRow.actionWidth(context),
              busy: _busy == desk.id,
              onPressed: rename,
            ),
    );
  }

  Widget _title(ThemeData theme, String title) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 12),
        child: Text(
          title,
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      );

  Widget _none(ThemeData theme) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Text(
          'Sin teléfonos',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
}

typedef _Named = ({String name, bool remove});

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.name,
    required this.action,
    this.removes = false,
  });

  final String title, name, action;

  /// Desde aquí también se saca el equipo del taller: casi nunca se usa.
  final bool removes;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.name)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done({bool remove = false}) {
    final name = _name.text.trim();
    if (!remove && name.isEmpty) return;
    Navigator.of(context).pop((name: name, remove: remove));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 360,
          child: TextField(
            key: const ValueKey('shop-computer-name'),
            controller: _name,
            autofocus: true,
            maxLength: 60,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
            decoration:
                const InputDecoration(labelText: 'Nombre', counterText: ''),
          ),
        ),
        actionsAlignment: widget.removes
            ? MainAxisAlignment.spaceBetween
            : MainAxisAlignment.end,
        actionsOverflowButtonSpacing: 4,
        actions: [
          if (widget.removes)
            TextButton(
              key: const ValueKey('shop-computer-remove'),
              style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: Theme.of(context).colorScheme.error),
              onPressed: () => _done(remove: true),
              child: const Text('Quitar del taller'),
            ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey('shop-computer-save'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _done,
              child: Text(widget.action),
            ),
          ]),
        ],
      );
}
