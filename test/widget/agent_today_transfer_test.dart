import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/cash_count_copy.dart'
    show cashMoney;
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_transfer.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_dues_service.dart';
import 'package:vinabike_erp/modules/purchases/services/supplier_transfer_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_supplier_dues_gateway.dart';
import '../support/fake_supplier_transfer_gateway.dart';
import '../support/frame_capture.dart';
import '../support/real_fonts.dart';

/// «Transferir a un proveedor» en la barra real, de la fila a quedar anotada
/// (dueño, 2026-12-29: «¿qué es lo que ejecutaría el botón de ya transferí?»).
void main() {
  setUpAll(() async {
    await loadRealFonts();
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es_CL');
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  const key = 'quote:11111111-1111-4111-8111-111111111111:pay';
  final now = DateTime.now().toUtc();

  late FakeAgentTodayService service;
  late FakeSupplierTransferGateway gateway;
  late FakeSupplierDuesGateway dues;
  late AgentTodayBar bar;

  Map<String, Object?> pay() => {
        'key': key,
        'kind': 'order_pay',
        'group': 'first',
        'audience': 'owner',
        'conversation_id': 'chat-norte',
        'chat': {
          'text': 'Cotización 400123',
          'at': now.subtract(const Duration(minutes: 40)).toIso8601String(),
          'from_customer': true,
          'channel': 'whatsapp',
        },
        'order': {
          'id': '11111111-1111-4111-8111-111111111111',
          'supplier': 'Distribuidora Norte',
          'supplier_id': 'norte',
          'ref': '400123',
          'total': 84760,
          'owes': 6000,
          'asked': 7,
          'lacks': 3,
        },
      };

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    service = FakeAgentTodayService(
        items: [pay(), ...FakeAgentTodayService.defaultItems()])
      ..isOwner = true;
    gateway = FakeSupplierTransferGateway(supplierTransferSheet(now: now))
      ..onNoted = (() => service.items.removeWhere((row) => row['key'] == key))
      ..onUndone = (() => service.items.insert(0, pay()));
    dues = FakeSupplierDuesGateway([], quotes: [supplierQuote('11111111')]);
    SupplierTransferService.shared =
        SupplierTransferService(gateway: gateway, onChanged: () {});
    SupplierDuesService.shared = SupplierDuesService(gateway: dues);
  });

  tearDown(() {
    pickTransferProof = pickTransferProofFile;
    SupplierTransferService.shared = SupplierTransferService();
    SupplierDuesService.shared = SupplierDuesService();
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = AgentTodayBar.desktop,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    bar = AgentTodayBar(service);
    await bar.pump(tester,
        size: size, brightness: brightness, textScale: textScale);
  }

  final row = AgentTodayBar.run(key);
  final action = AgentTodayBar.action;
  final amount = find.byKey(const ValueKey('agent-today-transfer-amount'));
  Finder part(String name) =>
      find.byKey(ValueKey('agent-today-transfer-$name'));
  final discount = find.byKey(const ValueKey('agent-today-discount-deuda'));
  Finder inSheet(Finder finder) =>
      find.descendant(of: find.byType(AgentTodayTransfer), matching: finder);

  Future<void> tap(WidgetTester tester, Finder finder) =>
      bar.tap(tester, finder);

  Future<void> open(WidgetTester tester) => tap(tester, row);

  for (final (screen, size) in [
    ('computador', AgentTodayBar.desktop),
    ('telefono', AgentTodayBar.phone),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('de la fila a quedar anotada: $screen, ${brightness.name}',
          (tester) async {
        final name = '$screen-${brightness.name}';
        await pump(tester, size: size, brightness: brightness);
        await captureFrame('transferir-1-lista-$name');
        await open(tester);
        expect(find.text('Transferir a'), findsOneWidget);
        expect(find.text('Distribuidora Norte'), findsWidgets);
        expect(tester.widget<Text>(amount).data, r'$84.760');
        expect(find.textContaining('DIST NORTE', findRichText: true),
            findsOneWidget);
        expect(tester.takeException(), isNull);
        // A la vista, un solo botón con relleno además de «⋯».
        expect(inSheet(find.byType(FilledButton)), findsOneWidget);
        await captureFrame('transferir-2-ficha-$name');

        // Cuánto falta de cada uno, en su renglón y sólo si se abre.
        expect(find.text('faltan 8'), findsNothing);
        await tap(tester, find.text('3 de 7 incompletos'));
        expect(find.text('faltan 8'), findsOneWidget);
        expect(find.text('falta 1'), findsOneWidget);
        expect(find.text('faltan 4 de 12'), findsOneWidget);
        expect(find.text(r'subió $1.827'), findsOneWidget);
        expect(find.textContaining('falta desde'), findsOneWidget);
        await captureFrame('transferir-2b-abierta-$name');
        expect(tester.takeException(), isNull);

        await tap(tester, part('copy'));
        expect(bar.copied, ['84760']);
        // Descontar después de copiar: lo copiado ya no es lo que se paga.
        await tap(tester, discount);
        expect(tester.widget<Text>(amount).data, r'$78.760');
        expect(find.text(r'Copiaste $84.760'), findsOneWidget);
        await tap(tester, part('copy'));
        expect(bar.copied, ['84760', '78760']);
        expect(find.text(r'$84.760 menos $6.000 a favor'), findsOneWidget);

        await tap(tester, action);
        expect(find.text(r'Anotar $78.760'), findsOneWidget);
        await captureFrame('transferir-3-anotar-$name');
        expect(tester.takeException(), isNull);
        expect(find.text('Ayer'), findsNothing);
        await tap(tester, part('day'));
        await captureFrame('transferir-3b-fecha-$name');
        await tap(tester, find.text('Ayer'));
        expect(find.text('Otro día'), findsNothing,
            reason: 'elegido y cerrado');
        await tap(tester, action);

        final sent = gateway.noted.single;
        expect(sent['amount'], 78760);
        expect(sent['source'], 'bank');
        expect(sent['dues'], ['deuda']);
        expect(sent['key'], key);
        expect(find.text(r'Pago anotado · $78.760'), findsOneWidget);
        expect(find.text('Ayer · del banco'), findsOneWidget);
        expect(find.textContaining('Siguiente: '), findsOneWidget);
        await captureFrame('transferir-4-anotada-$name');
        expect(tester.takeException(), isNull);

        await tap(tester, AgentTodayBar.next);
        expect(find.byType(AgentTodayTransfer), findsNothing);
        bar.toolbar.closeAssistantPage();
        await tester.pumpAndSettle();
        expect(row, findsNothing, reason: 'ya no está por transferir');
      });
    }
  }

  testWidgets('«Deshacer» la devuelve, y otra anotación es otra',
      (tester) async {
    await pump(tester);
    await open(tester);
    await tap(tester, action);
    await tap(tester, action);
    expect(gateway.noted, hasLength(1));
    await tap(tester, find.text('Deshacer'));
    expect(gateway.undone, ['anticipo-1']);
    expect(find.text('Ya transferí'), findsOneWidget);
    await tap(tester, action);
    await tap(tester, action);
    expect(gateway.noted, hasLength(2));
    expect(gateway.noted.last['operation'],
        isNot(gateway.noted.first['operation']));
  });

  testWidgets('lo que ya mostró la cartola no se deshace, y se dice por qué',
      (tester) async {
    await pump(tester);
    await open(tester);
    await tap(tester, action);
    await tap(tester, action);
    gateway.failure = 'supplier_transfer_in_bank';
    await tap(tester, find.text('Deshacer'));
    expect(find.text('Ya salió en la cartola'), findsOneWidget);
    expect(find.text(r'Pago anotado · $84.760'), findsOneWidget);
  });

  testWidgets('si falló, un segundo intento es la misma transferencia',
      (tester) async {
    await pump(tester);
    await open(tester);
    await tap(tester, action);
    await tap(tester, part('source'));
    await tap(tester, find.text('De la caja'));
    gateway.failure = 'sin red';
    await tap(tester, action);
    expect(find.text('No se pudo guardar'), findsOneWidget);
    expect(find.text(r'Anotar $84.760'), findsOneWidget);
    gateway.failure = null;
    await tap(tester, action);
    expect(gateway.noted.single['source'], 'cash');
  });

  testWidgets('si ya estaba pagada en una compra, dice en cuál y no la anota',
      (tester) async {
    gateway.answer = {
      'paid': {
        'id': 'compra',
        'number': '9107',
        'on': now.subtract(const Duration(days: 1)).toIso8601String(),
        'amount': 84760,
      },
    };
    await pump(tester);
    await open(tester);
    await tap(tester, action);
    await tap(tester, action);
    expect(find.text('Ya estaba pagada'), findsOneWidget);
    expect(find.textContaining('Factura 9107'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
    // Era otra: una persona lo dice.
    await tap(tester, find.text('Anotarla'));
    expect(gateway.noted.last['again'], isTrue);
    expect(find.text(r'Pago anotado · $84.760'), findsOneWidget);
  });

  for (final (left, title, other) in [
    (84000, 'No alcanza en el banco', 'Disponible en el banco'),
    (340000, 'Disponible en el banco', 'No alcanza en el banco'),
  ]) {
    testWidgets('con $left en el banco: «$title», y se anota igual',
        (tester) async {
      gateway.sheetRow = {
        ...supplierTransferSheet(now: now),
        'funds': {'bank': left, 'cash': 120000},
      };
      await pump(tester);
      await open(tester);
      expect(inSheet(find.text(title)), findsOneWidget);
      expect(inSheet(find.textContaining(cashMoney(left))), findsOneWidget);
      expect(find.text(other), findsNothing);
      expect(
          tester
              .widget<FilledButton>(inSheet(find.byType(FilledButton)))
              .enabled,
          isTrue);
      if (left < 84760) await captureFrame('transferir-no-alcanza');
    });
  }

  testWidgets('el monto se corrige ahí mismo', (tester) async {
    await pump(tester);
    await open(tester);
    await tap(tester, action);
    await tap(tester, part('amount-row'));
    await tester.enterText(
        find.byKey(const ValueKey('agent-today-transfer-amount-field')),
        '80000');
    await tester.pumpAndSettle();
    // Sin apretar «Listo»: lo escrito vale igual.
    await tap(tester, action);
    expect(gateway.noted.single['amount'], 80000);
  });

  testWidgets('el comprobante se guarda después, y si falla no pierde el pago',
      (tester) async {
    pickTransferProof = () async =>
        (bytes: Uint8List.fromList([1, 2, 3]), name: 'transferencia.png');
    await pump(tester);
    await open(tester);
    await tap(tester, action);
    await tap(tester, part('proof'));
    expect(find.text('transferencia.png'), findsOneWidget);
    await tap(tester, action);
    expect(gateway.saved, ['transferencia.png']);
    expect(gateway.attached, ['anticipo-1 archivo-1']);
    expect(find.text('Guardado'), findsOneWidget);
    // Queda puesto en su chat, sin mandar.
    await tap(tester, find.text('Ponerlo en su chat'));
    expect(bar.chats.hasOfferedComposerAttachments('chat-norte'), isTrue);
    expect(bar.toolbar.chats, ['chat-norte proveedor']);
  });

  testWidgets('preguntar deja el mensaje escrito, y al volver sigue lo elegido',
      (tester) async {
    await pump(tester);
    await open(tester);
    await tap(tester, discount);
    await tap(tester, part('mismatch'));
    await tap(tester, part('ask'));
    // Un solo mensaje, y se distingue lo de esta cotización de lo de antes.
    final draft = bar.chats.getConversationDraft('chat-norte')!;
    expect(draft.body, startsWith('Hola Alex'));
    expect(draft.body, contains('Funda de cambio (1)'));
    expect(draft.body, contains('\n\nQuedaron de antes 1 biela izquierda'));
    expect(draft.subtitle, 'Sin enviar');
    expect(bar.toolbar.chats, ['chat-norte proveedor']);
    // El chat ocupa la barra: al volver, la ficha se monta de nuevo.
    bar.toolbar.close();
    await tester.pumpAndSettle();
    expect(find.byType(AgentTodayTransfer), findsNothing);
    bar.toolbar.openTool(ToolbarTool.aiAssistant);
    await bar.unfold(tester);
    expect(tester.widget<Text>(amount).data, r'$78.760');
    // Tocarlo otra vez no lo escribe dos veces.
    await tap(tester, part('mismatch'));
    await tap(tester, part('ask'));
    expect(bar.chats.getConversationDraft('chat-norte')!.body, draft.body);
  });

  testWidgets('lo que la persona ya tenía escrito en ese chat no se pierde',
      (tester) async {
    await pump(tester);
    bar.chats.setConversationDraft('chat-norte', 'Alex, te llamo a las 5');
    await open(tester);
    await tap(tester, part('mismatch'));
    await tap(tester, part('ask'));
    final body = bar.chats.getConversationDraft('chat-norte')!.body;
    expect(body, startsWith('Alex, te llamo a las 5\n\nEn la cotización'));
    expect(body, isNot(contains('Hola')));
  });

  testWidgets('«No lo vamos a comprar» descarta también la cotización',
      (tester) async {
    dues.quotes = [supplierQuote('11111111-1111-4111-8111-111111111111')];
    await pump(tester);
    await open(tester);
    await tap(tester, AgentTodayBar.more);
    await tap(tester, find.text('No corresponde'));
    await tap(tester, find.text('No lo vamos a comprar'));
    expect(service.marks, ['dismissed $key']);
    expect(dues.dropped, ['11111111-1111-4111-8111-111111111111 drop']);
    await tap(tester, find.text('Deshacer'));
    expect(dues.dropped.last, '11111111-1111-4111-8111-111111111111 back');
  });

  testWidgets('apagado, o sin el detalle, sólo sale de la lista',
      (tester) async {
    gateway.sheetRow = supplierTransferSheet(now: now, on: false);
    await pump(tester);
    await open(tester);
    await tap(tester, action);
    expect(gateway.noted, isEmpty);
    expect(service.marks, ['done $key']);
    expect(find.text('Fuera de la lista'), findsOneWidget);
    await tap(tester, find.text('Deshacer'));
    expect(service.marks.last, 'back $key');
    expect(find.text('Ya transferí'), findsOneWidget);
  });

  testWidgets('si el detalle no carga, se reintenta y se puede marcar igual',
      (tester) async {
    gateway.failure = 'sin red';
    await pump(tester);
    await open(tester);
    expect(tester.widget<Text>(amount).data, r'$84.760');
    expect(find.text('No cargó el detalle'), findsOneWidget);
    gateway.failure = null;
    await tap(tester, find.text('Reintentar'));
    expect(find.text('No cargó el detalle'), findsNothing);
    expect(find.text('3 de 7 incompletos'), findsOneWidget);
  });

  testWidgets('si otra persona la anotó mientras se miraba, se dice',
      (tester) async {
    gateway.sheetRow = {
      ...supplierTransferSheet(now: now),
      'advance': {
        'id': 'anticipo-9',
        'supplier_id': 'norte',
        'amount': 84760,
        'on': now.toIso8601String().substring(0, 10),
        'source': 'bank',
        'by': 'Alex',
      },
    };
    await pump(tester);
    await open(tester);
    expect(find.text(r'Ya estaba anotada: $84.760'), findsOneWidget);
    expect(find.textContaining('Alex'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
    expect(action, findsNothing);
  });

  testWidgets('el «atrás» del teléfono vuelve del paso, y después a la lista',
      (tester) async {
    await pump(tester, size: AgentTodayBar.phone);
    await open(tester);
    await tap(tester, action);
    expect(find.text(r'Anotar $84.760'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ya transferí'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AgentTodayTransfer), findsNothing);
    expect(row, findsOneWidget);
    expect(bar.toolbar.activeTool, ToolbarTool.aiAssistant);
  });

  testWidgets('en un teléfono chico con letra grande nada se corta',
      (tester) async {
    await pump(tester,
        size: const Size(360, 760),
        textScale: 1.35,
        brightness: Brightness.dark);
    await open(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    await tap(tester, part('mismatch'));
    for (final button in [
      part('ask'),
      discount,
      part('copy'),
      part('products'),
      part('chat'),
    ]) {
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await captureFrame('transferir-letra-grande');
    await tap(tester, action);
    await captureFrame('transferir-letra-grande-anotar');
    expect(tester.takeException(), isNull);
  });
}
