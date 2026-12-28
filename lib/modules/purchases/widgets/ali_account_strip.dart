import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/stock_need_copy.dart' show stockDay;
import '../services/ali_account_service.dart';
import 'stock_controls.dart';

/// La cuenta de AliExpress en su carro, sólo cuando alguien tiene que hacer
/// algo: conectarla, o autorizarla otra vez. Al día no ocupa espacio, y no se
/// le muestra a quien no la puede conectar.
class AliAccountStrip extends StatefulWidget {
  const AliAccountStrip({super.key, this.service, this.openLink});

  final AliAccountService? service;

  /// Costura de prueba.
  final Future<bool> Function(Uri url)? openLink;

  @override
  State<AliAccountStrip> createState() => _AliAccountStripState();
}

class _AliAccountStripState extends State<AliAccountStrip>
    with WidgetsBindingObserver {
  late final AliAccountService _service = widget.service ?? AliAccountService();
  AliAccount? _account;
  bool _opening = false;

  /// Se abrió la página: al volver a la app se mira si quedó conectada.
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final account = await _service.load();
      if (!mounted) return;
      final connected = _waiting && !account.needsPerson(DateTime.now());
      setState(() {
        _account = account;
        if (connected) _waiting = false;
      });
      if (connected) _say('AliExpress conectado');
    } catch (error) {
      // Sin respuesta no se sabe si falta: no se muestra nada.
      debugPrint('[AliAccount] not loaded: $error');
    }
  }

  Future<void> _connect() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final url = await _service.authorizationUrl();
      final open = widget.openLink ??
          (Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);
      _waiting = await open(url);
      if (!_waiting) _say('No se pudo abrir AliExpress');
    } on AliAccountException catch (error) {
      _say(error.label);
    } catch (error) {
      debugPrint('[AliAccount] not opened: $error');
      _say('No se pudo abrir AliExpress');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final account = _account, now = DateTime.now();
    if (account == null || !account.canConnect || !account.needsPerson(now)) {
      return const SizedBox.shrink();
    }
    final roles = VinabikeThemeRoles.of(context);
    final phone = MediaQuery.sizeOf(context).width < 780;
    final until = account.until;
    final day = until == null ? '' : ' el ${stockDay(until, now: now)}';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 24, vertical: 8),
      decoration: BoxDecoration(
        color: roles.info.container,
        border: Border(bottom: BorderSide(color: roles.hairline)),
      ),
      child: Row(
        children: [
          Icon(Icons.link, size: 19, color: roles.info.onContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              switch (account.state) {
                AliAccountState.none => 'Cuenta de AliExpress sin conectar',
                AliAccountState.active => 'Cuenta de AliExpress: vence$day',
                AliAccountState.ended => 'Cuenta de AliExpress: venció$day',
              },
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: roles.info.onContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          StockQuietButton(
            label: account.state == AliAccountState.none
                ? 'Conectar'
                : 'Autorizar de nuevo',
            touch: MediaQuery.sizeOf(context).width < 900,
            onPressed: _opening ? null : _connect,
          ),
        ],
      ),
    );
  }
}
