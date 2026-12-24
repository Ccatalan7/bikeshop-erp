// La recepción que el cliente acepta (20261224020000): qué dice, cómo se nombra
// y cuántas hojas ocupa. Un solo dibujo (`buildJobReceptionPdf`) para WhatsApp,
// la cuenta y la app. Datos inventados.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_public_core/public_store/documents/job_quote_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/workshop_paper.dart';

const _steps = [
  {
    'kind': 'free',
    'title': '15 días sin costo',
    'body': 'Desde el aviso de que está lista.',
  },
  {
    'kind': 'storage',
    'title': '\$1.000 por día',
    'body': 'Desde el día 16, con tope de \$30.000.',
  },
  {
    'kind': 'unclaimed',
    'title': '23 dic 2027',
    'body': 'Al año sin retiro se entiende abandonada (art. 42, Ley 19.496). '
        'Con aviso previo.',
  },
];
const _conditions = [
  {
    'title': 'Presupuesto previo',
    'body': 'Ningún trabajo parte sin tu aprobación.',
  },
  {
    'title': 'Garantía',
    'body': 'Trabajo, 45 días. Repuestos nuevos, 6 meses. Sin perjuicio de la '
        'garantía legal.',
  },
];

/// Aceptó con el botón y después firmó.
const _twice = [
  {
    'method': 'whatsapp_button',
    'accepted_at': '2026-12-23T18:44:00+00:00',
    'phone': '56955550101',
    'button_text': 'Acepto las condiciones',
    'code': '1F2A-EFF5',
  },
  {
    'method': 'signature_link',
    'accepted_at': '2026-12-23T18:46:00+00:00',
    'phone': '56955550101',
    'code': '7F3A-91C2',
    'signature': _signature,
  },
];

const _signature = {
  'width': 330,
  'height': 200,
  'strokes': [
    [20, 120, 30, 80, 45, 60, 60, 110, 75, 130, 90, 70, 110, 60, 130, 120],
    [150, 100, 170, 60, 190, 120, 220, 90],
  ],
};

Map<String, Object?> _projection([Map<String, Object?> more = const {}]) => {
      'id': '7ec00000-0000-4000-8000-000000000001',
      'job_number': 'PG-00781',
      'received_at': '2026-12-23T18:40:00+00:00',
      'customer': {'name': 'Camila Rojas', 'phone': '56955550101'},
      'item': 'Trek 3700',
      'city': 'Viña del Mar',
      'bikes': [
        {
          'name': 'Trek 3700',
          'color': 'azul marino',
          'frame_size': 'M',
          'serial_number': 'WTU221C0412',
          'state': ['Rayón en el tubo superior', 'Freno trasero: frena poco.'],
          'stays': ['Luces', 'Caramayola'],
        },
      ],
      'asked': ['Cambio de cámara trasera', 'Regulación de frenos'],
      'terms': {
        'free_days': 15,
        'daily_amount': 1000,
        'cap_amount': 30000,
        'service_warranty_days': 45,
        'parts_warranty_months': 6,
      },
      'steps': _steps,
      'conditions': _conditions,
      'storefront': {
        'displayName': 'Viñabike',
        'storeUrl': 'https://www.vinabike.cl/',
      },
      ...more,
    };

