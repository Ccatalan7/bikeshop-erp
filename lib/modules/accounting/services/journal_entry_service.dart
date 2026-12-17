import 'package:flutter/foundation.dart';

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
    try {
      debugPrint('🔍 Loading journal entries with limit: $limit');
      final startTime = DateTime.now();

      // Load only recent entries with limit and ordering
      final entryDocs = await _databaseService.select(
        'journal_entries',
        orderBy: 'entry_date', // Use new column name
        descending: true,
        limit: limit,
        offset: offset,
      );

      final entriesLoadTime =
          DateTime.now().difference(startTime).inMilliseconds;
      debugPrint(
          '✅ Loaded ${entryDocs.length} entries in ${entriesLoadTime}ms');

      if (entryDocs.isEmpty) {
        // Una página vacía significa que se acabó el libro, no que no haya
        // nada: al paginar, vaciar la lista borraría lo ya cargado.
        if (!append) _journalEntries.clear();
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

  List<JournalEntry> getEntriesByType(JournalEntryType type) {
    return _journalEntries.where((entry) => entry.type == type).toList();
  }

  List<JournalEntry> getEntriesByDateRange(
      DateTime startDate, DateTime endDate) {
    return _journalEntries
        .where((entry) =>
            entry.date.isAfter(startDate.subtract(const Duration(days: 1))) &&
            entry.date.isBefore(endDate.add(const Duration(days: 1))))
        .toList();
  }

  List<JournalEntry> getEntriesBySource(
      String sourceModule, String sourceReference) {
    return _journalEntries
        .where((entry) =>
            entry.sourceModule == sourceModule &&
            entry.sourceReference == sourceReference)
        .toList();
  }

  List<JournalEntry> searchEntries(String query) {
    if (query.isEmpty) return _journalEntries;

    final lowerQuery = query.toLowerCase();
    return _journalEntries
        .where((entry) =>
            entry.entryNumber.toLowerCase().contains(lowerQuery) ||
            entry.description.toLowerCase().contains(lowerQuery) ||
            (entry.sourceModule?.toLowerCase().contains(lowerQuery) ?? false) ||
            (entry.sourceReference?.toLowerCase().contains(lowerQuery) ??
                false))
        .toList();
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
