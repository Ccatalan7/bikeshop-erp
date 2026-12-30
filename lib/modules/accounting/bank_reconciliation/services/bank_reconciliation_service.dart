import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../../shared/services/database_service.dart';
import '../../../../shared/services/gemini_proxy_service.dart';
import '../../models/account.dart';
import '../../utils/bank_ledger_account_policy.dart';
import '../../../hr/services/banco_chile_mailed_statement.dart';
import '../../../hr/services/payroll_bank_statement_parser.dart';
import '../../../hr/services/payroll_statement_extraction_service.dart';
import '../../../hr/services/payroll_statement_veryfi_ocr.dart';
import '../models/bank_reconciliation_models.dart';
import 'bank_reconciliation_advisor.dart';
import 'bank_reconciliation_ai_analyst.dart';
import 'bank_reconciliation_catalog_codec.dart';
import 'bank_reconciliation_matcher.dart';
import 'bank_reconciliation_engine.dart';
import 'bank_review_client.dart' show BankReviewClient;
import 'bank_review_facts.dart';
import 'bank_statement_codec.dart';
import 'bank_statement_account.dart';
import 'bank_statement_keys.dart';
import 'bank_statement_repeats.dart';

export 'bank_statement_codec.dart' show BankReconciliationServiceException;

typedef BankReconciliationRpc = Future<dynamic> Function(
  String functionName,
  Map<String, dynamic> params,
);

/// Another screen saved the conciliation after this one loaded it.
class BankReconciliationDraftConflict implements Exception {
  const BankReconciliationDraftConflict();
}

/// One statement file picked by the operator.
/// A saved conciliation and what the server closed in it. It lives here and
/// not with the models because those are compiled into the server's engine.
class BankReconciliationSavedSession extends BankReconciliationSessionSummary {
  const BankReconciliationSavedSession({
    required super.sessionId,
    required super.statementCount,
    required super.movementCount,
    required super.decidedCount,
    required super.draftRows,
    required super.updatedAt,
    super.draftDecisions,
    super.draftAnalyses,
    super.firstDate,
    super.lastDate,
    super.lastAppliedAt,
    this.automaticCount = 0,
    this.automatic = false,
  });

  /// Movements closed without a person.
  final int automaticCount;

  /// Every statement came from the mail; nobody uploaded it.
  final bool automatic;
}

class BankStatementFileInput {
  const BankStatementFileInput({
    required this.bytes,
    required this.filename,
    this.sourcePath,
    this.mailMessageId,
    this.key,
  });

  final Uint8List bytes;
  final String filename;
  final String? sourcePath;

  /// The mail that brought it: what marks that mail as imported.
  final String? mailMessageId;

  /// The key a person typed for a protected PDF.
  final String? key;

  BankStatementFileInput withKey(String key) => BankStatementFileInput(
        bytes: bytes,
        filename: filename,
        sourcePath: sourcePath,
        mailMessageId: mailMessageId,
        key: key,
      );
}

/// A statement that opens only with a key the company's RUT does not give.
class BankStatementKeyRequired extends BankReconciliationServiceException {
  const BankStatementKeyRequired(this.filename)
      : super('$filename: el PDF pide una clave.');

  final String filename;
}

class _ReadStatement {
  const _ReadStatement({
    required this.file,
    required this.extraction,
    required this.movements,
    required this.sourceType,
    required this.account,
    required this.firstDate,
    required this.lastDate,
    required this.warnings,
    this.period,
    this.openingBalanceClp,
    this.closingBalanceClp,
  });

  final BankStatementFileInput file;
  final PayrollStatementExtractionResult extraction;
  final List<BankStatementMovement> movements;
  final String sourceType;
  final BankStatementAccount account;
  final BankCivilDate? firstDate;
  final BankCivilDate? lastDate;
  final List<String> warnings;
  final BankStatementPeriod? period;
  final int? openingBalanceClp;
  final int? closingBalanceClp;
}

class BankReconciliationService {
  BankReconciliationService({
    required DatabaseService database,
    PayrollBankStatementParser parser = const PayrollBankStatementParser(),
    PayrollStatementVeryfiOcr veryfiOcr = const PayrollStatementVeryfiOcr(),
    BankReconciliationMatcher matcher = const BankReconciliationMatcher(),
    BankReconciliationAdvisor advisor = const BankReconciliationAdvisor(),
    BankReconciliationRpc? rpc,
    BankAiGenerate? aiGenerate,
    Future<String?> Function()? loadCompanyRut,
  })  : _database = database,
        _aiGenerate = aiGenerate,
        _loadCompanyRut = loadCompanyRut,
        _parser = parser,
        _veryfiOcr = veryfiOcr,
        _matcher = matcher,
        _advisor = advisor,
        _rpc = rpc ??
            ((functionName, params) =>
                database.supabase.rpc(functionName, params: params));

  static const parserName = BankStatementCodec.parserName;
  static const parserVersion = BankStatementCodec.parserVersion;

  final DatabaseService _database;
  final PayrollBankStatementParser _parser;
  final PayrollStatementVeryfiOcr _veryfiOcr;
  final BankReconciliationMatcher _matcher;
  final BankReconciliationAdvisor _advisor;
  final BankReconciliationRpc _rpc;
  final BankAiGenerate? _aiGenerate;
  final Future<String?> Function()? _loadCompanyRut;

