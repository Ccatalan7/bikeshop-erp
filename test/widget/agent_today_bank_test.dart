import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vinabike_erp/modules/accounting/bank_reconciliation/widgets/bank_question_panel.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_row_button.dart';
import 'package:vinabike_erp/shared/services/workspace_manager.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

typedef _Data = Map<String, dynamic>;

class _Workspaces extends WorkspaceManager {
  _Workspaces() : super(sessionIdentity: 'bank-today-test');
  final routes = <String>[];
  @override
  Future<T?> pushActiveWorkspace<T>(String route) async {
    routes.add(route);
    return null;
  }
}

const _base = {'group': 'calm', 'audience': 'owner'};
_Data _statement({int pending = 2}) => {
      ..._base,
      'kind': 'bank_closed',
      'key': 'bank_closed:sheet',
      'import_id': 'sheet',
      'from': '2026-12-01',
      'to': '2026-12-16',
      'movements': 13 + pending,
      'pending': pending,
      'closed': {
        'operation': 5,
        'cardDeposit': 6,
        'rule': 2,
        'person': 0,
        'elsewhere': 0
      },
    };
_Data _question(
  String id, {
  String title = 'TALLER CENTRAL',
  String detail = 'Gastos del taller · 3 antes',
  String version = 'v1',
  List<String> labels = const ['Es eso'],
}) =>
    {
      ..._base,
      'kind': 'bank_question',
      'key': 'bank_question:$id:$version',
      'row_id': id,
      'version': version,
      'title': title,
      'detail': detail,
      'amount': 81500,
      'direction': 'debit',
      'import_id': 'sheet',
      'booking_date': '2026-12-12',
      'options': [
        for (final (n, name) in labels.indexed) {'label': name, 'option': n}
      ],
    };
