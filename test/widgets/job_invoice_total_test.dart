import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/services/accounting_service.dart';
import 'package:vinabike_erp/modules/sales/models/job_invoice_difference.dart';
import 'package:vinabike_erp/modules/sales/models/sales_models.dart';
import 'package:vinabike_erp/modules/sales/services/sales_service.dart';
import 'package:vinabike_erp/modules/sales/widgets/job_invoice_total_dialog.dart';
import 'package:vinabike_erp/modules/sales/widgets/payment_form.dart';
import 'package:vinabike_erp/shared/services/database_service.dart';
import 'package:vinabike_erp/shared/services/payment_method_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';
import 'package:vinabike_erp/shared/services/tenant_table_changes.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/frame_capture.dart';

/// Un trabajo antiguo cuya factura no suma lo mismo: el cobro pregunta con cuál
/// total y cobra con ése, sin salir de ahí (20261231320000).
const _userId = '4d0d2f0e-53a6-4d57-8d0e-3a8f8c1f0c11';
const _tenantId = 'c0a80101-53a6-4d57-8d0e-3a8f8c1f0c11';

JobInvoiceDifference _differs({
  int invoice = 50000,
  int job = 49000,
  int paid = 0,
  bool canUpdate = true,
}) =>
    JobInvoiceDifference(
      invoiceNumber: 'FV-90069',
      invoiceTotal: invoice,
      jobNumber: 'PG-90034',
      jobTotal: job,
      paid: paid,
      canUpdate: canUpdate,
    );

/// El servidor de mentira: qué se le pidió y con qué se niega.
class _Server {
  final asked = <(String, Map<String, dynamic>)>[];
  final refusals = <Map<String, Object?>>[];

  /// Las tablas que se leyeron.
  final read = <String>[];

  /// La próxima llamada a esa función llega, y su respuesta se pierde.
  String? cut;

  Future<http.Response> answer(http.Request request) async {
    http.Response json(Object? body, [int status = 200]) =>
        http.Response(jsonEncode(body), status,
            headers: const {'content-type': 'application/json'},
            request: request);
    final name = request.url.pathSegments.last;
    if (request.url.path.contains('/rpc/')) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      asked.add((name, body));
      if (name == cut) {
        cut = null;
        throw http.ClientException('cortada', request.url);
      }
      if (refusals.isNotEmpty) return json(refusals.removeAt(0), 400);
      return json({
        'payment': {
          'id': 'pago-1',
          'tenant_id': _tenantId,
          'invoice_id': body['p_invoice_id'],
          'payment_method_id': body['p_payment_method_id'],
          'amount': body['p_amount'],
          'date': body['p_date'],
          'tax_treatment': body['p_tax_treatment'],
          'created_at': '2026-12-30T12:00:00Z',
          'updated_at': '2026-12-30T12:00:00Z',
        },
      });
    }
    read.add(name);
    return switch (name) {
      'user_profiles' => json([
          {'tenant_id': _tenantId, 'role': 'admin', 'permissions': const {}}
        ]),
      'payment_methods' => json([
          for (final (code, text) in const [
            ('card_debit', 'Tarjeta de débito'),
            ('cash', 'Efectivo'),
          ])
            {
              'id': 'medio-$code',
              'tenant_id': _tenantId,
              'code': code,
              'name': text,
              'account_id': 'cuenta',
              'is_active': true,
              'usage_scope': 'both',
            }
        ]),
      _ => json(const []),
    };
  }

  /// Como contesta la base cuando no suman lo mismo.
  void differs({int invoice = 50000, int job = 49000}) => refusals.add({
        'code': '23514',
        'message': 'La factura FV-90069 suma lo suyo y el trabajo PG-90034, '
            'otra cosa. No se registró ningún pago.',
        'hint': 'job_invoice_differs',
        'details': jsonEncode({
          'invoice_number': 'FV-90069',
          'invoice_total': invoice,
          'job_number': 'PG-90034',
          'job_total': job,
          'paid': 0,
          'can_update': true,
        }),
      });
}

