// The workshop quote the customer gets with the WhatsApp notice «Presupuesto
// listo» (20261107130000): one drawing in the shared core
// (`buildJobQuotePdf`), read by the HTML store with the notice's one-time
// code. These are the words it states.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_public_core/public_store/documents/job_quote_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/workshop_paper.dart';

Map<String, Object?> _projection({
  num discount = 0,
  List<Map<String, Object?>>? lines,
  List<Map<String, Object?>>? later,
  String? item = 'Trek Marlin 7',
}) =>
    {
      'job_id': 'job-1',
      'job_number': 'PG-00671',
      'valid_until': '2026-11-21T22:00:00+00:00',
      'issued_at': '2026-11-07T14:00:00+00:00',
      'customer': {'name': 'Camila Torres'},
      'item': item,
      'lines': lines ??
          [
            {
              'kind': 'service',
              'name': 'Cambio de cassette 11-46',
              'reason': 'Muy gastado',
              'quantity': 1,
              'unit_price': 39990,
              'total': 39990,
            },
            {
              'kind': 'part',
              'name': 'Cadena de 10 velocidades',
              'detail': 'Marca',
              'quantity': 1,
              'unit_price': 20000,
              'total': 20000,
            },
          ],
      'later': later,
      'subtotal': 59990,
      'discount': discount,
      'total': 59990 - discount,
      'storefront': {
        'schemaVersion': 1,
        'displayName': 'Viñabike',
        'legalName': 'NEWEN SpA',
        'tagline':
            'Repuestos, accesorios y taller de bicicletas en Viña del Mar.',
        'supportEmail': 'contacto@example.invalid',
        'supportPhone': '+56 9 0000 0000',
        'storeUrl': 'https://www.vinabike.cl/',
      },
    };