  /// The model the AI analysis asks: the same one the rest of the ERP uses
  /// for reading with judgement, through the tenant's Gemini proxy.
  static const aiModel = 'gemini-2.5-flash';

  /// Reads the movements nothing explains and proposes, per movement, what
  /// it probably is, what may be missing and the question that would settle
  /// it. Proposals are verified before they reach the review; nothing is
  /// applied. Batches arrive through [onBatch] as they are judged.
  Future<Map<String, BankAiAnalysis>> analyzeWithAi({
    required BankReconciliationPreparedDraft draft,
    required BankReconciliationWorkspaceOptions? options,
    Map<String, String> answers = const <String, String>{},
    Set<String>? rowIds,
    BankAiBatchCallback? onBatch,
  }) async {
    final analyst = BankReconciliationAiAnalyst(
      generate: _aiGenerate ?? _geminiGenerate,
    );
    try {
      return await analyst.analyze(
        draft: draft,
        options: options,
        answers: answers,
        rowIds: rowIds,
        onBatch: onBatch,
      );
    } catch (error) {
      debugPrint('BankReconciliationService AI analysis: $error');
      // Sin saldo también dice RESOURCE_EXHAUSTED, y esperar un minuto no lo
      // arregla: se dice aparte, antes de la rama del límite por minuto.
      if (error is GeminiProxyException && error.isOutOfCredit) {
        throw BankReconciliationServiceException(
          '${error.outOfCreditText} No se cambió nada.',
        );
      }
      final text = error.toString();
      throw BankReconciliationServiceException(
        text.contains('429') || text.contains('RESOURCE_EXHAUSTED')
            ? 'La IA está al límite de consultas por minuto. No se cambió '
                'nada: intenta de nuevo en un minuto.'
            : 'El análisis con IA no respondió. No se cambió nada: puedes '
                'intentar de nuevo.',
      );
    }
  }

