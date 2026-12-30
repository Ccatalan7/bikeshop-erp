import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../../shared/services/database_service.dart';

typedef BankReviewJson = Map<String, dynamic>;
typedef BankReviewRpc = Future<dynamic> Function(
    String name, BankReviewJson params);

class BankDestination {
  const BankDestination({required this.sessionId, required this.accountId});
  final String sessionId;
  final String accountId;
}

class BankSavedRule {
  const BankSavedRule({
    required this.id,
    required this.pattern,
    required this.account,
    required this.createdAt,
  });
  final String id;
  final String pattern;
  final String account;
  final DateTime createdAt;
}

class BankRowStatus {
  const BankRowStatus({
    required this.rowId,
    required this.importId,
    this.automatic = false,
    this.automaticStatement = false,
    this.canUndo = false,
    this.undone = false,
    this.heldByPerson = false,
    this.settledElsewhere = false,
    this.evidence,
    this.closeKind,
    this.actionKind,
    this.undoneBy,
    this.undoneAt,
    this.question,
  });

  final String rowId, importId;

  /// The server brought this statement from the mail; nobody uploaded it.
  final bool automaticStatement;
  final bool automatic, canUndo, undone, heldByPerson, settledElsewhere;
  final String? evidence, closeKind, actionKind, undoneBy;
  final DateTime? undoneAt;
  final BankReviewJson? question;

  factory BankRowStatus.fromJson(BankReviewJson row,
      {bool automaticStatement = false}) {
    final question = row['question'];
    final undone = row['undone'] == true;
    return BankRowStatus(
      rowId: row['row_id'] as String,
      importId: row['import_id'] as String,
      automatic: row['automatic'] == true,
      automaticStatement: automaticStatement,
      canUndo: row['can_undo'] == true,
      undone: undone,
      heldByPerson: row['held_by_person'] == true,
      settledElsewhere: row['settled_elsewhere'] == true,
      evidence: row['evidence'] as String?,
      closeKind: row['close_kind'] as String?,
      actionKind: row['action_kind'] as String?,
      undoneBy: undone ? row['undone_by_name'] as String? : null,
      undoneAt:
          undone ? DateTime.tryParse(row['undone_at']?.toString() ?? '') : null,
      question: question is Map ? BankReviewJson.from(question) : null,
    );
  }
}

/// Read models used by the two screens. The server owns the option payloads.
/// Resolving a route checks the tenant again, even for an id from Hoy.
class BankReviewClient {
  BankReviewClient(
      {DatabaseService? database, BankReviewRpc? rpc, String? operationScope})
      : _db = database,
        _rpc = rpc,
        _operationScope = operationScope;

  /// También para «Hoy» cuando se responde desde Conciliación.
  static final changes = ValueNotifier<int>(0);

  final DatabaseService? _db;
  final BankReviewRpc? _rpc;
  final String? _operationScope;
  final _requests = <String, Future<BankReviewJson>>{};
  final _retry = <String, String>{};

  Future<String> _tenant() async {
    final tenant = await _db!.getTenantId();
    if (tenant == null || tenant.trim().isEmpty) {
      throw StateError('bank_tenant_required');
    }
    return tenant;
  }

  Future<dynamic> _call(String name, BankReviewJson args) async {
    final rpc = _rpc;
    return rpc != null
        ? rpc(name, args)
        : _db!.supabase.rpc(name, params: args);
  }

  /// Only the opaque key survives a lost reply. Neither amounts, options,
  /// names nor question text are persisted on the device.
  Future<BankReviewJson> _send(String command, BankReviewJson args) {
    final identity = jsonEncode([command, args]);
    return _requests.putIfAbsent(
        identity,
        () => _issue(identity, command, args).whenComplete(() {
              _requests.remove(identity);
            }));
  }

