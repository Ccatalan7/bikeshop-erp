// Citar registros en el asistente (20261223010000): la lista que se abre con
// «#», la pieza dentro del texto y lo que se manda.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_agent_gateway_contracts.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_image_attachment.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_reference.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_reference_picker.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_references.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/services/bikeshop_service.dart';
import 'package:vinabike_erp/modules/crm/services/customer_service.dart';
import 'package:vinabike_erp/modules/inventory/services/inventory_service.dart';
import 'package:vinabike_erp/modules/purchases/services/purchase_service.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/tasks/services/task_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/ai_assistant_session_harness.dart';
import '../support/frame_capture.dart';

String _id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

AIAssistantReferenceOption _option(
  int n,
  AIAssistantReferenceKind kind,
  String noun,
  String title,
  String? subtitle,
  String? status, [
  AIAssistantReferenceGroup group = AIAssistantReferenceGroup.recent,
]) =>
    AIAssistantReferenceOption(
      reference:
          AIAssistantReference(kind: kind, id: _id(n), label: '$noun $title'),
      title: title,
      subtitle: subtitle,
      status: status,
      group: group,
    );

final _job = _option(
    1,
    AIAssistantReferenceKind.workshopJob,
    'Trabajo',
    'PG-00764',
    'Rosalía Inventada · Trek Marlin 7',
    'En reparación',
    AIAssistantReferenceGroup.open);
final _invoice = _option(2, AIAssistantReferenceKind.salesInvoice, 'Factura',
    'FV-00012', 'Bruno Inventado', 'Enviada');
final _all = <AIAssistantReferenceOption>[
  _job,
  _option(3, AIAssistantReferenceKind.workshopJob, 'Presupuesto', 'PG-00770',
      'Bruno Inventado · Giant Talon 2', 'Esperando aprobación'),
  _invoice,
  _option(4, AIAssistantReferenceKind.onlineOrder, 'Pedido', 'WEB-26-00031',
      'Carla Inventada', 'Para retirar'),
  _option(5, AIAssistantReferenceKind.purchaseInvoice, 'Compra', '45821',
      'Distribuidora Ejemplo', 'Recibida'),
  _option(6, AIAssistantReferenceKind.expense, 'Gasto', 'GTO-00345', 'Arriendo',
      'Pagado'),
  _option(7, AIAssistantReferenceKind.customerQuote, 'Cotización',
      'COT-26-00009', 'Diego Inventado', 'Por confirmar'),
];

typedef _Turn = ({String text, List<AIAssistantReference> references});

