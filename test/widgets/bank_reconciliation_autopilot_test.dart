import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:vinabike_erp/modules/accounting/bank_reconciliation/models/bank_reconciliation_models.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_reconciliation_service.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/services/bank_review_client.dart';
import 'package:vinabike_erp/modules/accounting/pages/bank_reconciliation_page.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/modules/messaging/providers/chat_provider.dart';
import 'package:vinabike_erp/modules/settings/services/appearance_service.dart';
import 'package:vinabike_erp/shared/services/navigation_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

const _from = BankCivilDate(2026, 12, 1);
const _to = BankCivilDate(2026, 12, 16);
const _evidence = 'Desde Tarjetas por recibir · 1 dic';
const _first = 'FV-00301 · Cliente Mayorista de la Zona Norte · 15/12';
const _second = 'FV-00302 · Cliente Mostrador · 16/12';
final _sha = 'a' * 64;

Finder _key(String name) => find.byKey(ValueKey('bank-reconciliation-$name'));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _checkFrame(WidgetTester tester) {
  expect(find.byType(ErrorWidget), findsNothing);
  expect(tester.takeException(), isNull);
}

class _Review extends BankReviewClient {
  bool undone = false;
  Completer<void>? refreshing;
  bool feeClosed = false;
  bool looked = true;
  bool unavailable = false;
  bool missing = false;

  /// Cómo se resolvió el que ya está conciliado.
  String closedBy = 'post_journal';
  final saved = <Map<String, dynamic>>[];
  final resumed = <String>[];

  BankReconciliationPreparedDraft draft() {
    final sale = BankReconciliationCandidate(
      targetKind: BankReconciliationTargetKind.salesPayment,
      targetId: 'sale',
      direction: BankMovementDirection.credit,
      amountClp: 58000,
      occurredOn: _to,
      label: 'Venta FV-00302',
      documentNumber: 'FV-00302',
    );
    // The local engine found a single sale. The server saw another
    // possible sale in the meantime and has a question for the same row.
    final proposal = BankReconciliationProposal(
      sourceRowId: 'transfer',
      matchKind: BankReconciliationMatchKind.direct,
      confidence: BankReconciliationConfidence.high,
      selectedForReview: true,
      allocations: [
        BankReconciliationAllocationDraft(
            candidate: sale, bankAmountClp: 58000),
      ],
      reasons: const ['Monto y fecha'],
    );
    BankReconciliationRowDraft row(
        String id, int ordinal, String description, int amount, int balance,
        {String? settled}) {
      return BankReconciliationRowDraft(
        movement: BankStatementMovement(
          sourceRowId: id,
          ordinal: ordinal,
          bookingDate: ordinal == 1 ? _from : _to,
          direction: amount < 0
              ? BankMovementDirection.debit
              : BankMovementDirection.credit,
          amountClp: amount.abs(),
          balanceClp: balance,
          description: description,
          normalizedDescription: description.toLowerCase(),
          sourcePage: 1,
          sourceLineStart: ordinal,
          sourceLineEnd: ordinal,
        ),
        proposals: [if (id == 'transfer') proposal],
        settled: settled == null
            ? null
            : BankSettledMovement(
                sameStatement: true,
                summary: settled,
                disposition: BankReconciliationDisposition.reconciled,
                decidedOn: _to,
              ),
      );
    }

    return BankReconciliationPreparedDraft(
      fileSha256: _sha,
      filename: 'Cartola diciembre.pdf',
      sourceType: 'pdf_text',
      parserName: 'test',
      parserVersion: '1',
      rows: [
        row('card', 1, 'ABONO DE TARJETAS', 5500, 105500,
            settled: undone ? null : 'Asiento de abono de tarjetas'),
        row('fee', 2, 'PAGO SERVICIO NUBE', -33500, 72000,
            settled: feeClosed ? 'Asiento de servicios digitales' : null),
        row('transfer', 3, 'TRASPASO DE CLIENTE MAYORISTA', 58000, 130000),
      ],
      candidateCatalog: [sale],
      sources: [
        BankStatementSource(
          fileSha256: _sha,
          filename: 'Cartola diciembre.pdf',
          sourceType: 'pdf_text',
          movementCount: 3,
          firstDate: _from,
          lastDate: _to,
          periodFrom: _from,
          periodTo: _to,
          openingBalanceClp: 100000,
          closingBalanceClp: 130000,
        ),
      ],
    );
  }

