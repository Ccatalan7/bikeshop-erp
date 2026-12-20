/// Aporte de una línea de compra. La cita acompaña al borrador y nunca
/// convierte una observación en valor guardado sin una elección explícita.
class ProductSpecProposal {
  const ProductSpecProposal(
      {required this.key,
      required this.value,
      required this.unit,
      required this.citation});

  final String key, unit, citation;
  final Object value;

  Object? forControl(String type, String? fieldUnit, List<String> options) {
    if (citation.trim().isEmpty ||
        (fieldUnit ?? '').trim().toLowerCase() != unit.trim().toLowerCase()) {
      return null;
    }
    if (type == 'number') {
      final n = num.tryParse(value.toString().replaceAll(',', '.'));
      if (n == null ||
          !n.isFinite ||
          (options.isNotEmpty &&
              !options.any((o) => num.tryParse(o.replaceAll(',', '.')) == n))) {
        return null;
      }
      return n;
    }
    if (type == 'single_select' && options.contains(value.toString())) {
      return value.toString();
    }
    if (type == 'boolean' &&
        value is bool &&
        (options.isEmpty || options.contains(value.toString()))) {
      return value;
    }
    return null;
  }
}
