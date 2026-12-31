import 'package:flutter/foundation.dart';

import '../../../shared/utils/shop_time.dart';

// El manual del taller (`shop_manual_v1`, 20261216130000): cómo se hace cada
// cosa aquí, con su porqué y de dónde salió. Lo que los registros sugieren
// llega escrito y alguien dice «Así es» o lo corrige; lo que es una cifra se
// calcula solo cada lunes (20261217233000).

/// De qué trata una regla, en el orden en que pasa un día: primero la gente,
/// después la bici, después el local.
enum ShopManualArea {
  customers('clientes', 'Clientes'),
  reception('recepcion', 'Recepción'),
  diagnosis('diagnostico', 'Diagnóstico'),
  workshop('taller', 'Taller'),
  prices('precios', 'Precios'),
  purchases('compras', 'Compras'),
  suppliers('proveedores', 'Proveedores'),
  storage('bodega', 'Bodega'),
  cash('caja', 'Caja'),
  shipping('envios', 'Envíos'),
  shop('local', 'El local'),
  web('web', 'Sitio web');

  const ShopManualArea(this.code, this.label);

  final String code;
  final String label;

  static ShopManualArea? fromCode(Object? code) {
    for (final area in values) {
      if (area.code == code) return area;
    }
    return null;
  }
}

/// Quién lo dice.
enum ShopManualOrigin {
  owner('owner'),
  team('team'),

  /// Lo que el ERP ya tenía guardado.
  records('records'),

  /// Una fuente de afuera.
  research('research');

  const ShopManualOrigin(this.code);

  final String code;

  static ShopManualOrigin fromCode(Object? code) => values.firstWhere(
        (origin) => origin.code == code,
        orElse: () => ShopManualOrigin.team,
      );
}

/// Una regla.
@immutable
class ShopManualEntry {
  const ShopManualEntry({
    required this.id,
    required this.area,
    required this.title,
    required this.body,
    this.why,
    this.keywords = const [],
    this.origin = ShopManualOrigin.team,
    this.note,
    this.saidOn,
    this.reviewedAt,
    this.live = false,
    this.pending = false,
  });

  final String id;
  final ShopManualArea area;
  final String title;
  final String body;
  final String? why;
  final List<String> keywords;
  final ShopManualOrigin origin;

  /// Con qué se sabe: «80 trabajos terminados en los últimos seis meses».
  final String? note;

  /// El día en que se dijo, sin hora.
  final DateTime? saidOn;
  final DateTime? reviewedAt;

  /// La calcula el ERP y la pone al día solo. Corregirla la deja fija.
  final bool live;

  /// Los registros la sugieren y nadie la ha confirmado.
  final bool pending;

  static ShopManualEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final area = ShopManualArea.fromCode(raw['area']);
    final title = _text(raw['title']);
    final body = _text(raw['body']);
    if (id == null || area == null || title == null || body == null) {
      return null;
    }
    return ShopManualEntry(
      id: id,
      area: area,
      title: title,
      body: body,
      why: _text(raw['why']),
      keywords: [
        if (raw['keywords'] case final List list)
          for (final word in list)
            if (_text(word) case final text?) text,
      ],
      origin: ShopManualOrigin.fromCode(raw['source_kind']),
      note: _text(raw['source_note']),
      saidOn: DateTime.tryParse(_text(raw['said_on']) ?? ''),
      reviewedAt: DateTime.tryParse(_text(raw['reviewed_at']) ?? '')?.toUtc(),
      live: raw['live'] == true,
      pending: raw['pending'] == true,
    );
  }
}

/// Lo que los registros no contestan.
@immutable
class ShopManualQuestion {
  const ShopManualQuestion({
    required this.id,
    required this.area,
    required this.question,
    this.context,
  });

  final String id;
  final ShopManualArea area;
  final String question;
  final String? context;

  static ShopManualQuestion? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final area = ShopManualArea.fromCode(raw['area']);
    final question = _text(raw['question']);
    if (id == null || area == null || question == null) return null;
    return ShopManualQuestion(
      id: id,
      area: area,
      question: question,
      context: _text(raw['context']),
    );
  }
}

/// El manual entero, o lo que responde una búsqueda.
@immutable
class ShopManual {
  const ShopManual({
    this.entries = const [],
    this.questions = const [],
    this.canSpeak = false,
  });

  /// En el orden de la base: lo que más se parece a lo buscado primero.
  final List<ShopManualEntry> entries;
  final List<ShopManualQuestion> questions;

  /// Una pregunta se puede contestar hablando (`spoken_text_mode`).
  final bool canSpeak;

