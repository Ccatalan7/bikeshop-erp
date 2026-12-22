import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

import '../../../shared/services/database_service.dart';
import '../models/journal_entry.dart';
import 'financial_projection_refresh_coordinator.dart';

class JournalEntryService extends ChangeNotifier {
  final DatabaseService _databaseService;
  final FinancialProjectionRefreshCoordinator _financialProjectionRefresh;
  final List<JournalEntry> _journalEntries = [];
  bool _isLoaded = false;

  /// Paginación real del libro. Antes la lista traía un tope fijo de 100 y no
  /// había forma de ver más: para encontrar un asiento antiguo había que
  /// adivinar un límite mayor y recargar todo. Ahora se piden los siguientes
  /// [_pageSize] sin volver a traer lo ya cargado.
  static const int _pageSize = 100;
  bool _hasMore = true;
  bool _isLoadingMore = false;

  /// Lo que se está buscando. Lo contesta la base, con el libro entero: la
  /// lista sólo tiene cargadas sus primeras páginas.
  RowSearch _search = RowSearch('');
  JournalEntryType? _type;

  /// Sube con cada lectura desde cero: una respuesta atrasada no pisa a la que
  /// se pidió después.
  int _generation = 0;

  final Set<String> _reversedIds = {};

  JournalEntryService(
    this._databaseService, {
    FinancialProjectionRefreshCoordinator? financialProjectionRefresh,
  }) : _financialProjectionRefresh = financialProjectionRefresh ??
            FinancialProjectionRefreshCoordinator.fallback;

  List<JournalEntry> get journalEntries => List.unmodifiable(_journalEntries);

  /// Quedan asientos más antiguos por traer.
  bool get hasMore => _hasMore;
  bool get isLoadingMore => _isLoadingMore;
  int get loadedCount => _journalEntries.length;

  /// Otro asiento ya dio vuelta éste, esté o no en lo cargado.
  bool isReversed(String? entryId) => _reversedIds.contains(entryId);

  /// Muestra los asientos que contestan [text] y [type], de todo el libro.
  Future<void> find({String text = '', JournalEntryType? type}) async {
    _search = RowSearch(text);
    _type = type;
    await reload();
  }

  Future<void> ensureLoaded() async {
    if (_isLoaded) return;
    await loadJournalEntries();
  }

  /// Force reload of journal entries from database
  Future<void> reload({int limit = 100}) async {
    _isLoaded = false;
    await loadJournalEntries(limit: limit);
  }