  BankReconciliationActions get actions => BankReconciliationActions(
        loadBankAccounts: () async => const [
          BankReconciliationAccountOption(
              accountId: 'bank', code: '1101', name: 'Banco'),
        ],
        loadWorkspaceOptions: ({required erpAccountId}) async =>
            BankReconciliationWorkspaceOptions(
          accounts: const [
            BankReconciliationLedgerAccountOption(
                accountId: 'cost',
                code: '6201',
                name: 'Servicios digitales',
                type: 'expense'),
          ],
          suppliers: const [],
          paymentMethods: const [],
        ),
        listSessions: ({required erpAccountId}) async => [
          BankReconciliationSavedSession(
            sessionId: 'review',
            statementCount: 1,
            movementCount: 3,
            decidedCount: undone ? 0 : 1,
            automaticCount: undone ? 0 : 1,
            automatic: true,
            draftRows: 0,
            firstDate: _from,
            lastDate: _to,
            updatedAt: DateTime(2026, 12, 16, 18, 15),
          )
        ],
        openSession: ({required erpAccountId, required importIds}) async =>
            const BankReconciliationSession(sessionId: 'review', revision: 1),
        resumeSession: ({required sessionId, required erpAccountId}) async {
          resumed.add(sessionId);
          if (refreshing != null) await refreshing!.future;
          return BankReconciliationResumedSession(
            // A new close advances the import revision. Nobody else
            // edited the saved draft.
            session: BankReconciliationSession(
                sessionId: sessionId, revision: saved.length + 1),
            draft: draft(),
            importReceipts: {
              _sha: BankStatementImportReceipt(
                importId: 'statement',
                revision: resumed.length,
                replayed: true,
                rowIdsBySourceRowId: const {
                  'card': 'row-card',
                  'fee': 'row-fee',
                  'transfer': 'row-transfer',
                },
              ),
            },
          );
        },
        saveSessionDraft: ({
          required sessionId,
          required revision,
          required draft,
        }) async {
          saved.add(draft);
          return revision + 1;
        },
        prepare: ({required files, required erpAccountId}) async =>
            throw StateError('Unexpected file'),
        createImport: (
                {required draft, required erpAccountId, operationKey}) async =>
            throw StateError('Unexpected import'),
        apply: ({required draft, required importReceipt, operationKey}) async =>
            throw StateError('Unexpected application'),
      );

  final destinations = <(String?, String?, String?)>[];
  final undos = <String>[];
  final answers = <(String, int, String)>[];
  final removed = <String>[];
  bool pendingChange = false;

  @override
  Future<BankDestination?> resolve(
      {String? rowId, String? sessionId, String? importId}) async {
    destinations.add((rowId, sessionId, importId));
    if (missing) return null;
    return const BankDestination(sessionId: 'review', accountId: 'bank');
  }

  @override
  Future<Map<String, BankRowStatus>> status(List<String> importIds) async {
    if (unavailable) throw StateError('Sin conexión');
    if (!importIds.contains('statement')) return {};
    return {
      'row-card': BankRowStatus(
        rowId: 'row-card',
        importId: 'statement',
        automaticStatement: true,
        automatic: !undone,
        canUndo: !undone,
        closeKind: undone ? null : 'cardDeposit',
        actionKind: undone ? null : closedBy,
        evidence: undone ? null : _evidence,
        heldByPerson: undone,
        undone: undone,
        undoneBy: undone ? 'Contabilidad' : null,
        undoneAt: undone ? DateTime.utc(2026, 12, 17, 12, 12) : null,
      ),
      'row-fee': BankRowStatus(
        rowId: 'row-fee',
        importId: 'statement',
        automaticStatement: true,
        automatic: feeClosed,
        closeKind: feeClosed ? 'rule' : null,
        evidence: feeClosed ? 'Regla «servicio nube»' : null,
      ),
      'row-transfer': BankRowStatus(
        rowId: 'row-transfer',
        importId: 'statement',
        automaticStatement: true,
        question: !looked
            ? null
            : const {
                'row_id': 'row-transfer',
                'version': 'v7',
                'title': 'CLIENTE MAYORISTA ZONA NORT',
                'detail': '2 ventas por este monto',
                'reason': 'twinOperations',
                'options': [
                  {'option': 0, 'label': _first},
                  {'option': 1, 'label': _second},
                ],
              },
      ),
    };
  }

