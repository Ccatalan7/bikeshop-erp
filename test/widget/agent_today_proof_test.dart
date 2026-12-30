import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_controller.dart';
import 'package:vinabike_erp/modules/accounting/transfer_receipts/services/transfer_receipt_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_proof.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/agent_today_view.dart';
import 'package:vinabike_erp/shared/services/ocr_file_handoff_service.dart';
import 'package:vinabike_erp/shared/services/right_toolbar_service.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/agent_today_bar.dart';
import '../support/fake_agent_today_service.dart';
import '../support/fake_transfer_receipt_service.dart';
import '../support/frame_capture.dart';
import '../support/receipt_picture.dart';
import '../support/today_jobs_fixture.dart' show todayAt;
import '../support/today_shop_day_fixture.dart';

class _Picker extends FilePicker {
  _Picker(this.picture);

  final Uint8List picture;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([
        PlatformFile(
            name: 'comprobante.png', size: picture.length, bytes: picture),
      ]);
}

/// Un archivo soltado, sin leerlo del disco.
class _Dropped extends DropItemFile {
  _Dropped(super.path, this.picture);

  final Uint8List picture;

  @override
  Future<Uint8List> readAsBytes() async => picture;
}

/// «Esperan la cartola» recibe el comprobante, y su ficha se abre encima de la
/// lista.
void main() {
  final picture = receiptPicture();
  late FakeTransferReceiptService receipts;
  late FakeAgentTodayService service;
  late AgentTodayBar bar;
  late OcrFileHandoffService ocr;

  setUpAll(() async {
    await initializeDateFormatting('es_CL');
    await prepareFrameCapture();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'http://127.0.0.1:54321', publishableKey: 'k');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'right_toolbar_blur_enabled': false});
    receipts = FakeTransferReceiptService(
        reading: readingOf('Tomas Vera Diaz', 118300));
    TransferReceiptService.shared = receipts;
    FilePicker.platform = _Picker(picture);
    service = FakeAgentTodayService(items: todayShopRows())
      ..byWeight = true
      ..isOwner = true
      ..hours = (todayAt(0, 10, 30), todayAt(0, 19))
      ..statement = (
        through: todayAt(-13, 12).split('T').first,
        items: [
          {
            'key': 'bill:planned:1',
            'kind': 'bill_unclear',
            'group': 'calm',
            'audience': 'owner',
            'bill': {
              'key': 'planned:1',
              'kind': 'planned',
              'title': 'Contador',
              'amount': 42000,
              'on': todayAt(-9, 12).split('T').first,
            },
          },
        ],
      );
    ocr = OcrFileHandoffService();
    bar = AgentTodayBar(service, providers: [
      ChangeNotifierProvider<OcrFileHandoffService>.value(value: ocr),
    ]);
  });
  tearDown(
      () => TransferReceiptService.shared = const TransferReceiptService());

  final line = find.byKey(const ValueKey('agent-today-statement'));
  final zone = find.byKey(const ValueKey('agent-today-proof'));
  final target = find.descendant(
      of: find.byType(AgentTodayView), matching: find.byType(DropTarget));
  Finder part(String name) => find.byKey(ValueKey('transfer-receipt-$name'));

  Future<void> reach(WidgetTester tester) => tester.scrollUntilVisible(
        line,
        300,
        scrollable: find
            .descendant(
                of: find.byType(AgentTodayView),
                matching: find.byType(Scrollable))
            .first,
      );

  Future<void> open(WidgetTester tester) async {
    await reach(tester);
    await bar.tap(tester, line);
  }

  final at =
      DropEventDetails(localPosition: Offset.zero, globalPosition: Offset.zero);
  Future<void> drop(WidgetTester tester, List<String> names) async {
    final over = tester.widget<DropTarget>(target);
    over.onDragEntered!(at);
    await tester.pumpAndSettle();
    expect(find.text('Suelta el comprobante'), findsOneWidget);
    over.onDragDone!(DropDoneDetails(
      files: [for (final name in names) _Dropped('/tmp/$name', picture)],
      localPosition: Offset.zero,
      globalPosition: Offset.zero,
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('apagado, la línea queda como siempre', (tester) async {
    receipts.on = false;
    await bar.pump(tester);
    await open(tester);
    expect(zone, findsNothing);
    expect(target, findsNothing);
  });

  testWidgets('se sube, se anota, y al volver «Hoy» se leyó otra vez',
      (tester) async {
    await bar.pump(tester);
    await reach(tester);
    expect(zone, findsNothing);
    await open(tester);
    expect(find.text('Subir un comprobante'), findsOneWidget);
    await bar.tap(tester, zone);
    expect(bar.toolbar.assistantTab, AssistantTab.proof);
    expect(find.text('Comprobante'), findsOneWidget);
    expect(find.text('A Tomás Vera'), findsOneWidget);

    await bar.tap(tester, find.text(r'Anotar $118.300'));
    expect(find.text('Pago anotado'), findsOneWidget);
    final reads = service.loads;
    TransferReceiptService.changes.value++;
    await tester.pump(const Duration(seconds: 2));
    expect(service.loads, greaterThan(reads));

    await bar.tap(tester, find.text('Listo'));
    expect(bar.toolbar.assistantTab, AssistantTab.today);
    expect(bar.today.proof, isNull);
    expect(line, findsOneWidget);
  });

  testWidgets('se suelta encima, aunque la línea esté cerrada', (tester) async {
    await bar.pump(tester);
    await reach(tester);
    await drop(tester, ['comprobante.png']);
    expect(find.text('A Tomás Vera'), findsOneWidget);
    // La flecha de arriba vuelve a la lista.
    bar.toolbar.closeAssistantPage();
    await tester.pumpAndSettle();
    expect(line, findsOneWidget);
    expect(find.text('Suelta el comprobante'), findsNothing);
  });

  testWidgets('de a uno, y lo que no es una foto ni un PDF no entra',
      (tester) async {
    await bar.pump(tester);
    await reach(tester);
    await drop(tester, ['planilla.xlsx']);
    expect(find.text('Sólo una foto o un PDF'), findsOneWidget);
    expect(bar.toolbar.assistantTab, AssistantTab.today);

    await drop(tester, ['notas.txt', 'uno.png', 'dos.png']);
    expect(find.text('De a uno: se abrió uno.png'), findsOneWidget);
    expect(bar.toolbar.assistantTab, AssistantTab.proof);
  });

  testWidgets('leyendo, sin poder leer, y lo que no es una transferencia',
      (tester) async {
    receipts.readError = StateError('sin red');
    await bar.pump(tester);
    await open(tester);
    await bar.tap(tester, zone);
    expect(find.text('No se pudo leer'), findsOneWidget);

    receipts
      ..readError = null
      ..reading = null;
    await bar.tap(tester, part('read-again'));
    expect(find.text('No es una transferencia'), findsOneWidget);
    expect(find.text('Registrar un gasto'), findsOneWidget);
  });

  testWidgets('como gasto, va a su forma con la imagen', (tester) async {
    receipts.reading = null;
    final toolbar = RightToolbarService();
    addTearDown(toolbar.dispose);
    final proof = TransferReceiptController(
      load: () async =>
          (bytes: picture, name: 'comprobante.png', mimeType: 'image/png'),
    );
    await proof.start();
    var closed = 0;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<OcrFileHandoffService>.value(value: ocr),
        ChangeNotifierProvider<RightToolbarService>.value(value: toolbar),
      ],
      child: MaterialApp(
        theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike, brightness: Brightness.light),
        home: Scaffold(
            body: AgentTodayProof(proof: proof, onClose: () => closed++)),
      ),
    ));
    await tester.tap(find.text('Registrar un gasto'));
    final handed = ocr.take(OcrFileHandoffTarget.quickExpense);
    expect(handed?.bytes, picture);
    expect(handed?.extension, 'png');
    expect(toolbar.activeTool, ToolbarTool.expenses);
    expect(closed, 1);
  });

  testWidgets('un sueldo sin guardar abre Nóminas', (tester) async {
    receipts.reading = readingOf('Tomas Vera Diaz', 55000);
    await bar.pump(tester);
    await open(tester);
    await bar.tap(tester, zone);
    await bar.tap(tester, part('option-payroll'));
    await bar.tap(tester, find.text('Abrir Nóminas'));
    expect(bar.workspaces.opened, ['/hr/payroll']);
  });

  for (final brightness in Brightness.values) {
    final tone = brightness == Brightness.dark ? '-oscuro' : '';
    for (final (name, size) in [
      ('computador', AgentTodayBar.desktop),
      ('telefono', AgentTodayBar.phone),
    ]) {
      testWidgets('capturas $name$tone', (tester) async {
        await bar.pump(tester, size: size, brightness: brightness);
        await open(tester);
        await tester.ensureVisible(zone);
        await tester.pumpAndSettle();
        await captureFrame('hoy-cartola-$name$tone');
        if (name == 'computador') {
          tester.widget<DropTarget>(target).onDragEntered!(at);
          await tester.pumpAndSettle();
          await captureFrame('hoy-soltar$tone');
          tester.widget<DropTarget>(target).onDragExited!(at);
          await tester.pumpAndSettle();
        }
        await bar.tap(tester, zone);
        await captureFrame('hoy-comprobante-$name$tone');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