  Future<BankReviewJson> _issue(
      String identity, String command, BankReviewJson args) async {
    final db = _db;
    final scope = db == null
        ? _operationScope
        : '${await _tenant()}:${db.supabase.auth.currentUser?.id}';
    final key = 'bank.touch.${sha256.convert(utf8.encode(jsonEncode([
          scope,
          identity
        ])))}';
    final store = scope == null ? null : await SharedPreferences.getInstance();
    final operation = store == null
        ? _retry.putIfAbsent(key, () => const Uuid().v4())
        : store.getString(key) ?? const Uuid().v4();
    if (store != null && store.getString(key) != operation) {
      if (!await store.setString(key, operation)) {
        throw StateError('bank_retry_unavailable');
      }
    }
    final raw = await _call(command, {...args, 'p_operation_key': operation});
    if (raw is! Map || raw.isEmpty) {
      throw const FormatException('bank_receipt_missing');
    }
    final receipt = BankReviewJson.from(raw);
    _retry.remove(key);
    if (store != null && store.getString(key) == operation) {
      // A confirmed posting must never turn into an error because of a local
      // cache failure. Replaying a retained key returns the same receipt.
      try {
        await store.remove(key);
      } catch (_) {}
    }
    changes.value++;
    return receipt;
  }

  Future<BankReviewJson> answer(String rowId, int option, String version) =>
      _send('answer_bank_question_v1',
          {'p_row_id': rowId, 'p_option': option, 'p_version': version});

  Future<BankReviewJson> undo(String rowId) =>
      _send('undo_bank_reconciliation_v1', {
        'p_row_id': rowId,
        'p_reason': 'Corrección de conciliación',
      });

  Future<BankDestination?> resolve(
      {String? rowId, String? sessionId, String? importId}) async {
    final tenant = await _tenant();
    final db = _db!.supabase;
    if (rowId != null) {
      final row = await db
          .from('bank_statement_rows')
          .select('import_id')
          .eq('tenant_id', tenant)
          .eq('id', rowId)
          .maybeSingle();
      if (row == null) return null;
      importId = row['import_id'] as String;
    }
    if (importId == null && sessionId == null) return null;
    final imports = await db
        .from('bank_statement_imports')
        .select('session_id,erp_account_id')
        .eq('tenant_id', tenant)
        .eq(importId == null ? 'session_id' : 'id', importId ?? sessionId!)
        .limit(1);
    if (imports.isEmpty) return null;
    final id = imports.first['session_id'];
    if (id is! String || (sessionId != null && sessionId != id)) return null;
    return BankDestination(
        sessionId: id, accountId: imports.first['erp_account_id'] as String);
  }

  Future<Map<String, BankRowStatus>> status(List<String> importIds) async {
    if (importIds.isEmpty) return {};
    final response =
        await _call('get_bank_autopilot_v1', {'p_import_ids': importIds});
    if (response is! Map || response['rows'] is! List) {
      throw const FormatException('bank_rows_missing');
    }
    final fromMail = response['automatic_imports'];
    final result = <String, BankRowStatus>{};
    for (final item in response['rows'] as List) {
      final row = BankReviewJson.from(item as Map);
      final status = BankRowStatus.fromJson(row,
          automaticStatement:
              fromMail is List && fromMail.contains(row['import_id']));
      if (importIds.contains(status.importId)) result[status.rowId] = status;
    }
    return result;
  }

  Future<bool> changed(Map<String, int> revisions) async {
    if (revisions.isEmpty) return false;
    final rows = await _db!.supabase
        .from('bank_statement_imports')
        .select('id,revision')
        .eq('tenant_id', await _tenant())
        .inFilter('id', revisions.keys.toList());
    return rows.length != revisions.length ||
        rows.any((r) => revisions[r['id']] != r['revision']);
  }

  Future<List<BankSavedRule>> rules() async {
    final tenant = await _tenant();
    final db = _db!.supabase;
    final rows = await db
        .from('bank_reconciliation_rules')
        .select('id,pattern,account_id,created_at')
        .eq('tenant_id', tenant)
        .order('created_at', ascending: false)
        .order('id', ascending: true);
    if (rows.isEmpty) return const [];
    final accounts = await db
        .from('accounts')
        .select('id,name')
        .eq('tenant_id', tenant)
        .inFilter(
            'id', rows.map((r) => r['account_id'] as String).toSet().toList());
    final names = {for (final a in accounts) a['id']: a['name'] as String};
    return [
      for (final row in rows)
        BankSavedRule(
          id: row['id'] as String,
          pattern: row['pattern'] as String,
          account: names[row['account_id']] ?? 'Cuenta sin identificar',
          createdAt: DateTime.parse(row['created_at'] as String),
        ),
    ];
  }

  Future<void> deleteRule(String id) async {
    await _call('delete_bank_reconciliation_rule_v1', {'p_rule_id': id});
  }
}

/// Only change the presentation of uppercase bank text. A truncated last
/// word stays truncated, and a document number retains its original case.
String bankDisplayTitle(String raw) {
  final text = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  return text.replaceAllMapped(
      RegExp(r'[A-ZÁÉÍÓÚÜÑ]{2,}(?:[-’\x27][A-ZÁÉÍÓÚÜÑ]+)*'), (m) {
    final word = m[0]!;
    if (const {
          'IVA',
          'AFP',
          'SII',
          'POS',
          'RUT',
          'CLP',
          'USD',
          'ATM',
          'SPA',
          'SA',
          'EIRL',
          'LTDA',
          'FV',
          'FC'
        }.contains(word) ||
        (m.start > 0 && RegExp('[a-záéíóúüñ]').hasMatch(text[m.start - 1])) ||
        (m.end < text.length &&
            RegExp('[a-záéíóúüñ0-9]').hasMatch(text[m.end]))) {
      return word;
    }
    if (m.start > 0 &&
        const {
          'DE',
          'DEL',
          'AL',
          'LA',
          'EL',
          'LAS',
          'LOS',
          'EN',
          'POR',
          'PARA',
          'CON'
        }.contains(word)) {
      return word.toLowerCase();
    }
    return word.splitMapJoin(RegExp(r"[-’']"),
        onNonMatch: (s) =>
            s.isEmpty ? s : '${s[0]}${s.substring(1).toLowerCase()}');
  });
}

String bankPeriod(String? from, String? to) {
  final start = DateTime.tryParse(from ?? '');
  final end = DateTime.tryParse(to ?? '');
  if (start == null || end == null || end.isBefore(start)) return '';
  const months = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sept',
    'oct',
    'nov',
    'dic'
  ];
  final years = start.year != end.year;
  String date(DateTime d) =>
      '${d.day} ${months[d.month - 1]}${years ? ' ${d.year}' : ''}';
  if (date(start) == date(end)) return date(end);
  return '${years || start.month != end.month ? date(start) : start.day} al ${date(end)}';
}

String bankMoney(num amount, {String? direction}) {
  final sign = switch (direction) {
    'debit' => '−',
    'credit' => '+',
    _ => amount < 0 ? '−' : ''
  };
  final digits = amount
      .abs()
      .round()
      .toString()
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.');
  return '$sign\$$digits';
}
