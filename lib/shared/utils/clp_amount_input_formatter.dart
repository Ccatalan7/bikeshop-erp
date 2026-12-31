import 'package:flutter/services.dart';

/// Groups digits with Chilean thousands separators while the operator types.
class ClpAmountInputFormatter extends TextInputFormatter {
  const ClpAmountInputFormatter({this.sign = false});

  /// `$8.000`, where nothing beside the field says it is money.
  final bool sign;

  /// The same text for an amount that is already known.
  String format(num amount) => formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(text: amount.round().toString()),
      ).text;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(text: '');
    }
    final buffer = StringBuffer(sign ? r'$' : '');
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) buffer.write('.');
      buffer.write(digits[index]);
    }
    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