  /// Trae la siguiente página y la AGREGA a lo ya cargado.
  Future<void> loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    _isLoadingMore = true;
    notifyListeners();
    try {
      await loadJournalEntries(
        limit: _pageSize,
        offset: _journalEntries.length,
        append: true,
      );
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  Future<void> loadJournalEntries({
    int limit = _pageSize,
    int offset = 0,
    bool append = false,
  }) async {
    final generation = append ? _generation : ++_generation;
    try {
      debugPrint('🔍 Loading journal entries with limit: $limit');
      final startTime = DateTime.now();

      final entryDocs = await _readEntries(limit: limit, offset: offset);
      if (generation != _generation) return;

      final entriesLoadTime =
          DateTime.now().difference(startTime).inMilliseconds;
      debugPrint(
          '✅ Loaded ${entryDocs.length} entries in ${entriesLoadTime}ms');

      if (entryDocs.isEmpty) {
        // Una página vacía significa que se acabó el libro, no que no haya
        // nada: al paginar, vaciar la lista borraría lo ya cargado.
        if (!append) {
          _journalEntries.clear();
          _reversedIds.clear();
        }
        _hasMore = false;
        _isLoaded = true;
        notifyListeners();
        return;
      }

      // Get all entry IDs for efficient line loading
      final entryIds = entryDocs
          .map((e) => e['id']?.toString())
          .where((id) => id != null)
          .cast<String>()
          .toList();

      debugPrint('🔍 Loading lines for ${entryIds.length} entries');
      final linesStartTime = DateTime.now();

      // Load only lines for these entries using WHERE IN clause
      final lineDocs = await _databaseService.select(
        'journal_lines',
        where: 'entry_id', // Correct column name from core_schema.sql
        whereIn: entryIds,
      );

      final linesLoadTime =
          DateTime.now().difference(linesStartTime).inMilliseconds;
      debugPrint('✅ Loaded ${lineDocs.length} lines in ${linesLoadTime}ms');

      final stockAdjustmentIds = entryDocs
          .where((entry) => entry['source_module'] == 'stock_adjustment')
          .map((entry) => entry['source_reference']?.toString())
          .where((id) => id != null && id.isNotEmpty)
          .cast<String>()
          .toSet()
          .toList();

      final stockAdjustmentOrigins = <String, String>{};
      if (stockAdjustmentIds.isNotEmpty) {
        final stockAdjustmentDocs = await _databaseService.select(
          'stock_adjustments',
          where: 'id',
          whereIn: stockAdjustmentIds,
        );

        for (final adjustment in stockAdjustmentDocs) {
          final adjustmentId = adjustment['id']?.toString();
          final adjustmentOrigin = adjustment['adjustment_origin']?.toString();
          if (adjustmentId == null || adjustmentOrigin == null) continue;
          stockAdjustmentOrigins[adjustmentId] = adjustmentOrigin;
        }
      }

      final linesByEntry = <String, List<JournalLine>>{};
      for (final rawLine in lineDocs) {
        final entryId =
            (rawLine['entry_id'] ?? rawLine['journal_entry_id'])?.toString();
        if (entryId == null) continue;
        final line = _mapLineFromFirestore(rawLine, entryId);
        linesByEntry.putIfAbsent(entryId, () => []).add(line);
      }

      final entries = <JournalEntry>[];
      for (final rawEntry in entryDocs) {
        final entryId = rawEntry['id']?.toString();
        if (entryId == null) continue;
        final lines = linesByEntry[entryId] ?? <JournalLine>[];
        final hydratedEntry = Map<String, dynamic>.from(rawEntry);
        final sourceReference = hydratedEntry['source_reference']?.toString();
        if (hydratedEntry['source_module'] == 'stock_adjustment' &&
            sourceReference != null) {
          hydratedEntry['stock_adjustment_origin'] =
              stockAdjustmentOrigins[sourceReference];
        }
        entries.add(_mapEntryFromFirestore(hydratedEntry, entryId, lines));
      }

      final reversedIds = await _readReversedIds(entryDocs);
      if (generation != _generation) return;
      if (!append) _reversedIds.clear();
      _reversedIds.addAll(reversedIds);

      // Already sorted by date DESC from query
      if (append) {
        final known = _journalEntries.map((e) => e.id).toSet();
        _journalEntries.addAll(entries.where((e) => !known.contains(e.id)));
      } else {
        _journalEntries
          ..clear()
          ..addAll(entries);
      }
      // Una página incompleta es la última.
      _hasMore = entryDocs.length >= limit;

      _isLoaded = true;

      final totalTime = DateTime.now().difference(startTime).inMilliseconds;
      debugPrint('✅ TOTAL: Loaded ${entries.length} entries in ${totalTime}ms');

      notifyListeners();
    } catch (e) {
      debugPrint('❌ Error loading journal entries: $e');
      rethrow;
    }
  }

  /// Una página del libro, lo más nuevo primero, con lo que se está buscando.
  Future<List<Map<String, dynamic>>> _readEntries({
    required int limit,
    required int offset,
  }) async {
    final tenantId = await _databaseService.requireSessionTenantId();
    var query = _databaseService.supabase
        .from('journal_entries')
        .select()
        .eq('tenant_id', tenantId);
    for (final pattern in _search.patterns) {
      query = query.matchRegex('search_text', pattern);
    }
    final type = _type;
    if (type != null) query = query.or(_typeFilter(type));
    final rows = await query
        .order('entry_date', ascending: false)
        // Un día tiene muchos asientos: sin un orden entre ellos, uno podría
        // quedar entre dos páginas.
        .order('entry_number', ascending: false)
        .order('id', ascending: false)
        .range(offset, offset + limit - 1);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// El tipo como lo lee [JournalEntry.fromJson]: manda `entry_type`, y uno que
  /// la app no conoce se muestra como manual.
  static String _typeFilter(JournalEntryType type) {
    if (type != JournalEntryType.manual) {
      return 'entry_type.eq.${type.name},'
          'and(entry_type.is.null,type.eq.${type.name})';
    }
    final others = JournalEntryType.values
        .where((other) => other != JournalEntryType.manual)
        .map((other) => other.name)
        .join(',');
    return 'entry_type.not.in.($others),'
        'and(entry_type.is.null,type.not.in.($others)),'
        'and(entry_type.is.null,type.is.null)';
  }

  /// De los manuales mostrados, los que ya tienen su reverso. Al buscar, el
  /// reverso puede no estar en la lista.
  Future<Set<String>> _readReversedIds(List<Map<String, dynamic>> rows) async {
    final manualIds = [
      for (final row in rows)
        if (row['source_module'] == 'Manual') row['id'].toString(),
    ];
    if (manualIds.isEmpty) return const {};
    final tenantId = await _databaseService.requireSessionTenantId();
    final reversals = await _databaseService.supabase
        .from('journal_entries')
        .select('reversal_of_id')
        .eq('tenant_id', tenantId)
        .inFilter('reversal_of_id', manualIds);
    return {for (final row in reversals) row['reversal_of_id'].toString()};
  }

  /// Un asiento escrito a mano entra entero por la base: cuadrado, con el
  /// número que le toca y quién lo hizo. Reintentar con la misma
  /// [operationKey] devuelve el mismo asiento, no otro. Devuelve su número.
  Future<String?> postManualEntry({
    required String operationKey,
    required DateTime date,
    required JournalEntryType type,
    required String description,
    required List<JournalLine> lines,
    String? reason,
  }) async {
    final receipt = await _databaseService.rpc(
      'post_manual_journal_v1',
      params: {
        'p_operation_key': operationKey,
        'p_entry_date': _civilDate(date),
        'p_type': type.name,
        'p_description': description.trim(),
        'p_reason': _blankToNull(reason),
        'p_lines': [
          for (final line in lines)
            {
              'account_id': line.accountId,
              'description': _blankToNull(line.description),
              'debit': line.debitAmount.round(),
              'credit': line.creditAmount.round(),
            },
        ],
      },
    );
    await _readBack(receipt);
    return receipt is Map ? receipt['entry_number']?.toString() : null;
  }

  /// Da vuelta un asiento manual con otro asiento. El primero se queda en el
  /// libro: borrar no deja rastro de lo que se corrigió.
  Future<void> reverseManualEntry({
    required String operationKey,
    required String entryId,
    required String reason,
  }) async {
    final receipt = await _databaseService.rpc(
      'reverse_manual_journal_v1',
      params: {
        'p_operation_key': operationKey,
        'p_entry_id': entryId,
        'p_reason': reason.trim(),
      },
    );
    await _readBack(receipt);
  }

  Future<void> _readBack(dynamic receipt) async {
    final entryId = receipt is Map ? receipt['entry_id']?.toString() : null;
    _recordCommittedJournalEntry(entryId);
    try {
      await reload();
    } catch (error) {
      // El asiento ya está guardado: que falle la relectura no es que falle él.
      debugPrint('No se pudo releer el libro: $error');
    }
  }

  static String _civilDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  void _recordCommittedJournalEntry(String? entityId) {
    _financialProjectionRefresh.recordCommitted(
      FinancialProjectionChange(
        kind: FinancialProjectionChangeKind.journalEntry,
        origin: FinancialProjectionChangeOrigin.localCommit,
        entityId: entityId,
      ),
    );
  }

  JournalEntry _mapEntryFromFirestore(
    Map<String, dynamic> rawEntry,
    String entryId,
    List<JournalLine> lines,
  ) {
    final data = Map<String, dynamic>.from(rawEntry);
    data['id'] = entryId;
    data['lines'] = lines.map((line) => line.toJson()).toList();
    data['date'] = _toDate(data['date']) ?? DateTime.now();
    data['created_at'] = _toDate(data['created_at']);
    data['updated_at'] = _toDate(data['updated_at']);
    data['total_debit'] = data['total_debit'] ??
        lines.fold<double>(0.0, (sum, line) => sum + line.debitAmount);
    data['total_credit'] = data['total_credit'] ??
        lines.fold<double>(0.0, (sum, line) => sum + line.creditAmount);

    return JournalEntry.fromJson(data);
  }

  JournalLine _mapLineFromFirestore(
      Map<String, dynamic> rawLine, String entryId) {
    final data = Map<String, dynamic>.from(rawLine);
    data['id'] = data['id']?.toString();
    data['entry_id'] = entryId;
    data['account_code'] = data['account_code']?.toString();
    data['account_name'] = data['account_name']?.toString();
    data['description'] = data['description']?.toString();
    data['created_at'] = _toDate(data['created_at']);
    return JournalLine.fromJson(data);
  }

  DateTime? _toDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    final typeLabel = value.runtimeType.toString();
    if (typeLabel == 'Timestamp') {
      try {
        return value.toDate();
      } catch (_) {
        return null;
      }
    }
    if (value is String) {
      return DateTime.tryParse(value);
    }
    return null;
  }
}
