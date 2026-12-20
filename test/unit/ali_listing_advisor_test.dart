import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_forecast.dart';
import 'package:vinabike_erp/modules/purchases/models/stock_need.dart';
import 'package:vinabike_erp/shared/services/ali_listing_advisor.dart';
import 'package:vinabike_erp/shared/services/gemini_proxy_service.dart';

const rotor = 'rotor_diameter_mm_value';
const disc = {
  'key': rotor,
  'label': 'Diámetro',
  'value': '160',
  'unit': 'mm',
  'decisive': true
};
const mount = {
  'key': 'rotor_mount_type',
  'label': 'Montaje',
  'value': '6 pernos',
  'decisive': true
};
const pads = {
  'key': 'pad_shape_code',
  'label': 'Forma',
  'value': 'A01S (Shimano)',
  'decisive': true
};
final need = StockNeed.fromMap({
  'key': 'privado',
  'label': 'Nombre del taller',
  'family': 'Frenos',
  'note': 'Interno',
  'have': 4321
})!;
final photo = Uint8List.fromList([255, 216, 255, ...List.filled(16, 0)]);

Future<AliListingAdvice> examine({
  String title = 'Brake rotor 160mm 180mm 203mm',
  String variant = '',
  Map<String, String> properties = const {},
  List<Uint8List> photos = const [],
  List<Map> fields = const [disc],
  String? needKey = 'privado',
  AliListingReader? reader,
  Map<String, dynamic> result = const {},
}) =>
    AliListingAdvisor(reader: reader ?? (_, __, ___) async => result).read(
      title: title,
      variant: variant,
      properties: properties,
      photos: photos,
      needs: [need],
      needKey: needKey,
      detail: (key) async => StockForecast.fromMap({
        'key': key,
        'fit': {'facts': fields}
      }),
    );

