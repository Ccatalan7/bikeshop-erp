import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/phone_links.dart';
import '../../../shared/services/return_navigation.dart';
import '../widgets/open_alone_switch.dart';

enum _Stage { reading, ready, expired, failed, linked }

/// Lo que abre en el celular el código que muestra un computador: con cuál se vincula,
/// si las tareas se abren solas, y el sí.
class PhoneLinkAcceptPage extends StatefulWidget {
  const PhoneLinkAcceptPage({super.key, required this.linkId});
  final String linkId;
  @override
  State<PhoneLinkAcceptPage> createState() => _PhoneLinkAcceptPageState();
}

class _PhoneLinkAcceptPageState extends State<PhoneLinkAcceptPage> {
  final _links = SupabasePhoneLinks.shared;
  _Stage _stage = _Stage.reading;
  PhoneLink? _link;
  String _phoneName = '';
  bool _saving = false, _opens = DeviceIdentity.opensByItself;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    setState(() => _stage = _Stage.reading);
    try {
      final name = await DeviceIdentity.name();
      final key = await DeviceIdentity.key();
      final link = await _links.look(widget.linkId);
      if (!mounted) return;
      setState(() {
        _phoneName = name;
        _link = link;
        if (!DeviceIdentity.isPhone || link == null) {
          _stage = _Stage.expired;
        } else if (!link.linked) {
          _stage = _Stage.ready;
        } else if (link.phoneKey == key) {
          _stage = _Stage.linked;
          _opens = link.opens;
        } else {
          // Otro celular lo leyó primero.
          _stage = _Stage.expired;
        }
      });
    } on Object catch (error) {
      debugPrint('No se leyó el código: $error');
      if (mounted) setState(() => _stage = _Stage.failed);
    }
  }

  Future<void> _accept() async {
    setState(() => _saving = true);
    try {
      final link = await _links.accept(widget.linkId,
          phone: await DeviceIdentity.key(), name: _phoneName, opens: _opens);
      if (!mounted) return;
      setState(() {
        _link = link;
        _stage = _Stage.linked;
      });
      phoneJustLinked.value = link.id;
    } on StateError catch (error) {
      debugPrint('No se vinculó: $error');
      if (mounted) setState(() => _stage = _Stage.expired);
    } on Object catch (error) {
      debugPrint('No se vinculó: $error');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('No se pudo vincular')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Después de vincular también se puede cambiar de idea.
  Future<void> _setOpens(bool opens) async {
    setState(() => _opens = opens);
    if (_stage != _Stage.linked) return;
    try {
      await _links.change(widget.linkId, opens: opens);
    } on Object catch (error) {
      debugPrint('No se cambió el vínculo: $error');
      if (!mounted) return;
      setState(() => _opens = !opens);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se guardó el cambio')));
    }
  }

  void _leave() =>
      ReturnNavigation.close(context, fallbackRoute: '/settings/phones');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final linked = _stage == _Stage.linked;
    final title = switch (_stage) {
      _Stage.reading || _Stage.ready => 'Vincular celular',
      _Stage.linked => 'Vinculado',
      _Stage.expired => 'Código vencido',
      _Stage.failed => 'Sin conexión',
    };
    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Cerrar',
              constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
              onPressed: _saving ? null : _leave,
              icon: const Icon(Icons.close_rounded, size: 26),
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 30),
                  switch (_stage) {
                    _Stage.reading => const SizedBox(
                        height: 170,
                        child: Center(child: CircularProgressIndicator())),
                    _Stage.failed => Icon(Icons.cloud_off_rounded,
                        size: 96, color: scheme.onSurfaceVariant),
                    _Stage.expired => Icon(Icons.qr_code_2_rounded,
                        size: 96, color: scheme.onSurfaceVariant),
                    _ => _Pair(
                        computer: _link!.computerName,
                        phone: _link!.phoneName ?? _phoneName,
                        linked: linked),
                  },
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (DeviceIdentity.opensByItself &&
                      (_stage == _Stage.ready || linked))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: scheme.outlineVariant)),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 10, 4),
                          child: OpenAloneSwitch(
                            value: _opens,
                            checked: linked,
                            onChanged: _saving ? null : _setOpens,
                          ),
                        ),
                      ),
                    ),
                  _action(theme),
                ]),
          ),
        ]),
      ),
    );
  }

  Widget _action(ThemeData theme) {
    final (label, onPressed) = switch (_stage) {
      _Stage.reading => ('Vincular', null),
      _Stage.ready => ('Vincular', _accept),
      _Stage.failed => ('Reintentar', _read),
      _ => ('Listo', _leave),
    };
    return FilledButton(
      key: const ValueKey('phone-link-accept'),
      style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          textStyle: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      onPressed: _saving ? null : onPressed,
      child: _saving
          ? const SizedBox.square(
              dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
          : Text(label),
    );
  }
}

/// El computador y este celular, con lo que los une al medio.
class _Pair extends StatelessWidget {
  const _Pair(
      {required this.computer, required this.phone, required this.linked});
  final String computer, phone;
  final bool linked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget device(IconData icon, String name) => Expanded(
          child: Column(children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(26)),
              child: Icon(icon, size: 52, color: scheme.primary),
            ),
            const SizedBox(height: 14),
            Text(name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ]),
        );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        device(Icons.laptop_mac_rounded, computer),
        SizedBox(
          width: 56,
          height: 96,
          child: Icon(linked ? Icons.check_circle_rounded : Icons.link_rounded,
              size: 34,
              color: linked ? scheme.primary : scheme.onSurfaceVariant),
        ),
        device(Icons.smartphone_rounded, phone),
      ]),
    );
  }
}
