import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../purchases/widgets/stock_controls.dart' show StockQuietButton;
import '../models/service_price.dart';
import '../models/service_price_copy.dart';
import '../services/service_prices_controller.dart';
import '../services/service_prices_service.dart';
import 'install_price_row.dart';
import 'service_market_form.dart';
import 'service_price_controls.dart';
import 'service_price_row.dart';

/// Los precios de servicios: lo que está por aprobar arriba, con su porqué, y
/// el resto de la lista debajo. Se aprueban juntos, con su «Deshacer».
class ServicePricesView extends StatefulWidget {
  const ServicePricesView({
    super.key,
    required this.controller,
    this.showsTitle = true,
    this.onBack,
    this.clock = DateTime.now,
  });

  final ServicePricesController controller;
  final bool showsTitle;

  /// Nulo si nadie abrió la página: no hay adónde volver.
  final VoidCallback? onBack;
  final DateTime Function() clock;

  static const String title = 'Precios de servicios';
  static const String askingTitle = 'Precios de otro taller';

  @override
  State<ServicePricesView> createState() => _ServicePricesViewState();
}

class _ServicePricesViewState extends State<ServicePricesView>
    with WidgetsBindingObserver
    implements ServicePriceActions {
  ServicePricesController get _controller => widget.controller;

  String? _openId;
  bool _showsRest = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_changed);
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_changed);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_controller.load());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  // ── Lo que hace cada fila ────────────────────────────────────────────────

  @override
  bool get canDecide => _controller.canDecide;

  @override
  bool get isBusy => _controller.isBusy;

  @override
  DateTime get now => widget.clock().toUtc();

  @override
  double? nextOf(ServicePrice service) => _controller.nextOf(service);

  @override
  bool changes(ServicePrice service) => _controller.changes(service);

  @override
  bool goesIn(ServicePrice service) => _controller.goesIn(service);

  @override
  void write(ServicePrice service, double? price) =>
      _controller.write(service, price);

  @override
  void toggle(ServicePrice service) => _controller.toggle(service);

  @override
  Future<void> keep(ServicePrice service) async {
    final error = await _controller.keep(service);
    if (error != null) return _toast('No se guardó');
    _toast(
      '${service.name}: queda igual',
      undo: () => _controller.keep(service, undo: true),
    );
  }

  @override
  void askOthers(ServicePrice? service) => _controller.startAsking(service);

  @override
  Future<void> removeMarket(ServiceMarketPrice other) async {
    final service = _controller.services!
        .firstWhere((service) => service.market.contains(other));
    final error = await _controller.removeMarket(other);
    if (error != null) return _toast('No se guardó');
    _toast(
      'Fuera: ${other.shop}',
      undo: () => _controller.addMarket(
        source: other.source,
        place: other.place,
        url: other.url,
        prices: {service.id: other.price},
      ),
    );
  }

  @override
  Future<void> openService(ServicePrice service) async {
    final route = '/inventory/services/${service.id}/edit';
    WorkspaceManager? workspaces;
    try {
      workspaces = context.read<WorkspaceManager>();
    } on ProviderNotFoundException {
      workspaces = null;
    }
    if (workspaces != null) {
      await workspaces.pushActiveWorkspace<void>(route);
    } else {
      await context.push<void>(route);
    }
    if (mounted) unawaited(_controller.load());
  }

  @override
  void openPage(String url, String title) {
    final opened = context
        .read<WorkspaceManager>()
        .openBrowserWorkspace(url, title: title);
    if (opened == null) {
      unawaited(
          launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication));
    }
  }

  Future<void> _apply() async {
    final gain = servicePricesTotal(_controller.gain);
    final (edits, error) = await _controller.apply();
    if (error != null) {
      // Ya se releyó: lo que cambió está a la vista.
      return _toast(ServicePricesService.isOutdated(error)
          ? 'Un precio cambió recién'
          : 'No se guardó');
    }
    if (edits == null) return;
    setState(() => _openId = null);
    _toast(
      [
        edits.length == 1
            ? '1 precio cambiado'
            : '${edits.length} precios cambiados',
        if (gain != null) gain,
      ].join(' · '),
      undo: () => _controller.undo(edits),
      seconds: 12,
    );
  }

  void _toast(
    String message, {
    Future<Object?> Function()? undo,
    int seconds = 6,
  }) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(message),
        duration: Duration(seconds: seconds),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () => unawaited(() async {
                  if (await undo() != null) _toast('No se pudo deshacer');
                }()),
              ),
      ));
  }

  // ── Página ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_controller.isAsking,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _controller.stopAsking();
        },
        child: _buildBody(context),
      );

  Widget _buildBody(BuildContext context) {
    final services = _controller.services;
    if (services == null) {
      return Center(
        child: _controller.error == null
            ? const BrandedLoading()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 30,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  const Text('No cargó'),
                  const SizedBox(height: 14),
                  VbButton(
                    label: 'Reintentar',
                    variant: VbButtonVariant.secondary,
                    onPressed: () => unawaited(_controller.load()),
                  ),
                ],
              ),
      );
    }
    if (_controller.isAsking) {
      return ServiceMarketForm(
        services: services,
        first: _controller.askingFor,
        draft: _controller.marketDraft,
        showsTitle: widget.showsTitle,
        onSave: _controller.saveMarketDraft,
        onClose: _controller.stopAsking,
      );
    }
    final roles = VinabikeThemeRoles.of(context);
    final changing = _controller.changing;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= ServicePriceColumns.wide;
        // Con el título al lado del botón, si caben.
        final actionAbove = constraints.maxWidth >= 620;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showsTitle || actionAbove)
              _Header(
                showsTitle: widget.showsTitle,
                onBack: widget.onBack,
                count: services.length,
                wide: wide,
                onAsk: isBusy ? null : () => askOthers(null),
                apply: actionAbove ? _applyButton(changing) : null,
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  child: StockQuietButton(
                    label: 'Precios de otro taller',
                    touch: true,
                    onPressed: isBusy ? null : () => askOthers(null),
                  ),
                ),
              ),
            Divider(height: 1, thickness: 1, color: roles.hairline),
            if (_controller.isStale)
              _Stale(onRetry: () => unawaited(_controller.load())),
            Expanded(child: _buildList(context, services, wide: wide)),
            if (!actionAbove && canDecide && changing > 0)
              _ApplyBar(
                count: changing,
                gain: servicePricesTotal(_controller.gain),
                busy: isBusy,
                onApply: _apply,
              ),
          ],
        );
      },
    );
  }

  Widget? _applyButton(int changing) {
    if (!canDecide || changing == 0) return null;
    final gain = servicePricesTotal(_controller.gain);
    return VbButton(
      key: const ValueKey('service-prices-apply'),
      label: [
        'Cambiar ${servicePricesCount(changing)}',
        if (gain != null) gain,
      ].join(' · '),
      busy: isBusy,
      onPressed: _apply,
    );
  }

  Widget _buildList(
    BuildContext context,
    List<ServicePrice> services, {
    required bool wide,
  }) {
    final proposed = [
      for (final service in services)
        if (service.proposal != null) service,
    ];
    final rest = [
      for (final service in services)
        if (service.proposal == null) service,
    ];
    // Lo que no cambia no estorba a lo que hay que decidir; si es lo único que
    // hay, se muestra. Un precio escrito a mano no se esconde.
    final folds = proposed.isNotEmpty && rest.isNotEmpty;
    final showsRest = !folds || _showsRest || rest.any(changes);
    Widget row(ServicePrice service) => ServicePriceRow(
          key: ValueKey('service-price-${service.id}'),
          service: service,
          actions: this,
          wide: wide,
          open: _openId == service.id,
          onToggle: () => setState(
            () => _openId = _openId == service.id ? null : service.id,
          ),
        );
    final gutter = ServicePriceColumns.gutterOf(wide: wide);
    final installs = [
      if (_controller.installs.isNotEmpty)
        _GroupTitle(
          title: 'Instalación de repuestos',
          count: _controller.installs.length,
          wide: wide,
        ),
      for (final install in _controller.installs)
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: InstallPriceRow(
            key: ValueKey('install-price-${install.key}'),
            install: install,
            next: _controller.installOf(install),
            onWrite: canDecide
                ? (amount) => _controller.writeInstall(install, amount)
                : null,
            enabled: !isBusy,
            wide: wide,
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide) _TableHeader(decides: canDecide),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _controller.load,
            child: ListView(
              key: const PageStorageKey('service-prices'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                if (folds)
                  _GroupTitle(
                    title: 'Por aprobar',
                    count: proposed.length,
                    wide: wide,
                  ),
                if (!folds) const SizedBox(height: 8),
                for (final service in proposed) row(service),
                if (folds) ...installs,
                if (folds)
                  _GroupTitle(
                    title: 'Sin propuesta',
                    count: rest.length,
                    wide: wide,
                    expanded: showsRest,
                    onTap: () => setState(() => _showsRest = !showsRest),
                  ),
                if (showsRest)
                  for (final service in rest) row(service),
                if (!folds) ...installs,
                if (services.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      'Ningún servicio todavía',
                      textAlign: TextAlign.center,
                      style: servicePriceCell(context, size: 15),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.showsTitle,
    required this.onBack,
    required this.count,
    required this.wide,
    required this.onAsk,
    required this.apply,
  });

  final bool showsTitle;
  final VoidCallback? onBack;
  final int count;
  final bool wide;
  final VoidCallback? onAsk;
  final Widget? apply;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final back = onBack;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        back == null ? ServicePriceColumns.gutterOf(wide: wide) : 12,
        10,
        ServicePriceColumns.gutterOf(wide: wide),
        10,
      ),
      child: Row(
        children: [
          if (showsTitle && back != null) ...[
            SizedBox(
              width: 40,
              height: 40,
              child: IconButton(
                tooltip: 'Volver',
                onPressed: back,
                icon: const Icon(Icons.arrow_back, size: 20),
              ),
            ),
            const SizedBox(width: 4),
          ],
          if (showsTitle)
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  ServicePricesView.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 16),
          StockQuietButton(
            key: const ValueKey('service-prices-ask'),
            label: wide ? 'Precios de otro taller' : 'Otro taller',
            semanticLabel: 'Anotar los precios de otro taller',
            touch: VbButton.densityOf(context) == VbDensity.touch,
            onPressed: onAsk,
          ),
          if (apply case final apply?) ...[
            const SizedBox(width: 10),
            apply,
          ],
        ],
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader({required this.decides});

  final bool decides;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget cell(String text, double width) => SizedBox(
          width: width,
          child: Text(text, textAlign: TextAlign.right, style: style),
        );
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ServicePriceColumns.gutter,
          12,
          ServicePriceColumns.gutter,
          0,
        ),
        child: Row(
          children: [
            const SizedBox(width: ServicePriceColumns.opens),
            const Expanded(flex: 5, child: SizedBox.shrink()),
            cell('Lista', ServicePriceColumns.list),
            cell('Se cobra', ServicePriceColumns.charged),
            const SizedBox(width: ServicePriceColumns.bandGap),
            Expanded(flex: 6, child: ServiceMarketScale(style: style)),
            if (decides) ...[
              const SizedBox(width: ServicePriceColumns.bandGap),
              cell('Nuevo', ServicePriceColumns.next),
              cell('Al mes', ServicePriceColumns.gain),
              const SizedBox(width: ServicePriceColumns.goes),
            ],
          ],
        ),
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle({
    required this.title,
    required this.count,
    required this.wide,
    this.expanded,
    this.onTap,
  });

  final String title;
  final int count;
  final bool wide;

  /// Nulo si no se abre ni se cierra.
  final bool? expanded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gutter = ServicePriceColumns.gutterOf(wide: wide);
    final content = Padding(
      padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 6),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$count',
            style: servicePriceCell(context, weight: FontWeight.w700, size: 13),
          ),
          if (expanded case final open?) ...[
            const Spacer(),
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return Semantics(header: true, child: content);
    return Semantics(
      expanded: expanded,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: content,
        ),
      ),
    );
  }
}

