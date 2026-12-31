import 'package:vinabike_erp/shared/utils/shop_time.dart';

// Los trabajos de un día de «Hoy», todo inventado: nombres, bicis, encargos,
// líneas y montos. Los días se cuentan desde hoy: la ficha usa el reloj del
// equipo.

/// Las [hour]:[minute] del taller, [days] días después de hoy.
String todayAt(int days, int hour, [int minute = 0]) {
  final day = shopTime(DateTime.now().toUtc());
  return shopClockToUtc(day.year, day.month, day.day + days, hour, minute)
      .toIso8601String();
}

/// Las filas, como las manda `agent_today_v1`.
List<Map<String, Object?>> todayJobRows() => [
      {
        'key': 'job:q1:job_quote',
        'kind': 'job_quote',
        'group': 'first',
        'customer': {'id': 'c1', 'name': 'Josefa Miranda'},
        'conversation_id': 'conv-q1',
        'job': {
          'id': 'q1',
          'number': 'PG-00201',
          'bike': 'Marca Uno Sierra',
          'stage': 'recepcion',
          'status': 'DIAGNOSTICO',
          'step': 'send_quote',
          'total': 116000,
          'balance': 116000,
          'since': todayAt(-1, 12, 1),
        },
        'weight': {
          'score': 58,
          'why': [
            {'c': 'inside', 'at': todayAt(-1, 12, 1)},
          ],
        },
      },
      {
        'key': 'job:w1:job_workshop',
        'kind': 'job_workshop',
        'group': 'workshop',
        'customer': {'id': 'c2', 'name': 'Marta Díaz'},
        'conversation_id': 'conv-w1',
        'job': {
          'id': 'w1',
          'number': 'PG-00199',
          'bike': 'Marca Dos Lago',
          'stage': 'taller',
          'status': 'COMENZAR',
          'step': 'start',
          'total': 22000,
          'balance': 22000,
          'since': todayAt(-1, 18, 3),
          'deadline': todayAt(2, 0),
        },
        'weight': {
          'score': 41,
          'why': [
            {'c': 'inside', 'at': todayAt(-1, 11, 10)},
          ],
        },
      },
      {
        'key': 'job:w2:job_workshop',
        'kind': 'job_workshop',
        'group': 'workshop',
        'customer': {'id': 'c3', 'name': 'Pablo Lagos'},
        'conversation_id': 'conv-w2',
        'job': {
          'id': 'w2',
          'number': 'PG-00192',
          'bike': 'Marca Tres Beta',
          'stage': 'taller',
          'status': 'EN_CURSO',
          'step': 'finish',
          'total': 105000,
          'balance': 55000,
          'since': todayAt(-5, 17, 14),
        },
        'missing': {
          'asks': [
            {'name': 'Sillín', 'reason': 'Cambio pedido', 'quantity': 1},
          ],
        },
      },
      {
        'key': 'job:d1:job_diagnose',
        'kind': 'job_diagnose',
        'group': 'workshop',
        'customer': {'id': 'c4', 'name': 'Rosa Fuentes'},
        'conversation_id': 'conv-d1',
        'job': {
          'id': 'd1',
          'number': 'PG-00203',
          'bike': 'Marca Cuatro Norte',
          'stage': 'recepcion',
          'status': 'PENDIENTE',
          'step': 'diagnose',
          'total': 0,
          'balance': 0,
          'since': todayAt(0, 9, 6),
        },
        'missing': {
          'asks': [
            {'name': 'Pedalier', 'reason': 'Revisión pedida', 'quantity': 1},
            {'name': 'Cambios', 'reason': 'Revisión pedida', 'quantity': 1},
          ],
        },
        'weight': {
          'score': 33,
          'why': [
            {'c': 'inside', 'at': todayAt(0, 9, 6)},
          ],
        },
      },
      {
        'key': 'job:p1:job_pickup',
        'kind': 'job_pickup',
        'group': 'pickup',
        'customer': {'id': 'c5', 'name': 'Tomás Riquelme'},
        'conversation_id': 'conv-p1',
        'job': {
          'id': 'p1',
          'number': 'PG-00188',
          'bike': 'Marca Cinco Cerro',
          'stage': 'para_retirar',
          'status': 'FINALIZADO',
          'step': 'deliver',
          'total': 39000,
          'balance': 39000,
          'since': todayAt(-1, 11, 3),
        },
        'visit': {
          'from': todayAt(0, 10),
          'to': todayAt(0, 23, 59),
          'purpose': 'pickup',
          'said': 'Ok, mañana paso por ella. Gracias',
          'said_at': todayAt(-1, 11, 6),
        },
      },
      {
        'key': 'cash:hoy',
        'kind': 'cash_count',
        'group': 'calm',
        'cash': {'last_at': todayAt(-7, 19, 10), 'last': 84500, 'days': 7},
      },
    ];

