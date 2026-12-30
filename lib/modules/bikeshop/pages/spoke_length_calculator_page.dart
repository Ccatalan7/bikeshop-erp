import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_form_section.dart';
import '../../../shared/widgets/vb_segmented.dart';
import '../models/spoke_length.dart';

/// El largo de los rayos de cada lado, a medida que se escribe.
class SpokeLengthCalculatorPage extends StatefulWidget {
  const SpokeLengthCalculatorPage({super.key});

  @override
  State<SpokeLengthCalculatorPage> createState() =>
      _SpokeLengthCalculatorPageState();
}

class _SpokeLengthCalculatorPageState extends State<SpokeLengthCalculatorPage> {
  final _erd = TextEditingController();
  final _spokes = TextEditingController(text: '32');
  final _leftFlange = TextEditingController();
  final _leftToCenter = TextEditingController();
  final _rightFlange = TextEditingController();
  final _rightToCenter = TextEditingController();
  int _crosses = 3;

  late final _fields = [
    _erd,
    _spokes,
    _leftFlange,
    _leftToCenter,
    _rightFlange,
    _rightToCenter,
  ];

  @override
  void initState() {
    super.initState();
    for (final field in _fields) {
      field.addListener(_changed);
    }
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(() {});

  double? _mm(TextEditingController field) {
    final value = double.tryParse(field.text.trim().replaceAll(',', '.'));
    return value == null || value <= 0 ? null : value;
  }

  /// Los rayos van en pares: la mitad a cada lado.
  int? get _spokeCount {
    final count = int.tryParse(_spokes.text.trim());
    return count == null || count < 12 || count.isOdd ? null : count;
  }

  double? _length(
    TextEditingController flange,
    TextEditingController toCenter,
  ) {
    final erd = _mm(_erd);
    final wide = _mm(flange);
    final center = _mm(toCenter);
    final count = _spokeCount;
    if (erd == null || wide == null || center == null || count == null) {
      return null;
    }
    return spokeLength(
      erd: erd,
      flange: wide,
      centerToFlange: center,
      spokes: count,
      crosses: _crosses,
    );
  }

  @override
  Widget build(BuildContext context) {
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VbFormSection(title: 'Llanta', children: [
          _pair(
            _field(_erd, 'ERD', helper: 'Diámetro donde termina el rayo'),
            _field(
              _spokes,
              'Rayos',
              unit: null,
              whole: true,
              error: _spokes.text.trim().isEmpty || _spokeCount != null
                  ? null
                  : 'Par, desde 12',
            ),
          ),
        ]),
        const SizedBox(height: 16),
        VbFormSection(title: 'Maza', children: [
          _side('Izquierda', 'Lado del disco', _leftFlange, _leftToCenter),
          const SizedBox(height: 20),
          _side('Derecha', 'Lado del piñón', _rightFlange, _rightToCenter),
        ]),
        const SizedBox(height: 16),
        VbFormSection(title: 'Cruces', children: [
          VbSegmented<int>(
            groupLabel: 'Cruces',
            value: _crosses,
            options: const [
              VbSegmentedOption(value: 0, label: 'Radial'),
              VbSegmentedOption(value: 1, label: '1'),
              VbSegmentedOption(value: 2, label: '2'),
              VbSegmentedOption(value: 3, label: '3'),
              VbSegmentedOption(value: 4, label: '4'),
            ],
            onChanged: (value) => setState(() => _crosses = value),
          ),
        ]),
      ],
    );
    final result = _Result(
      left: _length(_leftFlange, _leftToCenter),
      right: _length(_rightFlange, _rightToCenter),
    );
    return MainLayout(
      title: 'Calcular rayos',
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: box.maxWidth < 900
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [result, const SizedBox(height: 16), form],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: form),
                    const SizedBox(width: 16),
                    Expanded(child: result),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _side(
    String title,
    String detail,
    TextEditingController flange,
    TextEditingController toCenter,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: title, style: theme.textTheme.titleSmall),
            TextSpan(
              text: ' · $detail',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        _pair(
          _field(flange, 'Diámetro',
              helper: 'De la pestaña, entre agujeros opuestos'),
          _field(toCenter, 'Distancia',
              helper: 'De la pestaña al medio de la maza'),
        ),
      ],
    );
  }

  Widget _pair(Widget first, Widget second) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? helper,
    String? error,
    String? unit = 'mm',
    bool whole = false,
  }) =>
      TextField(
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(decimal: !whole),
        inputFormatters: [
          FilteringTextInputFormatter.allow(
              RegExp(whole ? r'^\d{0,2}' : r'^\d{0,3}[.,]?\d{0,2}')),
        ],
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          errorText: error,
          suffixText: unit,
        ),
      );
}

class _Result extends StatelessWidget {
  const _Result({required this.left, required this.right});

  final double? left;
  final double? right;

  @override
  Widget build(BuildContext context) => VbFormSection(
        title: 'Largo del rayo',
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _side(context, 'Izquierda', left)),
              const SizedBox(width: 12),
              Expanded(child: _side(context, 'Derecha', right)),
            ],
          ),
        ],
      );

  Widget _side(BuildContext context, String side, double? length) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(side, style: theme.textTheme.bodyMedium?.copyWith(color: quiet)),
        const SizedBox(height: 4),
        Text(
          length == null
              ? 'Faltan medidas'
              : '${length.toStringAsFixed(1).replaceAll('.', ',')} mm',
          style: length == null
              ? theme.textTheme.titleMedium?.copyWith(color: quiet)
              : theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
