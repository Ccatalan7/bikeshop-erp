import 'dart:async';

import 'package:vinabike_erp/modules/bikeshop/models/shop_manual.dart';
import 'package:vinabike_erp/modules/bikeshop/services/shop_manual_service.dart';

/// Responde como `shop_manual_v1` y sus comandos (20261216130000,
/// 20261217234000) sin una base. Toda regla y cifra es inventada.
class FakeShopManualService implements ShopManualService {
  FakeShopManualService({
    List<Map<String, Object?>>? entries,
    List<Map<String, Object?>>? questions,
  })  : entries = entries ?? defaultEntries(),
        questions = questions ?? defaultQuestions();

  List<Map<String, Object?>> entries;
  List<Map<String, Object?>> questions;

  /// `comando id`, en orden.
  final commands = <String>[];
  final keys = <String>[];
  final queries = <String>[];

  Object? loadError;
  Object? error;
  Completer<void>? holdLoad;

  /// Cuántas decidió hoy quien mira.
  int done = 0;

  /// `spoken_text_mode`: una pregunta se puede contestar hablando.
  bool canSpeak = false;

  static List<Map<String, Object?>> defaultEntries() => [
        {
          'id': 'caro',
          'area': 'clientes',
          'title': 'Le pareció caro',
          'body': 'Se arma otro con lo indispensable.\nLo demás queda anotado.',
          'why': 'Casi siempre acepta la segunda versión.',
          'source_kind': 'records',
          'source_note': '12 cosas dejadas para después',
          'said_on': '2026-12-17',
          'pending': true,
        },
        {
          'id': 'plazo',
          'area': 'clientes',
          'title': 'Para cuándo prometer una bici',
          'body': '1 cosa: 1 día.\n7 o más: 6 días.',
          'source_kind': 'records',
          'source_note': '80 trabajos de los últimos seis meses',
          'said_on': '2026-12-17',
          'live': true,
        },
        {
          'id': 'reclamo',
          'area': 'clientes',
          'title': 'Un reclamo: qué hacer primero',
          'body': 'Probar la bici y entender a qué se refiere.',
          'source_kind': 'owner',
          'source_note': 'Conversaciones del taller',
          'said_on': '2026-07-08',
        },
        {
          'id': 'cadena',
          'area': 'diagnostico',
          'title': 'Cadena gastada',
          'body': 'Con el medidor en 0,75 se cambia.',
          'source_kind': 'records',
          'source_note': '30 cambios de cadena',
          'said_on': '2026-12-17',
          'pending': true,
        },
        {
          'id': 'abono',
          'area': 'precios',
          'title': 'Cuándo pedir abono',
          'body': 'Cuando hay que comprar algo especial.',
          'source_kind': 'team',
          'said_on': '2026-09-20',
        },
      ];

  static List<Map<String, Object?>> defaultQuestions() => [
        {
          'id': 'abrir',
          'area': 'local',
          'question': '¿Qué se hace al abrir?',
          'context': 'Para quien abra solo la primera vez.',
        },
      ];

  /// Lo que «Hoy» pondría delante: hasta tres por día.
  Map<String, Object?>? get today {
    if (done >= 3) return null;
    final waiting = [
      for (final entry in entries)
        if (entry['pending'] == true)
          {
            'kind': 'entry',
            for (final key in ['id', 'area', 'title', 'body', 'why'])
              if (entry[key] != null) key: entry[key],
            'note': entry['source_note'],
          },
      for (final question in questions)
        {
          'kind': 'question',
          'id': question['id'],
          'area': question['area'],
          'title': question['question'],
          'short': question['title'],
          'body': question['context'],
          if (canSpeak) 'speak': true,
        },
    ]..sort((a, b) => _skipped.contains(a['id']) == _skipped.contains(b['id'])
        ? 0
        : _skipped.contains(a['id'])
            ? 1
            : -1);
    if (waiting.isEmpty) return null;
    final left = 3 - done;
    return {
      'key': 'questions:2026-12-16',
      'kind': 'questions',
      'group': 'calm',
      'count': waiting.length < left ? waiting.length : left,
      'ask': {...waiting.first, 'done': done, 'total': waiting.length},
    };
  }

