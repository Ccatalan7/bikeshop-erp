import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../accounting/widgets/cash_page_header.dart';
import '../services/store_photos_controller.dart';
import '../widgets/store_photos_view.dart';

/// Inventario › Fotos para la tienda: lo que tiene stock y la tienda no muestra por
/// no tener foto, de a tres.
class StorePhotosPage extends StatefulWidget {
  const StorePhotosPage({
    super.key,
    this.controller,
    this.includeWorkspaceShell = true,
  });

  /// Costuras de prueba: los datos, y la página sin el marco del ERP.
  final StorePhotosController? controller;
  final bool includeWorkspaceShell;

  static const String route = '/inventory/photos';

  @override
  State<StorePhotosPage> createState() => _StorePhotosPageState();
}

class _StorePhotosPageState extends State<StorePhotosPage> {
  late final StorePhotosController _controller =
      widget.controller ?? StorePhotosController.shared;
  AsyncCallback? _unfollow;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    unawaited(_controller.load());
    if (!DeviceIdentity.isPhone) unawaited(_follow());
  }

  /// Lo que se saca con el celular aparece solo en el computador.
  Future<void> _follow() async {
    final AsyncCallback unfollow;
    try {
      unfollow = await _controller.follow();
    } catch (error) {
      debugPrint('[StorePhotosPage] $error');
      return;
    }
    mounted ? _unfollow = unfollow : await unfollow();
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    if (_unfollow case final unfollow?) unawaited(unfollow());
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _close() =>
      ReturnNavigation.close(context, fallbackRoute: '/inventory/products');

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final opened = GoRouter.maybeOf(context)?.canPop() ?? false;
    final detail = _controller.isReady
        ? StorePhotosView.waitingLabel(_controller.waiting)
        : null;
    final body = StorePhotosView(
      controller: _controller,
      route: StorePhotosPage.route,
      header: compact
          ? null
          : CashPageHeader(
              title: StorePhotosView.title,
              detail: detail,
              onBack: opened ? _close : null,
            ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: StorePhotosView.title,
      onBackPressed: compact && opened ? _close : null,
      compactHeader: compact
          ? MainLayoutCompactHeader(
              title: StorePhotosView.title,
              contextLine: detail,
            )
          : null,
      body: body,
    );
  }
}