Map<String, Object?> _line(
  String id,
  String name, {
  String type = 'product',
  double quantity = 1,
  required double total,
  String? notes,
  String? side,
  Map<String, Object?>? answers,
  String? bike,
}) =>
    {
      'id': id,
      'job_bike_id': bike,
      'item_type': type,
      'service_product_id': type == 'service' ? 's-$id' : null,
      'product_name': name,
      'quantity': quantity,
      'unit_price': total / quantity,
      'total_price': total,
      'notes': notes,
      'location_key': side ?? 'none',
      'service_configuration_data': answers,
      'created_at': '2026-12-15T15:0${id.substring(1)}:00Z',
    };

Map<String, Object?> _bike(
  String id, {
  required String brand,
  required String model,
  required String color,
  String? request,
  String? notes,
  String? photo,
}) =>
    {
      'id': 'jb-$id',
      'order_index': 0,
      'work_requested': request,
      'technician_notes': notes,
      'image_urls': const <String>[],
      'bike': {
        'id': 'b-$id',
        'tenant_id': 't',
        'customer_id': 'c-$id',
        'brand': brand,
        'model': model,
        'color': color,
        'image_url': photo,
        'image_urls': const <String>[],
        'created_at': '2026-12-01T12:00:00Z',
        'updated_at': '2026-12-01T12:00:00Z',
      },
    };