void main() {
  test('a quote reads with the letterhead, the job and its lines', () {
    final quote = JobQuotePdfInput.fromProjection(_projection())!;
    expect(quote.storeName, 'Viñabike');
    expect(quote.storeOrigin, 'https://www.vinabike.cl');
    expect(quote.jobNumber, 'PG-00671');
    expect(quote.fileName, 'Presupuesto PG-00671.pdf');
    expect(quote.customerName, 'Camila Torres');
    expect(quote.itemLabel, 'Trek Marlin 7');
    expect([
      for (final line in quote.lines)
        '${line.kind} ${line.name} (${line.secondLine}) ${line.reason}'
    ], [
      'service Cambio de cassette 11-46 (null) Muy gastado',
      'part Cadena de 10 velocidades (Marca) null',
    ]);
    expect(quote.later, isEmpty);
    expect(quote.total, 59990);
    expect(quote.forWhom, 'Trek Marlin 7 · Camila Torres');
    expect(quote.dates,
        '7 de noviembre de 2026 · Válido hasta el 21 de noviembre');
    // Without the button of its message, it names none.
    expect(quote.approveButton, isNull);
    expect(quote.howToApprove, startsWith('Desde el mensaje con que llegó. '));
  });

  test('the PDF names the button of the message it travels with', () {
    // A PDF that said «Aprobar presupuesto» under a message whose button is
    // «Revisar y aprobar» sent the customer looking for a button that is not
    // there (2026-12-03).
    for (final button in ['Revisar y aprobar', 'Aprobar presupuesto']) {
      final quote = JobQuotePdfInput.fromProjection({
        ..._projection(),
        'approve_button': button,
      })!;
      expect(quote.approveButton, button);
      expect(
        quote.howToApprove,
        'Con el botón «$button». Si algo cambia al trabajar, te consultamos '
        'antes. No es boleta ni factura.',
      );
    }
  });

  test('two wheel builds are two lines the customer can tell apart', () {
    // A customer asked whether the same service was charged twice: it was one
    // wheel build per wheel and the PDF did not say the wheel (2026-12-03).
    Map<String, Object?> build(String? detail) => {
          'kind': 'service',
          'name': 'Enrayado + centrado',
          if (detail != null) 'detail': detail,
          'quantity': 1,
          'unit_price': 22000,
          'total': 22000,
        };
    final quote = JobQuotePdfInput.fromProjection(_projection(lines: [
      build('Rueda delantera · 26" · 32H'),
      build('Rueda trasera · 26" · 32H'),
      build(null),
      build('  '),
    ]))!;
    expect([
      for (final line in quote.lines) line.detail
    ], [
      'Rueda delantera · 26" · 32H',
      'Rueda trasera · 26" · 32H',
      null,
      null,
    ]);
  });

  test('a bike without a name says nothing more than the job number', () {
    expect(
        JobQuotePdfInput.fromProjection(_projection(item: 'bicicleta'))!
            .itemLabel,
        isNull);
    expect(
        JobQuotePdfInput.fromProjection(_projection(item: 'horquilla'))!
            .itemLabel,
        'Horquilla');
  });

  test('no number or no lines, no quote', () {
    expect(JobQuotePdfInput.fromProjection(null), isNull);
    expect(
        JobQuotePdfInput.fromProjection(_projection(lines: const [])), isNull);
    expect(
      JobQuotePdfInput.fromProjection({..._projection(), 'job_number': ' '}),
      isNull,
    );
  });

  test('several of the same say how much each one is; nothing is a price', () {
    final quote = JobQuotePdfInput.fromProjection(_projection(lines: [
      {
        'kind': 'other',
        'name': 'Rayos',
        'detail': 'Rueda trasera',
        'each_one': r'5 × $500',
        'total': 2500,
      },
      {'kind': 'service', 'name': 'Revisión', 'total': 0},
    ]))!;
    expect(quote.lines.first.secondLine, r'5 × $500 · Rueda trasera');
    expect(quote.lines.last.totalLabel, 'Sin costo');
  });

  test('what was left for later goes apart, with what it costs', () {
    final quote = JobQuotePdfInput.fromProjection(_projection(later: [
      {
        'name': 'Patines de freno V-brake',
        'detail': 'Marca · atrás',
        'reason': 'Gastados',
        'safety': true,
        'amount': 6000,
      },
      {'name': '  '},
      {'name': 'Puños'},
    ]))!;
    expect([
      for (final line in quote.later)
        (line.name, line.detail, line.reason, line.safety, line.amount)
    ], [
      ('Patines de freno V-brake', 'Marca · atrás', 'Gastados', true, 6000.0),
      ('Puños', null, null, false, 0.0),
    ]);
    // It never adds to what the customer is approving.
    expect(quote.total, 59990);
  });

  test('work and parts go apart, also what someone typed by hand', () {
    final quote = JobQuotePdfInput.fromProjection(_projection(lines: [
      for (final (kind, name) in [
        ('service', 'Mantención de freno'),
        ('part', 'Cadena de 6 a 8 velocidades'),
        ('other', 'INSTALACIÓN DE NEUMÁTICOS'),
        ('other', 'Cambio de piola'),
        ('other', 'Cambio trasero de segunda mano'),
        ('other', 'Neumático de segunda mano'),
        ('other', 'Enrayado con maza nueva'),
      ])
        {'kind': kind, 'name': name, 'total': 1000},
    ]))!;
    expect([
      for (final line in quote.lines)
        if (line.isWork) line.name
    ], [
      'Mantención de freno',
      'INSTALACIÓN DE NEUMÁTICOS',
      'Cambio de piola',
      'Enrayado con maza nueva',
    ]);
  });

  // Set QUOTE_PDF_OUT=<dir> to keep the drawn files for a visual check.
  test('a quote takes the sheets its list needs', () async {
    final out = Platform.environment['QUOTE_PDF_OUT'];
    final fonts = await WorkshopPaperFonts.load((face) async =>
        ByteData.sublistView(File('assets/fonts/$face.ttf').readAsBytesSync()));
    final logo = File('assets/images/vinabike_logo.webp').readAsBytesSync();
    for (final (lines, later, sheets) in [
      (1, 0, 1),
      (6, 2, 1),
      (6, 4, 1),
      (12, 0, 2),
      (20, 3, 2),
      (60, 0, 5),
    ]) {
      final bytes = await buildJobQuotePdf(
        JobQuotePdfInput.fromProjection({
          ..._projection(
            discount: lines == 12 ? 5000 : 0,
            lines: [
              for (var i = 1; i <= lines; i++)
                {
                  'kind': i.isOdd ? 'service' : 'part',
                  'name': 'Trabajo o repuesto número $i',
                  'detail': 'Marca · adelante y atrás',
                  'reason': i % 3 == 0 ? 'Frena poco' : null,
                  'safety': i % 3 == 0,
                  'total': 10000 * i,
                },
            ],
            later: [
              for (var i = 1; i <= later; i++)
                {'name': 'Puede esperar $i', 'reason': 'Suena', 'amount': 1000},
            ],
          ),
          'approve_button': 'Revisar y aprobar',
          'city': 'Viña del Mar',
        })!,
        fonts: fonts,
        logo: logo,
      );
      if (out != null) {
        File('$out/presupuesto-$lines-$later.pdf').writeAsBytesSync(bytes);
      }
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(_sheets(bytes), sheets, reason: '$lines líneas y $later');
    }
  });
}

/// How many pages the file says it has.
int _sheets(Uint8List bytes) =>
    RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length;
