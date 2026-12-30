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
  List<Map> differs = const [],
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
        'fit': {'facts': fields, 'differs': differs}
      }),
    );

Future<AliListingAdvice> checkGroup({
  required String title,
  String variant = '',
  String? target,
  String? actual,
  String? missing,
  String? label,
  String? fallback,
  bool multiple = false,
  Map<String, dynamic> choice = const {},
  List<Map> fields = const [],
  List<Map> differs = const [],
}) =>
    AliListingAdvisor(
        reader: (_, input, __) async =>
            input.containsKey('needs') ? choice : {}).read(
      title: title,
      variant: variant,
      properties: const {},
      photos: const [],
      needs: [
        for (final k in {
          'luz:delantera',
          'luz:trasera',
          'disco:160',
          if (target != null) target,
          if (fallback != null) fallback
        })
          StockNeed.fromMap({'key': k, 'label': k, 'family': 'Prueba'})!,
      ],
      needKey: target,
      fallbackNeedKey: fallback,
      group: multiple
          ? {'ambiguous': true}
          : actual == null
              ? null
              : {
                  'key': actual,
                  'label': label ?? actual,
                  if (missing != null) 'missing': missing,
                  'source': variant.isEmpty ? 'title' : 'variant',
                  'quote': variant.isEmpty ? title : variant
                },
      detail: (key) async => StockForecast.fromMap({
        'key': key,
        'fit': {'facts': fields, 'differs': differs}
      }),
    );

