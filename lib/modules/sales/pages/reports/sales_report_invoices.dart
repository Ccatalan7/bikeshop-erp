import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../shared/services/database_service.dart';
import '../../../../shared/services/list_pager.dart';
import '../../../../shared/services/list_reader.dart';
import '../../../../shared/services/tenant_service.dart';
import '../../../../shared/widgets/main_layout.dart';
import '../../models/sales_models.dart';
import '../../services/sales_service.dart';

/// A page or a document in memory cannot stand in for the report. Article
/// detail and its parent share a complete load, including the invoice items.
class SalesReportInvoices extends StatefulWidget {
  const SalesReportInvoices(
      {super.key,
      required this.title,
      required this.withItems,
      required this.builder});
  final String title;
  final bool withItems;
  final Widget Function(BuildContext, List<Invoice>) builder;
  @override
  State<SalesReportInvoices> createState() => _SalesReportInvoicesState();
}

class _SalesReportInvoicesState extends State<SalesReportInvoices> {
  late final _reader = ListReader(
      context.read<DatabaseService>(), context.read<TenantService>());
  late final _sales = context.read<SalesService>();
  late final _refresh =
      ListRefresh.report(busy: () => _loading, refresh: _load);
  StreamSubscription<String>? _watch;
  List<Invoice>? _rows;
  bool _failed = false;
  bool _loading = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = Visibility.of(context) && TickerMode.of(context);
    if (visible && _watch == null) {
      _watch =
          _reader.watch({'sales_invoices'}).listen((_) => _refresh.notice());
      _sales.invoiceRevision.addListener(_refresh.local);
    }
    _refresh.setVisible(visible);
  }

  Future<void> _load() async {
    _loading = true;
    try {
      // loadInvoices notifies listeners synchronously. Wait until the
      // dependency change or the local write has finished.
      await Future<void>.value();
      if (!mounted) return;
      if (!_refresh.visible) {
        _refresh.local();
        return;
      }
      final List<Invoice> invoices;
      if (widget.withItems) {
        await _sales.loadInvoices(forceRefresh: _started);
        if (_sales.invoiceError != null) throw StateError('invoices');
        invoices = _sales.cachedInvoices;
      } else {
        _reader.invalidate();
        final rows = await _reader.readAll('sales_invoices',
            columns:
                'id,tenant_id,date,status,customer_id,customer_name,total');
        invoices = rows.map(Invoice.fromJson).toList()
          ..sort((a, b) => b.date.compareTo(a.date));
      }
      if (mounted) {
        setState(() {
          _started = true;
          _rows = invoices;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      _loading = false;
      _refresh.idle();
    }
  }

  @override
  void dispose() {
    if (_watch != null) _sales.invoiceRevision.removeListener(_refresh.local);
    _watch?.cancel();
    _refresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_failed && _rows != null) return widget.builder(context, _rows!);
    return MainLayout(
        title: widget.title,
        onBackPressed: () => context.pop(),
        child: Center(
            child: _failed
                ? TextButton(
                    onPressed: _refresh.local,
                    child: const Text('No se pudo leer el informe. Reintentar'))
                : _refresh.visible
                    ? const CircularProgressIndicator()
                    : const SizedBox.shrink()));
  }
}
