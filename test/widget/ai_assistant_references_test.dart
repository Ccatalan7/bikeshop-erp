// Citar registros en el asistente (20261223010000): la lista que se abre con
// «#», la pieza dentro del texto y lo que se manda.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_agent_gateway_contracts.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_image_attachment.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_reference.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_destination.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_context_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_document_index.dart';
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
  String reply = 'Listo.';
  List<AIAssistantActionCard> cards = const <AIAssistantActionCard>[];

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
    return AIAssistantResponse(text: reply, cards: cards);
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
  String before,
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
  AIAssistantDocumentLookup? lookUp,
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
          documentLookup: lookUp ?? (_) async => const {},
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

/// El reconocedor de voz del equipo, por su canal.
class _Microphone {
  _Microphone(this.tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'initialize' || 'listen' || 'has_permission' => true,
          'locales' => <String>['es_CL:Español (Chile)'],
          _ => null,
        };
      },
    );
  }

  static const _channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
  final WidgetTester tester;
  final List<String> calls = <String>[];

  Future<void> _tapButton() async {
    await tester
        .tap(find.byKey(const ValueKey<String>('ai-assistant-voice-input')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> start() async {
    await _tapButton();
    await _emit('notifyStatus', 'listening');
  }

  /// Se toca otra vez el botón: termina y manda.
  Future<void> finish() async {
    await _tapButton();
    await _emit('notifyStatus', 'notListening');
  }

  Future<void> hears(String words, {bool last = false}) => _emit(
        'textRecognition',
        jsonEncode({
          'alternates': [
            {'recognizedWords': words, 'confidence': 0.9},
          ],
          'finalResult': last,
        }),
      );

  /// Tres segundos callado.
  Future<void> silence() => _emit('notifyStatus', 'notListening');

  Future<void> _emit(String method, String payload) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall(method, payload)),
      (_) {},
    );
    await tester.pump();
  }
}

