import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/phone_links.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/widgets/phone_frame.dart';
import '../../../shared/widgets/phone_link_dialog.dart';
import '../../../shared/widgets/vb_status_badge.dart';
import '../widgets/open_alone_switch.dart';

/// Configuración › Celulares vinculados. En un computador, sus celulares; en un celular,
/// sus computadores.
class PhoneLinksPage extends StatefulWidget {
  const PhoneLinksPage({super.key});
  @override
  State<PhoneLinksPage> createState() => _PhoneLinksPageState();
}

class _PhoneLinksPageState extends State<PhoneLinksPage> {
  final _links = SupabasePhoneLinks.shared;
  final _phone = DeviceIdentity.isPhone;
  List<PhoneLink>? _mine;
  bool _failed = false;
  Future<void> Function()? _silence;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_links.listen(_load).then((silence) {
      mounted ? _silence = silence : unawaited(silence());
    }, onError: (Object error) {
      debugPrint('Sin aviso en vivo de los vínculos: $error');
    }));
  }

  @override
  void dispose() {
    if (_silence case final silence?) unawaited(silence());
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final mine = await _links.of(await DeviceIdentity.key());
      if (mounted) {
        setState(() {
          _mine = mine;
          _failed = false;
        });
      }
    } on Object catch (error) {
      debugPrint('No se leyeron los vínculos: $error');
      if (mounted) setState(() => _failed = _mine == null);
    }
  }

  Future<void> _change(PhoneLink link, {bool? opens, bool end = false}) async {
    try {
      await _links.change(link.id, opens: opens, end: end);
    } on Object catch (error) {
      debugPrint('No se cambió el vínculo: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se guardó el cambio')));
      }
    }
    await _load();
  }

  Future<void> _unlink(PhoneLink link) async {
    final name = _phone ? link.computerName : link.phoneName ?? 'Celular';
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Desvincular $name'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Cancelar')),
          FilledButton(
              key: const ValueKey('phone-link-end'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Desvincular')),
        ],
      ),
    );
    if (sure ?? false) await _change(link, end: true);
  }

  Future<void> _link() async {
    if (await showPhoneLinkCode(context) != null) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = _mine;
    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SafeArea(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 10, 20, 10),
            child: Row(children: [
              IconButton(
                tooltip: 'Volver',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () =>
                    ReturnNavigation.close(context, fallbackRoute: '/settings'),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                    _phone ? 'Computadores vinculados' : 'Celulares vinculados',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w800)),
              ),
              if (!_phone && (mine?.isNotEmpty ?? false)) _linkButton(),
            ]),
          ),
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
          Expanded(
            child: mine == null
                ? Center(
                    child: _failed
                        ? TextButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Reintentar'))
                        : const CircularProgressIndicator())
                : mine.isEmpty
                    ? _empty(theme)
                    : ListView.separated(
                        padding: const EdgeInsets.all(20),
                        itemCount: mine.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (_, i) => _phone
                            ? _computerRow(theme, mine[i])
                            : _phoneRow(theme, mine[i])),
          ),
        ]),
      ),
    );
  }

  Widget _linkButton() => FilledButton.icon(
        key: const ValueKey('phone-link-new'),
        style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12))),
        onPressed: _link,
        icon: const Icon(Icons.add_link_rounded),
        label: const Text('Vincular celular'),
      );

  Widget _empty(ThemeData theme) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(
              height: 260,
              child: FittedBox(
                child: PhoneFrame(child: LinkedScreen(computer: 'Computador')),
              ),
            ),
            const SizedBox(height: 22),
            Text(
                _phone
                    ? 'Sin computadores vinculados'
                    : 'Sin celulares vinculados',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (_phone)
              Text('En el computador: Configuración › Celulares vinculados',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant))
            else
              Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _linkButton()),
          ]),
        ),
      );

  Widget _card(ThemeData theme, {required List<Widget> children}) => Material(
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.colorScheme.outlineVariant)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children),
        ),
      );

  Widget _name(ThemeData theme, IconData icon, String name, Widget detail) =>
      Row(children: [
        CircleAvatar(
            radius: 24,
            backgroundColor: theme.colorScheme.primary.withValues(alpha: .12),
            child: Icon(icon, color: theme.colorScheme.primary, size: 26)),
        const SizedBox(width: 14),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            detail,
          ]),
        ),
      ]);

  Widget _text(ThemeData theme, String text) => Text(text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium
          ?.copyWith(color: theme.colorScheme.onSurfaceVariant));

  Widget _end(PhoneLink link) => TextButton(
        key: ValueKey('phone-link-unlink-${link.id}'),
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: () => _unlink(link),
        child: const Text('Desvincular'),
      );

  Widget _phoneRow(ThemeData theme, PhoneLink link) => _card(theme, children: [
        Row(children: [
          Expanded(
            child: _name(
                theme,
                Icons.smartphone_rounded,
                link.phoneName ?? 'Celular',
                link.person == null
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: VbStatusBadge(
                            label: 'Sin conexión', tone: VbStatusTone.warning))
                    : _text(
                        theme,
                        '${link.personName ?? 'Equipo'} · '
                        '${!link.rings ? 'Código QR' : link.opens ? 'Apertura automática' : 'Notificación'}')),
          ),
          const SizedBox(width: 12),
          _end(link),
        ]),
      ]);

  Widget _computerRow(ThemeData theme, PhoneLink link) =>
      _card(theme, children: [
        Row(children: [
          Expanded(
            child: _name(
                theme,
                Icons.laptop_mac_rounded,
                link.computerName,
                _text(theme,
                    'Desde el ${DateFormat('d MMM', 'es').format(link.linkedAt!.toLocal())}')),
          ),
          _end(link),
        ]),
        if (DeviceIdentity.opensByItself) ...[
          Divider(height: 20, color: theme.colorScheme.outlineVariant),
          OpenAloneSwitch(
              value: link.opens,
              onChanged: (opens) => _change(link, opens: opens)),
        ],
      ]);
}