void main() {
  JobReceptionPdfInput read([Map<String, Object?> more = const {}]) =>
      JobReceptionPdfInput.fromProjection(_projection(more))!;

  test('dice la persona, su bici, cómo llegó y qué pidió', () {
    final paper = read();
    expect(paper.title, 'Tu Trek 3700 está en el taller');
    expect(paper.who,
        '23 de diciembre de 2026, 15:40 · Camila Rojas · +56 9 5555 0101');
    final bike = paper.bikes.single;
    expect(bike.facts, ['Azul marino · talla M', 'Serie WTU221C0412']);
    expect(bike.stateText,
        'Rayón en el tubo superior.\nFreno trasero: frena poco.');
    expect(bike.staysText, 'Luces, caramayola.');
    expect(paper.askedText, 'Cambio de cámara trasera y regulación de frenos.');
    expect(paper.terms!.freeLabel, '15 días');
    expect(paper.terms!.storageLabel, '\$1.000 por día, tope \$30.000');
  });

  test('concuerda con lo que se dejó', () {
    String title(String? item, [int bikes = 1]) => read({
          'item': item,
          'bikes': [
            for (var i = 0; i < bikes; i++) {'name': 'Bici $i'}
          ],
        }).title;
    expect(title('bicicleta'), 'Tu bicicleta está en el taller');
    expect(title('Trek 3700', 2), 'Tus bicicletas están en el taller');
    expect(title('Pastillas'), 'Tus pastillas están en el taller');
    expect(title('Cassette'), 'Tu cassette está en el taller');
  });

  test('nombra el botón de su mensaje; aceptada, se llama aceptada', () {
    expect(read().howToAccept,
        'En el taller, con tu firma, o respondiendo el mensaje con que llegó.');
    expect(read({'accept_button': 'Acepto las condiciones'}).howToAccept,
        'Con el botón «Acepto las condiciones», o en el taller con tu firma.');
    expect(
        read({
          'accept_button': 'Acepto las condiciones',
          'sign_button': 'Firmar con el dedo',
        }).howToAccept,
        'Con los botones «Acepto las condiciones» o «Firmar con el dedo», o en '
        'el taller con tu firma.');
    expect(read().fileName, 'Recepción PG-00781.pdf');
    final accepted = read({
      'acceptances': [
        {
          'method': 'whatsapp_button',
          'accepted_at': '2026-12-23T18:44:00+00:00',
          'phone': '56955550101',
          'button_text': 'Acepto las condiciones',
          'code': '7F3A-91C2',
        },
      ],
    });
    expect(accepted.isAccepted, isTrue);
    expect(accepted.signed, isNull);
    expect(accepted.acceptances.single.way.title, 'Aceptado por WhatsApp');
    expect(accepted.fileName, 'Recepción PG-00781, aceptada.pdf');
  });

  test('una firma se guarda y se lee en las medidas en que se hizo', () {
    // En el teléfono del taller, o en la página de su mensaje de WhatsApp.
    for (final (method, way, title) in [
      ('signature', ReceptionAcceptanceWay.signature, 'Firmado en el taller'),
      ('signature_link', ReceptionAcceptanceWay.link, 'Firmado por WhatsApp'),
    ]) {
      final signed = read({
        'acceptances': [
          {
            'method': method,
            'accepted_at': '2026-12-23T18:44:00+00:00',
            'code': '7F3A-91C2',
            'signature': _signature,
          },
        ],
      }).signed!;
      expect(signed.way, way);
      expect(signed.way.title, title);
      expect(signed.signature!.toJson(), _signature);
    }
    expect(
        HandSignature.read({'width': 0, 'height': 10, 'strokes': []}), isNull);
    expect(HandSignature.read('x'), isNull);
  });

  test('quien aceptó con el botón y después firma lleva las dos', () {
    final both = read({'acceptances': _twice});
    expect(both.signed!.code, '7F3A-91C2');
    expect(both.acceptances.first.inOneLine,
        'Aceptado por WhatsApp el 23 dic 2026, 15:44 · Código 1F2A-EFF5');
  });

  test('sin número o sin plazos no hay documento', () {
    expect(JobReceptionPdfInput.fromProjection(null), isNull);
    expect(
        JobReceptionPdfInput.fromProjection(_projection({'job_number': ' '})),
        isNull);
    expect(
        JobReceptionPdfInput.fromProjection(_projection({'steps': const []})),
        isNull);
  });

  test('un presupuesto lleva las condiciones de quien no las aceptó', () {
    JobQuotePdfInput quote(Object? reception) =>
        JobQuotePdfInput.fromProjection({
          'job_number': 'PG-00781',
          'issued_at': '2026-12-23T18:40:00+00:00',
          'item': 'Trek 3700',
          'lines': [
            {'kind': 'service', 'name': 'Cambio de cámara', 'total': 8000},
          ],
          'total': 8000,
          'approve_button': 'Revisar y aprobar',
          if (reception != null) 'reception': reception,
        })!;
    expect(quote(null).steps, isEmpty);
    expect(quote(null).howToApprove, isNot(contains('condiciones')));
    final waiting = quote({'steps': _steps, 'conditions': _conditions});
    expect(waiting.steps, hasLength(3));
    expect(waiting.howToApprove,
        contains('Al aprobar aceptas también las condiciones de arriba.'));
  });

  // RECEPTION_PDF_OUT=<carpeta> deja los archivos para mirarlos.
  test('cabe en una hoja, con lo más largo que se anota', () async {
    final out = Platform.environment['RECEPTION_PDF_OUT'];
    final fonts = await WorkshopPaperFonts.load((face) async =>
        ByteData.sublistView(File('assets/fonts/$face.ttf').readAsBytesSync()));
    final logo = File('assets/images/vinabike_logo.webp').readAsBytesSync();
    final photo =
        File('test/fixtures/bike_camera/mtb-oxford.jpg').readAsBytesSync();
    final cases = <String, (Map<String, Object?>, Uint8List?)>{
      'normal': (const {}, photo),
      'sin-foto': (const {}, null),
      'firmada': (
        const {
          'acceptances': [
            {
              'method': 'signature',
              'accepted_at': '2026-12-23T18:44:00+00:00',
              'code': '7F3A-91C2',
              'signature': _signature,
            },
          ],
        },
        photo
      ),
      'larga': (
        {
          'item': 'CorreosChile Doble Parrilla con Motor en Maza Trasera',
          'asked': [for (var i = 1; i <= 8; i++) 'Cambio de cámara $i'],
          'bikes': [
            {
              'name': 'CorreosChile Doble Parrilla con Motor en Maza Trasera',
              'color': 'Naranjo con blanco y negro',
              'state': [for (var i = 1; i <= 8; i++) 'Rayón número $i'],
              'stays': [for (var i = 1; i <= 8; i++) 'Accesorio $i'],
            },
          ],
        },
        photo
      ),
      'larga-con-las-dos': (
        {
          'acceptances': _twice,
          'item': 'CorreosChile Doble Parrilla con Motor en Maza Trasera',
          'asked': [for (var i = 1; i <= 8; i++) 'Cambio de cámara $i'],
          'bikes': [
            {
              'name': 'CorreosChile Doble Parrilla con Motor en Maza Trasera',
              'color': 'Naranjo con blanco y negro',
              'state': [for (var i = 1; i <= 8; i++) 'Rayón número $i'],
              'stays': [for (var i = 1; i <= 8; i++) 'Accesorio $i'],
            },
          ],
        },
        photo
      ),
      'sin-datos': (
        {'item': null, 'bikes': null, 'asked': null, 'customer': null},
        null
      ),
    };
    for (final MapEntry(:key, value: (more, bike)) in cases.entries) {
      final bytes = await buildJobReceptionPdf(read(more),
          fonts: fonts, logo: logo, bike: bike);
      if (out != null) {
        File('$out/recepcion-$key.pdf').writeAsBytesSync(bytes);
      }
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-', reason: key);
      expect(_sheets(bytes), key == 'larga' ? lessThanOrEqualTo(2) : 1,
          reason: key);
    }
  });
}

int _sheets(Uint8List bytes) =>
    RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length;