/// En el teléfono, lo que se va a cambiar al pie de la página.
class _ApplyBar extends StatelessWidget {
  const _ApplyBar({
    required this.count,
    required this.gain,
    required this.busy,
    required this.onApply,
  });

  final int count;
  final String? gain;
  final bool busy;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      gain ?? 'Sólo la lista',
                      style: servicePriceCell(
                        context,
                        color: scheme.onSurface,
                        weight: FontWeight.w700,
                        size: 17,
                      ),
                    ),
                    Text(
                      servicePricesCount(count),
                      style: servicePriceCell(context, size: 12.6),
                    ),
                  ],
                ),
              ),
              VbButton(
                key: const ValueKey('service-prices-apply'),
                label: 'Cambiar',
                semanticLabel: 'Cambiar ${servicePricesCount(count)}',
                busy: busy,
                onPressed: onApply,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La lista se quedó con lo que leyó antes.
class _Stale extends StatelessWidget {
  const _Stale({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final warning = VinabikeThemeRoles.of(context).warning;
    return Semantics(
      liveRegion: true,
      child: Container(
        color: warning.container,
        padding:
            const EdgeInsets.fromLTRB(ServicePriceColumns.gutter, 4, 12, 4),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 17, color: warning.onContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'No se actualizó',
                style: TextStyle(fontSize: 13, color: warning.onContainer),
              ),
            ),
            VbButton(
              label: 'Reintentar',
              variant: VbButtonVariant.text,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
