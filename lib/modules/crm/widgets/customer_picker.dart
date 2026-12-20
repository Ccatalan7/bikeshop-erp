import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/crm_models.dart';
import '../services/customer_service.dart';

/// Una consulta por intención. El resultado de «an» nunca reemplaza al de
/// «ana», ni siquiera durante la espera antes de pedir «ana».
class CustomerMatches extends StatefulWidget {
  const CustomerMatches({
    super.key,
    required this.service,
    required this.term,
    required this.builder,
    this.activeOnly = false,
  });

  final CustomerService service;
  final String term;
  final bool activeOnly;
  final Widget Function(List<Customer>) builder;

  @override
  State<CustomerMatches> createState() => _CustomerMatchesState();
}

class _CustomerMatchesState extends State<CustomerMatches> {
  Timer? _timer;
  int _ticket = 0;
  List<Customer>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(CustomerMatches oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.term.trim() != widget.term.trim() ||
        oldWidget.activeOnly != widget.activeOnly ||
        oldWidget.service != widget.service) {
      _request();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _request() {
    final ticket = ++_ticket;
    _timer?.cancel();
    _rows = null;
    _failed = false;
    final term = widget.term.trim();
    _timer =
        Timer(term.isEmpty ? Duration.zero : const Duration(milliseconds: 250),
            () async {
      try {
        final rows = await widget.service
            .searchCustomers(term, activeOnly: widget.activeOnly);
        if (mounted && ticket == _ticket) setState(() => _rows = rows);
      } catch (_) {
        if (mounted && ticket == _ticket) setState(() => _failed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Center(
          child: TextButton.icon(
        onPressed: () => setState(_request),
        icon: const Icon(Icons.refresh),
        label: const Text('Reintentar la búsqueda de clientes'),
      ));
    }
    final rows = _rows;
    if (rows == null) return const Center(child: CircularProgressIndicator());
    if (rows.isEmpty) {
      return const Center(child: Text('No se encontraron clientes'));
    }
    return widget.builder(rows);
  }
}

Future<Customer?> showCustomerPicker(
  BuildContext context, {
  bool activeOnly = false,
  Future<Customer?> Function(String)? onCreate,
}) {
  final service = context.read<CustomerService>();
  return showModalBottomSheet<Customer>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CustomerPicker(
        service: service, activeOnly: activeOnly, onCreate: onCreate),
  );
}

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker(
      {required this.service, required this.activeOnly, this.onCreate});

  final CustomerService service;
  final bool activeOnly;
  final Future<Customer?> Function(String)? onCreate;

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  String _term = '';
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) return;
    final customer = await widget.onCreate!(_name.text.trim());
    if (mounted && customer != null) Navigator.of(context).pop(customer);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            decoration: const InputDecoration(
                labelText: 'Buscar cliente', prefixIcon: Icon(Icons.search)),
            onChanged: (value) => setState(() => _term = value),
          ),
          if (widget.onCreate != null) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                labelText: 'Crear cliente rápido',
                hintText: 'Nombre del cliente',
                suffixIcon: IconButton(
                  onPressed: _create,
                  icon: const Icon(Icons.check),
                  tooltip: 'Crear cliente',
                ),
              ),
              onSubmitted: (_) => _create(),
            ),
          ],
          const SizedBox(height: 12),
          Flexible(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.5,
              child: CustomerMatches(
                service: widget.service,
                term: _term,
                activeOnly: widget.activeOnly,
                builder: (rows) => ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, index) {
                    final customer = rows[index];
                    final details = [
                      if (customer.rut.isNotEmpty) 'RUT: ${customer.rut}',
                      if ((customer.email ?? '').isNotEmpty) customer.email!,
                      if ((customer.phone ?? '').isNotEmpty) customer.phone!,
                    ];
                    return ListTile(
                      title: Text(customer.name),
                      subtitle:
                          details.isEmpty ? null : Text(details.join('\n')),
                      onTap: () => Navigator.of(context).pop(customer),
                    );
                  },
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Campo opcional. Al cerrarlo sin elegir se conserva el valor anterior.
class CustomerPickerField extends StatelessWidget {
  const CustomerPickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.placeholder,
    this.helper,
    this.activeOnly = false,
  });

  final String label;
  final String? value;
  final String? placeholder;
  final String? helper;
  final bool activeOnly;
  final ValueChanged<Customer?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final selected =
            await showCustomerPicker(context, activeOnly: activeOnly);
        if (context.mounted && selected != null) onChanged(selected);
      },
      child: InputDecorator(
        isEmpty: value == null && placeholder == null,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          suffixIcon: value == null
              ? const Icon(Icons.arrow_drop_down)
              : IconButton(
                  tooltip: 'Quitar cliente',
                  onPressed: () => onChanged(null),
                  icon: const Icon(Icons.close),
                ),
        ),
        child: Text(value ?? placeholder ?? '',
            maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
