import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// R-85 (2026-12-13): toda lectura de las sondas de portal del proveedor
/// filtra el taller, además de la política de la base. La prueba lee el
/// archivo para que una consulta nueva no lo olvide.
void main() {
  test('cada lectura de las sondas del proveedor filtra el taller', () {
    final source = File(
      'lib/shared/services/supplier_availability_service.dart',
    ).readAsStringSync();
    final reads = RegExp(r"\.from\('supplier_portal_probes'\)([\s\S]*?);")
        .allMatches(source)
        .toList();
    expect(reads, hasLength(4));
    for (final read in reads) {
      expect(
        read.group(1),
        contains(".eq('tenant_id', _tenantId)"),
        reason: read.group(0),
      );
    }
  });

  test('sin taller conocido no se lee ninguna sonda', () {
    final source = File(
      'lib/shared/services/supplier_availability_service.dart',
    ).readAsStringSync();
    expect(
      RegExp(r'if \(_tenantId\.isEmpty\) return null;').allMatches(source),
      hasLength(4),
    );
  });
}
