import 'today_jobs_fixture.dart' show todayAt;

// Un día entero de «Hoy» para el taller: las cinco que no esperan, trece más,
// diez hechas y ocho automáticas. Todo inventado: nombres, bicis, números y
// montos.

/// Las filas, como las manda `agent_today_v1` ordenadas por lo que pesan.
List<Map<String, Object?>> todayShopRows() => [
      _job('q1', 'job_quote', 'Carla Soto',
          top: true,
          score: 48,
          why: ('waits', todayAt(-6, 14)),
          job: {'step': 'prepare_quote', 'stage': 'recepcion'}),
      _job('q2', 'job_quote', 'Sebastián Mella',
          bike: 'Marca Uno Sierra',
          top: true,
          score: 46,
          why: ('inside', todayAt(-1, 12)),
          job: {'step': 'send_quote', 'stage': 'recepcion', 'total': 86000}),
      _job('w1', 'job_workshop', 'Diego Araya',
          bike: 'Marca Dos Beta',
          top: true,
          score: 44,
          missing: [
            'Cinta de manubrio',
            'Cadena'
          ],
          job: {
            'step': 'finish',
            'status': 'EN_CURSO',
            'stage': 'taller',
            'total': 134000,
            'balance': 54000,
            'since': todayAt(-6, 17),
          }),
      {
        'key': 'web:v1:quote',
        'kind': 'web_quote',
        'group': 'first',
        'top': true,
        'customer': {'id': 'c-v1', 'name': 'Gloria Díaz'},
        'web': {
          'id': 'v1',
          'number': 'WEB-26-00041',
          'paid_at': todayAt(-1, 12),
          'lines': 1,
        },
        'same': [
          {'key': 'web:v2:quote', 'id': 'v2', 'number': 'WEB-26-00042'},
        ],
        ..._weight(42),
      },
      {
        'key': 'task:t1',
        'kind': 'task',
        'group': 'first',
        'top': true,
        'task': {
          'id': 't1',
          'title': 'Comprar pilas para la pesa del mesón',
          'version': 1,
          'due': todayAt(-6, 19),
          'status': 'pending',
        },
        'doubt': {'what': 'stale', 'days': 5},
        ..._weight(36),
      },
      _job('p1', 'job_pickup', 'Valeria Rojas',
          bike: 'Marca Cinco Cerro',
          group: 'pickup',
          score: 11,
          job: {
            'step': 'deliver',
            'stage': 'para_retirar',
            'status': 'FINALIZADO',
            'total': 37000,
            'balance': 37000,
            'since': todayAt(-1, 11),
          },
          extra: {
            'visit': {
              'from': todayAt(0, 10),
              'to': todayAt(0, 23, 59),
              'purpose': 'pickup',
              'said': 'Mañana paso por ella',
              'said_at': todayAt(-1, 11, 6),
            },
          }),
      _job('p2', 'job_pickup', 'Beto Vergara',
          bike: 'Marca Seis Faro',
          group: 'pickup',
          score: 10,
          job: {
            'step': 'deliver',
            'stage': 'para_retirar',
            'status': 'FINALIZADO',
            'total': 29000,
            'balance': 29000,
            'since': todayAt(-120, 12),
          }),
      _job('d1', 'job_diagnose', 'Josefina Lagos',
          bike: 'Marca Tres Pampa',
          group: 'workshop',
          score: 33,
          missing: [
            'Pedalier',
            'Piñón',
            'Funda'
          ],
          job: {
            'step': 'diagnose',
            'stage': 'recepcion',
            'status': 'PENDIENTE',
            'since': todayAt(-1, 18),
          }),
      _job('w2', 'job_workshop', 'Javier Pinto',
          bike: 'Marca Siete Costa',
          group: 'workshop',
          score: 27,
          job: {
            'step': 'start',
            'stage': 'taller',
            'status': 'COMENZAR',
            'total': 23000,
            'since': todayAt(-1, 15),
          }),
      _job('w3', 'job_workshop', 'Hugo Fuentes',
          bike: 'Marca Dos Lago',
          group: 'workshop',
          score: 26,
          job: {
            'step': 'start',
            'stage': 'taller',
            'status': 'COMENZAR',
            'total': 12500,
            'since': todayAt(-1, 16),
          }),
      _job('d2', 'job_diagnose', 'Sergio Contreras',
          bike: 'Marca Ocho Norte',
          group: 'workshop',
          score: 25,
          missing: [
            'Diagnóstico completo'
          ],
          job: {
            'step': 'diagnose',
            'stage': 'recepcion',
            'status': 'PENDIENTE',
            'since': todayAt(0, 9),
          }),
      {
        'key': 'ask:a1',
        'kind': 'ask',
        'group': 'calm',
        'customer': {'id': 'c-a1', 'name': 'Elisa Riquelme'},
        'conversation_id': 'conv-a1',
        'ask': {
          'id': 'a1',
          'title': 'Decirle a Elisa el precio del neumático 29',
          'at': todayAt(-2, 12),
        },
        ..._weight(18),
      },
      {
        'key': 'order:o1:enter',
        'kind': 'order_enter',
        'group': 'calm',
        'order': {
          'id': 'o1',
          'supplier': 'Distribuidora Valle',
          'arrived_at': todayAt(-35, 12),
          'lines': 1,
          'total': 23500,
        },
        ..._weight(14),
      },
      {
        'key': 'stock:count:hoy',
        'kind': 'stock_count',
        'group': 'calm',
        'count': 8,
        'shelf': {'key': 'camara:26:auto', 'label': 'Cámara 26, válvula auto'},
        ..._weight(12),
      },
      {
        'key': 'stock:check:hoy',
        'kind': 'stock_check',
        'group': 'calm',
        'count': 2,
        'needs': [
          {'key': 'piola:freno', 'label': 'Piola de freno'},
          {'key': 'parche', 'label': 'Parche'},
        ],
        ..._weight(8),
      },
      _job('p3', 'job_pickup', 'Fabián Molina',
          bike: 'Marca Nueve Valle',
          group: 'calm',
          score: 3,
          job: {
            'step': 'deliver',
            'stage': 'para_retirar',
            'status': 'FINALIZADO',
            'total': 16500,
            'balance': 16500,
            'since': todayAt(-14, 12),
          }),
      _job('w4', 'job_paused', 'Ulises Cárdenas',
          bike: 'Marca Diez Duna',
          group: 'calm',
          score: 2,
          missing: [
            'Rayo trasero'
          ],
          job: {
            'step': 'resume',
            'stage': 'taller',
            'status': 'EN_PAUSA',
            'total': 27000,
            'since': todayAt(-28, 12),
          }),
      {
        'key': 'price:review',
        'kind': 'price_review',
        'group': 'calm',
        'count': 10,
        'gain': 64000,
        ..._weight(1),
      },
    ];