  @override
  Future<bool> changed(Map<String, int> revisions) async {
    if (!pendingChange || !revisions.containsKey('statement')) return false;
    pendingChange = false;
    return true;
  }

  @override
  Future<Map<String, dynamic>> undo(String rowId) async {
    undos.add(rowId);
    undone = true;
    return {'row_id': rowId};
  }

  @override
  Future<Map<String, dynamic>> answer(
      String rowId, int option, String version) async {
    answers.add((rowId, option, version));
    return {'stale': true, 'question': null};
  }

  @override
  Future<List<BankSavedRule>> rules() async => [
        if (removed.isEmpty)
          BankSavedRule(
            id: 'cloud',
            pattern: 'servicio nube',
            account: 'Servicios digitales',
            createdAt: DateTime.utc(2026, 10, 15, 12),
          ),
      ];

  @override
  Future<void> deleteRule(String id) async {
    removed.add(id);
  }
}

Future<_Review> _open(
  WidgetTester tester, {
  double width = 1400,
  Brightness brightness = Brightness.light,
  double scale = 1,
  String? rowId,
  String? sessionId,
  String? importId,
  String? view,
  bool looked = true,
  bool unavailable = false,
  bool missing = false,
  String closedBy = 'post_journal',
}) async {
  final review = _Review()
    ..closedBy = closedBy
    ..looked = looked
    ..missing = missing
    ..unavailable = unavailable;
  final manager = WorkspaceManager(sessionIdentity: 'test-bank-review');
  final workspace = manager.activeWorkspace!
    ..isPinned = true
    ..pinnedRouteRoot = '/accounting';
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, width == 360 ? 820 : 960);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(manager.dispose);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => NavigationService()),
      ChangeNotifierProvider.value(value: manager),
      ChangeNotifierProvider(create: (_) => AppearanceService()),
      ChangeNotifierProvider(create: (_) => ChatProvider()),
      Provider<Workspace>.value(value: workspace),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.pacific,
        brightness: brightness,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
        ),
        child: child!,
      ),
      home: BankReconciliationPage(
        actions: review.actions,
        reviewClient: review,
        rowId: rowId,
        sessionId: sessionId,
        importId: importId,
        view: view,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  _checkFrame(tester);
  return review;
}