final _server = _Server();

/// Nadie más cambia nada mientras dura la prueba.
class _NoChanges implements TenantTableChanges {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Completer<TenantTableChangeSubscription>().future;
}

Future<void> _pump(WidgetTester tester, Widget child,
    {Size size = const Size(390, 860),
    Brightness brightness = Brightness.light,
    double text = 1}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('es'),
    supportedLocales: const [Locale('es')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.resolve(
        preset: AppearancePresets.vinabike, brightness: brightness),
    builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: app!),
    home: Scaffold(body: SafeArea(child: child)),
  ));
  await tester.pumpAndSettle();
}

/// Deja terminar lo que el cobro refresca después, con la pantalla ya cerrada.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(minutes: 1));
}

/// Mientras pregunta, el botón de atrás sigue ocupado: su rueda nunca se queda
/// quieta.
Future<void> _wait(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

final _asInvoice = find.byKey(const ValueKey('charge-as-invoice'));
final _asJob = find.byKey(const ValueKey('charge-as-job'));

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('es');
    await Supabase.initialize(
      url: 'http://127.0.0.1:54321',
      publishableKey: 'test-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(_server.answer),
    );
    String part(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    await Supabase.instance.client.auth.recoverSession(jsonEncode({
      'access_token': '${part({'alg': 'none', 'typ': 'JWT'})}.${part({
            'exp': 4102444800,
            'sub': _userId,
            'role': 'authenticated',
          })}.firma',
      'expires_in': 3600,
      'refresh_token': 'renueva',
      'token_type': 'bearer',
      'user': {
        'id': _userId,
        'app_metadata': const <String, dynamic>{},
        'user_metadata': const <String, dynamic>{},
        'aud': 'authenticated',
        'created_at': '2026-09-29T00:00:00.000Z',
      },
    }));
    await prepareFrameCapture();
  });

  setUp(() {
    _server.asked.clear();
    _server.refusals.clear();
    _server.cut = null;
  });

  group('lo que dice la base', () {
    PostgrestException refusal(String? hint, Object? details) =>
        PostgrestException(
            message: 'x', code: '23514', hint: hint, details: details);

    test('se lee su detalle, y sólo de ese rechazo', () {
      const said = '{"invoice_number": "FV-90069", "invoice_total": 50000.00, '
          '"job_number": "PG-90034", "job_total": 49000, "paid": 0, '
          '"can_update": true, "job_id": "x"}';
      final read = JobInvoiceDifference.fromRefusal(
          refusal('job_invoice_differs', said))!;
      expect((read.invoiceTotal, read.jobTotal, read.paid, read.canUpdate),
          (50000, 49000, 0, true));
      expect('$read',
          'La factura FV-90069 suma \$50.000 y el trabajo PG-90034, \$49.000');
      for (final other in [
        refusal('order_changed', said),
        refusal('job_invoice_differs', 'no es un detalle'),
        refusal(null, null),
        StateError('sin red'),
      ]) {
        expect(JobInvoiceDifference.fromRefusal(other), isNull);
      }
    });

    test('se cobra todo el saldo si eso se iba a cobrar, o lo escrito', () {
      const invoice = JobInvoiceTotal.invoice, job = JobInvoiceTotal.job;
      final less = _differs();
      expect(less.amountFrom(invoice, typed: 50000), 50000);
      expect(less.amountFrom(job, typed: 50000), 49000);
      expect(less.amountFrom(job, typed: 20000), 20000);
      expect(less.amountFrom(job, typed: 49500), 49000);
      final more = _differs(job: 52000, paid: 10000);
      expect(more.amountFrom(invoice, typed: 40000), 40000);
      expect(more.amountFrom(job, typed: 40000), 42000);
      expect(more.amountFrom(job, typed: 5000), 5000);
    });
  });

  for (final (name, size, text) in const [
    ('computador', Size(1280, 800), 1.0),
    ('telefono', Size(360, 740), 1.0),
    ('letra-grande', Size(360, 740), 1.3),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('pregunta con las dos cifras ($name, ${brightness.name})',
          (tester) async {
        JobInvoiceTotal? chosen;
        await _pump(
          tester,
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => chosen = await askJobInvoiceTotal(
                  context, _differs(paid: name == 'telefono' ? 10000 : 0),
                  typed: name == 'telefono' ? 40000 : 50000),
              child: const Text('Cobrar'),
            ),
          ),
          size: size,
          brightness: brightness,
          text: text,
        );
        await tester.tap(find.text('Cobrar'));
        await tester.pumpAndSettle();
        expect(find.text('Factura FV-90069'), findsOneWidget);
        expect(find.text('\$50.000'), findsOneWidget);
        expect(find.text('Trabajo PG-90034'), findsOneWidget);
        expect(find.text('\$49.000'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await captureFrame('cobro-no-suman-$name-${brightness.name}');
        // Dos botones del mismo ancho, y la etiqueta entera.
        expect(tester.getSize(_asInvoice).width, tester.getSize(_asJob).width);
        for (final button in [_asInvoice, _asJob]) {
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
          final label = tester.renderObject<RenderBox>(
              find.descendant(of: button, matching: find.byType(Text)));
          expect(label.size.width, lessThan(tester.getSize(button).width - 20));
        }
        await tester.tap(_asJob);
        await tester.pumpAndSettle();
        expect(chosen, JobInvoiceTotal.job);
      });
    }
  }

  testWidgets('con otras líneas la factura no se cambia desde el cobro',
      (tester) async {
    JobInvoiceTotal? chosen = JobInvoiceTotal.job;
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => chosen = await askJobInvoiceTotal(
              context, _differs(canUpdate: false),
              typed: 50000),
          child: const Text('Cobrar'),
        ),
      ),
    );
    await tester.tap(find.text('Cobrar'));
    await tester.pumpAndSettle();
    expect(_asJob, findsNothing);
    expect(find.text('Editar la factura'), findsOneWidget);
    await captureFrame('cobro-no-suman-otras-lineas');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(chosen, isNull);
  });

  group('desde el cobro', () {
    late DatabaseService database;
    late TenantService tenant;
    late AccountingService accounting;
    late SalesService sales;
    late PaymentMethodService methods;

    setUp(() {
      database = DatabaseService();
      tenant = TenantService();
      accounting = AccountingService(database);
      sales = SalesService(database, accounting, tenant, changes: _NoChanges());
      methods = PaymentMethodService();
    });

    Future<int> open(WidgetTester tester) async {
      var completed = 0;
      // La app los trae al abrir; aquí también, antes de dibujar el cobro.
      await tester.runAsync(methods.loadPaymentMethods);
      await _pump(
        tester,
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SalesService>.value(value: sales),
            ChangeNotifierProvider<PaymentMethodService>.value(value: methods),
          ],
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: PaymentForm(
              invoice: Invoice(
                id: 'venta-1',
                tenantId: _tenantId,
                invoiceNumber: 'FV-90069',
                customerName: 'Cliente inventado',
                date: DateTime(2026, 1, 12),
                status: InvoiceStatus.confirmed,
                total: 50000,
                balance: 50000,
              ),
              dismissOnSubmit: false,
              onCompleted: () => completed++,
            ),
          ),
        ),
      );
      await tester
          .tap(find.byKey(const ValueKey('payment-charge-method-card_debit')));
      await _wait(tester);
      await tester.tap(find.byKey(const ValueKey('payment-charge-submit')));
      await _wait(tester);
      return completed;
    }

    testWidgets('poner la factura al día y cobrar es un toque', (tester) async {
      _server.differs();
      await open(tester);
      expect(find.text('Factura al día y cobrar \$49.000'), findsOneWidget);
      await tester.tap(_asJob);
      await _wait(tester);
      expect(_server.asked.map((call) => call.$1), [
        'register_sales_payment_with_invoice_tax',
        'charge_job_invoice_v1',
      ]);
      final (_, first) = _server.asked.first;
      final (_, second) = _server.asked.last;
      expect(first['p_amount'], 50000);
      expect((
        second['p_amount'],
        second['p_total_from'],
        second['p_seen_invoice_total'],
        second['p_seen_job_total'],
      ), (
        49000,
        'job',
        50000,
        49000
      ));
      expect(second['p_idempotency_key'], first['p_idempotency_key'],
          reason: 'la misma llave: un reintento no cobra dos veces');
      expect(find.text('Cobrado \$49.000 · factura al día'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('o se cobra lo que dice la factura', (tester) async {
      _server.differs();
      await open(tester);
      await tester.tap(_asInvoice);
      await _wait(tester);
      final (_, body) = _server.asked.last;
      expect((body['p_amount'], body['p_total_from']), (50000, 'invoice'));
      expect(find.text('Cobrado \$50.000'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('si se perdió la respuesta, cobrar otra vez es el mismo cobro',
        (tester) async {
      _server
        ..differs()
        ..cut = 'charge_job_invoice_v1';
      await open(tester);
      await tester.tap(_asJob);
      await _wait(tester);
      expect(
          find.textContaining('No se pudo registrar el pago'), findsOneWidget);
      final (_, lost) = _server.asked.last;
      await tester.tap(find.byKey(const ValueKey('payment-charge-submit')));
      await _wait(tester);
      final (name, again) = _server.asked.last;
      expect(_server.asked, hasLength(3));
      expect(name, 'charge_job_invoice_v1');
      expect(again, lost, reason: 'el mismo monto con la misma llave');
      await _close(tester);
    });

    testWidgets('si cambió mientras se elegía, pregunta con lo nuevo',
        (tester) async {
      _server
        ..differs()
        ..differs(job: 45000);
      await open(tester);
      await tester.tap(_asJob);
      await _wait(tester);
      expect(find.text('Factura al día y cobrar \$45.000'), findsOneWidget);
      await tester.tap(_asJob);
      await _wait(tester);
      expect(_server.asked.last.$2['p_seen_job_total'], 45000);
      expect(find.text('Cobrado \$45.000 · factura al día'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('lo que ya anotó el aviso del banco no es un error',
        (tester) async {
      _server.refusals.add({
        'code': '23514',
        'message': 'Ya está anotado: el banco avisó esta transferencia el '
            '30/12 a las 15:04.',
        'hint': 'sale_noted_by_bank_notice',
        'details': jsonEncode({'payment_id': 'pago-9'}),
      });
      final completed = await open(tester);
      expect(completed, 1, reason: 'la pantalla se cierra como al cobrar');
      expect(
          find.text('Ya está anotado: el banco avisó esta transferencia el '
              '30/12 a las 15:04.'),
          findsOneWidget);
      expect(find.textContaining('No se pudo'), findsNothing);
      expect(_server.asked, hasLength(1), reason: 'no se cobra otra vez');
      expect(_server.read, contains('sales_invoices'),
          reason: 'y la venta se vuelve a leer: ya está pagada');
      await _close(tester);
    });

    testWidgets('dejarlo no cobra ni avisa un error', (tester) async {
      _server.differs();
      await open(tester);
      await tester.tap(find.text('Cancelar'));
      await _wait(tester);
      expect(_server.asked, hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
      // Y se puede volver a intentar.
      _server.differs();
      await tester.tap(find.byKey(const ValueKey('payment-charge-submit')));
      await _wait(tester);
      expect(_asInvoice, findsOneWidget);
      await _close(tester);
    });

    testWidgets('otro rechazo sigue saliendo como error', (tester) async {
      _server.refusals.add({
        'code': '40001',
        'message': 'La factura ya no coincide con el trabajo.',
        'hint': null,
        'details': null,
      });
      await open(tester);
      expect(_asInvoice, findsNothing);
      expect(
          find.textContaining('No se pudo registrar el pago'), findsOneWidget);
      await _close(tester);
    });
  });
}
