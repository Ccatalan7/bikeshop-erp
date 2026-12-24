// The delivery and warranty document has one drawing
// (`buildDeliveryWarrantyPdf` in the shared core): the ERP reads it with
// `ensure_job_delivery_document_v1` and the customer's account with
// `list_my_job_delivery_documents_v1`, both the projection of
// `mechanic_job_delivery_documents` (20261104200000…220000). These are the
// words it states.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_public_core/public_store/documents/delivery_warranty_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/store_document_style.dart';
import 'package:vinabike_public_core/public_store/documents/workshop_paper.dart';
import 'package:vinabike_public_core/public_store/models/storefront_logo_source.dart';

Map<String, Object?> _projection({
  Object? storefront = const {
    'schemaVersion': 1,
    'displayName': 'Viñabike',
    'legalName': 'NEWEN SpA',
    'tagline': 'Repuestos, accesorios y taller de bicicletas en Viña del Mar.',
    'supportEmail': 'contacto@example.invalid',
    'supportPhone': '+56 9 0000 0000',
    'storeUrl': 'https://www.vinabike.cl/',
  },
  List<Map<String, Object?>>? bikes,
  List<Map<String, Object?>>? lines,
  List<Map<String, Object?>>? later,
  int serviceDays = 14,
}) =>
    {
      'id': 'doc-1',
      'job_id': 'job-1',
      'job_number': 'PG-26-00412',
      'delivered_at': '2026-11-04T19:30:00+00:00',
      'service_warranty_days': serviceDays,
      'service_warranty_expires_at': '2026-11-18T19:30:00+00:00',
      'service_warranty_days_remaining': 14,
      'parts_warranty_months': 2,
      'parts_warranty_expires_at': '2027-01-04T19:30:00+00:00',
      'parts_warranty_days_remaining': 61,
      'invoice_id': null,
      'storefront': storefront,
      'snapshot': {
        'job_number': 'PG-26-00412',
        'customer': {'name': 'Pía Contreras'},
        'subject_notes': null,
        'later': later,
        'bikes': bikes ??
            [
              {
                'job_bike_id': 'jb-1',
                'brand': 'Trek',
                'model': 'Marlin 7',
                'year': 2022,
                'color': 'Negra',
                'serial_number': 'WTU123',
              },
            ],
        'lines': lines ??
            [
              {
                'kind': 'service',
                'name': 'Mantención completa',
                'quantity': 1,
                'job_bike_id': 'jb-1'
              },
              {
                'kind': 'part',
                'name': 'Pastillas Shimano B01S',
                'quantity': 2,
                'job_bike_id': 'jb-1'
              },
              {
                'kind': 'other',
                'name': 'Limpieza de transmisión',
                'quantity': 1,
                'job_bike_id': null
              },
              {
                'kind': 'part',
                'name': '   ',
                'quantity': 1,
                'job_bike_id': null
              },
            ],
      },
    };