  final _skipped = <Object?>{};
  final _retired = <String, Map<String, Object?>>{};
  final _dropped = <String, Map<String, Object?>>{};

  Future<void> _run(String command) async {
    if (error case final error?) throw error;
    commands.add(command);
  }

  void _decided() {
    done++;
    ShopManualService.changes.value++;
  }

  @override
  Future<ShopManual> load({String query = ''}) async {
    queries.add(query);
    final failure = loadError;
    final words = query.trim().toLowerCase();
    final answer = {
      'entries': [
        for (final entry in entries)
          if (words.isEmpty ||
              '${entry['title']} ${entry['body']}'
                  .toLowerCase()
                  .contains(words))
            entry,
      ],
      'questions': questions,
      if (canSpeak) 'speak': true,
    };
    await holdLoad?.future;
    if (failure != null) throw failure;
    return ShopManual.fromMap(answer)!;
  }

  @override
  Future<ShopManualEntry> confirm(String id) async {
    await _run('confirm $id');
    final at = entries.indexWhere((entry) => entry['id'] == id);
    entries = [...entries]..[at] = {
        ...entries[at],
        'pending': null,
        'reviewed_at': '2026-12-17T14:00:00Z',
      };
    _decided();
    return ShopManualEntry.fromMap(entries[at])!;
  }

  @override
  Future<ShopManualEntry> retire(String id) async {
    await _run('retire $id');
    final entry = entries.firstWhere((entry) => entry['id'] == id);
    _retired[id] = entry;
    entries = [...entries]..remove(entry);
    _decided();
    return ShopManualEntry.fromMap(entry)!;
  }

  @override
  Future<ShopManualEntry> restore(String id) async {
    await _run('restore $id');
    final entry = _retired.remove(id)!;
    entries = [entry, ...entries];
    _decided();
    return ShopManualEntry.fromMap(entry)!;
  }

  @override
  Future<ShopManualEntry> save({
    required String operationKey,
    String? replaces,
    ShopManualArea? area,
    String? title,
    String? body,
    String? why,
  }) async {
    keys.add(operationKey);
    await _run('save ${replaces ?? 'nueva'}: $body');
    final old = replaces == null
        ? const <String, Object?>{}
        : entries.firstWhere((entry) => entry['id'] == replaces);
    final saved = <String, Object?>{
      'id': '${replaces ?? 'nueva'}-2',
      'area': area?.code ?? old['area'],
      'title': title ?? old['title'],
      'body': body ?? old['body'],
      'why': why ?? old['why'],
      'source_kind': 'team',
      'said_on': '2026-12-17',
      'reviewed_at': '2026-12-17T14:00:00Z',
    };
    entries = [
      saved,
      for (final entry in entries)
        if (entry['id'] != replaces) entry,
    ];
    _decided();
    return ShopManualEntry.fromMap(saved)!;
  }

  @override
  Future<void> answer(String questionId, String answer) async {
    await _run('answer $questionId: $answer');
    questions = [
      for (final question in questions)
        if (question['id'] != questionId) question,
    ];
    _decided();
  }

  @override
  Future<void> drop(String questionId) async {
    await _run('drop $questionId');
    final question =
        questions.firstWhere((question) => question['id'] == questionId);
    _dropped[questionId] = question;
    questions = [...questions]..remove(question);
    _decided();
  }

  @override
  Future<void> reopen(String questionId) async {
    await _run('reopen $questionId');
    questions = [...questions, _dropped.remove(questionId)!];
    ShopManualService.changes.value++;
  }

  @override
  Future<void> skip(String id) async {
    await _run('skip $id');
    _skipped.add(id);
  }
}
