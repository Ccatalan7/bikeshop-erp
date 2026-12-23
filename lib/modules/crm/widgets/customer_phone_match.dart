import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../models/crm_models.dart';

/// Al crear un cliente, dice si ese celular ya tiene ficha y la ofrece.
///
/// **Por qué (R-181, 2026-12-23).** El que vuelve meses después y no aparece al
/// buscarlo por el nombre se creaba de nuevo: 17 celulares estaban en 38
/// fichas, con sus bicis, sus facturas y su deuda partidas. No detiene el alta:
/// en una familia se comparte el celular.
class CustomerPhoneMatch extends StatefulWidget {
  const CustomerPhoneMatch({
    super.key,
    required this.phone,
    required this.find,
    required this.onUse,
    this.actionLabel = 'Usar',
  });

  final TextEditingController phone;

  /// Busca en el servidor (`CustomerService.searchCustomers`). Lo que devuelve
  /// se compara igual por el celular: la búsqueda mira también el RUT.
  final Future<List<Customer>> Function(String digits) find;

  final ValueChanged<Customer> onUse;
  final String actionLabel;

  static const _wait = Duration(milliseconds: 300);

  /// Los ocho números propios de un celular chileno, sin el +56 ni el 9: así
  /// «+56 9 1234 5678», «912345678» y «1234 5678» son el mismo.
  static String? keyOf(String? phone) {
    final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
    return digits.length < 8 ? null : digits.substring(digits.length - 8);
  }

  @override
  State<CustomerPhoneMatch> createState() => _CustomerPhoneMatchState();
}

class _CustomerPhoneMatchState extends State<CustomerPhoneMatch> {
  Timer? _debounce;
  String? _asked;
  List<Customer> _found = const [];

  @override
  void initState() {
    super.initState();
    widget.phone.addListener(_onPhone);
    _onPhone();
  }

  @override
  void didUpdateWidget(CustomerPhoneMatch old) {
    super.didUpdateWidget(old);
    if (old.phone == widget.phone) return;
    old.phone.removeListener(_onPhone);
    widget.phone.addListener(_onPhone);
    _onPhone();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.phone.removeListener(_onPhone);
    super.dispose();
  }

  void _onPhone() {
    final key = CustomerPhoneMatch.keyOf(widget.phone.text);
    if (key == _asked) return;
    _asked = key;
    _debounce?.cancel();
    if (_found.isNotEmpty) setState(() => _found = const []);
    if (key != null) {
      _debounce = Timer(CustomerPhoneMatch._wait, () => unawaited(_ask(key)));
    }
  }

  Future<void> _ask(String key) async {
    final List<Customer> rows;
    try {
      rows = await widget.find(key);
    } catch (_) {
      // Sin conexión no hay aviso, y el alta sigue igual.
      return;
    }
    if (!mounted || _asked != key) return;
    final same = rows
        .where((c) => CustomerPhoneMatch.keyOf(c.phone) == key)
        .take(2)
        .toList(growable: false);
    if (same.isNotEmpty) setState(() => _found = same);
  }

  @override
  Widget build(BuildContext context) {
    if (_found.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final customer in _found)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: VbNotice(
              title: 'Ya tiene ficha',
              body: '${customer.name} · ${customer.phone?.trim() ?? ''}',
              action: VbButton(
                label: widget.actionLabel,
                variant: VbButtonVariant.secondary,
                semanticLabel: '${widget.actionLabel} ${customer.name}',
                onPressed: () => widget.onUse(customer),
              ),
            ),
          ),
      ],
    );
  }
}