void main() {
  test('a delivery reads with the letterhead, both warranties and the job', () {
    final document = DeliveryWarrantyPdfInput.fromProjection(_projection())!;

    expect(document.storeName, 'Viñabike');
    expect(document.storeOrigin, 'https://www.vinabike.cl');
    expect(document.jobNumber, 'PG-26-00412');
    expect(document.fileName, 'comprobante_entrega_PG-26-00412.pdf');
    expect(document.customerName, 'Pía Contreras');
    expect(document.serviceWarrantyLabel, '14 días');
    expect(document.partsWarrantyLabel, '2 meses');
    expect(document.later, isEmpty);
    expect(document.bikes.single.title, 'Trek Marlin 7 2022');
    expect(document.bikes.single.facts,
        ['Trek Marlin 7 2022 negra', 'Serie WTU123']);
    expect(document.title, 'Tu Trek Marlin 7 2022 está lista');
    // A line without a name is not drawn.
    expect([
      for (final line in document.lines) line.name
    ], [
      'Mantención completa',
      'Pastillas Shimano B01S',
      'Limpieza de transmisión',
    ]);
    expect([for (final line in document.lines) line.quantityLabel],
        [null, '× 2', null]);
    expect(document.hasParts, isTrue);
    expect(document.thanksLine, 'Gracias por confiar en Viñabike.');
  });

  test('it says what it does not cover and that the law still stands', () {
    expect(DeliveryWarrantyPdfInput.notCovered,
        'No cubre golpes, mal uso ni desgaste normal.');
    expect(DeliveryWarrantyPdfInput.legalLine,
        'Sin perjuicio de la garantía legal (Ley 19.496).');
  });

  test('the QR makes the account, or opens the one there is', () {
    final url =
        customerPortalClaimUrl('https://www.vinabike.cl/', 'abc_DEF-123');
    expect(url, 'https://www.vinabike.cl/cuenta/vincular#c=abc_DEF-123');
    expect(
      DeliveryWarrantyPdfInput.fromProjection(_projection(), claimUrl: url)!
          .accountUrl,
      url,
    );
    expect(
      DeliveryWarrantyPdfInput.fromProjection(_projection())!.accountUrl,
      'https://www.vinabike.cl/cuenta',
    );
  });

  test('the title agrees with what was left', () {
    String title(String item, {List<Map<String, Object?>> bikes = const []}) {
      final projection = _projection(bikes: bikes);
      (projection['snapshot']! as Map<String, Object?>)['subject_notes'] = item;
      return DeliveryWarrantyPdfInput.fromProjection(projection)!.title;
    }

    expect(title('Trek 3700'), 'Tu Trek 3700 está lista');
    expect(title('Bicicleta'), 'Tu bicicleta está lista');
    expect(title('Rueda trasera'), 'Tu rueda trasera está lista');
    expect(title('Pastillas de freno'), 'Tus pastillas de freno están listas');
    expect(title('Pedales'), 'Tus pedales están listos');
    expect(title('Desviador trasero'), 'Tu desviador trasero está listo');
    expect(title('Cuadro / Frame'), 'Tu cuadro está listo');
    expect(
      title('Trek 3700', bikes: [
        {'job_bike_id': 'jb-1', 'model': 'Trek 3700'},
        {'job_bike_id': 'jb-2', 'model': 'Oxford Merak'},
      ]),
      'Tus bicicletas están listas',
    );
  });

  test('several bikes list their own work; loose lines go last', () {
    final document = DeliveryWarrantyPdfInput.fromProjection(
      _projection(
        bikes: [
          {'job_bike_id': 'jb-1', 'brand': 'Trek', 'model': 'Marlin 7'},
          {'job_bike_id': 'jb-2', 'brand': 'Oxford', 'model': 'Merak'},
        ],
        lines: [
          {
            'kind': 'service',
            'name': 'Mantención',
            'quantity': 1,
            'job_bike_id': 'jb-1'
          },
          {
            'kind': 'service',
            'name': 'Parche cámara',
            'quantity': 1,
            'job_bike_id': 'jb-2'
          },
          {
            'kind': 'other',
            'name': 'Lavado',
            'quantity': 1,
            'job_bike_id': null
          },
        ],
      ),
    )!;

    expect([for (final group in document.groups) group.bike?.title],
        ['Trek Marlin 7', 'Oxford Merak', null]);
    expect([
      for (final group in document.groups)
        [for (final line in group.lines) line.name]
    ], [
      ['Mantención'],
      ['Parche cámara'],
      ['Lavado'],
    ]);
  });

  test('no number, no delivery or no warranty dates, no document', () {
    expect(DeliveryWarrantyPdfInput.fromProjection(null), isNull);
    expect(
        DeliveryWarrantyPdfInput.fromProjection({'job_number': 'X'}), isNull);
    final noDate = Map<String, Object?>.of(_projection())
      ..remove('delivered_at');
    expect(DeliveryWarrantyPdfInput.fromProjection(noDate), isNull);
  });

  test(
      'without the identity the store is still named, and no web address is '
      'made up', () {
    final document =
        DeliveryWarrantyPdfInput.fromProjection(_projection(storefront: null))!;
    expect(document.storeName, 'Tienda');
    expect(document.storeOrigin, isNull);
    expect(document.accountUrl, isNull);
  });

  test('a job without parts says nothing of a parts warranty', () {
    final withParts = DeliveryWarrantyPdfInput.fromProjection(_projection())!;
    expect(withParts.showsPartsWarranty, isTrue);

    final onlyService = DeliveryWarrantyPdfInput.fromProjection(
      _projection(
        lines: [
          {'kind': 'service', 'name': 'Regulación de frenos', 'quantity': 2},
        ],
      ),
    )!;
    expect(onlyService.showsPartsWarranty, isFalse);
  });

  test('a line says its wheel or side, as on the quote', () {
    // The receipt froze its lines without the wheel until 2026-12-03: an
    // older one reads as before.
    final document = DeliveryWarrantyPdfInput.fromProjection(
      _projection(
        lines: [
          {
            'kind': 'service',
            'name': 'Enrayado + centrado',
            'detail': 'Rueda trasera · 26" · 32H',
            'quantity': 1,
          },
          {
            'kind': 'part',
            'name': 'Disco de freno 160 mm',
            'detail': 'Delantero'
          },
          {'kind': 'service', 'name': 'Regulación de cambios', 'quantity': 1},
        ],
      ),
    )!;
    expect([
      for (final line in document.lines) line.label
    ], [
      'Enrayado + centrado · Rueda trasera · 26" · 32H',
      'Disco de freno 160 mm · Delantero',
      'Regulación de cambios',
    ]);
  });

  test('what was left undone, as the customer already knew it', () {
    final document = DeliveryWarrantyPdfInput.fromProjection(_projection(
      later: [
        {'name': 'Mantención de freno', 'reason': 'Frena poco', 'safety': true},
        {'name': 'Puños', 'detail': 'Marca', 'amount': 6000},
      ],
    ))!;
    expect([
      for (final line in document.later)
        (line.name, line.detail, line.reason, line.safety)
    ], [
      ('Mantención de freno', null, 'Frena poco', true),
      ('Puños', 'Marca', null, false),
    ]);
  });

  test('a note the workshop wrote for itself is not read, even if it came', () {
    final projection = _projection();
    final snapshot = projection['snapshot']! as Map<String, Object?>;
    snapshot
      ..['client_request'] = 'NOTA'
      ..['diagnosis'] = 'NOTA'
      ..['work_performed'] = 'NOTA';
    final document = DeliveryWarrantyPdfInput.fromProjection(projection)!;
    expect(document.subjectNotes, isNull);
    expect([
      for (final line in document.lines) line.label,
      for (final line in document.later) line.name,
      for (final bike in document.bikes) bike.title,
    ], isNot(contains(contains('NOTA'))));
  });

  test('a shop without service warranty draws no bar for it', () {
    final document =
        DeliveryWarrantyPdfInput.fromProjection(_projection(serviceDays: 0))!;
    expect(document.showsServiceWarranty, isFalse);
  });

  test('the letterhead takes the store logo by the site\'s rule', () {
    // The canonical store, without a logo of its own on the site: the
    // bundled one, as the store draws it.
    expect(
      storeDocumentLogoSource(tenantId: VinabikeCanonicalTenant.id),
      'assets/$storefrontBundledLogoAsset',
    );
    // A logo on the site wins.
    expect(
      storeDocumentLogoSource(
        identityLogoUrl: 'https://cdn.example.invalid/logo.png',
        tenantId: VinabikeCanonicalTenant.id,
      ),
      'https://cdn.example.invalid/logo.png',
    );
    // Another store without one: its name in letters.
    expect(storeDocumentLogoSource(tenantId: 'otro'), isNull);
    // Bytes that are not an image never break the document.
    expect(storeDocumentLogoImage(Uint8List.fromList([1, 2, 3])), isNull);
    expect(
      storeDocumentLogoImage(
        File('assets/images/vinabike_logo.webp').readAsBytesSync(),
      ),
      isNotNull,
    );
  });

  // Set DELIVERY_PDF_OUT=<dir> to keep the drawn files for a visual check.
  test('the document is drawn, with and without the QR', () async {
    final fonts = await WorkshopPaperFonts.load((face) async =>
        ByteData.sublistView(File('assets/fonts/$face.ttf').readAsBytesSync()));
    final logo = File('assets/images/vinabike_logo.webp').readAsBytesSync();
    final out = Platform.environment['DELIVERY_PDF_OUT'];
    final cases = {
      'con-qr': DeliveryWarrantyPdfInput.fromProjection(
        _projection(),
        claimUrl: customerPortalClaimUrl(
          'https://vinabike.cl',
          'q1w2e3r4t5y6u7i8o9p0a1s2d3f4g5h6j7k8l9z0x1c',
        ),
      )!,
      'con-cuenta': DeliveryWarrantyPdfInput.fromProjection(
        _projection(
          later: [
            {
              'name': 'Mantención de freno',
              'reason': 'Frena poco',
              'safety': true
            },
            {'name': 'Puños', 'detail': 'Marca'},
          ],
        ),
      )!,
      'sin-garantia': DeliveryWarrantyPdfInput.fromProjection(
        _projection(serviceDays: 0, storefront: null),
      )!,
      'largo': DeliveryWarrantyPdfInput.fromProjection(
        _projection(
          lines: [
            for (var i = 1; i <= 40; i++)
              {
                'kind': i.isOdd ? 'service' : 'part',
                'name': 'Trabajo o repuesto número $i',
                'detail': 'Marca · adelante y atrás',
                'quantity': 1,
              },
          ],
        ),
      )!,
      'varias-bicis': DeliveryWarrantyPdfInput.fromProjection(
        _projection(
          bikes: [
            {'job_bike_id': 'jb-1', 'brand': 'Trek', 'model': 'Marlin 7'},
            {'job_bike_id': 'jb-2', 'brand': 'Oxford', 'model': 'Merak'},
          ],
          lines: [
            {
              'kind': 'service',
              'name': 'Mantención',
              'quantity': 1,
              'job_bike_id': 'jb-1'
            },
            {
              'kind': 'part',
              'name': 'Cadena KMC X11',
              'quantity': 1,
              'job_bike_id': 'jb-1'
            },
            {
              'kind': 'service',
              'name': 'Parche cámara',
              'quantity': 1,
              'job_bike_id': 'jb-2'
            },
          ],
        ),
      )!,
    };
    for (final entry in cases.entries) {
      final bytes = await buildDeliveryWarrantyPdf(
        entry.value,
        fonts: fonts,
        logo: logo,
      );
      if (out != null) {
        File('$out/comprobante-${entry.key}.pdf').writeAsBytesSync(bytes);
      }
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
  });
}
