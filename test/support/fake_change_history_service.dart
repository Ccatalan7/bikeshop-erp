import 'package:vinabike_erp/shared/models/record_change.dart';
import 'package:vinabike_erp/shared/services/change_history_service.dart';

/// Quién hizo cada cambio, con datos inventados. Se instala con [use], que la
/// saca al terminar la prueba.
class FakeChangeHistoryService implements ChangeHistoryService {
  FakeChangeHistoryService({this.changes = const {}, this.fails = false});

  /// La historia de cada cosa, lo último primero. Las marcas salen de ella.
  final Map<String, List<RecordChange>> changes;
  bool fails;

  /// Qué contesta un «Deshacer».
  ChangeUndo undoEnds = ChangeUndo.done;
  final List<String> undone = [];
  final List<Set<String>> asked = [];

  /// Cuántos cambios trae cada lectura de la historia.
  int pageSize = 60;

  static void use(
    ChangeHistoryService service,
    void Function(void Function()) addTearDown,
  ) {
    final before = ChangeHistoryService.shared;
    ChangeHistoryService.shared = service;
    addTearDown(() => ChangeHistoryService.shared = before);
  }

  @override
  Future<Map<String, RecordMarks>> marks(
    ChangeKind kind,
    Iterable<String> ids, {
    List<String>? slots,
  }) async {
    asked.add(ids.toSet());
    if (fails) throw StateError('sin conexión');
    return {
      for (final id in ids)
        if (changes[id] case final all? when all.isNotEmpty)
          id: RecordMarks.fromMap(_marksOf(all)),
    };
  }

  @override
  Future<RecordHistory> history(
    ChangeKind kind,
    String id, {
    DateTime? before,
  }) async {
    if (fails) throw StateError('sin conexión');
    final all = [
      for (final change in changes[id] ?? const <RecordChange>[])
        if (before == null || !change.at.isAfter(before)) change,
    ];
    return RecordHistory(
      changes: all.take(pageSize).toList(),
      more: all.length > pageSize,
    );
  }

  @override
  Future<ChangeUndo> undo(String undoId) async {
    if (fails) throw StateError('sin conexión');
    undone.add(undoId);
    return undoEnds;
  }
}

/// Un cambio como lo manda la base.
Map<String, dynamic> changeMap(
  String aspect,
  DateTime at, {
  String? id,
  String? what,
  String? before,
  String? after,
  num? amount,
  String? label,
  String? note,
  int? count,
  String? quote,
  String? chat,
  String? undoId,
  Map<String, dynamic>? actor,
  List<Map<String, dynamic>>? then,
}) =>
    {
      'id': id ?? '$aspect:${at.millisecondsSinceEpoch}',
      'at': at.toUtc().toIso8601String(),
      'aspect': aspect,
      if (what != null) 'what': what,
      if (before != null) 'before': before,
      if (after != null) 'after': after,
      if (amount != null) 'amount': amount,
      if (label != null) 'label': label,
      if (note != null) 'note': note,
      if (count != null) 'count': count,
      if (quote != null) 'quote': quote,
      if (chat != null) 'chat': chat,
      if (undoId != null) 'undo_id': undoId,
      'actor': actor,
      if (then != null) 'then': then,
    };

Map<String, dynamic> personActor(
  String name, {
  String source = 'app',
  List<String>? there,
  List<String> also = const [],
  bool mine = false,
}) =>
    {
      'kind': 'person',
      'source': source,
      'name': name,
      'user_id': 'u-${name.toLowerCase()}',
      if (there != null) 'there': there,
      if (also.isNotEmpty) 'also': also,
      if (mine) 'mine': true,
    };

const claudeReadTheChat = {'kind': 'claude', 'source': 'chat'};
const customerButton = {'kind': 'customer', 'source': 'whatsapp'};

/// La historia y las marcas de una lista de [changeMap]. Lo que se movió solo
/// (`then`) trae además su propia marca, como en la base.
List<RecordChange> changesFrom(Iterable<Map<String, dynamic>> maps) =>
    [for (final map in maps) RecordChange.fromMap(map)!];

Map<String, Object?> _marksOf(List<RecordChange> all) {
  final marks = <String, Object?>{};
  Map<String, Object?> raw(RecordChange change) => {
        'id': change.id,
        'at': change.at.toUtc().toIso8601String(),
        'aspect': change.aspect,
        'what': change.what,
        'before': change.before,
        'after': change.after,
        'amount': change.amount,
        'label': change.label,
        'note': change.note,
        'count': change.count,
        'times': all
            .where((other) =>
                other.aspect == change.aspect && other.what != 'removed')
            .length,
        'quote': change.quote,
        'chat': change.chatId,
        'undo_id': change.undoId,
        'actor': _actor(change.actor),
      };
  for (final change in all) {
    marks.putIfAbsent('last', () => raw(change));
    marks.putIfAbsent(change.aspect, () => raw(change));
    for (final moved in change.then) {
      marks.putIfAbsent(
        moved.aspect,
        () => {
          ...raw(moved),
          'actor': {
            'kind': 'system',
            'source': 'rule',
            'cause': _actor(change.actor),
          },
        },
      );
    }
  }
  return marks;
}

Map<String, Object?>? _actor(ChangeActor? actor) => actor == null
    ? null
    : {
        'kind': actor.kind.code,
        'source': actor.source,
        'name': actor.name,
        'user_id': actor.userId,
        if (actor.there != null) 'there': actor.there,
        if (actor.also.isNotEmpty) 'also': actor.also,
        if (actor.mine) 'mine': true,
        if (actor.cause != null) 'cause': _actor(actor.cause),
      };