void main() {
  test('alternativas y veredicto del modelo no prueban una medida', () async {
    final answer = await examine(result: {
      'verdict': 'match',
      'facts': [
        {'key': rotor, 'value': 160, 'source': 'title', 'quote': '160mm'}
      ]
    });
    expect(answer.label, 'Falta saber');
    expect(answer.reason, 'Diámetro');
    expect(answer.facts, isEmpty);
  });
  test('la variante decide, evidencia por dato y paquete, costo con envío',
      () async {
    final a = await examine(
        variant: '160-B065 1pc',
        fields: [disc, mount],
        properties: {'Mount': '6 bolts'});
    expect(a.label, 'Calza');
    expect(a.facts.first['source'], 'variant');
    expect(a.facts.last['source'], 'property:1');
    expect(a.unitsPerPack, 1);
    final b = await examine(variant: '180-B089 2pc');
    expect(b.label, 'No calza');
    expect(b.reason, contains('180 mm'));
    expect(b.toJson()['pack_evidence'], {'source': 'variant', 'quote': '2pc'});
    expect(
        AliListingAdvisor.unitPrice(
            price: 100,
            shipping: 20,
            packages: 2,
            unitsPerPack: b.unitsPerPack),
        55);
    expect(
        AliListingAdvisor.unitPrice(
            price: 100, shipping: null, unitsPerPack: 1),
        isNull);
    expect(
        AliListingAdvisor.unitPrice(
            price: 100, shipping: 0, unitsPerPack: null),
        isNull);
  });
  test(
      'no inventa montaje, detecta otro estándar y prevalece una contradicción',
      () async {
    expect((await examine(variant: '160mm', fields: [disc, mount])).reason,
        'Montaje');
    expect((await examine(variant: 'Center lock', fields: [disc, mount])).label,
        'No calza');
    expect(
        (await examine(variant: '160 mm', fields: [
          {...disc, 'decisive': false}
        ]))
            .label,
        'Falta saber');
    expect((await examine(variant: '160 mm', fields: [])).label, 'Falta saber');
  });
  test('un número no demuestra la forma, importan marca, serie y sufijo',
      () async {
    for (final (name, code, verdict) in [
      ('DUST', 'DS-02S', 'match'),
      ('ZTTO', 'MS-01D', 'match'),
      ('DUST', 'DS-01S', 'conflict'),
      ('Shimano', 'B01S', 'conflict'),
      ('ZTTO', 'MS-02D', 'conflict'),
      ('ZTTO', 'MJ-944', 'unknown'),
      ('', 'DS-02S', 'unknown'),
      ('ZTTO', 'DS-02S', 'unknown'),
      ('Pad for Shimano', 'A01S', 'unknown')
    ]) {
      final a = await examine(title: name, variant: code, fields: [pads]);
      expect(a.verdict, verdict, reason: '$name $code');
      if (verdict != 'unknown') {
        expect(a.facts.single['brand_evidence'],
            {'source': 'title', 'quote': name});
      }
    }
  });
  test(
      'hasta tres fotos con transcripción y cita, sin valores objetivo en el modelo',
      () async {
    late Map<String, Object?> sent;
    late int count;
    final a = await examine(
        title: 'Metal pads',
        photos: List.filled(4, photo),
        fields: [
          {...pads, 'value': 'SRAM Guide'}
        ],
        reader: (task, input, pics) async {
          sent = input;
          count = pics.length;
          return {
            'photos': {
              'photo:1': 'ZTTO MJ-02F 23,5 × 28,7 mm',
              'photo:4': 'DUST DS-02S'
            },
            'facts': [
              {
                'key': 'dimensions',
                'value': '23,5 × 28,7 mm',
                'source': 'photo:1',
                'quote': '23,5 × 28,7 mm'
              },
              {
                'key': 'caliper',
                'value': 'ZOOM',
                'source': 'photo:1',
                'quote': 'ZOOM'
              },
              {
                'key': 'brand',
                'value': 'DUST',
                'source': 'photo:4',
                'quote': 'DUST'
              },
            ]
          };
        });
    expect(count, 3);
    expect(sent.toString(), isNot(contains('Guide')));
    expect(a.verdict, 'match');
    expect(a.facts, hasLength(2));
    expect(a.facts.first['source'], 'photo:1');
    expect(a.facts.first['quote'], 'MJ-02F');
    expect(a.facts.last['value'], '23,5 × 28,7 mm');
    expect(
        (await examine(title: 'ZTTO', variant: 'MS-02D', fields: [
          {...pads, 'value': 'SRAM Guide'}
        ]))
            .verdict,
        'conflict');
    expect(
        (await examine(title: 'ZTTO', fields: [
          pads
        ], result: {
          'photos': {'photo:1': 'MS-01D'}
        }))
            .verdict,
        'unknown');
  });
  test('medidas en propiedad con cita exacta, fuera de la cita no se toman',
      () async {
    for (final (raw, verdict) in [('48', 'match'), ('50', 'unknown')]) {
      final a = await examine(title: 'Presta', fields: [
        {
          'key': 'valve_length_mm',
          'value': 48,
          'label': 'Largo',
          'unit': 'mm',
          'decisive': true
        }
      ], properties: {
        'Length': '48 mm'
      }, result: {
        'facts': [
          {
            'key': 'valve_length_mm',
            'value': raw,
            'source': 'property:1',
            'quote': '48 mm'
          }
        ]
      });
      expect(a.verdict, verdict);
    }
  });
  test(
      'propone una de las necesidades sólo si la cita existe, respeta la elección directa',
      () async {
    for (final (key, quote, expected, count) in [
      (null, 'Brake', 'privado', 2),
      (null, 'No está', null, 2),
      ('privado', 'No está', 'privado', 1)
    ]) {
      final calls = <Map<String, Object?>>[];
      final a = await examine(
          needKey: key,
          reader: (task, input, pics) async {
            calls.add(input);
            return {'index': 0, 'source': 'title', 'quote': quote};
          });
      expect(calls, hasLength(count));
      expect(calls.toString(), isNot(contains('Interno')));
      expect(calls.toString(), isNot(contains('4321')));
      expect(a.needKey, expected);
      expect(
          a.needEvidence, count == 2 && expected != null ? isNotNull : isNull);
    }
  });
  test(
      'sin conexión conserva la lectura literal, con envío desconocido sin precio unitario',
      () async {
    final a = await examine(
        variant: '160 mm', reader: (_, __, ___) => throw StateError('Sin red'));
    expect(a.verdict, 'match');
    expect(a.unitsPerPack, isNull);
  });
  test(
      'búsqueda con datos decisivos, nunca nombre interno ni medidas inventadas',
      () async {
    final fit = StockFit.fromMap(const {
      'facts': [
        pads,
        {
          'key': 'rotor_mount_type',
          'label': 'Montaje',
          'value': '6 pernos',
          'decisive': false
        }
      ]
    });
    for (final query in [
      'A01S brake pads',
      '180mm pads',
      'B01S brake pads',
      'brake pads',
      'https://example.invalid'
    ]) {
      late Map<String, Object?> sent;
      final advisor = AliListingAdvisor(reader: (_, input, __) async {
        sent = input;
        return {'query': query};
      });
      final text = await advisor.search(need: need, fit: fit);
      expect(text, query.startsWith('A01S') ? query : 'Frenos A01S');
      expect(sent.toString(), isNot(contains(need.label)));
      expect(sent.toString(), isNot(contains('pernos')));
    }
  });
  test(
      'una unidad común al final de la lista no selecciona automáticamente el último diámetro',
      () async {
    const title = '180/203/160mm · 6 bolts';
    expect((await examine(title: title)).verdict, 'unknown');
    expect((await examine(title: title, variant: '180-B 1pc')).verdict,
        'conflict');
    expect(
        (await examine(title: title, variant: '160-A 1pc')).verdict, 'match');
  });
  test('no aparece una marca por citar el código de una pieza compatible',
      () async {
    final missing = await examine(
        title: 'Pads for Shimano', variant: 'DS-02S', fields: [pads]);
    expect(missing.reason, 'Marca');
    final other = await examine(
        title: 'Shimano',
        properties: {'Brand': 'Otra'},
        variant: 'A01S',
        fields: [pads]);
    expect(other.label, 'Falta saber');
    final a = await examine(
        title: 'ZTTO disc brake pads',
        variant: 'MS-02D',
        fields: [
          {...pads, 'value': 'SRAM Level y DB (2 pistones)'},
          {
            'key': 'braking_surface',
            'label': 'Pista',
            'value': 'Disco',
            'decisive': true
          }
        ]);
    expect(a.verdict, 'match');
    expect(
        (await examine(title: 'ZTTO', variant: 'MJ-02F', fields: [
          {...pads, 'value': 'SRAM Level y DB'}
        ]))
            .verdict,
        'conflict');
  });
  test('dos fotos que no coinciden dejan el dato pendiente', () async {
    final a = await examine(title: 'ZTTO', photos: [
      photo,
      photo
    ], fields: [
      pads
    ], result: {
      'photos': {'photo:1': 'MS-01D', 'photo:2': 'MS-02D'}
    });
    expect(a.verdict, 'unknown');
  });
  test('una consulta en inglés conserva las medidas y la válvula', () async {
    final fit = StockFit.fromMap(const {
      'facts': [
        {
          'key': 'size',
          'label': 'Medida',
          'value': '700x25c',
          'decisive': true
        },
        {
          'key': 'valve_type',
          'label': 'Válvula',
          'value': 'Presta',
          'decisive': true
        },
        {
          'key': 'valve_length_mm',
          'label': 'Largo',
          'value': 48,
          'unit': 'mm',
          'decisive': true
        },
      ]
    });
    const target = '700x25c inner tube presta 48mm';
    final search =
        AliListingAdvisor(reader: (_, __, ___) async => {'query': target});
    expect(await search.search(need: need, fit: fit), target);
  });

  test('la propuesta reutiliza la transcripción de las mismas fotos', () async {
    final batches = <int>[];
    final a = await examine(
        title: 'Pads',
        needKey: null,
        photos: [photo],
        fields: [pads],
        reader: (_, input, images) async {
          batches.add(images.length);
          if (input.containsKey('needs')) {
            return {
              'index': 0,
              'source': 'photo:1',
              'quote': 'DS-02S',
              'photos': {'photo:1': 'DUST DS-02S'}
            };
          }
          return {
            'photos': {'photo:1': 'ZTTO MS-02D'}
          };
        });
    expect(batches, [1, 0]);
    expect(a.needEvidence, {'source': 'photo:1', 'quote': 'DS-02S'});
    expect(a.label, 'Calza');
  });

  test('la medida por defecto del aviso no elige la variante', () async {
    expect(
        (await examine(properties: {'Diameter': '160mm'})).verdict, 'unknown');
    expect(
        (await examine(variant: '180-B 1pc', properties: {'Diameter': '160mm'}))
            .verdict,
        'conflict');
    expect(
        (await examine(title: 'Rotor', properties: {'Diameter': '160mm'}))
            .verdict,
        'match');
  });
  test('la coma decimal no separa dos alternativas', () async {
    final a = await examine(title: 'Rotor', properties: {
      'Thickness': '1,8 mm'
    }, fields: [
      {
        'key': 'thickness',
        'label': 'Espesor',
        'value': '1,8',
        'unit': 'mm',
        'decisive': true
      }
    ], result: {
      'facts': [
        {
          'key': 'thickness',
          'source': 'property:1',
          'quote': '1,8 mm',
          'value': 1.8
        }
      ]
    });
    expect(a.label, 'Calza');
    expect(a.facts.single['quote'], '1,8 mm');
  });

  test(
      'el proxy recibe las fotos de la variante, jamás datos del pedido ni herramientas',
      () async {
    final proxy = _Capture();
    final a = await examine(
        title: 'Pastillas',
        photos: [photo, photo],
        fields: [pads],
        reader: proxyAliListingReader(service: proxy));
    expect(a.verdict, 'match');
    final images =
        proxy.parts.where((part) => part.containsKey('inlineData')).toList();
    expect(images, hasLength(2));
    expect(images.first['inlineData'],
        {'mimeType': 'image/jpeg', 'data': base64Encode(photo)});
    expect(proxy.parts[1]['text'], 'photo:1');
    expect(proxy.parts.toString(), isNot(contains('Interno')));
    expect(proxy.parts.toString(), isNot(contains('4321')));
    expect(proxy.tools, isEmpty);
  });
}

class _Capture extends Fake implements GeminiProxyService {
  late List parts;
  late List tools;
  @override
  Future<GeminiProxyGenerateResult> generateContent(
      {required String model,
      required List<Map<String, dynamic>> contents,
      Map<String, dynamic>? systemInstruction,
      List<Map<String, dynamic>> tools = const [],
      Map<String, dynamic>? generationConfig}) async {
    this.tools = tools;
    parts = contents.single['parts'] as List;
    return const GeminiProxyGenerateResult(
        text: '{"photos":{"photo:2":"DUST DS-02S"}}', functionCalls: []);
  }
}