/// Lo hecho del día, con quién lo hizo si se sabe.
List<Map<String, Object?>> todayShopDone() => [
      for (final (index, (kind, title, hour, minute, name)) in const [
        ('job_pickup', 'Ximena', 16, 10, 'Vera Ejemplo'),
        ('job_pickup', 'Marta · Marca Dos Luna', 15, 35, 'Vera Ejemplo'),
        ('job_workshop', 'Marta · Marca Dos Luna', 14, 20, null),
        ('job_quote', 'Sebastián · Marca Uno Sierra', 13, 25, null),
        ('job_reply', 'Sergio · Marca Ocho Norte', 12, 50, 'Vera Ejemplo'),
        ('chat_reply', 'Karen', 12, 40, null),
        ('job_diagnose', 'Marta · Marca Dos Luna', 12, 15, null),
        ('ask', 'Marcar entregada la Marca Dos de Sergio', 11, 30, null),
        ('order_enter', 'Distribuidora Valle', 10, 45, 'Vera Ejemplo'),
        ('stock_buy', 'Pedido a Distribuidora Valle', 10, 20, null),
      ].indexed)
        {
          'key': 'hecha-$index',
          'kind': kind,
          'group': 'workshop',
          'title': title,
          'at': todayAt(0, hour, minute),
          if (name != null)
            'actor': {
              'kind': 'person',
              'source': 'app',
              'name': name,
              'user_id': 'u1',
              'at': todayAt(0, hour, minute),
            },
        },
    ];

/// Lo que se hizo solo desde que cerró ayer.
List<Map<String, Object?>> todayShopAlone() => [
      for (final (kind, customer, day, hour, minute) in const [
        ('delivered', 'Ximena Paz', 0, 16, 12),
        ('delivered', 'Karen Ruz', 0, 16, 12),
        ('delivered', 'Marta Ibarra', 0, 15, 38),
        ('ready', 'Marta Ibarra', 0, 14, 50),
        ('received', 'Sergio Contreras', 0, 13, 30),
        ('received', 'Marta Ibarra', 0, 11, 20),
        ('ready', 'Karen Ruz', -1, 17, 30),
      ])
        {
          'what': 'notice',
          'kind': kind,
          'customer': customer,
          'at': todayAt(day, hour, minute),
        },
      {
        'what': 'chat',
        'kind': 'move',
        'type': 'approved',
        'title': 'Hugo · aprobó, a Comenzar',
        'job_id': 'w3',
        'at': todayAt(0, 11, 45),
      },
    ];

Map<String, Object?> _weight(int score, [(String, String)? why]) => {
      'weight': {
        'score': score,
        'why': [
          if (why case (final code, final at)) {'c': code, 'at': at},
        ],
      },
    };

Map<String, Object?> _job(
  String id,
  String kind,
  String customer, {
  required int score,
  (String, String)? why,
  String? bike,
  String group = 'first',
  bool top = false,
  List<String> missing = const [],
  Map<String, Object?> job = const {},
  Map<String, Object?> extra = const {},
}) =>
    {
      'key': 'job:$id:$kind',
      'kind': kind,
      'group': group,
      if (top) 'top': true,
      'customer': {'id': 'c-$id', 'name': customer},
      'conversation_id': 'conv-$id',
      'job': {
        'id': id,
        'number': 'PG-002${id.codeUnitAt(0) % 10}${id.substring(1)}',
        if (bike != null) 'bike': bike,
        ...job,
      },
      if (missing.isNotEmpty)
        'missing': {
          'asks': [
            for (final name in missing) {'name': name, 'quantity': 1},
          ],
        },
      ...extra,
      ..._weight(score, why),
    };
