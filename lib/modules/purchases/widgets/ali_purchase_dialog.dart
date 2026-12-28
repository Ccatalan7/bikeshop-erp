import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../services/ali_account_service.dart';

/// Trae al ERP una compra de AliExpress por el número de cualquiera de sus
/// pedidos. Las demás formas (el aviso de AliExpress, un correo) no pasan por
/// aquí. Devuelve el pedido para abrirlo, o nulo.
Future<String?> showAliPurchaseDialog(
  BuildContext context, {
  AliAccountService? service,
}) =>
    showDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierLabel: 'Cerrar',
      builder: (context) => Dialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: AliPurchaseForm(service: service ?? AliAccountService()),
        ),
      ),
    );

class AliPurchaseForm extends StatefulWidget {
  const AliPurchaseForm({
    super.key,
    required this.service,
    this.every = const Duration(seconds: 3),
  });

  final AliAccountService service;

  /// Cada cuánto se mira en qué va.
  final Duration every;

  @override
  State<AliPurchaseForm> createState() => _AliPurchaseFormState();
}

class _AliPurchaseFormState extends State<AliPurchaseForm> {
  final TextEditingController _text = TextEditingController();
  AliPurchase? _found;
  String? _failed;
  bool _asking = false;
  Timer? _look;
  int _looks = 0;

  bool get _reading =>
      _asking || _found?.state == AliPurchaseState.reading && _failed == null;

  @override
  void dispose() {
    _look?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final copied = await Clipboard.getData(Clipboard.kTextPlain);
    final text = copied?.text?.trim() ?? '';
    if (!mounted || text.isEmpty) return;
    _text.text = text;
    await _follow();
  }

  Future<void> _follow() async {
    if (_reading) return;
    _look?.cancel();
    _looks = 0;
    setState(() {
      _asking = true;
      _failed = null;
      _found = null;
    });
    try {
      _keep(await widget.service.follow(_text.text));
    } on AliAccountException catch (error) {
      _stop(error.label);
    } catch (error) {
      debugPrint('[AliPurchase] not asked: $error');
      _stop('No se pudo traer');
    }
  }

  void _stop(String why) {
    if (!mounted) return;
    setState(() {
      _asking = false;
      _failed = why;
    });
  }

  void _keep(AliPurchase found) {
    if (!mounted) return;
    setState(() {
      _asking = false;
      _found = found;
    });
    if (found.state != AliPurchaseState.reading) return;
    // Tres minutos: después sigue sola, y aparece en lo que viene.
    if (++_looks * widget.every.inSeconds > 180) {
      return _stop('AliExpress se está demorando');
    }
    _look = Timer(widget.every, () async {
      try {
        _keep(await widget.service.purchase(found.number));
      } catch (error) {
        debugPrint('[AliPurchase] not read: $error');
        _keep(found);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final found = _found;
    final ready = found?.state == AliPurchaseState.ready;
    final why = _failed ??
        switch (found?.state) {
          AliPurchaseState.unpaid => 'Sin pagar todavía',
          AliPurchaseState.cancelled => 'Anulada en AliExpress',
          AliPurchaseState.failed => 'AliExpress no entregó ese pedido',
          _ => null,
        };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Semantics(
                header: true,
                child: const Text(
                  'Compra de AliExpress',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(12, 0),
              child: SizedBox.square(
                dimension: 48,
                child: IconButton(
                  key: const ValueKey('ali-purchase-close'),
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, size: 21),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          if (ready)
            _Ready(purchase: found!)
          else
            TextField(
              key: const ValueKey('ali-purchase-number'),
              controller: _text,
              autofocus: true,
              enabled: !_reading,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => unawaited(_follow()),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
              decoration: InputDecoration(
                labelText: 'Número de uno de sus pedidos',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixIcon: IconButton(
                  key: const ValueKey('ali-purchase-paste'),
                  tooltip: 'Pegar',
                  onPressed: _reading ? null : () => unawaited(_paste()),
                  icon: const Icon(Icons.content_paste, size: 20),
                ),
              ),
            ),
          if (why != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  why,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: roles.warning.onContainer,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 18),
          if (ready && found!.orderId != null)
            VbButton(
              key: const ValueKey('ali-purchase-open'),
              label: 'Abrir la compra',
              expand: true,
              onPressed: () => Navigator.of(context).pop(found.orderId),
            )
          else
            VbButton(
              key: const ValueKey('ali-purchase-follow'),
              label: _reading ? 'Leyendo la compra' : 'Traer',
              busy: _reading,
              expand: true,
              onPressed: _reading ? null : () => unawaited(_follow()),
            ),
          if (_reading) ...[
            const SizedBox(height: 10),
            Text(
              'Toma menos de un minuto',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// La compra que llegó: cuánto fue y qué falta reconocer.
class _Ready extends StatelessWidget {
  const _Ready({required this.purchase});

  final AliPurchase purchase;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const figures = [FontFeature.tabularFigures()];
    final lines = purchase.lines, unknown = purchase.unknown;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (purchase.total case final total?)
            Text(
              cashMoney(total),
              style: TextStyle(
                fontSize: 34,
                height: 1.15,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
                color: scheme.onSurface,
                fontFeatures: figures,
              ),
            ),
          const SizedBox(height: 2),
          Text(
            [
              if (purchase.ref case final ref?) ref,
              lines == 1 ? '1 producto' : '$lines productos',
              if (unknown > 0) '$unknown por reconocer',
            ].join(' · '),
            style: TextStyle(
              fontSize: 14.5,
              color: scheme.onSurfaceVariant,
              fontFeatures: figures,
            ),
          ),
        ],
      ),
    );
  }
}
