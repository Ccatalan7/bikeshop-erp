import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../modules/purchases/models/ali_purchase_run.dart';
import '../../modules/purchases/widgets/ali_purchase_strip.dart';
import '../services/aliexpress_daily_invoice_service.dart';
import '../services/aliexpress_listing.dart';
import 'ali_listing_bar.dart';

/// Un puente por WebView real. Android puede mostrar una publicación en la
/// ventana hija que transportó el sitio. No recrear esa navegación ni perder
/// el opener que requiere la autenticación.
class AliListingBridge extends ChangeNotifier {
  static const _handler = 'VinabikeAliListingChanged';
  InAppWebViewController? _controller;
  AliExpressListing? _listing;
  AliPurchaseRun? _run;
  Timer? _timer, _checkout;
  String? _source, _item;
  int _version = 0;
  bool _failed = false, _closed = false;

  void attach(InAppWebViewController controller) {
    if (_closed) return;
    _controller = controller;
    controller.addJavaScriptHandler(
      handlerName: _handler,
      callback: (_) {
        if (identical(controller, _controller)) _schedule();
        return null;
      },
    );
  }

  void clear() {
    if (_closed) return;
    _version++;
    _timer?.cancel();
    _checkout?.cancel();
    _item = null;
    if (_listing == null && !_failed) return;
    _listing = null;
    _failed = false;
    notifyListeners();
  }

  void loaded(Uri? uri) {
    if (_closed) return;
    final item = aliItemId(uri);
    if (item != _item) clear();
    _item = item;
    _schedule();
    if (_run != null && isAliCheckout(uri)) _watchCheckout();
  }

  /// La confirmación dice en su lugar que algo salió mal. Su error llega
  /// después que la página.
  void _watchCheckout([int look = 0]) {
    _checkout?.cancel();
    if (look > 3) return;
    _checkout = Timer(Duration(seconds: 2 + look), () async {
      final controller = _controller, run = _run;
      if (_closed || controller == null || run == null) return;
      try {
        final broken = await controller.evaluateJavascript(
            source: "!!document.querySelector("
                "'.placeorder-render-error,.shopcart-empty')");
        if (_closed || !identical(_controller, controller)) return;
        if (!isAliCheckout(await controller.getUrl())) return;
        run.opened(broken != true);
      } catch (_) {
        // La navegación puede interrumpir una lectura.
      }
      if (!_closed) _watchCheckout(look + 1);
    });
  }

  // El mensaje de la página sólo avisa. La dirección y la lectura vienen
  // siempre del documento principal, también al compartir un enlace corto.
  Future<AliExpressListing?> _read() async {
    final controller = _controller;
    final item = _item;
    if (controller == null || item == null || _closed) return null;
    _source ??=
        await rootBundle.loadString('assets/browser/aliexpress_listing.js');
    final before = await controller.getUrl();
    if (_closed || aliItemId(before) != item) return null;
    final allowed =
        jsonEncode(AliExpressDailyInvoiceService.trustedRegistrableDomains);
    final raw = await controller.evaluateJavascript(
      source: "$_source($allowed,'$_handler')",
    );
    final after = await controller.getUrl();
    if (_closed ||
        before.toString() != after.toString() ||
        _item != item ||
        !identical(_controller, controller)) {
      return null;
    }
    return AliExpressListing.parse(after, raw, now: DateTime.now());
  }

  void _schedule() {
    if (_closed || _item == null) return;
    _timer?.cancel();
    final version = ++_version;
    _timer = Timer(const Duration(milliseconds: 200), () async {
      AliExpressListing? next;
      try {
        next = await _read();
      } catch (_) {
        // La navegación puede interrumpir una lectura.
      }
      if (_closed || version != _version) return;
      if (_listing?.offerKey == next?.offerKey && next != null) return;
      _listing = next;
      _failed = next == null;
      notifyListeners();
    });
  }

  Future<bool> _verify(AliExpressListing expected) async {
    try {
      if ((await _read())?.offerKey == expected.offerKey) return true;
    } catch (_) {
      // Nunca guardar la oferta anterior si no se pudo verificar.
    }
    _schedule();
    return false;
  }

  /// Con una compra en curso ([run]) la franja la acompaña en la confirmación; si
  /// no, mira la publicación que está abierta.
  Widget bar(AliListingIntent? intent,
      {AliPurchaseRun? run, ValueChanged<Uri>? go}) {
    _run = run;
    return ListenableBuilder(
      listenable: Listenable.merge([this, run]),
      builder: (context, _) {
        if (run != null && go != null && !run.ended) {
          return AliPurchaseStrip(run: run, go: go);
        }
        if (_listing case final listing?) {
          return AliListingBar(
            key: ValueKey(listing.descriptionKey),
            listing: listing,
            intent: intent,
            verify: _verify,
          );
        }
        if (_failed) {
          return TextButton.icon(
            onPressed: _schedule,
            icon: const Icon(Icons.refresh),
            label: const Text('Publicación sin leer'),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _checkout?.cancel();
    _controller = null;
    super.dispose();
  }
}