void main() {
  setUpAll(prepareFrameCapture);
  // Las pestañas guardan su sesión: sin esto, una prueba corrida sola se cae.
  setUp(() => SharedPreferences.setMockInitialValues(const {}));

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

  testWidgets('un documento que nombra la respuesta se toca y se abre',
      (tester) async {
    final panel = await _pump(tester, lookUp: (names) async {
      expect(names, ['GTO-09171', 'compra 98394', 'GTO-09999']);
      return {
        'GTO-09171': AIAssistantReference(
            kind: AIAssistantReferenceKind.expense, id: _id(31), label: ''),
        'compra 98394': AIAssistantReference(
            kind: AIAssistantReferenceKind.purchaseInvoice,
            id: _id(32),
            label: ''),
      };
    });
    panel.engine.reply = 'Sobra **GTO-09171**, de la compra 98394.\n\n'
        '| Gasto | Monto |\n|---|---|\n| GTO-09171 | \$13.150 |\n'
        '| GTO-09999 | \$8.910 |\n';
    AIAssistantActionCard card(
      AIAssistantEntityKind kind,
      String title,
      int n,
    ) =>
        AIAssistantActionCard(
          kind: kind.name,
          title: title,
          destination:
              AIAssistantEntityRef.verified(kind: kind, id: _id(n)).destination,
          entityRef: AIAssistantEntityRef.verified(kind: kind, id: _id(n)),
        );
    panel.engine.cards = [
      card(AIAssistantEntityKind.expense, 'GTO-09171 en tarjeta', 31),
      card(AIAssistantEntityKind.purchaseInvoice, '98394 en tarjeta', 32),
    ];
    await _type(tester, 'cuál sobra');
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    await tester.tapOnText(find.textRange.ofSubstring('compra 98394'));
    await tester.pumpAndSettle();
    expect(panel.workspaces.pushed, ['/purchases/${_id(32)}']);

    // Lo que ya se abre en la tabla no se repite abajo en una tarjeta.
    expect(find.text('GTO-09171 en tarjeta'), findsNothing);
    expect(find.text('98394 en tarjeta'), findsOneWidget);

    // En la tabla, la fila entera: aquí se toca su monto.
    await tester.tap(find.text(r'$13.150', findRichText: true));
    await tester.pumpAndSettle();
    expect(panel.workspaces.pushed.last, '/accounting/expenses/${_id(31)}');

    // El que no existe es texto y no abre nada.
    await tester.tap(find.text('GTO-09999', findRichText: true));
    await tester.pumpAndSettle();
    expect(panel.workspaces.pushed, hasLength(2));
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
    final panel =
        await _pump(tester, search: (query, open, before) async => _all);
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
    await _pump(tester, search: (query, open, before) {
      if (!query.contains(' ')) return Future.value(_all);
      return (pending = Completer<List<AIAssistantReferenceOption>>()).future;
    });
    await _type(tester, '#rosalía');
    expect(_list, findsOneWidget);
    await _type(tester, '#rosalía está');
    pending!.complete(const []);
    await tester.pump();
    expect(_list, findsNothing);
    await _type(tester, '#rosalía está l');
    await tester.pump(const Duration(seconds: 1));
    expect(_list, findsNothing, reason: 'todavía no contesta y no hay qué ver');
    pending!.complete(const []);
    await tester.pump();
    expect(_list, findsNothing);
  });

  testWidgets('la palabra de antes del «#» viaja con la búsqueda',
      (tester) async {
    final asked = <(String, String)>[];
    await _pump(tester, search: (query, open, before) async {
      asked.add((query, before));
      return [
        _invoice,
        _option(
            1,
            AIAssistantReferenceKind.workshopJob,
            'Trabajo',
            'PG-00764',
            'Rosalía Inventada',
            'En reparación',
            AIAssistantReferenceGroup.other),
      ];
    });
    await _type(tester, 'y la factura #12');
    expect(asked.single, ('12', 'y la factura '));
    expect(find.text('Otros'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_text(tester).compose().text, 'y la Factura FV-00012');
  });

  testWidgets('escribir la frase no pregunta en cada letra', (tester) async {
    var asked = 0;
    Future<void> write(String text) async {
      for (var end = 1; end <= text.length; end++) {
        await tester.enterText(_input, text.substring(0, end));
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(seconds: 1));
    }

    await _pump(tester, search: (query, open, before) async {
      asked++;
      return query.contains(' ') ? const [] : _all;
    });
    await write('el #764 está listo para entregar?');
    expect(asked, 4, reason: 'al abrir y una por cada cifra');
    expect(_list, findsNothing);

    asked = 0;
    await write('#bianchi de juan está lista para entregar?');
    // Una por letra hasta que la frase no calza con nada, y otra al parar.
    expect(asked, lessThanOrEqualTo('#bianchi d'.length + 1));
    expect(_list, findsNothing);
  });

  testWidgets('una medida se sigue buscando', (tester) async {
    await _pump(tester, search: (query, open, before) async => _all);
    await _type(tester, 'un neumático #700 x 25');
    expect(_list, findsOneWidget);
    await _type(tester, 'el #700 está');
    expect(_list, findsNothing);
  });

  testWidgets('sin una fila marcada, Tab sigue de largo', (tester) async {
    await _pump(tester, search: (query, open, before) async => _all);
    await _type(tester, '#bianchi trek');
    expect(_list, findsOneWidget);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_text(tester).references, isEmpty);
    expect(tester.widget<TextField>(_input).focusNode!.hasFocus, isFalse);
  });

  testWidgets('copiar da el nombre, y pegarlo es otra vez la pieza',
      (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await _pump(tester);
    await _type(tester, 'mira #');
    await _key(tester, LogicalKeyboardKey.enter);
    final text = _text(tester);
    text.selection =
        TextSelection(baseOffset: 0, extentOffset: text.text.length);
    await tester.pump();
    Actions.invoke(
      primaryFocus!.context!,
      const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
    );
    await tester.pump();
    expect(text.text, isEmpty, reason: 'se cortó');
    expect(clipboard, 'mira Trabajo PG-00764 ');

    await _type(tester, 'oye, ${clipboard!}');
    expect(text.references.single.id, _id(1));
    expect(text.compose().text, 'oye, mira Trabajo PG-00764');
  });

  testWidgets('con más de ocho avisa y no pierde lo escrito', (tester) async {
    final panel = await _pump(tester);
    final text = _text(tester);
    AIAssistantReference customer(int n) => AIAssistantReference(
        kind: AIAssistantReferenceKind.customer,
        id: _id(n),
        label: 'Cliente $n');
    await tester.showKeyboard(_input);
    for (var n = 1; n <= 8; n++) {
      text.cite(customer(n));
    }
    // Se quita uno, se cita otro y se devuelve el primero.
    final eight = text.text;
    text.value = TextEditingValue(
        text: eight.substring(2),
        selection: TextSelection.collapsed(offset: eight.length - 2));
    text.cite(customer(9));
    text.value = TextEditingValue(
        text: '${eight.substring(0, 2)}${text.text}',
        selection: const TextSelection.collapsed(offset: 0));
    await tester.pump();
    expect(text.references, hasLength(9));
    await tester.tap(_send);
    await tester.pump();
    expect(panel.engine.turns, isEmpty);
    expect(text.references, hasLength(9));
    expect(find.text('Caben 8 registros por mensaje.'), findsOneWidget);
  });

  testWidgets('el botón se puede usar con lector de pantalla', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    expect(
      tester.getSemantics(
          find.byKey(const ValueKey<String>('ai-assistant-cite'))),
      containsSemantics(
        label: 'Citar un registro',
        isButton: true,
        hasTapAction: true,
        isEnabled: true,
        hasEnabledState: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('con la letra al doble la lista y la pieza se leen enteras',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, size: const Size(384, 860));
    await _type(tester, 'mira #');
    expect(tester.takeException(), isNull);
    final row = find
        .byKey(ValueKey<String>('ai-reference-option-workshopJob-${_id(1)}'));
    final lines = tester
        .widgetList<RichText>(
            find.descendant(of: row, matching: find.byType(RichText)))
        .length;
    expect(lines, greaterThanOrEqualTo(3));
    for (final text in tester.renderObjectList<RenderBox>(
        find.descendant(of: row, matching: find.byType(RichText)))) {
      final top = text.localToGlobal(Offset.zero).dy;
      expect(top, greaterThanOrEqualTo(tester.getTopLeft(row).dy - 0.5));
      expect(top + text.size.height,
          lessThanOrEqualTo(tester.getBottomLeft(row).dy + 0.5));
    }
    await _key(tester, LogicalKeyboardKey.enter);
    expect(tester.takeException(), isNull);
    final chip = tester.getRect(find.byType(AIAssistantReferenceChip));
    expect(chip.height, lessThan(70), reason: 'la letra no crece dos veces');
  });

  group('dictar', () {
    Future<void> onPhone(Future<void> Function() body) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    testWidgets(
        'agrega después de lo citado y se manda al detenerlo',
        (tester) => onPhone(() async {
              final panel = await _pump(tester);
              await _type(tester, 'mira #');
              await _key(tester, LogicalKeyboardKey.enter);
              final microphone = _Microphone(tester);
              await microphone.start();
              await microphone.hears('está');
              await microphone.hears('está listo');
              await microphone.finish();
              await tester.pumpAndSettle();
              expect(panel.engine.turns.single.text,
                  'mira Trabajo PG-00764 está listo');
              expect(panel.engine.turns.single.references.single.id, _id(1));
              await microphone.hears('está listo hoy', last: true);
              expect(_text(tester).text, isEmpty,
                  reason: 'lo que llega tarde no vuelve a llenar la caja');
            }));

    testWidgets(
        'al quedar callado el texto espera en la caja',
        (tester) => onPhone(() async {
              final panel = await _pump(tester);
              final microphone = _Microphone(tester);
              await microphone.start();
              await microphone.hears('qué sigue');
              await microphone.silence();
              await microphone.hears('qué sigue hoy', last: true);
              await tester.pumpAndSettle();
              expect(panel.engine.turns, isEmpty);
              expect(_text(tester).text, 'qué sigue hoy');
              await _type(tester, 'qué sigue hoy en el taller');
              await microphone.hears('qué sigue', last: true);
              expect(_text(tester).text, 'qué sigue hoy en el taller');
              // La librería deja corriendo su propio plazo de silencio.
              await tester.pump(const Duration(seconds: 6));
            }));

    testWidgets(
        'lo que se quita mientras se dicta no vuelve ni se manda',
        (tester) => onPhone(() async {
              final panel = await _pump(tester);
              await _type(tester, 'mira #');
              await _key(tester, LogicalKeyboardKey.enter);
              final microphone = _Microphone(tester);
              await microphone.start();
              await microphone.hears('está');
              await tester.tap(find.byType(AIAssistantReferenceChip));
              await tester.pump();
              expect(microphone.calls, contains('cancel'));
              await microphone.hears('está listo');
              await microphone.silence();
              await tester.pumpAndSettle();
              expect(_text(tester).references, isEmpty);
              expect(_text(tester).text, 'mira está');
              expect(panel.engine.turns, isEmpty);
            }));

    testWidgets(
        'callado no manda lo que ya estaba escrito',
        (tester) => onPhone(() async {
              final panel = await _pump(tester);
              await _type(tester, 'un borrador');
              final microphone = _Microphone(tester);
              await microphone.start();
              await microphone.finish();
              await tester.pumpAndSettle();
              expect(panel.engine.turns, isEmpty);
              expect(_text(tester).text.trim(), 'un borrador');
            }));

    testWidgets(
        'al cambiar de cuenta se corta',
        (tester) => onPhone(() async {
              final panel = await _pump(tester);
              await _type(tester, 'mira #');
              await _key(tester, LogicalKeyboardKey.enter);
              final microphone = _Microphone(tester);
              await microphone.start();
              await panel.session.synchronize(
                authUserId: null,
                profile: null,
                profileIsLoading: false,
                profileLoadIssue: null,
                cachedTenantId: null,
                resolveTenantId: () async => null,
              );
              await tester.pump();
              await microphone.hears('está listo', last: true);
              expect(_text(tester).references, isEmpty);
              expect(_text(tester).text.contains('listo'), isFalse);
            }));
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
    final panel = await _pump(tester, search: (query, open, before) async {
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

  testWidgets('la ficha abierta dentro de una página también es lo abierto',
      (tester) async {
    List<AIAssistantReference>? offered;
    final panel = await _pump(tester, search: (query, open, before) async {
      offered = open;
      return _all;
    });
    final workspaceOwner = Object();
    final workspace = panel.workspaces.activeWorkspace!
      ..currentRoute = '/taller/pegas';
    workspace.showRecord(workspaceOwner, '/taller/pegas/${_id(1)}',
        isOnTop: () => true);
    await _type(tester, 'mira #');
    expect(offered!.single.id, _id(1));
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AIAssistantReferenceChip));
    expect(panel.workspaces.pushed, isEmpty, reason: 'ya se está viendo');
    workspace.hideRecord(workspaceOwner);
    await tester.tap(find.byType(AIAssistantReferenceChip));
    expect(panel.workspaces.pushed, hasLength(1));
  });

  testWidgets(
      'una respuesta vieja no reemplaza a la de lo escrito, y Enter '
      'espera la que falta', (tester) async {
    final answers = <String, Completer<List<AIAssistantReferenceOption>>>{};
    final panel = await _pump(tester,
        search: (query, open, before) => (answers[query] =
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
    await _pump(tester, search: (query, open, before) async {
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

    test('la pieza de otra caja no se convierte en un registro de ésta', () {
      final one = cited();
      final other = AIAssistantReferenceTextController()
        ..value = const TextEditingValue(
            text: '#', selection: TextSelection.collapsed(offset: 1))
        ..cite(_invoice.reference);
      final foreign = one.text.substring(3, 4);
      if (foreign == other.text.substring(0, 1)) return; // una en cinco mil
      final pasted = other.adopt(
        other.value,
        TextEditingValue(text: '${other.text}$foreign!'),
      );
      expect(pasted.text, '${other.text}!');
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
      testWidgets('captura los documentos de una respuesta, $name',
          (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        debugDisableShadows = false;
        try {
          final panel = await _pump(
            tester,
            brightness: brightness,
            size: size,
            lookUp: (names) async => {
              for (final name in names)
                name: AIAssistantReference(
                  kind: name.startsWith('GTO')
                      ? AIAssistantReferenceKind.expense
                      : AIAssistantReferenceKind.purchaseInvoice,
                  id: _id(names.indexOf(name) + 1),
                  label: '',
                ),
            },
          );
          panel.engine.reply = 'Es el **GTO-09176**: \$35.000 en efectivo, '
              'anotado el 28 de diciembre. La compra 98394 es otra.\n\n'
              '| Gasto | Fecha | Monto |\n|---|---|---|\n'
              '| GTO-09170 | 23 dic | \$12.500 |\n'
              '| GTO-09176 | 28 dic | \$35.000 |\n';
          await _type(tester, 'el gasto de la cadena');
          await _key(tester, LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          await captureFrame('documentos_$name');
        } finally {
          debugDisableShadows = true;
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}
