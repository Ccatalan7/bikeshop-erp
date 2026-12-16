import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/widgets/vb_button.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import 'stock_controls.dart';

/// Contar un producto en el estante: lo que dice el ERP y lo que hay. La
/// diferencia se guarda con el ajuste de siempre, como «Regularización por
/// conteo».
class StockCountForm extends StatefulWidget {
  const StockCountForm({
    super.key,
    required this.product,
    required this.onSave,
  });

  final StockNeedProduct product;

  /// Guarda lo contado. Devuelve el error, o nulo si quedó.
  final Future<Object?> Function(int counted) onSave;

  @override
  State<StockCountForm> createState() => _StockCountFormState();
}

class _StockCountFormState extends State<StockCountForm> {
  late final TextEditingController _counted = TextEditingController(
    text: '${widget.product.stock < 0 ? 0 : widget.product.stock}',
  );
  bool _saving = false;
  bool _failed = false;

  int? get _value => int.tryParse(_counted.text.trim());

  @override
  void initState() {
    super.initState();
    _counted.selection =
        TextSelection(baseOffset: 0, extentOffset: _counted.text.length);
  }

  @override
  void dispose() {
    _counted.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _value;
    if (value == null || _saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final error = await widget.onSave(value);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = _value;
    final difference = value == null ? 0 : value - widget.product.stock;
    final form = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stockProductName(widget.product.name),
          style: TextStyle(fontSize: 13.4, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            SizedBox(
              width: 96,
              child: TextField(
                key: const ValueKey('stock-count-field'),
                controller: _counted,
                autofocus: true,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(labelText: 'Hay'),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _save(),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                [
                  'ERP ${widget.product.stock}',
                  if (difference != 0)
                    difference > 0 ? '+$difference' : '−${-difference}',
                ].join(' · '),
                style: stockCell(context, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
        if (_failed) ...[
          const SizedBox(height: 10),
          Text(
            'No se guardó',
            style: TextStyle(fontSize: 13, color: stockUrgentInk(context)),
          ),
        ],
        const SizedBox(height: 16),
        VbButton(
          label: difference == 0 ? 'Calza' : 'Guardar',
          busy: _saving,
          onPressed: value == null ? null : _save,
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 3, 14, 14),
      child: form,
    );
  }
}
