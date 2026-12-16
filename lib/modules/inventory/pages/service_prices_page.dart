import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../models/service_price.dart';
import '../models/service_price_copy.dart';
import '../services/service_prices_controller.dart';
import '../services/service_prices_service.dart';
import '../widgets/service_prices_view.dart';

/// Inventario › Servicios › Precios (lienzo 5P3nShCQ9x4yBUCJeQ5afb, «Precios»).
///
/// Lo que dice la lista, lo que de verdad se cobra, lo que cobran otros talleres
/// y el precio propuesto. Nada cambia solo: se aprueban juntos, en un toque.
class ServicePricesPage extends StatefulWidget {
  const ServicePricesPage({
    super.key,
    this.controller,
    this.includeWorkspaceShell = true,
    this.clock = DateTime.now,
  });

  /// Costuras de prueba: los datos, la página sin el marco del ERP y la hora.
  final ServicePricesController? controller;
  final bool includeWorkspaceShell;
  final DateTime Function() clock;

  static const String route = '/inventory/services/prices';

  @override
  State<ServicePricesPage> createState() => _ServicePricesPageState();
}

class _ServicePricesPageState extends State<ServicePricesPage> {
  late final ServicePricesController _controller =
      widget.controller ?? ServicePricesController();

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  bool get _opened => GoRouter.maybeOf(context)?.canPop() ?? false;

  void _close() {
    // Quien anota precios de otro taller vuelve primero a la lista.
    if (_controller.isAsking) return _controller.stopAsking();
    ReturnNavigation.close(context, fallbackRoute: '/inventory/services');
  }

  @override
  Widget build(BuildContext context) {
    final compact = ResponsiveViewport.usesCompactShell(context);
    final body = ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: ServicePricesView(
        controller: _controller,
        showsTitle: !compact,
        onBack: _opened ? _close : null,
        clock: widget.clock,
      ),
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => MainLayout(
        title: ServicePricesView.title,
        onBackPressed:
            compact && (_opened || _controller.isAsking) ? _close : null,
        compactHeader: compact
            ? MainLayoutCompactHeader(
                title: _controller.isAsking
                    ? ServicePricesView.askingTitle
                    : ServicePricesView.title,
                contextLine: _controller.isAsking ? null : _contextLine,
              )
            : null,
        body: body,
      ),
    );
  }

  String? get _contextLine {
    final waiting = [
      for (final service in _controller.services ?? const <ServicePrice>[])
        if (service.proposal != null) service,
    ].length;
    return waiting == 0 ? null : '$waiting por aprobar';
  }
}

/// En Servicios: cuántos precios esperan y cuánto suman. Sin nada por aprobar
/// queda la entrada a la lista.
class ServicePricesStrip extends StatefulWidget {
  const ServicePricesStrip({super.key, this.service});

  final ServicePricesService? service;

  @override
  State<ServicePricesStrip> createState() => _ServicePricesStripState();
}

class _ServicePricesStripState extends State<ServicePricesStrip> {
  late final ServicePricesService _service =
      widget.service ?? ServicePricesService();
  int _waiting = 0;
  double _gain = 0;

  @override
  void initState() {
    super.initState();
    ServicePricesService.changes.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    ServicePricesService.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final prices = await _service.load();
      if (!mounted) return;
      final proposed = [
        if (prices.canDecide)
          for (final service in prices.services)
            if (service.proposal != null) service,
      ];
      setState(() {
        _waiting = proposed.length;
        _gain = proposed.fold(
            0, (sum, service) => sum + service.gainAt(service.proposal!.price));
      });
    } catch (error) {
      // Sin la cifra, la entrada sirve igual.
      debugPrint('[ServicePrices] strip: $error');
    }
  }

  Future<void> _open() async {
    WorkspaceManager? workspaces;
    try {
      workspaces = context.read<WorkspaceManager>();
    } on ProviderNotFoundException {
      workspaces = null;
    }
    if (workspaces != null) {
      await workspaces.pushActiveWorkspace<void>(ServicePricesPage.route);
    } else {
      await context.push<void>(ServicePricesPage.route);
    }
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = servicePricesTotal(_gain);
    final waiting = _waiting > 0;
    final compact = ResponsiveViewport.usesCompactShell(context);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
        ),
      ),
      padding: EdgeInsets.only(left: compact ? 12 : 24, right: 12),
      child: Row(
        children: [
          Icon(Icons.sell_outlined, size: 16, color: scheme.primary),
          const SizedBox(width: 10),
          Text(
            'Precios',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              [
                if (waiting) '$_waiting por aprobar',
                if (waiting && total != null) total,
                if (!waiting) 'Lo que se cobra y otros talleres',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: waiting ? FontWeight.w600 : null,
                color: waiting ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('service-prices-strip-open'),
            onPressed: _open,
            style: TextButton.styleFrom(
              minimumSize: Size(72, compact ? 48 : 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
            ),
            child: Text(waiting ? 'Revisar' : 'Ver'),
          ),
        ],
      ),
    );
  }
}