const _unread = <String, dynamic>{
  ..._base,
  'kind': 'bank_unread',
  'key': 'bank_unread:j1',
  'message_id': 'mail',
  'title': 'Cartola por revisar',
  'reason': 'previous_missing',
  'detail': 'Falta la cartola anterior',
};
const _fee = <String, dynamic>{
  ..._base,
  'kind': 'bank_commission',
  'key': 'bank_commission:term:v1',
  'title': 'Comisión de tarjetas · diciembre',
  'detail': r'1,42 % de $500.000',
  'amount': 7100,
  'rate': 0.0142,
  'net_amount': 492900,
  'row_id': 'term',
  'version': 'v1',
  'options': [
    {'option': 0, 'label': 'Anotar comisión'}
  ],
};
const _missing = <String, dynamic>{
  ..._base,
  'kind': 'bank_missing',
  'key': 'bank_missing:p1',
  'title': 'Pago sin abono en la cartola',
  'detail': r'FV-90001 · Persona Inventada · $20.000 · aviso del 18/11',
  'invoice_id': 'venta-1',
  'payment_id': 'p1',
  'through': '2026-11-30',
};
const _reply = <String, dynamic>{
  'kind': 'chat_reply',
  'key': 'urgent',
  'group': 'first',
  'conversation_id': 'conversation',
  'customer': {'name': 'Cliente'},
  'chat': {
    'at': '2026-12-16T12:30:00Z',
    'text': 'Cambio de cámara',
    'channel': 'whatsapp',
    'from_customer': true
  },
};

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    if (frameCaptureDir == null) {
      await loadRealFonts();
    } else {
      await prepareFrameCapture();
    }
  });

  late FakeAgentTodayService service;
  late AgentTodayController today;
  late _Workspaces workspaces;
  late List<_Data> answers;
  late List<_Data> reversals;
  Future<_Data> Function(_Data)? answer;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    workspaces = _Workspaces();
    answers = [];
    reversals = [];
    answer = null;
    addTearDown(workspaces.dispose);
  });

  Future<void> mount(
    WidgetTester tester,
    List<_Data> items, {
    double width = 1400,
    double height = 1200,
    double panel = 410,
    double scale = 1,
    Brightness brightness = Brightness.light,
    bool closing = false,
    bool peek = false,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    service = FakeAgentTodayService(items: items)..isOwner = true;
    if (closing) {
      service.closing = {
        'closes_at': '2026-12-16T22:00:00Z',
        'waiting_keys': ['urgent'],
      };
    }
    today =
        AgentTodayController(service: service, manual: FakeShopManualService());
    addTearDown(today.dispose);
    final client = BankReviewClient(rpc: (name, params) async {
      if (name == 'answer_bank_question_v1') {
        answers.add(Map.of(params));
        if (answer != null) return answer!(params);
        return {'row_id': params['p_row_id'], 'can_undo': true};
      }
      if (name == 'get_bank_autopilot_v1') {
        expect(params['p_import_ids'], ['sheet']);
        return {
          'mode': 'on',
          'rows': [
            {'row_id': 'r1', 'import_id': 'sheet', 'can_undo': true}
          ]
        };
      }
      if (name == 'undo_bank_reconciliation_v1') {
        reversals.add(Map.of(params));
        return {'row_id': params['p_row_id']};
      }
      throw StateError('Comando inesperado $name');
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: today),
        ChangeNotifierProvider<WorkspaceManager>.value(value: workspaces),
      ],
      child: MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: brightness),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          maxScaleFactor: scale,
          child: Scaffold(
              body: Align(
            alignment: Alignment.topRight,
            child: SizedBox(
              width: width < 900 ? width : panel,
              child: RepaintBoundary(
                key: const ValueKey('bank-today-frame'),
                child: peek
                    ? AgentTodayPeek(
                        bankClient: client,
                        onSeeAll: () {},
                        clock: () => FakeAgentTodayService.now)
                    : AgentTodayView(
                        bankClient: client,
                        clock: () => FakeAgentTodayService.now),
              ),
            ),
          )),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('Resumen, seis preguntas, salto y «Ver N más»', (tester) async {
    await mount(
        tester,
        [
          _statement(pending: 10),
          for (var i = 1; i <= 10; i++)
            _question('row$i', title: 'PROVEEDOR $i'),
        ],
        height: 650);
    expect(find.text('Banco · 1 al 16 dic'), findsOneWidget);
    expect(find.text('23 movimientos'), findsOneWidget);
    expect(find.text('13 conciliados · 10 por aclarar'), findsOneWidget);
    expect(find.text('Abonos de tarjetas'), findsOneWidget);
    expect(find.text('Pagos con su venta o compra'), findsOneWidget);
    expect(find.text('Cargos con regla'), findsOneWidget);
    expect(find.byType(BankQuestionPanel), findsNWidgets(6));
    final top = tester.getTopLeft(find.text('Por aclarar')).dy;
    await tester.tap(find.text('Aclarar 10'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Por aclarar')).dy, lessThan(top));
    await tester.ensureVisible(find.text('Ver 4 más'));
    await tester.tap(find.text('Ver 4 más'));
    await tester.pumpAndSettle();
    expect(find.byType(BankQuestionPanel), findsNWidgets(10));
    expect(workspaces.routes, isEmpty);
    expect(service.marks, isEmpty);
  });

  testWidgets('Cero pendientes lleva a Solos de la cartola', (tester) async {
    await mount(tester, [_statement(pending: 0)]);
    expect(find.textContaining('Aclarar '), findsNothing);
    await tester.tap(find.text('Ver los 13'));
    await tester.pump();
    expect(workspaces.routes,
        ['/accounting/bank-reconciliation?import=sheet&view=solos']);
    expect(service.marks, isEmpty);
  });

  testWidgets('El cierre del día conserva la única tarjeta destacada',
      (tester) async {
    await mount(tester, [_reply, _statement(), _question('r1')], closing: true);
    expect(find.byKey(const ValueKey('agent-today-closing')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('agent-today-bank-summary')), findsNothing);
    expect(find.text('Banco · 1 al 16 dic'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Banco')).dy,
        greaterThan(tester.getTopLeft(find.text('Antes de cerrar')).dy));
  });

  testWidgets('Sin opciones y sin lectura abren sus destinos exactos',
      (tester) async {
    await mount(tester, [_question('r1', labels: []), _unread]);
    expect(find.text('Cartola sin leer'), findsOneWidget);
    expect(find.text('Falta la cartola anterior'), findsOneWidget);
    expect(find.text('Taller Central'), findsOneWidget);
    await tester.tap(find.text('Abrir').first);
    await tester.pump();
    await tester.tap(find.text('Abrir').last);
    await tester.pump();
    expect(
        workspaces.routes,
        unorderedEquals([
          '/accounting/bank-reconciliation?row=r1',
          '/accounting/bank-reconciliation?message=mail',
        ]));
    expect(answers, isEmpty);
    expect(service.marks, isEmpty);
  });

  testWidgets('Un pago que la cartola no trae abre su venta', (tester) async {
    await mount(tester, [_missing, _unread]);
    expect(find.text('Pago sin abono en la cartola'), findsOneWidget);
    expect(
        find.text(r'FV-90001 · Persona Inventada · $20.000 · aviso del 18/11'),
        findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Abrir la venta'));
    await tester.pump();
    expect(workspaces.routes, ['/sales/invoices/venta-1']);
    expect(answers, isEmpty, reason: 'mirar no lo deshace ni lo contesta');
  });

  for (final (name, width, panel, scale) in const [
    ('telefono', 384.0, 384.0, 1.0),
    ('computador', 1400.0, 405.0, 1.0),
    ('letra-grande', 360.0, 360.0, 1.5),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('Un pago sin abono, $name y ${brightness.name}',
          (tester) async {
        await mount(tester, [_missing, _unread],
            width: width,
            panel: panel,
            height: 420,
            scale: scale,
            brightness: brightness);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.bySemanticsLabel('Abrir la venta')).height,
            greaterThanOrEqualTo(width < 900 ? 48 : 0));
        await captureFrame('hoy-banco-sin-abono-$name-${brightness.name}',
            of: find.byKey(const ValueKey('bank-today-frame')));
      });
    }
  }

  testWidgets('Anotar la comisión usa la pregunta de la terminal',
      (tester) async {
    await mount(tester, [_fee]);
    expect(find.text('Comisión de tarjetas · diciembre'), findsOneWidget);
    expect(find.text(r'1,42 % de $500.000'), findsOneWidget);
    expect(find.textContaining(r'$7.100'), findsOneWidget);
    await tester.tap(find.text('Anotar'));
    await tester.pumpAndSettle();
    expect(answers.single['p_row_id'], 'term');
    expect(answers.single['p_option'], 0);
    expect(today.today!.items, isEmpty);
  });

  testWidgets('Una opción, fila ocupada, recibo y deshacer', (tester) async {
    final pending = Completer<_Data>();
    answer = (_) => pending.future;
    await mount(tester, [_statement(pending: 1), _question('r1')]);
    final target = tester.getCenter(find.text('Es eso'));
    await tester.tapAt(target);
    await tester.pump();
    await today.refresh();
    await tester.pump();
    await tester.tapAt(target);
    await tester.pump();
    expect(answers, hasLength(1));
    expect(answers.single['p_operation_key'], isNotEmpty);
    pending.complete({'row_id': 'r1', 'revision': 2});
    await tester.pumpAndSettle();
    expect(find.text('Taller Central'), findsNothing);
    expect(find.text('14 conciliados · 0 por aclarar'), findsOneWidget);
    expect(find.text('Movimiento conciliado'), findsOneWidget);
    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('bank-reconciliation-confirm-undo')));
    await tester.pumpAndSettle();
    expect(reversals.single['p_row_id'], 'r1');
    expect(find.text('Taller Central'), findsOneWidget);
    expect(service.marks, isEmpty);
  });

  testWidgets('Una falla no quita la fila y reintentar reutiliza la llave',
      (tester) async {
    answer = (_) async {
      if (answers.length == 1) throw StateError('falla simulada');
      return {'row_id': 'r1', 'can_undo': false};
    };
    await mount(tester, [_question('r1')]);
    await tester.tap(find.text('Es eso'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No se pudo aplicar'), findsOneWidget);
    expect(find.text('Taller Central'), findsOneWidget);
    expect(service.marks, isEmpty);
    await tester.tap(find.text('Es eso'));
    await tester.pumpAndSettle();
    expect(answers, hasLength(2));
    expect(answers.first['p_operation_key'], answers.last['p_operation_key']);
    expect(today.today!.items, isEmpty);
  });

  testWidgets('Versión cambiada, nueva mirada y recarga', (tester) async {
    answer = (_) async => {
          'stale': true,
          'question': answers.length == 1
              ? _question('r1',
                  version: 'v2', title: 'OTRO COMERCIO', labels: ['Es esa'])
              : null
        };
    await mount(tester, [_question('r1')]);
    await tester.tap(find.text('Es eso'));
    await tester.pumpAndSettle();
    expect(find.textContaining('La pregunta cambió'), findsOneWidget);
    expect(find.text('Otro Comercio'), findsOneWidget);
    await tester.tap(find.text('Es esa'));
    await tester.pumpAndSettle();
    expect(answers.last['p_version'], 'v2');
    expect(answers.last['p_operation_key'],
        isNot(answers.first['p_operation_key']));
    expect(find.text('Se está mirando de nuevo'), findsOneWidget);
    expect(find.text('Es esa'), findsNothing);
    await today.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Se está mirando de nuevo'), findsNothing);
    expect(find.text('Es eso'), findsOneWidget);
    expect(service.marks, isEmpty);
  });

  testWidgets('Una venta con nombre largo se elige leyéndola entera',
      (tester) async {
    const label = 'FV-301 · Cliente del Taller Central · 15/12';
    await mount(
        tester,
        [
          _question('r1', labels: [label])
        ],
        width: 360,
        panel: 360,
        scale: 1.4);
    // It does not fit in the column of buttons, so nothing is taken unread.
    expect(find.text(label), findsNothing);
    await tester.tap(find.text('Elegir'));
    await tester.pumpAndSettle();
    expect(answers, isEmpty);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(answers.single['p_option'], 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('El botón de la columna dice lo mismo en una línea',
      (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(
        tester,
        [
          _question('r1', labels: ['Esperar (7 días)']),
          _question('r2', labels: ['Venta sin registrar']),
          _question('r3'),
        ],
        width: 360,
        panel: 360);
    final buttons = find.byType(AIRowButton);
    final sizes = [
      for (final element in buttons.evaluate())
        tester.getSize(find.byWidget(element.widget)),
    ];
    expect(sizes, hasLength(3));
    expect(sizes.toSet(), hasLength(1));
    expect(find.bySemanticsLabel(RegExp('^Venta sin registrar · ')),
        findsOneWidget);
    await tester.tap(find.text('Esperar'));
    await tester.pumpAndSettle();
    expect(answers.single['p_row_id'], 'r1');
    await tester.tap(find.text('Anotar venta'));
    await tester.pumpAndSettle();
    expect(answers.last['p_row_id'], 'r2');
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets(
      'Una respuesta que llega después de cerrar Hoy actualiza el controlador',
      (tester) async {
    final pending = Completer<_Data>();
    answer = (_) => pending.future;
    await mount(tester, [_question('r1')]);
    await tester.tap(find.text('Es eso'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete({'row_id': 'r1', 'revision': 3});
    await tester.pumpAndSettle();
    expect(answers, hasLength(1));
    expect(today.today!.items, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('El chat abre la misma pregunta sin marcarla', (tester) async {
    await mount(tester, [_question('r1', labels: [])], peek: true);
    await tester.tap(find.text('Abrir'));
    await tester.pump();
    expect(workspaces.routes.single, '/accounting/bank-reconciliation?row=r1');
    expect(service.marks, isEmpty);
  });

  testWidgets('La elección explícita se aplica desde el teclado',
      (tester) async {
    await mount(tester, [
      _question('r1',
          title: 'SERVICIO NUBE',
          detail: 'Servicios digitales · 4 antes',
          labels: ['Siempre', 'Sólo esta vez'])
    ]);
    await tester.tap(find.text('Elegir'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Servicios digitales'), findsWidgets);
    expect(find.text('Abrir en Conciliación'), findsOneWidget);
    final label = find.text('Sólo esta vez');
    final focus = Focus.maybeOf(tester.element(label));
    expect(focus, isNotNull);
    focus!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(answers.single['p_option'], 1);
  });

  testWidgets('Vista normal del banco con el detalle de Siempre',
      (tester) async {
    await mount(
        tester,
        [
          _statement(pending: 4),
          {
            ..._question('nube',
                title: 'SERVICIO NUBE',
                detail: 'Servicios digitales · 4 antes',
                labels: ['Siempre', 'Sólo esta vez']),
            'amount': 1990
          },
          {
            ..._question('sueldo',
                title: 'Sueldo de Mecánica', detail: '7 al 13 dic'),
            'amount': 61400
          },
          {
            ..._question('proveedor',
                title: 'Proveedor sin factura',
                detail: 'Cierra al ingresar la compra',
                labels: ['Esperar']),
            'amount': 50600
          },
          {
            ..._question('cliente',
                title: 'CLIENTE TALLER',
                detail: 'Sin venta por este monto',
                labels: []),
            'direction': 'credit',
            'amount': 22700
          },
        ],
        panel: 405,
        height: 895);
    await tester.tap(find.text('Elegir'));
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate((w) =>
            w is Semantics &&
            w.properties.label == 'Servicio Nube → Servicios digitales'),
        findsOneWidget);
    expect(find.text('Servicios digitales'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    expect(find.text('Siempre'), findsOneWidget);
    expect(find.text('Sólo esta vez'), findsOneWidget);
    expect(find.text(r'−$1.990'), findsOneWidget);
    expect(find.text(r'+$22.700'), findsOneWidget);
    await captureFrame('hoy-banco-405-normal',
        of: find.byKey(const ValueKey('bank-today-frame')));
    await tester.tap(find.text('Abrir en Conciliación'));
    await tester.pump();
    expect(
        workspaces.routes.single, '/accounting/bank-reconciliation?row=nube');
    expect(answers, isEmpty);
    expect(service.marks, isEmpty);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'Hoy a todo el ancho con comisión y cartola sin leer, ${brightness.name}',
        (tester) async {
      await mount(
          tester,
          [
            _statement(pending: 1),
            _fee,
            _unread,
            _question('r1'),
          ],
          width: 1400,
          panel: 1400,
          height: 1000,
          brightness: brightness,
          scale: 1.5);
      final summary = find.byKey(const ValueKey('agent-today-bank-summary'));
      expect(tester.getSize(summary).width, greaterThan(1350));
      expect(find.text('Cartola sin leer'), findsOneWidget);
      expect(find.text('Anotar'), findsOneWidget);
      expect(find.text('Es eso'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await captureFrame('hoy-ancho-1400-${brightness.name}',
          of: find.byKey(const ValueKey('bank-today-frame')));
    });
  }

  for (final width in [360.0, 800.0, 1400.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('Banco, ${width.toInt()} y ${brightness.name}, letra grande',
          (tester) async {
        const option = 'FV-00317 · Taller Mecánico del Sector Norte · 11/12';
        await mount(
            tester,
            [
              _statement(),
              _question('r1',
                  title: 'CLIENTE DEL TALLER',
                  detail: '2 ventas por este monto',
                  labels: [option, 'FV-00216 · Cliente Taller · 12/12']),
              _question('r2',
                  title: 'Sueldo de Mecánica', detail: '7 al 13 dic'),
            ],
            width: width,
            brightness: brightness,
            height: 1440,
            scale: 1.5);
        await tester.ensureVisible(find.text('Elegir'));
        await tester.tap(find.text('Elegir'));
        await tester.pumpAndSettle();
        expect(find.text(option), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('hoy-banco-${width.toInt()}-${brightness.name}',
            of: find.byKey(const ValueKey('bank-today-frame')));
        await tester.ensureVisible(find.text(option));
        await tester.tap(find.text(option));
        await tester.pumpAndSettle();
        expect(answers.single['p_option'], 0);
        expect(answers.single['p_row_id'], 'r1');
        expect(find.byType(BankQuestionPanel), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