/// Los mismos trabajos, como los manda la lectura de la ficha.
List<Map<String, Object?>> todayJobGlances({String? photo}) => [
      {
        'id': 'q1',
        'job_number': 'PG-00201',
        'arrival_date': todayAt(-1, 12, 1),
        'client_request': null,
        'notes': null,
        'discount_amount': 0,
        'bikes': [
          _bike('q1',
              brand: 'Marca Uno',
              model: 'Sierra',
              color: 'Verde y gris',
              request: 'CAMBIO DE NEUMÁTICO TRASERO\n'
                  'REVISIÓN GENERAL ANTES DE UN VIAJE',
              photo: photo),
        ],
        'items': [
          _line('l1', 'NEUMATICO 24 X 1.95 ALAMBRE NEGRO',
              total: 14000,
              notes: 'CAMBIO DE NEUMATICO TRASERO',
              bike: 'jb-q1'),
          _line('l2', 'Enrayado + centrado',
              type: 'service',
              quantity: 2,
              total: 36000,
              notes: 'Tamaño de rueda: 24" · Cantidad de perforaciones: 28H · '
                  'Plataforma de freno: Herradura\n'
                  'RAYOS NUEVOS POR PRECAUCION',
              answers: {
                '_notes': 'RAYOS NUEVOS POR PRECAUCION',
                'wheel_size': 'v_24',
              },
              bike: 'jb-q1'),
          _line('l3', 'Mantención de cambio',
              type: 'service',
              quantity: 2,
              total: 15000,
              notes: 'Platos delanteros: 2 platos · Piñones traseros: 8 '
                  'piñones · ¿Qué desviadores?: Trasero, Delantero',
              answers: {'rear_cog_count': '8'},
              bike: 'jb-q1'),
          _line('l4', 'Mantención de freno',
              type: 'service', quantity: 2, total: 20000, bike: 'jb-q1'),
          _line('l5', 'Zapata de freno 60mm',
              quantity: 2, total: 5000, bike: 'jb-q1'),
          _line('l6', 'CADENA 1/2 X 3/32 114 E 8 VEL EN BOLSA\nC/U',
              total: 13000, bike: 'jb-q1'),
          _line('l7', 'Lavado a fondo',
              type: 'service', total: 9000, bike: 'jb-q1'),
          _line('l8', 'Engrase de dirección',
              type: 'service',
              total: 4000,
              notes: 'TENIA JUEGO',
              bike: 'jb-q1'),
        ],
      },
      {
        'id': 'w1',
        'job_number': 'PG-00199',
        'arrival_date': todayAt(-1, 11, 10),
        'client_request': null,
        'notes': null,
        'discount_amount': 0,
        'bikes': [
          _bike('w1',
              brand: 'Marca Dos',
              model: 'Lago',
              color: 'Blanco y naranjo',
              request: 'RUEDA CHUECA (CENTRAR)\n'
                  'REVISAR RUIDO AL PEDALEAR [PUEDE SER EL MOTOR]',
              photo: photo),
        ],
        'items': [
          _line('l1', 'Centrado de rueda (c/u)',
              type: 'service', total: 11000, side: 'rear', bike: 'jb-w1'),
          _line('l2', 'Ajuste de motor',
              type: 'service', total: 6000, bike: 'jb-w1'),
          _line('l3', 'PEDAL PLASTICO 9/16X100MM', total: 5000, bike: 'jb-w1'),
        ],
      },
      {
        'id': 'w2',
        'job_number': 'PG-00192',
        'arrival_date': todayAt(-6, 15),
        'client_request': null,
        'notes': null,
        'discount_amount': 0,
        'bikes': [
          _bike('w2',
              brand: 'Marca Tres',
              model: 'Beta',
              color: 'Azul',
              request: 'CAMBIO DE MAZA TRASERA\n'
                  'ENRAYADO RUEDA TRASERA\nCOTIZAR SILLÍN 240mm',
              notes: 'Dejó las llaves del candado en recepción'),
        ],
        'items': [
          _line('l1', 'MAZA TRASERA DISCO 32H 8V CON CIERRE\nC/U',
              total: 27000, side: 'rear', bike: 'jb-w2'),
          _line('l2', 'Neumático 27.5x2.10 negro',
              total: 25000, side: 'front', bike: 'jb-w2'),
          _line('l3', 'Enrayado + centrado',
              type: 'service',
              total: 21000,
              side: 'rear',
              notes:
                  'Tamaño de rueda: 27.5" · Cantidad de perforaciones: 32H · '
                  'Plataforma de freno: Disco Mecánico',
              answers: {'which_wheel': 'rear', 'wheel_size': 'v_27_5'},
              bike: 'jb-w2'),
          _line('l4', 'Mecánica media',
              type: 'service',
              total: 32000,
              notes: '+LIMPIEZA DE CASSETTE\n+REGULACIÓN DE FRENOS',
              bike: 'jb-w2'),
        ],
      },
      {
        'id': 'd1',
        'job_number': 'PG-00203',
        'arrival_date': todayAt(0, 9, 6),
        'client_request': null,
        'notes': null,
        'discount_amount': 0,
        'bikes': [
          _bike('d1',
              brand: 'Marca Cuatro',
              model: 'Norte',
              color: 'Roja',
              request: 'Suena al pedalear en subida.\n'
                  'Revisar los cambios.\n'
                  'Empezó después de una lluvia'),
        ],
        'items': const <Map<String, Object?>>[],
      },
      {
        'id': 'p1',
        'job_number': 'PG-00188',
        'arrival_date': todayAt(-4, 12),
        'client_request': null,
        'notes': null,
        'discount_amount': 3000,
        'bikes': [
          _bike('p1',
              brand: 'Marca Cinco',
              model: 'Cerro',
              color: 'Celeste',
              request: 'CAMBIO DE PEDALES\nREGULACIÓN DE CAMBIOS'),
        ],
        'items': [
          _line('l1', 'PEDAL ALUMINIO 9/16 PAR', total: 13000, bike: 'jb-p1'),
          _line('l2', 'Regulación de cambios',
              type: 'service', total: 6000, side: 'rear', bike: 'jb-p1'),
          _line('l3', 'Recarga de sellante',
              type: 'service', quantity: 2, total: 12000, bike: 'jb-p1'),
          _line('l4', 'Centrado de rueda (c/u)',
              type: 'service', total: 11000, side: 'rear', bike: 'jb-p1'),
        ],
      },
    ];
