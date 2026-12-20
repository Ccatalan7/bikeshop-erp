import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_codec.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_statement_keys.dart';
import 'package:vinabike_erp/modules/hr/models/payroll_statement_reconciliation.dart';
import 'package:vinabike_erp/modules/hr/services/payroll_bank_statement_parser.dart';
import 'package:vinabike_erp/modules/hr/services/payroll_statement_extraction_service.dart';

const _company = '00000073-0';

// Las máquinas de GitHub no tienen Deno, y el lector del servidor baja su
// librería de npm. Una caída de la red no puede frenar una publicación: allá
// se comprueba la app, y la comparación corre donde haya Deno.
final Object _withoutDeno =
    Process.runSync('which', ['deno']).exitCode == 0 ? false : 'Sin Deno';

void main() {
  final bytes = _statement();
  Future<(PayrollStatementExtractionResult, PayrollBankStatementParseResult)>
      read() async {
    final app = await PayrollStatementExtractionService().extract(
      bytes: bytes,
      filename: 'prueba.pdf',
      keys: bankStatementKeysFor(_company),
    );
    return (
      app,
      const PayrollBankStatementParser().parsePages(
        app.pages.map((page) => page.text).toList(),
        statementYear: 2026,
      )
    );
  }

  test('la app lee una cartola cifrada ficticia', () async {
    final (_, parsed) = await read();
    expect(parsed.rows, hasLength(3));
    expect(parsed.warnings, isEmpty);
    expect(parsed.openingBalanceClp, 100000);
    expect(parsed.closingBalanceClp, 118950);
  });

  test('la función lee los mismos movimientos que la app', () async {
    final (app, parsed) = await read();
    final expected = BankStatementCodec.mapMovements(parsed.rows)
        .map(BankStatementCodec.rowPayload)
        .toList();
    final result = await _edge(bytes);
    expect(result['ok'], isTrue, reason: result['code']?.toString());
    final statement = result['statement'] as Map;
    expect(statement['file_sha256'], app.fileSha256);
    expect(statement['rows'], expected);
    final metadata = statement['source_metadata'] as Map;
    expect(metadata['account_ending'], '6984');
    expect(metadata['opening_balance'], parsed.openingBalanceClp);
    expect(metadata['closing_balance'], parsed.closingBalanceClp);
    expect(await _edge(bytes, company: null), {
      'ok': false,
      'code': 'pdf_key_required',
    });
  }, skip: _withoutDeno);

  test('una diferencia de un peso deja la cartola fuera', () async {
    expect(await _edge(_statement(mismatch: true)), {
      'ok': false,
      'code': 'reader_balance_mismatch',
    });
  }, skip: _withoutDeno);
}

// El PDF viaja por stdin. Nada de archivos temporales, claves en argumentos
// ni material de clientes.
Future<Map<String, dynamic>> _edge(
  Uint8List bytes, {
  String? company = _company,
}) async {
  final process = await Process.start('deno', [
    'run',
    '--no-lock',
    '--node-modules-dir=false',
    'supabase/functions/bank-autopilot/compare_fixture.ts',
  ]);
  final output = process.stdout.transform(utf8.decoder).join();
  final errors = process.stderr.transform(utf8.decoder).join();
  process.stdin.writeln(jsonEncode({
    'bytes': base64Encode(bytes),
    'company': company,
  }));
  await process.stdin.close();
  expect(await process.exitCode, 0, reason: await errors);
  return jsonDecode(await output) as Map<String, dynamic>;
}

Uint8List _statement({bool mismatch = false}) {
  final document = PdfDocument();
  document.pageSettings.margins.all = 0;
  document.security.userPassword = bankStatementKeysFor(_company).first;
  final font = PdfStandardFont(PdfFontFamily.helvetica, 8);
  final page = document.pages.add();
  void line(double y, Map<int, String> cells) {
    for (final cell in cells.entries) {
      page.graphics.drawString(
        cell.value,
        font,
        bounds: Rect.fromLTWH(cell.key * 2.0, y, 110, 14),
      );
    }
  }

  line(16, {10: 'Estado de Cuenta', 185: 'CUENTA', 224: 'XXXXXXXX6984'});
  line(32, {
    10: 'DESDE',
    32: ':',
    40: '01/05/2026',
    80: 'HASTA',
    100: ':',
    110: '31/05/2026',
  });
  line(64, {
    14: 'FECHA',
    45: 'DETALLE',
    64: 'DE',
    72: 'TRANSACCION',
    119: 'SUCURSAL',
    150: 'Nro.',
    160: 'DOCTO',
    176: 'MONTO',
    192: 'CARGOS',
    213: 'MONTO',
    232: 'DEPOSITOS',
    265: 'SALDO',
  });
  line(80, {15: '01/05', 32: 'SALDO', 50: 'INICIAL', 272: '100.000'});
  line(96, {
    15: '04/05',
    32: 'CARGO TARJETA',
    114: 'INTERNET',
    152: '101',
    192: '1.050',
    278: '0',
  });
  line(112, {
    15: '04/05',
    32: 'ABONO TERMINAL',
    114: 'INTERNET',
    152: '102',
    235: '30.000',
    272: '128.950',
  });
  line(128, {
    15: '05/05',
    32: 'PAGO PROVEEDOR',
    114: 'INTERNET',
    152: '103',
    192: '10.000',
    272: '118.950',
  });
  line(144, {
    15: '31/05',
    32: 'SALDO',
    50: 'FINAL',
    272: mismatch ? '118.951' : '118.950',
  });
  try {
    return Uint8List.fromList(document.saveSync());
  } finally {
    document.dispose();
  }
}