  /// Lo que cabe en una regla o en una respuesta: unos cuatro minutos hablando.
  static const int longest = 4000;

  /// Hablando se puede pasar: el campo sólo corta lo que se teclea.
  static String? tooLong(String text) {
    final extra = text.trim().length - longest;
    return extra > 0 ? 'Muy largo: sobran $extra letras' : null;
  }

  int get pendingCount => entries.where((entry) => entry.pending).length;

  static ShopManual? fromMap(Object? raw) {
    if (raw is! Map || raw['entries'] is! List) return null;
    return ShopManual(
      entries: [
        for (final entry in raw['entries'] as List)
          if (ShopManualEntry.fromMap(entry) case final parsed?) parsed,
      ],
      questions: [
        if (raw['questions'] case final List list)
          for (final question in list)
            if (ShopManualQuestion.fromMap(question) case final parsed?) parsed,
      ],
      canSpeak: raw['speak'] == true,
    );
  }

  /// [entry] en el lugar de [replaces], o al principio si es nueva.
  ShopManual put(ShopManualEntry entry, {String? replaces}) {
    final at = entries.indexWhere(
      (other) => other.id == (replaces ?? entry.id),
    );
    return ShopManual(
      entries: at < 0 ? [entry, ...entries] : ([...entries]..[at] = entry),
      questions: questions,
      canSpeak: canSpeak,
    );
  }

  ShopManual without(String id) => ShopManual(
        entries: [
          for (final entry in entries)
            if (entry.id != id) entry,
        ],
        questions: [
          for (final question in questions)
            if (question.id != id) question,
        ],
        canSpeak: canSpeak,
      );
}

/// Dónde queda la respuesta a medias de una pregunta: la misma en «Hoy» y en la
/// pantalla del manual.
String shopManualDraftKey(String questionId) => 'manual:$questionId';

/// Lo que «Hoy» pone delante: una regla por confirmar o una pregunta, de a una
/// y hasta tres por día (`shop_manual_next_internal`, 20261217234000).
@immutable
class ShopManualAsk {
  const ShopManualAsk({
    required this.id,
    required this.title,
    this.short,
    this.canSpeak = false,
    this.isQuestion = false,
    this.body,
    this.why,
    this.note,
    this.left = 1,
    this.total = 1,
  });

  final String id;

  /// Sin respuesta escrita: hay que contestarla.
  final bool isQuestion;

  /// El título de la regla, o la pregunta.
  final String title;

  /// El nombre corto de una pregunta: «Hacer la boleta».
  final String? short;

  /// Se puede contestar hablando (`spoken_text_mode`).
  final bool canSpeak;

  /// La regla entera, o lo que ayuda a contestar.
  final String? body;
  final String? why;
  final String? note;

  /// Cuántas le quedan por hoy a quien mira.
  final int left;

  /// Cuántas esperan en total: con una sola no hay «Otra».
  final int total;

  static ShopManualAsk? fromMap(Object? raw, {int left = 1}) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final title = _text(raw['title']);
    final isQuestion = raw['kind'] == 'question';
    final body = _text(raw['body']);
    if (id == null || title == null) return null;
    // Una regla sin su texto no se puede confirmar.
    if (!isQuestion && body == null) return null;
    return ShopManualAsk(
      id: id,
      isQuestion: isQuestion,
      title: title,
      short: _text(raw['short']),
      canSpeak: isQuestion && raw['speak'] == true,
      body: body,
      why: _text(raw['why']),
      note: _text(raw['note']),
      left: left < 1 ? 1 : left,
      total: _count(raw['total']) ?? 1,
    );
  }
}

/// De dónde sale una regla: «Por confirmar · 40 trabajos», «Al día · 190
/// trabajos», «Dicho por el dueño · julio de 2026».
String shopManualSource(ShopManualEntry entry) {
  final said = entry.saidOn;
  final when =
      said == null ? null : '${_months[said.month - 1]} de ${said.year}';
  final (String who, String? detail) = entry.live
      ? ('Al día', entry.note)
      : entry.pending
          ? ('Por confirmar', entry.note)
          : switch (entry.origin) {
              ShopManualOrigin.owner => ('Dicho por el dueño', when),
              ShopManualOrigin.team => ('Dicho por el equipo', when),
              ShopManualOrigin.records || ShopManualOrigin.research => (
                  'Confirmado',
                  _confirmed(entry) ?? entry.note
                ),
            };
  return detail == null ? who : '$who · $detail';
}

String? _confirmed(ShopManualEntry entry) {
  final at = entry.reviewedAt;
  if (at == null) return null;
  final day = shopTime(at);
  return '${_months[day.month - 1]} de ${day.year}';
}

const _months = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int? _count(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
