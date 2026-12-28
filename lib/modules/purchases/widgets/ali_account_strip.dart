import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/stock_need_copy.dart' show stockDay;
import '../services/ali_account_service.dart';
import 'stock_controls.dart';

/// La cuenta de AliExpress en su carro, sólo cuando alguien tiene que hacer
/// algo: conectarla, o autorizarla otra vez. Al día no ocupa espacio, y no se
/// le muestra a quien no la puede conectar.
class AliAccountStrip extends StatelessWidget {
  const AliAccountStrip({super.key, required this.controller, this.openLink});

  final AliAccountController controller;

  /// Costura de prueba.
  final Future<bool> Function(Uri url)? openLink;

  Future<void> _connect(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = await controller.connect(openLink ??
        (url) => launchUrl(url, mode: LaunchMode.externalApplication));
    if (failed != null) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: controller, builder: (context, _) => _strip(context));

  Widget _strip(BuildContext context) {
    final account = controller.account, now = DateTime.now();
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
            onPressed: controller.opening ? null : () => _connect(context),
          ),
        ],
      ),
    );
  }
}