// Registering glyphs with FontLoader alone doesn't satisfy google_fonts.
// During preload only, give its asset lookup the two local substitutes
// used by the test. Complete both requests before drawing the page.
Future<void> _loadBankFonts() async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final fonts = {
    'assets/fonts/IBMPlexMono-Bold.ttf':
        await rootBundle.load('assets/fonts/Barlow-Bold.ttf'),
    'assets/fonts/IBMPlexSans-Regular.ttf':
        await rootBundle.load('assets/fonts/Barlow-Regular.ttf'),
  };
  // The compact header requests the system monospace family explicitly.
  await (FontLoader('monospace')
        ..addFont(rootBundle.load('assets/fonts/Barlow-Regular.ttf')))
      .load();
  const key = 'AssetManifest.bin';
  final manifest = const StandardMessageCodec().encodeMessage({
    for (final path in fonts.keys)
      path: [
        {'asset': path},
      ]
  });
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  rootBundle.evict(key);
  messenger.setMockMessageHandler('flutter/assets', (message) async {
    final path = utf8.decode(message!.buffer
        .asUint8List(message.offsetInBytes, message.lengthInBytes));
    return path == key ? manifest : fonts[path];
  });
  try {
    await GoogleFonts.pendingFonts([
      GoogleFonts.ibmPlexMono(fontWeight: FontWeight.bold),
      GoogleFonts.ibmPlexSans(),
    ]);
  } finally {
    messenger.setMockMessageHandler('flutter/assets', null);
    rootBundle.evict(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadBankFonts();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.invalid',
      publishableKey: 'local',
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    if (frameCaptureDir == null) {
      await loadRealFonts();
    } else {
      await prepareFrameCapture();
    }
  });

  for (final width in <double>[360, 800, 1400]) {
    for (final brightness in Brightness.values) {
      final variant = '${width.toInt()}-${brightness.name}';
      testWidgets('Solos desde Hoy · $variant · letra grande', (tester) async {
        final review = await _open(
          tester,
          width: width,
          brightness: brightness,
          scale: 1.4,
          sessionId: 'review',
          view: 'solos',
        );
        expect(review.resumed, ['review']);
        expect(_key('row-card'), findsOneWidget);
        expect(_key('row-fee'), findsNothing);
        expect(_key('row-transfer'), findsNothing);
        expect(find.textContaining(_evidence), findsWidgets);
        expect(_key('undo-card'), findsOneWidget);
        expect(find.text('Cartola del 1 al 16 dic'), findsOneWidget);
        expect(find.textContaining('En el banco'), findsWidgets);
        expect(find.textContaining('faltan 2 en el libro'), findsOneWidget);
        await captureFrame('bank-solos-$variant');
        if (width == 360) {
          final undo = _key('undo-card');
          await tester.ensureVisible(undo);
          await tester.pumpAndSettle();
          expect(undo.hitTestable(), findsOneWidget);
          await captureFrame('bank-undo-visible-$variant');
        }
        _checkFrame(tester);
      });

      testWidgets('Por fila sin preselección · $variant · letra grande',
          (tester) async {
        final review = await _open(
          tester,
          width: width,
          brightness: brightness,
          scale: 1.4,
          rowId: 'row-transfer',
        );
        expect(review.destinations.single.$1, 'row-transfer');
        expect(review.resumed, ['review']);
        final question = _key('question-transfer');
        expect(question, findsOneWidget);
        expect(
          find.descendant(
            of: question,
            matching: find.text('Cliente Mayorista Zona Nort'),
          ),
          findsOneWidget,
        );
        expect(find.text('2 ventas por este monto'), findsWidgets);
        expect(find.text(_first), findsOneWidget);
        expect(find.text(_second), findsOneWidget);
        // The options stay in view, with no button to fold them, and the
        // editor below starts with nothing chosen.
        expect(find.text('Elegir'), findsNothing);
        expect(find.text('Resolver a mano'), findsOneWidget);
        expect(tester.widget(_key('action-pending')), isA<OutlinedButton>());
        expect(find.text('Asociada'), findsNothing);
        expect(review.answers, isEmpty);
        expect(review.saved, isEmpty);
        await captureFrame('bank-question-$variant');
        final option = find.widgetWithText(OutlinedButton, _first);
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        expect(option.hitTestable(), findsOneWidget);
        expect(tester.getSize(option).height,
            greaterThanOrEqualTo(width == 360 ? 48 : 44));
        if (width == 360) {
          await captureFrame('bank-options-visible-$variant');
        }
        _checkFrame(tester);
      });
    }
  }

  testWidgets('Importación desde Hoy y filtros por estado', (tester) async {
    final review = await _open(tester, importId: 'statement', view: 'solos');
    expect(review.destinations.single.$3, 'statement');
    expect(find.text('Solos 1'), findsOneWidget);
    expect(find.text('Por aclarar 2'), findsOneWidget);
    expect(find.text('Todos 3'), findsOneWidget);
    await _tap(tester, _key('filter-open'));
    expect(_key('row-card'), findsNothing);
    expect(_key('row-fee'), findsOneWidget);
    expect(_key('row-transfer'), findsOneWidget);
    await _tap(tester, _key('filter-all'));
    expect(_key('row-card'), findsOneWidget);
    expect(_key('row-fee'), findsOneWidget);
    expect(_key('row-transfer'), findsOneWidget);
    await _tap(tester, _key('filter-solos'));
    expect(_key('row-card'), findsOneWidget);
    expect(_key('row-fee'), findsNothing);
    expect(_key('row-transfer'), findsNothing);
    _checkFrame(tester);
  });

  testWidgets('Una consulta caída no se confunde con una fila sin revisar',
      (tester) async {
    final review =
        await _open(tester, rowId: 'row-transfer', unavailable: true);
    expect(find.text('Decisiones del banco no disponibles'), findsOneWidget);
    expect(find.text('Quedará pendiente'), findsOneWidget);
    expect(find.text('Asociada'), findsNothing);
    review.unavailable = false;
    await _tap(tester, _key('refresh'));
    expect(_key('question-transfer'), findsOneWidget);
    expect(find.text('Asociada'), findsNothing);
    expect(find.text('Decisiones del banco no disponibles'), findsNothing);
    _checkFrame(tester);
  });

  testWidgets('Sin mirada del servidor se conserva la decisión local',
      (tester) async {
    await _open(tester, rowId: 'row-transfer', looked: false);
    expect(_key('question-transfer'), findsNothing);
    expect(find.text('Quedará pendiente'), findsNothing);
    expect(find.text('Asociada'), findsOneWidget);
    _checkFrame(tester);
  });

  testWidgets('Respuesta por id, índice y versión y espera de nueva mirada',
      (tester) async {
    final review = await _open(tester, rowId: 'row-transfer');
    final option = find.text(_second);
    await tester.ensureVisible(option);
    final focus = Focus.of(tester.element(option));
    focus.requestFocus();
    await tester.pumpAndSettle();
    expect(focus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(review.answers, [('row-transfer', 1, 'v7')]);
    expect(find.text('Se está mirando de nuevo'), findsWidgets);
    expect(find.text(_first), findsNothing);
    expect(find.text(_second), findsNothing);
    expect(find.text('Asociada'), findsNothing);
    expect(review.saved, isEmpty);
    _checkFrame(tester);
  });

  testWidgets('Deshacer uno dividido dice que vuelven todas sus partes',
      (tester) async {
    await _open(tester, sessionId: 'review', view: 'solos', closedBy: 'split');
    await _tap(tester, _key('undo-card'));
    expect(find.textContaining(r'Se anula cada parte de los $5.500'),
        findsOneWidget);
    _checkFrame(tester);
  });

  testWidgets('Deshacer explica el asiento antes de devolverlo a Por aclarar',
      (tester) async {
    final review = await _open(tester, sessionId: 'review', view: 'solos');
    await _tap(tester, _key('undo-card'));
    expect(find.textContaining(r'Se revierte el asiento por $5.500'),
        findsOneWidget);
    expect(review.undos, isEmpty);
    await captureFrame('bank-confirm-undo');
    await _tap(tester, find.text('Cancelar'));
    expect(review.undos, isEmpty);
    expect(_key('undo-card'), findsOneWidget);

    await _tap(tester, _key('undo-card'));
    await _tap(tester, _key('confirm-undo'));
    expect(review.undos, ['row-card']);
    expect(find.text('Por aclarar 3'), findsOneWidget);
    expect(_key('row-card'), findsOneWidget);
    expect(_key('undo-card'), findsNothing);
    expect(find.textContaining('Deshecho por Contabilidad'), findsWidgets);
    expect(find.textContaining('09:12'), findsWidgets);
    _checkFrame(tester);
  });

  testWidgets('Una conciliación concurrente conserva el motivo aún sin guardar',
      (tester) async {
    final review = await _open(tester, rowId: 'row-transfer');
    const reason = 'Duplicado en el libro auxiliar';
    await _tap(tester, _key('action-dismiss'));
    final field = _key('dismiss-reason');
    await tester.ensureVisible(field);
    await tester.enterText(field, reason);
    await tester.pump();
    expect(review.saved, isEmpty);
    review.feeClosed = true;
    await _tap(tester, _key('refresh'));
    expect(review.resumed, ['review', 'review']);
    expect(find.textContaining('El banco concilió 1 movimiento'), findsWidgets);
    expect(find.text(reason), findsOneWidget);
    // A surviving TextEditingController alone would make the preceding
    // assertion pass. The saved draft must also have the text.
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pumpAndSettle();
    expect(review.saved.last['rows']['$_sha:transfer']['resolution'], {
      'action': 'dismiss',
      'reason': reason,
    });
    expect(review.saved.last['rows'], isNot(contains('$_sha:fee')));
    _checkFrame(tester);
  });

  testWidgets('Salir mientras recarga guarda el texto de las otras filas',
      (tester) async {
    final review = await _open(tester, rowId: 'row-transfer');
    const reason = 'Repetido en el libro auxiliar';
    await _tap(tester, _key('action-dismiss'));
    await tester.enterText(_key('dismiss-reason'), reason);
    await tester.pump();
    review.refreshing = Completer<void>();
    await tester.tap(_key('refresh'));
    await tester.pump();
    expect(review.resumed, ['review', 'review']);
    expect(review.saved, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    review.refreshing!.complete();
    await tester.pumpAndSettle();
    expect(
        review.saved.single['rows']['$_sha:transfer']['resolution']['reason'],
        reason);
    _checkFrame(tester);
  });

  testWidgets('La mirada periódica avisa sólo con un cambio de revisión',
      (tester) async {
    final review = await _open(tester, sessionId: 'review');
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(review.resumed, ['review']);
    review
      ..feeClosed = true
      ..pendingChange = true;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(review.resumed, ['review', 'review']);
    expect(find.textContaining('El banco concilió 1 movimiento'), findsWidgets);
    await _tap(tester, _key('filter-solos'));
    expect(_key('row-fee'), findsOneWidget);
    expect(_key('undo-fee'), findsNothing);
    expect(find.textContaining('Regla «servicio nube»'), findsWidgets);
    _checkFrame(tester);
  });

  for (final width in <double>[360, 1400]) {
    testWidgets('Todos: un botón del mismo ancho y el monto abajo · $width',
        (tester) async {
      await _open(tester, width: width, sessionId: 'review');
      await captureFrame('bank-todos-${width.toInt()}');
      final buttons = find.byType(AIRowButton);
      expect(buttons, findsNWidgets(3));
      final rects = [
        for (final element in buttons.evaluate())
          tester.getRect(find.byWidget(element.widget)),
      ];
      expect(rects.map((r) => r.right).toSet(), hasLength(1));
      expect(rects.map((r) => r.width).toSet(), hasLength(1));
      expect(find.text('Deshacer'), findsOneWidget);
      expect(find.text('Aclarar'), findsNWidgets(2));
      for (final amount in [r'+$5.500', '−\$33.500', r'+$58.000']) {
        expect(tester.getRect(find.text(amount)).right,
            closeTo(rects.first.right, 1));
      }
      _checkFrame(tester);
    });
  }

  testWidgets('En el teléfono la flecha sube un nivel a la vez',
      (tester) async {
    await _open(tester, width: 360, rowId: 'row-transfer');
    // Straight from a link: the arrow leaves, the list is one touch away.
    expect(_key('back'), findsOneWidget);
    await _tap(tester, _key('resolution-back'));
    expect(_key('row-card'), findsOneWidget);
    expect(_key('question-transfer'), findsNothing);
    // From the list, the arrow goes back to the list.
    await _tap(tester, _key('resolve-transfer'));
    expect(_key('question-transfer'), findsOneWidget);
    expect(_key('back'), findsNothing);
    await _tap(tester, _key('resolution-back'));
    expect(_key('row-card'), findsOneWidget);
    expect(_key('back'), findsOneWidget);
    _checkFrame(tester);
  });

  testWidgets('Un enlace que ya no abre deja a mano las guardadas',
      (tester) async {
    await _open(tester, sessionId: 'review', missing: true);
    expect(find.textContaining('Conciliación no disponible'), findsOneWidget);
    expect(_key('session-review'), findsOneWidget);
    _checkFrame(tester);
  });

  testWidgets('Registro automático y quitar una regla de la empresa',
      (tester) async {
    final review = await _open(tester);
    expect(find.text('Conciliaciones guardadas'), findsOneWidget);
    expect(find.textContaining('Automático'), findsWidgets);
    expect(
        find.text('1 cartola · 3 movimientos · 1 aplicados (1 solo) · '
            '2 pendientes'),
        findsOneWidget);
    // The saved ones are the page: they take its whole width.
    expect(tester.getSize(_key('session-review')).width,
        greaterThan(tester.view.physicalSize.width * .75));
    expect(find.text('Elegir archivos'), findsNothing);
    await captureFrame('bank-register');
    await _tap(tester, _key('rules'));
    expect(find.textContaining('Servicios digitales'), findsWidgets);
    expect(find.textContaining('desde 15/10/2026'), findsWidgets);
    await captureFrame('bank-rules');
    await _tap(tester, _key('remove-rule-cloud'));
    expect(find.text('¿Quitar esta regla?'), findsOneWidget);
    expect(review.removed, isEmpty);
    await _tap(tester, _key('confirm-remove-rule'));
    expect(review.removed, ['cloud']);
    expect(_key('remove-rule-cloud'), findsNothing);
    _checkFrame(tester);
  });
}
