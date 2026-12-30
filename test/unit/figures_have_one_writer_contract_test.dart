import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/figures.dart';

void main() {
  test('una cifra va con coma, puntos en los miles y sin ceros de más', () {
    expect(figure(34.0), '34');
    expect(figure(2.5), '2,5');
    expect(figure(2.449), '2,4');
    expect(figure(1250.75, decimals: 2), '1.250,75');
    expect(figure(0.3, decimals: 0), '0');
    expect(figure(-0.04), '0');
    expect(figure(-3.25, decimals: 2), '-3,25');
  });

  test('un archivo dice lo que pesa', () {
    expect(fileSize(640), '640 B');
    expect(fileSize(840 * 1024), '840 KB');
    expect(fileSize(3565158), '3,4 MB');
    expect(fileSize(1288490189), '1,2 GB');
  });

  test('ninguna pantalla escribe sus decimales con punto', () {
    // Una cifra con su unidad pasa por `figure` o `fileSize`. Las medidas de
    // una pieza (mm) y los controles del editor (px) van aparte.
    final loose = RegExp(
      r'''toStringAsFixed\([12]\)\}\s*(?:%|h\b|hrs|MB|KB|GB|un\b|extras|al mes)''',
    );
    final offenders = <String>[
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (loose.hasMatch(line) && !line.contains('debugPrint'))
              '${file.path}:${index + 1} ${line.trim()}',
    ];
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