void main() {
  test('no hereda la válvula de la otra medida del título', () async {
    final a = await checkGroup(
        title: 'Cámara 26x2.10 Presta',
        variant: '29x2.10',
        target: 'camara:29:auto',
        actual: 'camara:29',
        missing: 'Válvula',
        fields: [
          {
            'key': 'valve_standard',
            'label': 'Válvula',
            'value': 'Auto',
            'decisive': true
          }
        ]);
    expect(a.label, 'Falta saber');
    expect(a.reason, 'Válvula');
    expect(a.facts, isEmpty);
  });
  test('la búsqueda conserva el aro aunque no venga en los campos', () async {
    final n = StockNeed.fromMap({
      'key': 'camara:700:ruta:francesa',
      'label': 'dato privado',
      'family': 'Cámaras'
    })!;
    final a = AliListingAdvisor(reader: (_, input, __) async {
      expect(input.toString(), isNot(contains('privado')));
      expect(input.toString(), contains('700'));
      return {'query': 'inner tube'};
    });
    final query = await a.search(need: n, fit: StockFit.fromMap(const {}));
    expect(query, contains('700'));
    expect(query, isNot(contains('privado')));
  });
  test('una diferencia explícita en el grupo contradice una ficha sólo parcial',
      () async {
    final a = await checkGroup(
        title: 'Cadena 10 v',
        target: 'cadena:11',
        actual: 'cadena:10',
        label: 'Cadena de 10 v');
    expect(a.label, 'No calza');
    expect(a.reason, 'Cadena de 10 v');
  });
  test(
      'las opciones se eligen y las medidas nuevas se confirman sin cambiar el veredicto',
      () async {
    const key = 'valve_length_mm';
    const choices = [
      {
        'key': key,
        'label': 'Largo de la válvula',
        'unit': 'mm',
        'readings': [
          {'value': '60', 'matches': 3},
          {'value': '48', 'matches': 2}
        ]
      },
    ];
    for (final (size, source, expected) in [
      ('48', 'variant', null),
      ('80', 'variant', '80 mm'),
      ('80', 'title', null)
    ]) {
      final a = await examine(
          title: 'Válvula de 80 mm',
          variant: source == 'title' ? 'Presta' : 'Presta $size mm',
          fields: const [
            {
              'key': 'valve_type',
              'label': 'Válvula',
              'value': 'Presta',
              'decisive': true
            }
          ],
          differs: choices,
          reader: (_, input, __) async {
            expect(input.toString(), contains(key));
            expect(input.toString(), isNot(contains('matches')));
            return {
              'facts': [
                {
                  'source': source,
                  'key': key,
                  'value': size,
                  'quote': '$size mm'
                }
              ]
            };
          });
      expect(a.label, 'Calza');
      expect(a.choices.single.description,
          'Largo de la válvula: 60 mm (3), 48 mm (2)');
      expect(a.choices.single.confirm, expected);
    }
    final explicit = await examine(
        variant: '700x35-43 FV 80 mm', fields: [], differs: choices);
    expect(explicit.choices.single.confirm, '80 mm');
    final undecided =
        await examine(title: 'Sin ficha', fields: [], differs: choices);
    expect(undecided.label, 'Falta saber');
    expect(undecided.choices.single.confirm, isNull);
  });

  test('las unidades del paquete no se leen del menú de alternativas',
      () async {
    for (final (title, variant, units) in [
      ('6 pares de pastillas cerámicas', 'MS-01B', 6),
      ('Pastillas', 'Resin 4Pairs', 4),
      ('Rotor 140MM 180MM 203MM', 'R7-180-180MM', 2),
      ('Rotor 140MM 180MM 203MM', 'R7-180MM', null),
      ('Adaptadores 3/8/40 Uds', 'cable B-8pcs', 8),
      ('Adaptadores 3/8/40 Uds', 'verde', null),
      ('Adaptadores 3/8/40 pcs', 'verde', null),
      ('Adaptadores 3 uds', 'verde', 3),
      ('Adaptadores 3 uds', '8-20 piezas', null)
    ]) {
      final a = await examine(title: title, variant: variant);
      expect(a.unitsPerPack, units, reason: variant);
      if (units != null) expect(a.packEvidence, isNotNull);
    }
    // Una pastilla se vende por par: cuatro piezas son dos.
    for (final (title, variant, units) in [
      ('Pastillas B01S', '4pcs', 2),
      ('1 par/2 unidades de pastillas de freno', 'Negro', 1),
      ('Pastillas B01S', 'Resin 4Pairs', 4),
      ('Pastillas B01S', '3pcs', null),
    ]) {
      final a = await checkGroup(
          title: title, variant: variant, target: 'pastillas:b01');
      expect(a.unitsPerPack, units, reason: '$title · $variant');
    }
    // Lo que se compra por caja se cuenta en cajas: cien terminales son una.
    for (final (variant, units) in [
      ('100pcs', 1),
      ('500 Pcs', 5),
      ('50pcs', null)
    ]) {
      final a = await AliListingAdvisor(reader: (_, __, ___) async => {}).read(
        title: 'Terminales de funda',
        variant: variant,
        properties: const {},
        photos: const [],
        needs: [
          StockNeed.fromMap({
            'key': 'terminal-piola',
            'label': 'Terminal de piola',
            'family': 'Insumos',
            'buy': {
              'product_id': 'x',
              'name': 'Terminal 100pcs',
              'contents': 100
            }
          })!
        ],
        needKey: 'terminal-piola',
        detail: (key) async => StockForecast.fromMap({'key': key}),
      );
      expect(a.unitsPerPack, units, reason: variant);
    }
    final kit =
        await examine(title: 'Pinzas 160 mm', variant: 'Front-Rear Calipers');
    expect(kit.verdict, 'unknown');
    expect(kit.assortment, isTrue);
    expect(kit.facts, isEmpty);
    expect(kit.unitsPerPack, 1);
    expect(kit.reason, contains('dos fichas'));
  });

  test('el aro y el ancho no se sustituyen por una válvula correcta', () async {
    const valve = {
      'key': 'valve_standard',
      'label': 'Válvula',
      'value': 'Presta',
      'decisive': true
    };
    const target = 'camara:700:ancha:francesa';
    for (final (text, key, verdict) in [
      ('26x1.95 Presta', 'camara:26:francesa', 'conflict'),
      ('700x23/28C FV', 'camara:700:ruta:francesa', 'conflict'),
      ('700x36/42C Presta', target, 'match'),
      ('Presta', null, 'unknown'),
    ]) {
      final a = await checkGroup(
          title: 'Cámara 26 y 700 Presta',
          variant: text,
          target: target,
          actual: key,
          label: text,
          fields: [valve]);
      expect(a.verdict, verdict, reason: '$text · ${a.reason}');
      if (key != null) {
        expect(a.reason, contains(text));
        expect(a.toJson()['group_evidence']['quote'], text);
      }
      expect(a.facts.single['key'], 'valve_standard');
    }
    final other = await checkGroup(
        title: 'Cámara 29 AV',
        variant: '27.5×1.9-2.25 AV',
        target: 'camara:29:auto',
        actual: 'camara:27.5:auto',
        label: 'Cámara 27.5',
        fields: [
          {...valve, 'value': 'Auto'}
        ]);
    expect(other.reason, contains('27.5'));
    expect(other.label, 'No calza');
    expect(
        (await checkGroup(
                title: 'Cámara 700x36 Presta o 700x23 Presta',
                variant: 'FV',
                multiple: true,
                target: target,
                fields: [valve]))
            .label,
        'Falta saber');
  });

  test('un ancho ausente no es un ancho normal y la gama no es medida',
      () async {
    for (final (target, actual, missing, verdict) in [
      ('camara:26:ancha:francesa', 'camara:26', 'Válvula', 'conflict'),
      ('camara:26:ancha:francesa', 'camara:26', 'Ancho', 'unknown'),
      ('camara:29:auto', 'camara:29', 'Válvula', 'unknown'),
      ('neumatico:700:ruta', 'neumatico:700:gravel', null, 'conflict'),
      ('neumatico:26:mtb:economico', 'neumatico:26:mtb', null, 'match'),
      ('neumatico:26:mtb', 'neumatico:700', 'Ancho', 'conflict'),
    ]) {
      expect(
          (await checkGroup(
                  title: actual,
                  target: target,
                  actual: actual,
                  missing: missing))
              .verdict,
          verdict,
          reason: target);
    }
  });

  test(
      'cita válida antes que el título, alternativa literal no sustituye variante',
      () async {
    const title = 'Luz delantera urbana o luz trasera de carga rápida';
    for (final (quote, expected) in [
      ('delantera', 'luz:delantera'),
      ('sin cita', 'luz:trasera')
    ]) {
      final a = await checkGroup(
          title: title,
          fallback: 'luz:trasera',
          actual: 'luz:trasera',
          choice: {'index': 0, 'source': 'title', 'quote': quote});
      expect(a.needKey, expected);
    }
    const options = 'Rotor 160mm 180mm 203mm';
    const choice = {'index': 2, 'source': 'title', 'quote': '160mm'};
    expect(
        (await checkGroup(
                title: options,
                variant: '180 mm',
                actual: 'disco:180',
                fallback: 'disco:180',
                choice: choice))
            .needKey,
        'disco:180');
    expect(
        (await checkGroup(
                title: options,
                variant: 'negro',
                multiple: true,
                choice: choice))
            .needKey,
        isNull);
    expect(
        (await checkGroup(
                title: 'Juego liviano',
                variant: 'MS-01B',
                fallback: 'pastillas:b01'))
            .needKey,
        'pastillas:b01');
  });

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
      'un dato de texto calza con o sin tilde, y un signo suelto no es un dato',
      () async {
    for (final (stated, verdict) in [
      ('Cerámico', 'match'),
      ('CERAMICO', 'match'),
      ('Metálico', 'unknown'),
      ('-', 'unknown'),
    ]) {
      final a = await examine(title: 'Brake pads', fields: [
        {
          'key': 'pad_compound',
          'value': 'Cerámico',
          'label': 'Compuesto',
          'decisive': true
        }
      ], properties: {
        'Material': 'Ceramico'
      }, result: {
        'facts': [
          {
            'key': 'pad_compound',
            'value': stated,
            'source': 'property:1',
            'quote': 'Ceramico'
          }
        ]
      });
      expect(a.verdict, verdict, reason: stated);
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
    final need = StockNeed.fromMap({
      'key': 'pastillas:a01s',
      'label': 'Nombre del taller',
      'family': 'Frenos',
      'note': 'Interno',
      'have': 4321
    })!;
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
      expect(
          text, query.startsWith('A01S') ? query : 'pastillas a01s bicicleta');
      expect(sent.toString(), isNot(contains(need.label)));
      expect(sent.toString(), isNot(contains('pernos')));
    }
  });
  group('la búsqueda dice qué pieza es y la medida que la separa', () {
    Future<(String, List<Map<String, Object?>>)> search(
        String key, List<String> answers,
        [List<Map> facts = const []]) async {
      final sent = <Map<String, Object?>>[];
      final text = await AliListingAdvisor(reader: (_, input, __) async {
        sent.add(input);
        return answers.length < sent.length
            ? const {}
            : {'query': answers[sent.length - 1]};
      }).search(
          need: StockNeed.fromMap(
              {'key': key, 'label': 'Escrito a mano', 'family': 'Cambios'})!,
          fit: StockFit.fromMap({'facts': facts}));
      return (text, sent);
    }

    const clamp = {
      'key': 'handlebar_clamp_mm',
      'label': 'Abrazadera',
      'value': 22.2,
      'unit': 'mm',
      'decisive': true
    };
    test('la familia sola no distingue una manilla de un cambio', () async {
      const spare = 'manilla cambio 11 bicicleta';
      for (final (answer, expected) in const [
        ('11 speed shifter lever 22.2mm', '11 speed shifter lever 22.2mm'),
        ('11 speed shifter', '11 speed shifter'),
        ('shifter lever 22.2mm', spare),
        ('11 speed shifter 31.8mm', spare),
      ]) {
        final (text, sent) =
            await search('manilla-cambio:11', [answer, answer], [clamp]);
        expect(text, expected);
        expect(sent.first['part'], 'manilla cambio 11');
        expect(sent.toString(), isNot(contains('Escrito a mano')));
      }
    });
    test('un rango, una palabra y una pulgada dicen la misma medida', () async {
      const tube = [
        {
          'key': 'tube_fit_rows',
          'label': 'Medida',
          'value': 'Ancho mínimo: 58.4 mm · Ancho máximo: 63.5 mm',
          'decisive': true
        },
        {
          'key': 'valve_standard',
          'label': 'Válvula',
          'value': 'Auto (Schrader / americana)',
          'decisive': true
        }
      ];
      for (final (key, answer, good, facts) in [
        ('cadena:6-8', '6 7 8 speed chain', true, const <Map>[]),
        ('cadena:6-8', '6 speed chain', false, const <Map>[]),
        ('cadena:6-8', '6 8 9 speed chain', false, const <Map>[]),
        ('volante:3', 'triple crankset', true, const <Map>[]),
        ('camara:26:ancha:auto', '26x2.3/2.5 schrader tube', true, tube),
        ('camara:26:ancha:auto', '26x4.0 schrader tube', false, tube),
        ('camara:26:ancha:auto', '26x2.3/2.5 presta tube', false, tube),
      ]) {
        final (text, _) = await search(key, [answer, answer], facts);
        expect(text == answer, good, reason: '$key · $answer → $text');
      }
    });
    test('una respuesta descartada se pide otra vez, sin red no', () async {
      final (text, sent) =
          await search('cadena:9', ['bike chain', '9 speed bike chain']);
      expect(text, '9 speed bike chain');
      expect(sent.length, 2);
      final (offline, tries) = await search('cadena:9', const []);
      expect(offline, 'cadena 9 bicicleta');
      expect(tries.length, 1);
    });
    test('ni el identificador de una ficha ni el nivel de precio se buscan',
        () async {
      final (_, sent) = await search(
          'pieza:0b7c1d2e-1111-4222-8333-444455556666:economico', ['part']);
      expect(sent.first['part'], 'pieza');
    });
  });
  test('la comparación dice lo que hace falta, lo que trae y de dónde sale',
      () async {
    final a = await examine(
        title: 'Brake rotor 160mm 180mm 203mm',
        variant: 'HS1-180MM',
        fields: [
          disc,
          {
            'key': 'rotor_mount_type',
            'label': 'Fijación',
            'value': '6 pernos',
            'decisive': true
          }
        ]);
    expect(a.verdict, 'conflict');
    expect([
      for (final r in a.rows) (r.label, r.wanted, r.found, r.state)
    ], [
      (disc['label'], '160 mm', '180 mm', 'conflict'),
      ('Fijación', '6 pernos', null, 'unknown'),
    ]);
    expect(a.rows.first.quote, contains('180'));
    // Lo que se guarda en el carro no cambia: la tabla es sólo para mirar.
    expect(a.toJson().containsKey('rows'), isFalse);
  });
  test('el motivo no repite la medida que ya dice el grupo', () async {
    final a = await checkGroup(
        title: 'Rotor 180mm',
        target: 'disco:160',
        actual: 'disco:180',
        label: 'Disco de 180 mm',
        fields: [disc]);
    expect(a.reason, 'Disco de 180 mm');
  });
  test('«six nail» y «6 lug bolts» son el montaje de 6 pernos', () async {
    const mount = {
      'key': 'rotor_mount_type',
      'label': 'Montaje',
      'value': '6 pernos',
      'decisive': true
    };
    for (final text in ['six nail', '6 lug bolts', 'seis clavos', '6 screws']) {
      final a = await examine(
          title: 'Brake rotor 160mm $text', fields: [disc, mount]);
      expect(a.verdict, 'match', reason: text);
    }
    final other = await examine(
        title: 'Brake rotor 160mm center lock', fields: [disc, mount]);
    expect(other.verdict, 'conflict');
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
      {required AiTask task,
      required String model,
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