class _CitingEngine extends AIAssistantService
    implements AIAssistantImageTurnEngine, AIAssistantReferenceTurnEngine {
  final List<_Turn> turns = <_Turn>[];

  @override
  Future<AIAssistantResponse> sendMessageWithReferences(
    String message, {
    required List<AIAssistantReference> references,
    required List<AIAssistantImageAttachment> images,
    required AIAssistantTurnAuthority authority,
    List<MechanicJob>? jobs,
    bool jobsAreCurrentView = false,
    bool visibleJobsSourceUnavailable = false,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) async {
    turns.add((text: message, references: references));
    return const AIAssistantResponse(text: 'Está en reparación desde ayer.');
  }

  @override
  Future<AIAssistantResponse> sendMessageWithImages(
    String message, {
    required List<AIAssistantImageAttachment> images,
    required AIAssistantTurnAuthority authority,
    List<MechanicJob>? jobs,
    bool jobsAreCurrentView = false,
    bool visibleJobsSourceUnavailable = false,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) async =>
      const AIAssistantResponse(text: '');

  @override
  Future<AIAssistantResponse> sendMessage(
    String message, {
    List<MechanicJob>? jobs,
    CustomerService? customerService,
    InventoryService? inventoryService,
    BikeshopService? bikeshopService,
    bool jobsAreCurrentView = false,
    String? jobSummaryScopeLabel,
    PurchaseService? purchaseService,
    SalesService? salesService,
    bool allowJobCacheFallback = true,
    bool visibleJobsSourceUnavailable = false,
    TaskService? taskService,
    required AIAssistantTurnAuthority authority,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) async {
    turns.add((text: message, references: const []));
    return const AIAssistantResponse(text: 'Listo.');
  }
}

class _Workspaces extends WorkspaceManager {
  final List<String> pushed = <String>[];

  @override
  Future<T?> pushActiveWorkspace<T>(String route) async {
    pushed.add(route);
    return null;
  }
}

class _Panel {
  _Panel(this.engine, this.session, this.workspaces);
  final _CitingEngine engine;
  final AIAssistantSessionService session;
  final _Workspaces workspaces;
}

Future<List<AIAssistantReferenceOption>> _find(
  String query,
  List<AIAssistantReference> open,
) async =>
    query.isEmpty
        ? _all
        : [
            for (final option in _all)
              if (option.reference.label.toLowerCase().contains(query) ||
                  (option.subtitle ?? '').toLowerCase().contains(query))
                option,
          ];

Future<_Panel> _pump(
  WidgetTester tester, {
  AIAssistantReferenceSearch search = _find,
  Brightness brightness = Brightness.light,
  Size size = const Size(520, 860),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final engine = _CitingEngine();
  final session = await boundAiSession(engineFactory: () => engine);
  addTearDown(session.dispose);
  final workspaces = _Workspaces();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AIAssistantSessionService>.value(value: session),
      ChangeNotifierProvider<AIAssistantContextService>(
          create: (_) => AIAssistantContextService()),
      ChangeNotifierProvider<WorkspaceManager>(create: (_) => workspaces),
      ChangeNotifierProvider<RightToolbarService>(
          create: (_) => RightToolbarService()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.resolve(
        preset: AppearancePresets.all.first,
        brightness: brightness,
      ),
      home: Scaffold(
        body: AIChatPanel(
          jobs: const [],
          turnServicesOverride: const AIAssistantTurnServices(),
          referenceSearch: search,
        ),
      ),
    ),
  ));
  await tester.pump();
  return _Panel(engine, session, workspaces);
}

final _input = find.byKey(const ValueKey<String>('ai-assistant-message-input'));
final _list = find.byKey(const ValueKey<String>('ai-reference-list'));
final _send = find.byKey(const ValueKey<String>('ai-assistant-send-message'));

AIAssistantReferenceTextController _text(WidgetTester tester) =>
    tester.widget<TextField>(_input).controller!
        as AIAssistantReferenceTextController;

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_input, text);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(prepareFrameCapture);

  testWidgets('«#», Enter y Enter: se cita y se manda tipo e id',
      (tester) async {
    final panel = await _pump(tester);
    await _type(tester, 'puedes revisar el trabajo #');
    expect(_list, findsOneWidget);
    expect(find.text('Abierto'), findsOneWidget);
    expect(find.text('Reciente'), findsOneWidget);

    await _key(tester, LogicalKeyboardKey.enter);
    expect(panel.engine.turns, isEmpty, reason: 'elegir no manda el mensaje');
    expect(_list, findsNothing);
    expect(find.byType(AIAssistantReferenceChip), findsOneWidget);

    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(panel.engine.turns.single.text, 'puedes revisar el Trabajo PG-00764',
        reason: 'la pieza reemplaza la palabra que ya decía qué es');
    expect(panel.engine.turns.single.references.single.id, _id(1));
    expect(_text(tester).text, isEmpty);

    // En lo enviado se ve igual y se abre con push.
    await tester.tap(find.byType(AIAssistantReferenceChip));
    expect(panel.workspaces.pushed, ['/taller/pegas/${_id(1)}']);
  });

  testWidgets('las flechas eligen otra y Esc cierra sin borrar',
      (tester) async {
    final panel = await _pump(tester);
    await _type(tester, 'mira #');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_text(tester).references.single.id, _id(2));

    await _type(tester, 'mira #7');
    await _key(tester, LogicalKeyboardKey.escape);
    expect(_list, findsNothing);
    expect(_text(tester).text, 'mira #7');
    await _type(tester, 'mira #76');
    expect(_list, findsNothing, reason: 'cerrada con Esc no vuelve sola');
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(panel.engine.turns.single.text, 'mira #76');
  });

  testWidgets('la frase que sigue al «#764» se manda con Enter',
      (tester) async {
    final panel = await _pump(tester, search: (query, open) async => _all);
    await _type(tester, 'el #764 está listo');
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(panel.engine.turns.single.text, 'el #764 está listo');
  });

  testWidgets('el botón abre la lista, el mouse elige y un toque la quita',
      (tester) async {
    await _pump(tester);
    await _type(tester, 'revisa');
    final button = find.byKey(const ValueKey<String>('ai-assistant-cite'));
    await tester.tap(button);
    await tester.pump();
    await tester.pump();
    expect(_text(tester).text, 'revisa #');
    expect(_list, findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(_list, findsNothing);
    await tester.tap(button);
    await tester.pump();
    await tester.pump();
    await tester.tap(find
        .byKey(ValueKey<String>('ai-reference-option-salesInvoice-${_id(2)}')));
    await tester.pump();
    expect(_text(tester).compose().text, 'revisa Factura FV-00012');

    await tester.tap(find.byType(AIAssistantReferenceChip));
    await tester.pump();
    expect(_text(tester).text, 'revisa ');
  });

  testWidgets('la flecha manda aunque la lista esté abierta', (tester) async {
    final panel = await _pump(tester);
    await _type(tester, 'mira #764');
    expect(_list, findsOneWidget);
    await tester.tap(_send);
    await tester.pumpAndSettle();
    expect(panel.engine.turns.single.text, 'mira #764');
    expect(panel.engine.turns.single.references, isEmpty);
    expect(_list, findsNothing);
  });

  testWidgets('el «enviar» del teclado del teléfono elige, y después manda',
      (tester) async {
    final panel = await _pump(tester);
    await tester.showKeyboard(_input);
    await _type(tester, 'mira #764');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump();
    expect(panel.engine.turns, isEmpty);
    expect(_text(tester).references.single.id, _id(1));
    expect(tester.widget<TextField>(_input).focusNode!.hasFocus, isTrue,
        reason: 'el teclado no se cierra al elegir');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(panel.engine.turns.single.text, 'mira Trabajo PG-00764');
  });

  testWidgets('la lista no se asoma vacía con cada letra de la frase',
      (tester) async {
    Completer<List<AIAssistantReferenceOption>>? pending;
    await _pump(tester, search: (query, open) {
      if (!query.contains(' ')) return Future.value(_all);
      return (pending = Completer<List<AIAssistantReferenceOption>>()).future;
    });
    await _type(tester, '#764');
    expect(_list, findsOneWidget);
    await _type(tester, '#764 está');
    pending!.complete(const []);
    await tester.pump();
    expect(_list, findsNothing);
    await _type(tester, '#764 está l');
    expect(_list, findsNothing, reason: 'todavía no contesta y no hay qué ver');
    pending!.complete(const []);
    await tester.pump();
    expect(_list, findsNothing);
  });

  testWidgets('el botón no borra lo seleccionado', (tester) async {
    await _pump(tester);
    await _type(tester, 'revisa esto hoy');
    _text(tester).selection =
        const TextSelection(baseOffset: 7, extentOffset: 11);
    await tester.tap(find.byKey(const ValueKey<String>('ai-assistant-cite')));
    await tester.pump();
    await tester.pump();
    expect(_text(tester).text, 'revisa esto # hoy');
    expect(_list, findsOneWidget);
  });

  testWidgets(
      'lo abierto parte por lo que se está mirando y no se abre dos '
      'veces', (tester) async {
    List<AIAssistantReference>? offered;
    final panel = await _pump(tester, search: (query, open) async {
      offered = open;
      return _all;
    });
    var uncovered = 0;
    panel.workspaces.uncoverWorkspace = () {
      uncovered++;
      return null;
    };
    panel.workspaces.activeWorkspace!.currentRoute =
        '/taller/pegas/${_id(1)}?tab=diagnostico';
    await _type(tester, 'mira #');
    expect(offered!.single.id, _id(1));
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final chip = find.byType(AIAssistantReferenceChip);
    await tester.tap(chip);
    expect(panel.workspaces.pushed, isEmpty,
        reason: 'esa ficha ya está en pantalla');
    expect(uncovered, 1, reason: 'en el teléfono el asistente la tapaba');

    panel.workspaces.activeWorkspace!.currentRoute = '/dashboard';
    await tester.tap(chip);
    expect(panel.workspaces.pushed, ['/taller/pegas/${_id(1)}']);
  });

  testWidgets(
      'una respuesta vieja no reemplaza a la de lo escrito, y Enter '
      'espera la que falta', (tester) async {
    final answers = <String, Completer<List<AIAssistantReferenceOption>>>{};
    final panel = await _pump(tester,
        search: (query, open) => (answers[query] =
                Completer<List<AIAssistantReferenceOption>>())
            .future);
    await _type(tester, '#7');
    await _type(tester, '#76');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(panel.engine.turns, isEmpty);
    answers['7']!.complete([_invoice]);
    await tester.pump();
    expect(_text(tester).references, isEmpty);
    answers['76']!.complete([_job]);
    await tester.pump();
    await tester.pump();
    expect(_text(tester).references.single.id, _id(1));
  });

  testWidgets('sin conexión se puede reintentar', (tester) async {
    var fail = true;
    await _pump(tester, search: (query, open) async {
      if (fail) throw StateError('sin red');
      return _all;
    });
    await _type(tester, '#');
    expect(find.text('Sin conexión'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    await tester.pump();
    expect(find.text('PG-00764', findRichText: true), findsNothing);
    expect(find.textContaining('PG-00764', findRichText: true), findsOneWidget);
  });

  testWidgets('al salir de la cuenta no queda nada citado', (tester) async {
    final panel = await _pump(tester);
    await _type(tester, 'mira #');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_text(tester).references, hasLength(1));
    await panel.session.synchronize(
      authUserId: null,
      profile: null,
      profileIsLoading: false,
      profileLoadIssue: null,
      cachedTenantId: null,
      resolveTenantId: () async => null,
    );
    await tester.pump();
    expect(_text(tester).references, isEmpty);
    expect(_text(tester).text.codeUnits.any((unit) => unit >= 0xE000), isFalse);
  });

  testWidgets('en el teléfono las filas y los botones miden 48 o más',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await _pump(tester, size: const Size(384, 420));
      await _type(tester, 'mira #');
      expect(
          tester
              .getSize(find.byKey(ValueKey<String>(
                  'ai-reference-option-workshopJob-${_id(1)}')))
              .height,
          greaterThanOrEqualTo(48));
      expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('ai-assistant-cite'))),
          const Size(48, 48));
      expect(tester.takeException(), isNull);
      expect(tester.getBottomLeft(_list).dy,
          lessThanOrEqualTo(tester.getTopLeft(_input).dy));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  group('la pieza dentro del texto', () {
    AIAssistantReferenceTextController cited() =>
        AIAssistantReferenceTextController()
          ..value = const TextEditingValue(
              text: 've # y', selection: TextSelection.collapsed(offset: 4))
          ..cite(_job.reference);

    test('es un carácter: un retroceso la borra entera', () {
      final controller = cited();
      expect(controller.text.length, 'vex y'.length + 1);
      expect(controller.compose().text, 've Trabajo PG-00764 y');
      final mention = controller.compose().mentions.single;
      expect(controller.compose().text.substring(mention.start, mention.end),
          'Trabajo PG-00764');
      controller.text = controller.text.replaceRange(3, 4, '');
      expect(controller.references, isEmpty);
    });

    test('reemplaza la palabra que ya decía qué es, con o sin tilde', () {
      String cite(String written) => (AIAssistantReferenceTextController()
            ..value = TextEditingValue(
                text: written,
                selection: TextSelection.collapsed(offset: written.length))
            ..cite(_all.last.reference))
          .compose()
          .text;
      expect(cite('ve la cotizacion #'), 've la Cotización COT-26-00009');
      expect(cite('ve la factura #'), 've la factura Cotización COT-26-00009');
      expect(cite('precotización #'), 'precotización Cotización COT-26-00009');
    });

    test('un emoji antes de la cita llega entero', () {
      const written = 'lista 🚲👍🏽 #';
      final controller = AIAssistantReferenceTextController()
        ..value = const TextEditingValue(
            text: written,
            selection: TextSelection.collapsed(offset: written.length))
        ..cite(_job.reference);
      expect(controller.compose().text, 'lista 🚲👍🏽 Trabajo PG-00764');
      controller.dropReferences();
      expect(controller.text, 'lista 🚲👍🏽  ');
    });

    test('citada dos veces va una vez en el pedido y no pasa de ocho', () {
      final controller = AIAssistantReferenceTextController();
      for (var n = 1; n <= 8; n++) {
        expect(
            controller.cite(AIAssistantReference(
                kind: AIAssistantReferenceKind.customer,
                id: _id(n),
                label: 'Cliente $n')),
            isTrue);
      }
      expect(
          controller.cite(AIAssistantReference(
              kind: AIAssistantReferenceKind.customer,
              id: _id(9),
              label: 'Cliente 9')),
          isFalse);
      expect(
          controller.cite(AIAssistantReference(
              kind: AIAssistantReferenceKind.customer,
              id: _id(1),
              label: 'Cliente 1')),
          isTrue);
      expect(controller.references, hasLength(8));
      expect(controller.compose().mentions, hasLength(9));
    });

    test('un «#» en medio de una palabra no abre nada', () {
      bool opens(String text) =>
          (AIAssistantReferenceTextController()
                ..value = TextEditingValue(
                    text: text,
                    selection: TextSelection.collapsed(offset: text.length)))
              .openCitation !=
          null;
      expect(opens('#'), isTrue);
      expect(opens('trabajo #764'), isTrue);
      expect(opens('(#764'), isTrue);
      expect(opens('a#7'), isFalse);
      expect(opens('# algo'), isFalse);
      expect(opens('#7\n'), isFalse);
    });
  });

  test('cada clase abre su registro y se reconoce por su ruta', () {
    for (final kind in AIAssistantReferenceKind.values) {
      final reference =
          AIAssistantReference(kind: kind, id: _id(1), label: 'x');
      final back = AIAssistantReference.fromRoute(reference.route);
      expect(back?.sameRecord(reference), isTrue, reason: kind.name);
    }
    for (final route in [
      '/taller/pegas',
      '/taller/pegas/revision/${_id(1)}',
      '/purchases/suppliers/${_id(1)}',
      '/dashboard',
    ]) {
      expect(AIAssistantReference.fromRoute(route), isNull, reason: route);
    }
  });

  test('la app, el servidor y la base conocen las mismas clases', () {
    final app = {for (final kind in AIAssistantReferenceKind.values) kind.name};
    Set<String> quoted(String text, String quote) => {
          for (final match
              in RegExp('$quote([a-zA-Z]+)$quote').allMatches(text))
            match.group(1)!,
        };
    String between(String path, String start, String end) {
      final source = File(path).readAsStringSync();
      final from = source.indexOf(start);
      expect(from, isNonNegative, reason: '$path: $start');
      return source.substring(
          from + start.length, source.indexOf(end, from + start.length));
    }

    expect(
      quoted(
          between('supabase/functions/_shared/ai_agent/contracts.ts',
              'export const agentRecordReferenceKinds = [', ']'),
          '"'),
      app,
    );
    const migration =
        'supabase/migrations/20261223010000_the_assistant_cites_records.sql';
    expect(
      quoted(
          between(
              migration, "coalesce(item.value ->> 'kind', '') not in (", ')'),
          "'"),
      app,
    );
  });

  test('el pedido lleva sólo tipo e id, y sin citas es el de siempre', () {
    Map<String, Object?> wire(List<AIAssistantReference> references) =>
        AIAgentGatewayRequest(
          clientRequestId: _id(90),
          threadId: null,
          message: 'hola',
          viewContext: AIAgentGatewayViewContext.none(),
          references: references,
        ).toJson();
    expect(wire(const []).containsKey('references'), isFalse);
    expect(wire([_job.reference])['references'], [
      {'kind': 'workshopJob', 'id': _id(1)},
    ]);
  });

  test('una clase que esta versión no conoce se salta', () {
    final options = AIAssistantReferenceOption.parse({
      'items': [
        {'kind': 'payroll', 'id': _id(1), 'label': 'x', 'title': 'x'},
        {
          'kind': 'bike',
          'id': _id(2),
          'label': 'Bicicleta Trek',
          'title': 'Trek',
          'group': 'open',
        },
      ],
    });
    expect(options.single.noun, 'Bicicleta ');
    expect(() => AIAssistantReferenceOption.parse('no'), throwsFormatException);
  });

  if (frameCaptureDir != null) {
    for (final (name, brightness, size, platform) in [
      ('claro', Brightness.light, const Size(440, 760), TargetPlatform.macOS),
      ('oscuro', Brightness.dark, const Size(440, 760), TargetPlatform.macOS),
      (
        'telefono',
        Brightness.light,
        const Size(384, 520),
        TargetPlatform.android
      ),
      (
        'telefono_oscuro',
        Brightness.dark,
        const Size(384, 520),
        TargetPlatform.android
      ),
    ]) {
      testWidgets('captura $name', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        debugDisableShadows = false;
        try {
          await _pump(tester, brightness: brightness, size: size);
          await _type(tester, 'puedes revisar el trabajo #');
          await _key(tester, LogicalKeyboardKey.enter);
          await _key(tester, LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          await _type(tester, 'y la factura #');
          await _key(tester, LogicalKeyboardKey.arrowDown);
          await _key(tester, LogicalKeyboardKey.arrowDown);
          await captureFrame('citar_lista_$name');
          await _key(tester, LogicalKeyboardKey.enter);
          await tester.pump(const Duration(milliseconds: 300));
          await captureFrame('citar_pieza_$name');
        } finally {
          debugDisableShadows = true;
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}
