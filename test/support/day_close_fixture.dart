Map<String, dynamic> closeFixture({int waiting = 4, int later = 0}) {
  Map<String, dynamic> chat(int i) => {
        'key': 'chat_reply:$i',
        'kind': 'chat_reply',
        'conversation_id': 'chat-$i',
        'customer': 'Ficha-$i',
        'title': 'Ficha-$i',
        'since': '2026-12-16T01:20:00Z',
      };
  return {
    'day': '2026-12-19',
    'collected': 96000,
    'payments': 6,
    'normal': 85000,
    'delivered': 4,
    'finished': 2,
    'received': 5,
    'next_day': '2026-12-21',
    'next_opens_hm': '10:30',
    'cash': {'used': true, 'counted': false, 'last_day': '2026-12-07'},
    'waiting': [for (var i = 0; i < waiting; i++) chat(i)],
    'later': [for (var i = waiting; i < waiting + later; i++) chat(i)],
    'other': [
      {
        'key': 'job_diagnose:1',
        'kind': 'job_diagnose',
        'job_id': 'j1',
        'title': 'Diagnóstico de frenos',
        'detail': 'Bici urbana',
        'since': '2026-12-18T14:15:00Z'
      },
      {
        'key': 'job_pickup:2',
        'kind': 'job_pickup',
        'job_id': 'j2',
        'title': 'Bici sin retirar',
        'is_visit': true,
        'balance': 32000,
        'since': '2026-12-19T14:15:00Z'
      },
      {'key': 'cash_count', 'kind': 'cash_count', 'title': 'Caja sin contar'},
    ],
    'upcoming': [
      {
        'key': 'visit:1',
        'kind': 'visit',
        'conversation_id': 'chat-cita',
        'title': 'Retiro de bici',
        'detail': 'Lista',
        'balance': 15000
      },
    ],
  };
}