  static Future<String> _geminiGenerate({
    required String system,
    required String prompt,
  }) async {
    final result = await GeminiProxyService().generateContent(
      task: AiTask.bankStatement,
      model: aiModel,
      systemInstruction: <String, dynamic>{
        'parts': <Map<String, dynamic>>[
          <String, dynamic>{'text': system},
        ],
      },
      contents: <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'parts': <Map<String, dynamic>>[
            <String, dynamic>{'text': prompt},
          ],
        },
      ],
      // A bounded thought keeps one batch far below the proxy's 150 s.
      generationConfig: const <String, dynamic>{
        'responseMimeType': 'application/json',
        'temperature': 0.2,
        'thinkingConfig': <String, dynamic>{'thinkingBudget': 2048},
      },
    );
    if (result.text.trim().isEmpty) throw StateError('Empty AI response');
    return result.text;
  }

  /// Every direct table read is scoped to the operator's tenant explicitly,
  /// not only by row-level security.
  Future<String> _requireTenantId() async {
    final tenantId = await _database.getTenantId();
    if (tenantId == null || tenantId.trim().isEmpty) {
      throw const BankReconciliationServiceException(
        'No pudimos identificar la empresa de tu sesión.',
      );
    }
    return tenantId;
  }

  Future<List<BankReconciliationAccountOption>> loadBankAccounts() async {
    final tenantId = await _requireTenantId();
    final rows = await _database.supabase
        .from('accounts')
        .select(
          'id, tenant_id, code, name, type, category, parent_id, is_active',
        )
        .eq('tenant_id', tenantId)
        .eq('type', 'asset')
        .eq('is_active', true)
        .order('code', ascending: true);
    final accounts = rows
        .map((raw) => Account.fromJson(Map<String, dynamic>.from(raw)))
        .toList(growable: false);
    final result = <BankReconciliationAccountOption>[];
    for (final account
        in BankLedgerAccountPolicy.activeBankAccounts(accounts)) {
      final id = account.id?.trim() ?? '';
      final code = account.code.trim();
      final name = account.name.trim();
      if (id.isEmpty || code.isEmpty || name.isEmpty) continue;
      result.add(
        BankReconciliationAccountOption(
          accountId: id,
          code: code,
          name: name,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  Future<BankReconciliationWorkspaceOptions> loadWorkspaceOptions({
    required String erpAccountId,
  }) async {
    final tenantId = await _requireTenantId();
    final accountRows = await _database.supabase
        .from('accounts')
        .select('id, code, name, type, category, is_active')
        .eq('tenant_id', tenantId)
        .eq('is_active', true)
        .order('code', ascending: true);
    final methodRows = await _database.supabase
        .from('payment_methods')
        .select('id, code, name, account_id, is_active, usage_scope')
        .eq('tenant_id', tenantId)
        .eq('account_id', erpAccountId)
        .eq('is_active', true)
        .inFilter('usage_scope', const ['outbound', 'both']).order('name',
            ascending: true);
    final supplierRows = await _database.supabase
        .from('suppliers')
        .select('id, name')
        .eq('tenant_id', tenantId)
        .eq('is_active', true)
        .order('name', ascending: true);

    return BankReviewFacts.workspace(
        erpAccountId, accountRows, methodRows, supplierRows);
  }

  Future<BankReconciliationPreparedDraft> prepare({
    required Uint8List bytes,
    required String filename,
    required String erpAccountId,
    String? sourcePath,
    int? statementYear,
    PayrollStatementPreparationProgressCallback? onProgress,
  }) {
    return prepareMany(
      files: <BankStatementFileInput>[
        BankStatementFileInput(
          bytes: bytes,
          filename: filename,
          sourcePath: sourcePath,
        ),
      ],
      erpAccountId: erpAccountId,
      statementYear: statementYear,
      onProgress: onProgress,
    );
  }

  /// Reads one or several statements of the same account and reviews them
  /// together: a card sale of 30 June settled on 2 July is explained across
  /// the two files, and one assignment covers every movement.
  Future<BankReconciliationPreparedDraft> prepareMany({
    required List<BankStatementFileInput> files,
    required String erpAccountId,
    int? statementYear,
    PayrollStatementPreparationProgressCallback? onProgress,
  }) async {
    if (files.isEmpty) {
      throw const BankReconciliationServiceException(
        'Elige al menos una cartola.',
      );
    }
    final extractionService = PayrollStatementExtractionService(
      cloudDocumentTextExtractor: _veryfiOcr.extractText,
    );
    final statements = <_ReadStatement>[];
    final seenFiles = <String>{};
    final unread = <BankReconciliationServiceException>[];
    for (final file in files) {
      final _ReadStatement statement;
      try {
        statement = await _readStatement(
          extractionService,
          file,
          statementYear: statementYear,
          onProgress: onProgress,
        );
      } on BankReconciliationServiceException catch (error) {
        // One file nobody can read does not hold back the others.
        unread.add(error);
        continue;
      }
      if (seenFiles.add(statement.extraction.fileSha256)) {
        statements.add(statement);
      }
    }
    if (statements.isEmpty) throw unread.first;
    return _review(
      unread: <String>[for (final error in unread) error.message],
      statements: <BankStatementEvidence>[
        for (final statement in statements)
          BankStatementEvidence(
            fileSha256: statement.extraction.fileSha256,
            filename: statement.file.filename,
            sourceType: statement.sourceType,
            account: statement.account,
            movements: statement.movements,
            firstDate: statement.firstDate,
            lastDate: statement.lastDate,
            mailMessageId: statement.file.mailMessageId,
            warnings: statement.warnings,
            openingBalanceClp: statement.openingBalanceClp,
            closingBalanceClp: statement.closingBalanceClp,
            periodFrom: _civilDate(statement.period?.from),
            periodTo: _civilDate(statement.period?.to),
          ),
      ],
      erpAccountId: erpAccountId,
    );
  }

  /// Reviews statements already read, from their files or from what an
  /// earlier import saved: one assignment covers every movement.
  Future<BankReconciliationPreparedDraft> _review({
    required List<BankStatementEvidence> statements,
    required String erpAccountId,
    List<String> unread = const <String>[],
  }) async {
    final engine =
        BankReconciliationEngine(matcher: _matcher, advisor: _advisor);
    final dated = statements
        .expand((s) => s.movements)
        .map((m) => m.bookingDate)
        .nonNulls
        .toList()
      ..sort();
    if (dated.isEmpty) {
      return engine
          .review(
              statements: statements,
              unread: unread,
              facts: BankReviewFacts(context: BankReconciliationContext()))
          .draft;
    }

    // The very same account snapshot as the worker, including rows of files
    // not visible in this session. Never infer uniqueness from a failed RPC.
    BankReviewFacts facts;
    try {
      final raw = await _rpc(
          'get_bank_autopilot_facts_v1', {'p_erp_account_id': erpAccountId});
      facts = BankReviewFacts.fromJson(_receiptMap(raw));
      if (facts.fromDate == null || facts.asOf == null) {
        throw const FormatException('missing_window');
      }
    } catch (_) {
      final historical = await loadContext(
          erpAccountId: erpAccountId,
          from: dated.first.addDays(-45),
          to: dated.last.addDays(10));
      return engine
          .review(
            statements: statements,
            unread: [
              ...unread,
              'Sin información completa de la cuenta. Sólo sugerencias.'
            ],
            facts: BankReviewFacts(context: historical, held: {
              for (final statement in statements)
                for (final m in statement.movements)
                  BankReviewFacts.key(statement.fileSha256, m),
            }),
          )
          .draft;
    }
    final outside = dated.first.compareTo(facts.fromDate!) < 0 ||
        dated.last.compareTo(facts.asOf!) > 0;
    if (outside) {
      // Historical imports still have their own candidate catalog. They can
      // be reviewed, but cannot displace the worker's current assignments.
      final historical = await loadContext(
          erpAccountId: erpAccountId,
          from: dated.first.addDays(-45),
          to: dated.last.addDays(10));
      final recent = facts.context;
      facts = BankReviewFacts(
        context: BankReconciliationContext(
          candidates: {
            for (final c in [...historical.candidates, ...recent.candidates])
              c.identity: c
          }.values.toList(),
          reconciledRows: {
            for (final r in [
              ...historical.reconciledRows,
              ...recent.reconciledRows
            ])
              '${r.fileSha256}:${r.sourceRowId}': r
          }.values.toList(),
          payrollLines: historical.payrollLines,
          openInvoices: historical.openInvoices,
          parties: historical.parties,
          decisions: historical.decisions,
          openAdvances: historical.openAdvances,
          rules: recent.rules,
        ),
        options: facts.options,
        terminals: facts.terminals,
        clearing: facts.clearing,
        gaps: facts.gaps,
        statements: facts.statements,
        rowIds: facts.rowIds,
        undone: facts.undone,
        held: {
          ...facts.held,
          for (final statement in statements)
            for (final m in statement.movements)
              if (m.bookingDate != null &&
                  (m.bookingDate!.compareTo(facts.fromDate!) < 0 ||
                      m.bookingDate!.compareTo(facts.asOf!) > 0))
                BankReviewFacts.key(statement.fileSha256, m),
        },
      );
    }
    final existing = facts.statements.map((s) => s.fileSha256).toSet();
    final fresh = statements.any((s) => !existing.contains(s.fileSha256));
    final gaps = fresh
        ? BankStatementGap.between([
            await _previousStatement(
                erpAccountId: erpAccountId,
                first: dated.first,
                except: statements.map((s) => s.fileSha256).toSet()),
            for (final s in statements) s.movements,
          ])
        : const <BankStatementGap>[];
    return engine
        .review(
            statements: statements,
            facts: facts,
            unread: unread,
            additionalGaps: gaps)
        .draft;
  }

  /// The account's last statement before [first], from the rows its import
  /// kept. Empty when there is none, or one reaches that day: those overlap.
  Future<List<BankStatementMovement>> _previousStatement({
    required String erpAccountId,
    required BankCivilDate first,
    required Set<String> except,
  }) async {
    try {
      final tenantId = await _requireTenantId();
      final imports = await _database.supabase
          .from('bank_statement_imports')
          .select('id,file_sha256')
          .eq('tenant_id', tenantId)
          .eq('erp_account_id', erpAccountId);
      final others = <String>[
        for (final item in imports)
          if (!except.contains(item['file_sha256']?.toString()))
            item['id'].toString(),
      ];
      if (others.isEmpty) return const <BankStatementMovement>[];
      final rows = await _database.supabase
          .from('bank_statement_rows')
          .select(
            'import_id,source_row_id,ordinal,booking_date,operation_date,'
            'direction,amount,description,normalized_description,'
            'counterparty_observed,document_number,balance,warning_codes,'
            'source_page,source_page_end,source_line_start,source_line_end',
          )
          .eq('tenant_id', tenantId)
          .inFilter('import_id', others)
          .gte('booking_date', first.addDays(-45).toString())
          .lte('booking_date', first.toString())
          .order('booking_date', ascending: false)
          .limit(600);
      final byImport = <String, List<BankStatementMovement>>{};
      for (final raw in rows) {
        final row = Map<String, dynamic>.from(raw);
        byImport
            .putIfAbsent(row['import_id'].toString(), () => [])
            .add(BankStatementCodec.movementFromRow(row));
      }
      // Newest day first: the first import seen is the last statement.
      final last = byImport.values.firstOrNull;
      if (last == null || last.first.bookingDate == first) {
        return const <BankStatementMovement>[];
      }
      return last;
    } catch (error) {
      // Only the notice of a missing statement is lost.
      debugPrint('BankReconciliationService previous statement: $error');
      return const <BankStatementMovement>[];
    }
  }

  /// Which movements an earlier review settled: the rows of this statement
  /// it decided, and those an overlapping statement of the account did.
  @visibleForTesting
  static Map<String, BankSettledMovement> settledMovements(
    List<(BankStatementMovement, String, int)> entries,
    List<BankReconciledRow> reconciled, {
    Set<String> mailed = const <String>{},
  }) =>
      BankReconciliationEngine.settledMovements(entries, reconciled,
          mailed: mailed);

  Future<_ReadStatement> _readStatement(
    PayrollStatementExtractionService extractionService,
    BankStatementFileInput file, {
    required int? statementYear,
    required PayrollStatementPreparationProgressCallback? onProgress,
  }) async {
    PayrollStatementExtractionResult extraction;
    var keys = <String>[if (file.key case final key?) key.trim()];
    Future<PayrollStatementExtractionResult> read({bool ocr = false}) =>
        extractionService.extract(
          bytes: file.bytes,
          filename: file.filename,
          sourcePath: file.sourcePath,
          forceImageOcrForPdf: ocr,
          keys: keys,
          onProgress: onProgress,
        );
    try {
      try {
        extraction = await read();
      } on PayrollStatementKeyRequired {
        // Only a protected file asks for the company's record.
        keys = <String>[...keys, ...bankStatementKeysFor(await _companyRut())];
        extraction = await read();
      }
    } on PayrollStatementKeyRequired {
      throw BankStatementKeyRequired(file.filename);
    } on PayrollStatementExtractionException catch (error) {
      throw BankReconciliationServiceException(
        '${file.filename}: ${error.message}',
      );
    }

    var year = statementYear ?? _inferStatementYear(extraction);
    year ??= DateTime.now().year;
    var parsed = _parser.parsePages(
      extraction.pages.map((page) => page.text).toList(growable: false),
      statementYear: year,
    );
    if (extraction.inputKind == PayrollStatementInputKind.pdf &&
        extraction.method == PayrollStatementExtractionMethod.embeddedPdfText &&
        parsed.rows.isEmpty &&
        !parsed.hasNoMovements) {
      try {
        extraction = await read(ocr: true);
      } on PayrollStatementExtractionException catch (error) {
        throw BankReconciliationServiceException(
          '${file.filename}: ${error.message}',
        );
      }
      parsed = _parser.parsePages(
        extraction.pages.map((page) => page.text).toList(growable: false),
        statementYear: year,
      );
    }
    if (extraction.needsImageOcr ||
        (parsed.rows.isEmpty && !parsed.hasNoMovements)) {
      throw BankReconciliationServiceException(
        '${file.filename}: no se reconocieron movimientos bancarios '
        'revisables.',
      );
    }
    final movements = BankStatementCodec.mapMovements(parsed.rows);
    final dated = movements
        .map((movement) => movement.bookingDate)
        .whereType<BankCivilDate>()
        .toList(growable: false)
      ..sort();
    return _ReadStatement(
      period: BankStatementPeriod.find(
          extraction.pages.map((page) => page.text).toList()),
      file: file,
      extraction: extraction,
      movements: movements,
      sourceType: _sourceType(extraction),
      account: BankStatementAccount.read(
        extraction.pages.take(2).map((page) => page.text).join('\n'),
      ),
      firstDate: dated.isEmpty ? null : dated.first,
      lastDate: dated.isEmpty ? null : dated.last,
      warnings: <String>[
        ...extraction.warnings,
        ...parsed.warnings.map((warning) => warning.message),
      ],
      openingBalanceClp: parsed.openingBalanceClp,
      closingBalanceClp: parsed.closingBalanceClp,
    );
  }

  /// The account holder's RUT, as the company's record has it.
  Future<String?> _companyRut() async {
    final load = _loadCompanyRut;
    if (load != null) return load();
    final tenantId = await _requireTenantId();
    final company = await _database.supabase
        .from('companies')
        .select('tax_id, rut')
        .eq('tenant_id', tenantId)
        .eq('is_default', true)
        .limit(1)
        .maybeSingle();
    final rut = '${company?['tax_id'] ?? ''}'.trim();
    return rut.isNotEmpty ? rut : company?['rut'] as String?;
  }

  Future<List<BankReconciliationCandidate>> loadCandidates({
    required String erpAccountId,
    required BankCivilDate from,
    required BankCivilDate to,
  }) async {
    final context = await loadContext(
      erpAccountId: erpAccountId,
      from: from,
      to: to,
    );
    return context.candidates;
  }

  /// Candidates plus what explains an unregistered movement: unpaid payroll,
  /// open invoices, counterparties and earlier decisions.
  Future<BankReconciliationContext> loadContext({
    required String erpAccountId,
    required BankCivilDate from,
    required BankCivilDate to,
  }) async {
    final raw = await _rpc(
      'get_bank_reconciliation_candidates_v2',
      <String, dynamic>{
        'p_erp_account_id': erpAccountId,
        'p_from_date': from.toString(),
        'p_to_date': to.toString(),
      },
    );
    final context = const BankReconciliationCatalogCodec().context(raw);
    return context.copyWith(rules: await loadRules());
  }

  /// The company's rules for statement lines by their words. Without them
  /// the review still works on the shared merchant table.
  Future<List<BankReconciliationRule>> loadRules() async {
    try {
      final tenantId = await _requireTenantId();
      final rows = await _database.supabase
          .from('bank_reconciliation_rules')
          .select('id,pattern,direction,action,account_id,description')
          .eq('tenant_id', tenantId);
      return <BankReconciliationRule>[
        for (final row in rows) ruleFromRow(Map<String, dynamic>.from(row)),
      ];
    } catch (error) {
      debugPrint('BankReconciliationService rules: $error');
      return const <BankReconciliationRule>[];
    }
  }

  static BankReconciliationRule ruleFromRow(Map<String, dynamic> row) =>
      BankReviewFacts.ruleFromRow(row);

  /// Teaches the company rule for lines with [pattern]; the same text again
  /// replaces it.
  Future<BankReconciliationRule> saveRule({
    required String pattern,
    required BankMovementDirection direction,
    required BankReconciliationActionKind action,
    required String accountId,
    required String description,
  }) async {
    final raw = await _rpc(
      'save_bank_reconciliation_rule_v1',
      <String, dynamic>{
        'p_pattern': pattern,
        'p_direction':
            direction == BankMovementDirection.credit ? 'credit' : 'debit',
        'p_action': action == BankReconciliationActionKind.createExpense
            ? 'create_expense'
            : 'post_journal',
        'p_account_id': accountId,
        'p_description': description,
      },
    );
    return ruleFromRow(_receiptMap(raw));
  }

  Future<BankStatementImportReceipt> createImport({
    required BankReconciliationPreparedDraft draft,
    required String erpAccountId,
    String? operationKey,
  }) async {
    final key = operationKey ?? const Uuid().v4();
    final raw = await _rpc(
      'save_bank_statement_import_v1',
      <String, dynamic>{
        'p_operation_key': key,
        'p_erp_account_id': erpAccountId,
        for (final entry in BankStatementCodec.importPayload(draft).entries)
          'p_${entry.key}': entry.value,
      },
    );
    final receipt = _receiptMap(raw);
    // The server keys rows by the file's own row id; the review keys them by
    // the id made unique across statements.
    final draftIdByPersisted = <String, String>{
      for (final row in draft.rows)
        row.movement.persistedRowId: row.movement.sourceRowId,
    };
    final rowMap = <String, String>{};
    final rows = receipt['rows'];
    if (rows is List) {
      for (final item in rows.whereType<Map>()) {
        final source = item['source_row_id']?.toString() ?? '';
        final id = item['row_id']?.toString() ?? '';
        final draftId = draftIdByPersisted[source];
        if (draftId != null && id.isNotEmpty) rowMap[draftId] = id;
      }
    }
    if (rowMap.length != draft.rows.length) {
      throw const BankReconciliationServiceException(
        'El servidor no confirmó todas las filas importadas.',
      );
    }
    final confirmed = BankStatementImportReceipt(
      importId: _requiredText(receipt, 'import_id'),
      revision: _requiredInt(receipt, 'revision'),
      rowIdsBySourceRowId: rowMap,
      replayed: receipt['replayed'] == true,
    );
    BankReviewClient.changes.value++;
    return confirmed;
  }

  /// Registers the conciliation these imports belong to, or opens the one
  /// they already joined, with its saved draft.
  Future<BankReconciliationSession> openSession({
    required String erpAccountId,
    required List<String> importIds,
  }) async {
    final raw = await _rpc(
      'open_bank_reconciliation_session_v1',
      <String, dynamic>{
        'p_erp_account_id': erpAccountId,
        'p_import_ids': importIds,
      },
    );
    final receipt = _receiptMap(raw);
    final draft = receipt['draft'];
    return BankReconciliationSession(
      sessionId: _requiredText(receipt, 'session_id'),
      revision: _requiredInt(receipt, 'revision'),
      draft: draft is Map ? Map<String, dynamic>.from(draft) : const {},
      created: receipt['created'] == true,
    );
  }

  /// Saves the draft over [revision]; another screen's newer save is never
  /// overwritten ([BankReconciliationDraftConflict]).
  Future<int> saveSessionDraft({
    required String sessionId,
    required int revision,
    required Map<String, dynamic> draft,
  }) async {
    final dynamic raw;
    try {
      raw = await _rpc(
        'save_bank_reconciliation_session_draft_v1',
        <String, dynamic>{
          'p_session_id': sessionId,
          'p_expected_revision': revision,
          'p_draft': draft,
        },
      );
    } catch (error) {
      if (error.toString().contains('bank_reconciliation_draft_conflict')) {
        throw const BankReconciliationDraftConflict();
      }
      rethrow;
    }
    return _requiredInt(_receiptMap(raw), 'revision');
  }

  /// The account's saved conciliations, newest first.
  Future<List<BankReconciliationSessionSummary>> listSessions({
    required String erpAccountId,
  }) async {
    final raw = await _rpc(
      'list_bank_reconciliation_sessions_v1',
      <String, dynamic>{'p_erp_account_id': erpAccountId},
    );
    final items = raw is List ? raw : const <Object?>[];
    return <BankReconciliationSavedSession>[
      for (final item in items.whereType<Map>())
        BankReconciliationSavedSession(
          sessionId: item['session_id'].toString(),
          statementCount: _intOf(item['statement_count']) ?? 0,
          movementCount: _intOf(item['movement_count']) ?? 0,
          decidedCount: _intOf(item['decided_count']) ?? 0,
          draftRows: _intOf(item['draft_rows']) ?? 0,
          draftDecisions: _intOf(item['draft_decisions']) ?? 0,
          draftAnalyses: _intOf(item['draft_analyses']) ?? 0,
          automaticCount: _intOf(item['automatic_count']) ?? 0,
          automatic: item['automatic'] == true,
          updatedAt: DateTime.tryParse(item['updated_at']?.toString() ?? '')
                  ?.toLocal() ??
              DateTime.now(),
          firstDate: _civilDate(item['first_date']),
          lastDate: _civilDate(item['last_date']),
          lastAppliedAt:
              DateTime.tryParse(item['last_applied_at']?.toString() ?? '')
                  ?.toLocal(),
        ),
    ];
  }

  /// Rebuilds a saved conciliation from the rows its imports kept — the
  /// files are never stored — and reviews it against today's ERP: what was
  /// applied shows as settled, the rest is decided again from the draft.
  Future<BankReconciliationResumedSession> resumeSession({
    required String sessionId,
    required String erpAccountId,
  }) async {
    final tenantId = await _requireTenantId();
    final imports = await _database.supabase
        .from('bank_statement_imports')
        .select('id,file_sha256,account_fingerprint,source_metadata,revision')
        .eq('tenant_id', tenantId)
        .eq('erp_account_id', erpAccountId)
        .eq('session_id', sessionId)
        .order('created_at', ascending: true);
    if (imports.isEmpty) {
      throw const BankReconciliationServiceException(
        'Esta conciliación no tiene cartolas guardadas.',
      );
    }
    final importIds = <String>[
      for (final item in imports) item['id'].toString(),
    ];
    final rows = <Map<String, dynamic>>[];
    const page = 1000;
    for (var from = 0;; from += page) {
      final batch = await _database.supabase
          .from('bank_statement_rows')
          .select(
            'id,import_id,source_row_id,ordinal,booking_date,operation_date,'
            'direction,amount,description,normalized_description,'
            'counterparty_observed,document_number,balance,warning_codes,'
            'source_page,source_page_end,source_line_start,source_line_end',
          )
          .eq('tenant_id', tenantId)
          .inFilter('import_id', importIds)
          .order('id', ascending: true)
          .range(from, from + page - 1);
      rows.addAll(batch.map(Map<String, dynamic>.from));
      if (batch.length < page) break;
    }
    final multiple = imports.length > 1;
    final evidence = <BankStatementEvidence>[];
    final receipts = <String, BankStatementImportReceipt>{};
    for (final item in imports) {
      final importId = item['id'].toString();
      final sha = item['file_sha256'].toString();
      final metadata = item['source_metadata'];
      final own = rows.where((row) => row['import_id'].toString() == importId);
      final movements = <BankStatementMovement>[
        for (final row in own) BankStatementCodec.movementFromRow(row),
      ];
      final dated = movements
          .map((movement) => movement.bookingDate)
          .whereType<BankCivilDate>()
          .toList(growable: false)
        ..sort();
      evidence.add(BankStatementEvidence(
        fileSha256: sha,
        filename: dated.isEmpty
            ? 'Cartola guardada'
            : 'Cartola ${_dayMonthYear(dated.first)} – '
                '${_dayMonthYear(dated.last)}',
        sourceType: metadata is Map
            ? metadata['source_type']?.toString() ?? 'pdf_text'
            : 'pdf_text',
        account: BankStatementAccount(
          fingerprint: item['account_fingerprint']?.toString(),
          ending:
              metadata is Map ? metadata['account_ending']?.toString() : null,
        ),
        movements: movements,
        firstDate: dated.isEmpty ? null : dated.first,
        lastDate: dated.isEmpty ? null : dated.last,
        mailMessageId:
            metadata is Map ? metadata['mail_message_id']?.toString() : null,
        periodFrom:
            metadata is Map ? _civilDate(metadata['period_from']) : null,
        periodTo: metadata is Map ? _civilDate(metadata['period_to']) : null,
        openingBalanceClp:
            metadata is Map ? _intOf(metadata['opening_balance']) : null,
        closingBalanceClp:
            metadata is Map ? _intOf(metadata['closing_balance']) : null,
      ));
      receipts[sha] = BankStatementImportReceipt(
        importId: importId,
        revision: _intOf(item['revision']) ?? 1,
        rowIdsBySourceRowId: <String, String>{
          for (final row in own)
            multiple
                ? '${sha.substring(0, 12)}:${row['source_row_id']}'
                : row['source_row_id'].toString(): row['id'].toString(),
        },
        replayed: true,
      );
    }
    final draft = await _review(
      statements: evidence,
      erpAccountId: erpAccountId,
    );
    final session = await openSession(
      erpAccountId: erpAccountId,
      importIds: importIds,
    );
    return BankReconciliationResumedSession(
      draft: draft,
      session: session,
      importReceipts: receipts,
    );
  }

  static String _dayMonthYear(BankCivilDate date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<BankReconciliationApplyReceipt> apply({
    required BankReconciliationPreparedDraft draft,
    required BankStatementImportReceipt importReceipt,
    String? operationKey,
  }) async {
    final actions = BankStatementCodec.actions(
        draft.rows, importReceipt.rowIdsBySourceRowId);
    // v3 is v2 plus paying Nómina salaries in the same transaction.
    final dynamic raw;
    try {
      raw = await _rpc(
        'apply_bank_reconciliation_actions_v3',
        <String, dynamic>{
          'p_import_id': importReceipt.importId,
          'p_expected_revision': importReceipt.revision,
          'p_operation_key': operationKey ?? const Uuid().v4(),
          'p_actions': actions,
        },
      );
    } catch (error) {
      final message = _payrollFailureMessage(error.toString());
      if (message == null) rethrow;
      throw BankReconciliationServiceException(message);
    }
    final receipt = _receiptMap(raw);
    final confirmed = BankReconciliationApplyReceipt(
      importId: _requiredText(receipt, 'import_id'),
      revision: _requiredInt(receipt, 'revision'),
      status: _requiredText(receipt, 'status'),
      allocationCount: _requiredInt(receipt, 'allocation_count'),
      replayed: receipt['replayed'] == true,
      createdExpenseCount: _intOf(receipt['created_expense_count']) ?? 0,
      createdJournalCount: _intOf(receipt['created_journal_count']) ?? 0,
      payrollPaymentCount: _intOf(receipt['payroll_payment_count']) ?? 0,
    );
    BankReviewClient.changes.value++;
    return confirmed;
  }

  /// What the operator can do when Nómina refused to pay a salary. Nothing
  /// was saved: the apply is one transaction.
  static String? _payrollFailureMessage(String error) {
    if (error.contains('bank_reconciliation_payroll_line_changed') ||
        error.contains('payroll_payment_version_conflict') ||
        error.contains('payroll_voucher_lifecycle_version_conflict') ||
        error.contains('payroll_voucher_is_not_a_draft') ||
        error.contains('payroll_expense_payment_exceeds_line_balance') ||
        error.contains('Los movimientos exceden el saldo')) {
      return 'Un sueldo cambió en Nómina después de preparar la revisión '
          '(se pagó, se editó o se confirmó la semana). No se guardó nada: '
          'vuelve a subir las cartolas para ver lo que Nómina debe hoy.';
    }
    if (error.contains('bank_reconciliation_payroll_access_required') ||
        error.contains('Payroll access denied')) {
      return 'Tu usuario no puede pagar sueldos. No se guardó nada: pide '
          'acceso a Nómina o deja esas transferencias pendientes.';
    }
    if (error.contains('bank_reconciliation_payroll_advance_invalid')) {
      return 'Un anticipo de esta revisión ya se aplicó o cambió en Nómina. '
          'No se guardó nada: vuelve a subir las cartolas.';
    }
    if (error.contains('bank_reconciliation_payroll_method_invalid')) {
      return 'La cuenta no tiene un medio de pago «Transferencia» activo. '
          'No se guardó nada: créalo en Métodos de pago y vuelve a intentar.';
    }
    if (error.contains('debe registrarse como anticipo')) {
      return 'Nómina no acepta un sueldo pagado antes de cerrar su semana: '
          'regístralo como anticipo en Nómina. No se guardó nada.';
    }
    if (error.contains('bank_reconciliation_payroll')) {
      return 'Nómina no pudo registrar un sueldo de esta revisión. No se '
          'guardó nada; revisa esos movimientos o págalos en Nómina.';
    }
    if (error.contains('bank_reconciliation_split_total_mismatch')) {
      return 'Las partes de un movimiento dividido no suman lo mismo que el '
          'movimiento. No se guardó nada: corrige los montos.';
    }
    if (error.contains('bank_reconciliation_split_supplier_invalid')) {
      return 'Un proveedor elegido en un movimiento dividido ya no existe. '
          'No se guardó nada: elige otro o déjalo en blanco.';
    }
    if (error.contains('bank_reconciliation_split_expense_needs_debit')) {
      return 'Un abono no se registra como gasto. No se guardó nada: usa una '
          'cuenta que no sea de gasto para esa parte.';
    }
    if (error.contains('bank_reconciliation_row_already_decided') ||
        error.contains('bank_reconciliation_revision_conflict')) {
      return 'Esta cartola se aplicó en otra revisión mientras tenías ésta '
          'abierta. No se guardó nada: vuelve a subirla para ver lo que '
          'queda pendiente.';
    }
    if (error.contains('bank_reconciliation_row_settled_elsewhere') ||
        error.contains('bank_reconciliation_settled_elsewhere_unproven') ||
        error.contains('bank_reconciliation_target_already_linked')) {
      return 'Un movimiento u operación de esta revisión ya quedó conciliado '
          'en otra cartola. No se guardó nada: vuelve a subir las cartolas '
          'y aparecerá como ya conciliado.';
    }
    return null;
  }

  BankCivilDate? _civilDate(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null ? null : BankCivilDate.fromDateTime(parsed);
  }

  int? _inferStatementYear(PayrollStatementExtractionResult extraction) {
    final counts = <int, int>{};
    final pattern = RegExp(r'\b(20\d{2})\b');
    for (final page in extraction.pages) {
      for (final match in pattern.allMatches(page.text)) {
        final year = int.tryParse(match.group(1)!);
        if (year != null) {
          counts.update(year, (count) => count + 1, ifAbsent: () => 1);
        }
      }
    }
    if (counts.isEmpty) return null;
    final ranked = counts.entries.toList()
      ..sort((left, right) => right.value.compareTo(left.value));
    return ranked.first.key;
  }

  String _sourceType(PayrollStatementExtractionResult extraction) {
    if (extraction.inputKind == PayrollStatementInputKind.image) {
      return 'image_ocr';
    }
    return extraction.method == PayrollStatementExtractionMethod.embeddedPdfText
        ? 'pdf_text'
        : 'pdf_ocr';
  }

  Map<String, dynamic> _receiptMap(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    throw const BankReconciliationServiceException(
      'El servidor respondió sin un comprobante válido.',
    );
  }

  String _requiredText(Map<String, dynamic> value, String key) {
    final text = value[key]?.toString().trim() ?? '';
    if (text.isEmpty) {
      throw const BankReconciliationServiceException(
        'El comprobante del servidor está incompleto.',
      );
    }
    return text;
  }

  int _requiredInt(Map<String, dynamic> value, String key) {
    final result = _intOf(value[key]);
    if (result == null) {
      throw const BankReconciliationServiceException(
        'El comprobante del servidor está incompleto.',
      );
    }
    return result;
  }

  int? _intOf(dynamic value) {
    if (value is num) return value.round();
    return int.tryParse(value?.toString() ?? '');
  }
}
