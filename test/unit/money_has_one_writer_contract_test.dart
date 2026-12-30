import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Un peso se escribe con punto y sin decimales, y lo escribe un solo dueño:
/// `ChileanUtils` o `VbMoneyText.formatClp`. Cada archivo armaba el suyo, y la
/// caja decía «$13,000», los reportes «13.000 $» y el carro «$13000»
/// (R-110, 2026-12-30).
void main() {
  // En dólares: lo que cobra Meta por los avisos.
  const dollars = {'lib/modules/settings/pages/whatsapp_settings_page.dart'};
  const owner = {
    'packages/vinabike_public_core/lib/shared/utils/chilean_utils.dart',
  };
  // Sólo para depurar: nadie lo ve.
  const debug = {
    'lib/modules/pos/models/pos_cart_item.dart',
    'lib/modules/pos/models/pos_transaction.dart',
  };
  final byHand = RegExp(r'\\\$ ?\$\{[^{}]*toStringAsFixed\(0\)');

  Iterable<File> sources() sync* {
    for (final root in ['lib', 'packages', 'services']) {
      for (final file in Directory(root).listSync(recursive: true)) {
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.contains('/test/') &&
            !file.path.contains('/.dart_tool/') &&
            !file.path.contains('/build/')) {
          yield file;
        }
      }
    }
  }

  test('nadie más arma un formato de moneda', () {
    final wrong = [
      for (final file in sources())
        if (!owner.contains(file.path) &&
            !dollars.contains(file.path) &&
            file.readAsStringSync().contains(
                RegExp(r'NumberFormat\.(currency|simpleCurrency|compact)')))
          file.path,
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('ningún monto va sin su punto de miles', () {
    final wrong = [
      for (final file in sources())
        if (!debug.contains(file.path))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (byHand.hasMatch(line)) '${file.path}:${index + 1}',
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
    expect(byHand.hasMatch(r"'\$${price.toStringAsFixed(0)}'"), isTrue);
    expect(byHand.hasMatch(r"'${hours.toStringAsFixed(0)} h'"), isFalse);
  });
}
